import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import 'apk_mirror.dart';

/// [XY] v0.1.2 应用内更新：APK 下载器。
///
/// ## 为什么要分片 + 镜像
///
/// 单流下载的瓶颈在「单连接对 GitHub 的吞吐」（实测约 1 MB/s），换镜像只能提升有限。
/// 分 4 段并发、每段走一个实测最快的源，把「单连接带宽」变成「多连接带宽之和」。
/// 代价是 4 倍并发连接，对 55MB 的包完全可接受。
///
/// ## 为什么每段写独立临时文件
///
/// 并发写同一个文件需要不停 `setPositionSync`，而 `writeFrom` 是异步的 ——
/// 两次 await 之间别的段可能插进来改掉文件指针，导致**静默写错位置**。
/// 写独立文件再按序拼接，逻辑简单、不会错位，代价是一次额外的 55MB 磁盘与约 1 秒拼接。
///
/// ## 可逆性
/// 删除本文件 + 移除 `android_update_dialog.dart` 的调用 = 回到「跳浏览器下载」。
class ApkDownloadService {
  ApkDownloadService._();
  static final ApkDownloadService instance = ApkDownloadService._();

  /// 分段数。1MB 以下的包不分段。
  ///
  /// v0.1.2 真机从 4 降到 2：移动网络下 4 路并发会互相抢带宽并加剧握手超时
  /// （实测段 1/2 连续 3 次连接超时，而段 0 单流反而在推进）。
  /// 桌面/宽带环境 4 路更快，但更新主要发生在手机网络。
  static const int segmentCount = 2;
  static const int minSegmentBytes = 1024 * 1024;

  /// 单段最多换几个源重试（弱网下需要更多耐心）。
  static const int maxMirrorAttempts = 5;

