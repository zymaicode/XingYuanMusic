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

    // [XY] v0.1.5 断点续传：目标文件名由**内容摘要**决定，而不是时间戳。
    //
    // 旧实现每次下载都新建 `xingyuan-update-<毫秒时间戳>.apk`，于是应用被杀 /
    // 用户放弃后重来一次，55MB 全白下。现在同一 Release 的同一份 APK 永远对应
    // 同一个文件名，分段文件原地复用，下次从断点继续。
    final key = (sha256Hex != null && sha256Hex.length >= 12)
        ? sha256Hex.substring(0, 12)
        : 'nosha';
    final destPath =
        dir.path + Platform.pathSeparator + 'xingyuan-update-' + key + '.apk';

    // 换版本时清掉上一版的残留（否则缓存目录会越堆越大）。
    await _evictOtherVersions(dir, key, onLog);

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

    // [XY] v0.1.5：先把「上次已经下好的部分」算进进度，进度条才不会从 0 开始跳。
    for (var i = 0; i < segments.length; i++) {
      final part = File(destPath + '.part' + i.toString());
      if (await part.exists()) {
        final len = await part.length();
        final segLen = segments[i].$2 - segments[i].$1 + 1;
        if (len > segLen) {
          // 长度异常（上次写坏了）：当作没有，删掉重下这一段
          await part.delete();
        } else {
          received += len;
        }
      }
    }
    if (received > 0) {
      onLog?.call('[XyUpdate] 断点续传：已有 ' +
          received.toString() +
          'B / ' +
          totalBytes.toString() +
          'B');
      onProgress(received, totalBytes);
    }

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
      // [XY] v0.1.5：**只有拼接成功才删分段**。失败时保留 .partN，
      // 下次进入同一版本会从这里接着下（这就是断点续传的落点）。
      for (final p in parts) {
        if (await p.exists()) {
          try {
            await p.delete();
          } catch (_) {}
        }
      }
    } on Exception {
      onLog?.call('[XyUpdate] 下载中断，已保留分段供下次续传');
      rethrow;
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

  /// 清掉不属于当前版本的文件（上一版的 apk 与 .part*）。
  ///
  /// 断点续传要求分段文件稳定保留，所以清理必须**按版本隔离**：
  /// 只删前缀不匹配的文件，当前版本的分段一个都不动。
  Future<void> _evictOtherVersions(
      Directory dir, String keepKey, void Function(String)? onLog) async {
    try {
      final keepPrefix = 'xingyuan-update-' + keepKey;
      await for (final e in dir.list()) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        if (!name.startsWith('xingyuan-update-')) continue;
        if (name.startsWith(keepPrefix)) continue;
        try {
          await e.delete();
          onLog?.call('[XyUpdate] 清理旧版本残留: ' + name);
        } catch (_) {}
      }
    } catch (e) {
      onLog?.call('[XyUpdate] 清理残留失败(忽略): ' + e.toString());
    }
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

    // [XY] v0.1.5 断点续传：这一段已经下过多少字节。
    //
    // 判定「完整」用 size >= length：拼接前每段文件大小应恰好等于段长，
    // 大于只可能是上次写到一半被打断留下的脏数据，直接删掉重下。
    var existing = await target.exists() ? await target.length() : 0;
    if (existing == length) {
      onLog?.call('[XyUpdate] 段 ' + startIndex.toString() + ' 已完整，跳过');
      return;
    }
    if (existing > length) {
      await target.delete();
      existing = 0;
    }

    Object? lastError;
    for (var attempt = 0; attempt < maxMirrorAttempts; attempt++) {
      final source = sources[(startIndex + attempt) % sources.length];
      final sw = Stopwatch()..start();
      try {
        final from = start + existing;
        final response = await _dio().get<ResponseBody>(
          source.url,
          options: Options(
            responseType: ResponseType.stream,
            headers: <String, Object?>{
              'Range': 'bytes=' + from.toString() + '-' + end.toString(),
            },
            validateStatus: (s) => s != null && s >= 200 && s < 300,
          ),
        );
        // 续传时用 append，不能覆盖已有字节
        final sink = target.openWrite(
            mode: existing > 0 ? FileMode.append : FileMode.write);
        var written = 0;
        await for (final chunk in response.data!.stream) {
          sink.add(chunk);
          written += chunk.length;
          onChunk(chunk.length);
        }
        await sink.close();
        sw.stop();
        final totalWritten = existing + written;
        if (totalWritten != length) {
          throw StateError('分段长度不符: ' +
              totalWritten.toString() +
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
        // [XY] v0.1.5：失败重试要接着写，不能重头来。
        //
        // 旧实现只是把进度回退，但 `existing` 没更新 —— 下次重试仍从老位置
        // `Range` 请求，然后把新数据 append 到已写内容后面，文件直接写坏。
        try {
          if (await target.exists()) {
            final already = await target.length();
            final newly = already - existing;
            if (newly > 0) onChunk(-newly);
            existing = already;
            if (existing >= length) {
              onLog?.call('[XyUpdate] 段 ' + startIndex.toString() + ' 补齐，跳过重试');
              return;
            }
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