  // 弱网参数：移动网络握手经常 20s+，低速流中间会有长时间无数据。
  // 真机实测（4G，直连 67 KB/s）：15s connect / 60s receive 会反复把「慢但能下」
  // 的连接判死，下载永远推不完。
  Dio _dio() => Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 150),
        sendTimeout: const Duration(seconds: 30),
        headers: <String, Object?>{'User-Agent': 'XingYuanMusic-Update'},
      ));

  /// 下载 APK 到 `<cache>/xy_updates/`，返回文件。
  ///
  /// [githubUrl] 是 Release 资产原始地址；[sha256Hex] 为期望摘要（可空，空则跳过校验）。
  /// 进度回调给出累计已下载字节与总字节。
  Future<File> download({
    required String githubUrl,
    required int totalBytes,
    String? sha256Hex,
    required void Function(int received, int total) onProgress,
    void Function(String)? onLog,
  }) async {
    final dir = await _updateDir();
    final destPath = dir.path +
        Platform.pathSeparator +
        'xingyuan-update-' +
        DateTime.now().millisecondsSinceEpoch.toString() +
        '.apk';

    final ranked = await ApkMirrorSelector.rank(githubUrl, onLog: onLog);
    // 探测全失败也继续：直连仍可能在小请求上失败、大请求上可用（罕见但存在）
    final sources = ranked.isNotEmpty
        ? ranked
        : <MirrorSpeed>[
            MirrorSpeed(
              mirror: const ApkMirror('直连 GitHub', ''),
              url: githubUrl,
              bytes: 0,
              ms: 0,
            )
          ];

    onLog?.call('[XyUpdate] 开始下载 ' + totalBytes.toString() + 'B，' +
        sources.length.toString() + ' 个可用源');

    final segments = _planSegments(totalBytes);
    final parts = <File>[];
    var received = 0;

    try {
      final futures = <Future<void>>[];
      for (var i = 0; i < segments.length; i++) {
        final seg = segments[i];
        final file = File(destPath + '.part' + i.toString());
        parts.add(file);
        futures.add(_fetchSegment(
          githubUrl: githubUrl,
          sources: sources,
          start: seg.$1,
          end: seg.$2,
          target: file,
          startIndex: i,
          onChunk: (int bytes) {
            received += bytes;
            onProgress(received, totalBytes);
          },
          onLog: onLog,
        ));
      }
      await Future.wait(futures);
      await _concat(parts, destPath);
    } finally {
      for (final p in parts) {
        if (await p.exists()) {
          try {
            await p.delete();
          } catch (_) {}
        }
      }
    }

    final file = File(destPath);
    final len = await file.length();
    if (len <= 0) throw StateError('下载得到的文件为空');
    if (totalBytes > 0 && len != totalBytes) {
      throw StateError('下载大小不符：期望 ' +
          totalBytes.toString() +
          'B，实际 ' +
          len.toString() +
          'B');
    }

    if (sha256Hex != null && sha256Hex.isNotEmpty) {
      onLog?.call('[XyUpdate] 校验 sha256…');
      final actual = await _sha256Of(file);
      if (actual != sha256Hex.toLowerCase()) {
        try {
          await file.delete();
        } catch (_) {}
        throw StateError('安装包校验失败（可能被镜像篡改或下载不完整）');
      }
      onLog?.call('[XyUpdate] sha256 校验通过');
    }

    return file;
  }

  /// 更新包目录：`<cache>/xy_updates/`（与 Android 侧 FileProvider 的 `cache-path` 对齐）。
  Future<Directory> _updateDir() async {
    final base = await getTemporaryDirectory();
    final dir = Directory(base.path + Platform.pathSeparator + 'xy_updates');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 把 [total] 切成若干段；返回 (start, end) 闭区间。
  List<(int, int)> _planSegments(int total) {
    if (total <= 0) return const <(int, int)>[(0, -1)];
    if (total < minSegmentBytes) return <(int, int)>[(0, total - 1)];
    final parts = segmentCount;
    final size = (total / parts).ceil();
    final out = <(int, int)>[];
    var start = 0;
    while (start < total) {
      final end = (start + size - 1).clamp(0, total - 1);
      out.add((start, end));
      start = end + 1;
    }
    return out;
  }

  /// 拉取一段。失败按 [maxMirrorAttempts] 换源重试。
  Future<void> _fetchSegment({
    required String githubUrl,
    required List<MirrorSpeed> sources,
    required int start,
    required int end,
    required File target,
    required int startIndex,
    required void Function(int bytes) onChunk,
    void Function(String)? onLog,
  }) async {
    final length = end - start + 1;
    if (length <= 0) {
      await target.writeAsBytes(const <int>[]);
      return;
    }
    Object? lastError;
    for (var attempt = 0; attempt < maxMirrorAttempts; attempt++) {
      final source = sources[(startIndex + attempt) % sources.length];
      final sw = Stopwatch()..start();
      try {
        final response = await _dio().get<ResponseBody>(
          source.url,
          options: Options(
            responseType: ResponseType.stream,
            headers: <String, Object?>{
              'Range': 'bytes=' + start.toString() + '-' + end.toString(),
            },
            validateStatus: (s) => s != null && s >= 200 && s < 300,
          ),
        );
        final sink = target.openWrite();
        var written = 0;
        await for (final chunk in response.data!.stream) {
          sink.add(chunk);
          written += chunk.length;
          onChunk(chunk.length);
        }
        await sink.close();
        sw.stop();
        if (written != length) {
          throw StateError('分段长度不符: ' +
              written.toString() +
              ' != ' +
              length.toString());
        }
        onLog?.call('[XyUpdate] 段 ' +
            startIndex.toString() +
            ' 完成，源=' +
            source.mirror.label +
            '，' +
            sw.elapsedMilliseconds.toString() +
            'ms');
        return;
      } catch (e) {
        sw.stop();
        lastError = e;
        onLog?.call('[XyUpdate] 段 ' +
            startIndex.toString() +
            ' 第 ' +
            (attempt + 1).toString() +
            ' 次失败（源=' +
            source.mirror.label +
            '）：' +
            e.toString());
        // 失败重来会重复计数，先把已报的进度扣掉，避免进度条超过 100%
        try {
          if (await target.exists()) {
            final already = await target.length();
            if (already > 0) onChunk(-already);
          }
        } catch (_) {}
      }
    }
    throw StateError('分段下载失败: ' + (lastError?.toString() ?? '未知'));
  }

  /// 按序拼接分段文件。
  Future<void> _concat(List<File> parts, String destPath) async {
    final sink = File(destPath).openWrite();
    try {
      for (final p in parts) {
        await sink.addStream(p.openRead());
      }
    } finally {
      await sink.close();
    }
  }

  /// 流式算 SHA-256，避免把 55MB 一次性读进内存。
  Future<String> _sha256Of(File file) async {
    final sink = _DigestSink();
    final input = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    final digest = sink.value;
    if (digest == null) throw StateError('摘要计算失败');
    return digest.toString();
  }
}

/// 只收一个结果的 Digest 收集器（crypto 的分块转换需要一个 Sink）。
class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}
