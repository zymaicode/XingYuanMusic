import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import 'apk_mirror.dart';
import '../../core/config/remote_config.dart';
import '../../core/services/xy_event.dart';
import 'apk_route.dart';
import 'update_route_mode.dart';
import 'route_scoreboard.dart';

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
/// [XY] v0.1.25：该线路不支持 Range（返回 200 而非 206）。
///
/// 捕获后整个下载降级为单流（1 段覆盖全文件），而不是分段重试。
class _RangeUnsupported implements Exception {
  const _RangeUnsupported(this.routeLabel);
  final String routeLabel;
  @override
  String toString() => '$routeLabel 不支持分段下载（未返回 206）';
}

class ApkDownloadService {
  ApkDownloadService._();
  static final ApkDownloadService instance = ApkDownloadService._();

  /// 分段数。1MB 以下的包不分段。
  ///
  /// ## 为什么 v0.1.13 又改回 4 段（但限制并发 2）
  ///
  /// v0.1.2 从 4 降到 2，是因为**4 路并发**在移动网络下互相抢带宽、握手超时翻倍。
  /// 但段数太少还有个副作用：段越长，线路决定就越「一锤定音」。
  /// 真机实测（用户报告）：一次下载里前半截国内线路快、后半截国外线路快，
  /// 2 段 × 27MB 意味着很可能整段都跑在一条已经变慢的线路上。
  ///
  /// 现在分开两件事：**段数 4**（更细的线路切换粒度）+ **并发 2**（不抢带宽）。
  /// [XY] v0.1.35：改为可远程配置（默认值仍在 RemoteConfig.defaults 里）。
  static int get segmentCount =>
      RemoteConfig.instance.getInt('download.segmentCount');
  static const int minSegmentBytes = 1024 * 1024;

  /// 同时进行的段数上限。段数多于它时，其余段排队。
  /// [XY] v0.1.35：可远程调（曾因固定 2 路并发导致下载不满带宽）。
  static int get maxConcurrentSegments =>
      RemoteConfig.instance.getInt('download.maxConcurrentSegments');

  /// 单段最多换几条线路重试（弱网下需要更多耐心）。
  static const int maxRouteAttempts = 5;

  // 弱网参数：移动网络握手经常 20s+，低速流中间会有长时间无数据。
  // 真机实测（4G，直连 67 KB/s）：15s connect / 60s receive 会反复把「慢但能下」
  // 的连接判死，下载永远推不完。
  Dio _dio() => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 150),
      sendTimeout: const Duration(seconds: 30),
      headers: <String, Object?>{'User-Agent': 'XingYuanMusic-Update'},
    ),
  );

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

    // [XY] v0.1.25：线路由**用户自选**（直链 / 镜像加速）。
    //
    // 智能分流（v0.1.13 的 EWMA 评分 + 段级择优）保留代码但置空：
    // 实测开局探测严重低估速度（探测 15KB/s，实测 856KB/s），初始评分不可信。
    // 用户比自己清楚有没有开代理，让他选比我们猜准。
    final mode = UpdateRouteModeStore.instance.mode;
    final routes = kSmartRouteSelection
        ? kUpdateRoutes.where((r) => r.enabled).toList()
        : _routesForMode(mode);
    if (routes.isEmpty) {
      throw StateError('没有可用的下载线路（模式: $mode）');
    }
    final scoreboard = RouteScoreboard();
    if (kSmartRouteSelection) {
      final probed = await ApkMirrorSelector.probeRoutes(
        githubUrl,
        routes,
        onLog: onLog,
      );
      scoreboard.seed(probed);
    }

    onLog?.call(
      '[XyUpdate] 开始下载 ' +
          totalBytes.toString() +
          'B，模式=' +
          modeLabel(mode) +
          '，候选线路=' +
          routes.map((r) => r.label).join('/'),
    );
    // [XY] v0.1.27：下载全链路埋点（用户点名要的）
    XyEvent.log('update.start', {
      'mode': mode.name,
      'bytes': totalBytes,
      'routes': routes.length,
      'segments': segmentCount,
      'concurrency': maxConcurrentSegments,
      'smart': kSmartRouteSelection,
    });

    // 全链路计时（给 update.done 算总吞吐）
    final totalSw = Stopwatch()..start();

    // [XY] v0.1.42：**先判断候选线路能不能分段，再决定下载形态**。
    //
    // Gitee 忽略 Range 头（实测 `-r 0-1048575` 返回完整 55.7MB），
    // 原先的流程是「先分段 → 拿不到 206 → 抛 _RangeUnsupported → 删半成品
    // → 整包单流重下」—— 用户选了 Gitee 就必然白跑一轮。
    //
    // 现在：所有候选线路都不支持 Range 时，**一开始就走单流**。
    // 混合模式（mirror）里 Gitee 已被排除，所以这里只会命中 Gitee 模式。
    final canSegment = totalBytes > 0 && routes.any((r) => r.supportsRange);
    final unknownLength = totalBytes <= 0;
    final segments = canSegment
        ? _planSegments(totalBytes)
        : <(int, int)>[(0, totalBytes > 0 ? totalBytes - 1 : 0)];
    final parts = <File>[];
    var received = 0;
    if (!canSegment) {
      onLog?.call(
        '[XyUpdate] 候选线路不支持分段（' +
            routes.map((r) => r.label).join('/') +
            '），直接单流下载',
      );
      XyEvent.log('update.single', {
        'reason': 'no-range-support',
        'routes': routes.map((r) => r.id).join(','),
        'bytes': totalBytes,
      });
    }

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
      onLog?.call(
        '[XyUpdate] 断点续传：已有 ' +
            received.toString() +
            'B / ' +
            totalBytes.toString() +
            'B',
      );
      onProgress(received, totalBytes);
    }

    try {
      // 段任务：每段独立选线路，但同时最多跑 maxConcurrentSegments 个。
      final tasks = <Future<void> Function()>[];
      for (var i = 0; i < segments.length; i++) {
        final seg = segments[i];
        final file = File(destPath + '.part' + i.toString());
        parts.add(file);
        tasks.add(
          () => _fetchSegment(
            githubUrl: githubUrl,
            routes: routes,
            scoreboard: scoreboard,
            start: seg.$1,
            end: seg.$2,
            target: file,
            startIndex: i,
            // 不支持分段时已经只规划了 1 段，这里同样放行 200 响应。
            allowSingleStream: !canSegment,
            unknownLength: unknownLength,
            onChunk: (int bytes) {
              received += bytes;
              onProgress(received, totalBytes);
            },
            onLog: onLog,
          ),
        );
      }
      try {
        await _runWithConcurrency(tasks, maxConcurrentSegments);
      } on _RangeUnsupported catch (e) {
        // [XY] v0.1.25：线路不支持分段 → 删掉半成品，整包单流重下。
        //
        // 单流只发一个请求，不依赖 Range，对代理/反代最友好。
        // 代价是不能并发，但只要线路本身够快，比「分段反复失败重下整包」快得多。
        onLog?.call('[XyUpdate] ' + e.toString() + '，降级为单流下载');
        XyEvent.log('update.degrade', {
          'reason': 'range-unsupported',
          'route': e.routeLabel,
          'bytes': totalBytes,
        });
        for (final p in parts) {
          try {
            if (await p.exists()) await p.delete();
          } catch (_) {}
        }
        parts
          ..clear()
          ..add(File(destPath + '.part0'));
        received = 0;
        onProgress(0, totalBytes);
        await _fetchSegment(
          githubUrl: githubUrl,
          routes: routes,
          scoreboard: scoreboard,
          start: 0,
          end: totalBytes > 0 ? totalBytes - 1 : 0,
          target: parts.first,
          startIndex: 0,
          allowSingleStream: true,
          unknownLength: unknownLength,
          onChunk: (int bytes) {
            received += bytes;
            onProgress(received, totalBytes);
          },
          onLog: onLog,
        );
      }
      onLog?.call('[XyUpdate] 下载完成，最终评分: ' + scoreboard.describe(routes));
      XyEvent.log('update.done', {
        'bytes': totalBytes,
        'ms': totalSw.elapsedMilliseconds,
        'kbps': totalSw.elapsedMilliseconds > 0
            ? ((totalBytes / 1024) / (totalSw.elapsedMilliseconds / 1000))
                  .round()
            : 0,
      });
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
      throw StateError(
        '下载大小不符：期望 ' + totalBytes.toString() + 'B，实际 ' + len.toString() + 'B',
      );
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
    Directory dir,
    String keepKey,
    void Function(String)? onLog,
  ) async {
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

  /// 并发调度：同时最多 [limit] 个任务，其余排队。
  ///
  /// 不用 `Future.wait` 一把梭：段数从 2 提到 4 后，4 路并发会在移动网络下抢带宽
  /// （v0.1.2 真机实测过：段 1/2 连续 3 次连接超时，而单流在推进）。
  Future<void> _runWithConcurrency(
    List<Future<void> Function()> tasks,
    int limit,
  ) async {
    if (tasks.isEmpty) return;
    var next = 0;
    Object? firstError;
    StackTrace? firstStack;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= tasks.length) return;
        try {
          await tasks[i]();
        } catch (e, st) {
          // 记录第一个错误，但让其它段继续跑（失败段会在下一轮同一版本续传）
          firstError ??= e;
          firstStack ??= st;
        }
      }
    }

    final workers = <Future<void>>[];
    for (var i = 0; i < limit && i < tasks.length; i++) {
      workers.add(worker());
    }
    await Future.wait(workers);
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
  }

  /// [XY] v0.1.25：按用户选择的模式挑候选线路。
  ///
  /// - 直链：只给 GitHub 直链一条
  /// - **Gitee：只给 gitee 一条**（v0.1.40 新增，国内不开代理时最稳）
  /// - 镜像加速：给全部镜像线路（按定义顺序，失败自动换下一条）
  ///
  /// [gitee] 是 `RouteKind.template`（`isDirect == false`），原先被并进 mirror 与三个
  /// gh 反代混排 —— 用户在设置里看不到它，也就无法主动选它。
  static List<UpdateRoute> _routesForMode(UpdateRouteMode mode) {
    final all = kUpdateRoutes.where((r) => r.enabled).toList();
    switch (mode) {
      case UpdateRouteMode.direct:
        return all.where((r) => r.isDirect).toList();
      case UpdateRouteMode.gitee:
        return all.where((r) => r.id == 'gitee').toList();
      case UpdateRouteMode.mirror:
        // mirror 里排除 gitee：它有自己的独立选项，混进来会让「镜像加速」
        // 的行为随 Gitee 可用性漂移，不好排查。
        return all.where((r) => !r.isDirect && r.id != 'gitee').toList();
    }
  }

  /// 模式的中文名（日志与 toast 共用）。
  static String modeLabel(UpdateRouteMode mode) {
    switch (mode) {
      case UpdateRouteMode.direct:
        return '直链';
      case UpdateRouteMode.gitee:
        return 'Gitee';
      case UpdateRouteMode.mirror:
        return '镜像加速';
    }
  }

  /// 拉取一段。每次尝试按评分板选**当前最快**的线路，失败则排除该线重试。
  Future<void> _fetchSegment({
    required String githubUrl,
    required List<UpdateRoute> routes,
    required RouteScoreboard scoreboard,
    required int start,
    required int end,
    required File target,
    required int startIndex,
    required void Function(int bytes) onChunk,
    void Function(String)? onLog,

    /// true 表示本次是**整包单流**（不分段）：此时允许服务器返回 200。
    bool allowSingleStream = false,

    /// true 表示总大小未知（例如 Gitee 资产没有 size）：跳过长度校验，读到 EOF 为止。
    bool unknownLength = false,
  }) async {
    final length = unknownLength ? -1 : end - start + 1;
    if (!unknownLength && length <= 0) {
      await target.writeAsBytes(const <int>[]);
      return;
    }

    // [XY] v0.1.5 断点续传：这一段已经下过多少字节。
    //
    // 判定「完整」用 size >= length：拼接前每段文件大小应恰好等于段长，
    // 大于只可能是上次写到一半被打断留下的脏数据，直接删掉重下。
    var existing = await target.exists() ? await target.length() : 0;
    if (!unknownLength && existing == length) {
      onLog?.call('[XyUpdate] 段 ' + startIndex.toString() + ' 已完整，跳过');
      return;
    }
    if (!unknownLength && existing > length) {
      await target.delete();
      existing = 0;
    }

    Object? lastError;
    final tried = <String>{};
    for (var attempt = 0; attempt < maxRouteAttempts; attempt++) {
      // [XY] v0.1.13：按评分选线路，而不是按下标轮转。
      //
      // 轮转的问题：第 1 次用 A、第 2 次用 B、第 3 次用 C，与你现在哪条快无关。
      // 现在每次重试都取「当前评分最高且本轮没试过」的那条；全试过了就清空重来。
      var route = scoreboard.best(routes, exclude: tried);
      if (route == null) {
        tried.clear();
        route = scoreboard.best(routes);
      }
      if (route == null) {
        throw StateError('没有可用的更新线路');
      }
      tried.add(route.id);
      final source = route;
      final url = route.build(githubUrl);
      final sw = Stopwatch()..start();
      var attemptBytes = 0;
      try {
        final from = start + existing;
        // [XY] v0.1.42：单流用**开区间**（`bytes=N-`），分段用闭区间。
        //
        // - 分段：必须闭区间，服务端要知道段的边界，且必须回 206。
        // - 单流：开区间是标准写法（HTTP/1.1 RFC 7233）。发闭区间 `bytes=0-58452437`
        //   对 Gitee 这种忽略 Range 的线路无害（它照样返 200 全量），但对支持 Range
        //   的线路会多做一次边界校验；而 `-` 结尾的语义就是「从这里到文件末尾」，
        //   服务端不必知道文件总长也能处理。
        final rangeHeader = allowSingleStream
            ? 'bytes=' + from.toString() + '-'
            : 'bytes=' + from.toString() + '-' + end.toString();
        final response = await _dio().get<ResponseBody>(
          url,
          options: Options(
            responseType: ResponseType.stream,
            headers: <String, Object?>{'Range': rangeHeader},
            // 只接受 206（Partial Content）。
            //
            // ## 为什么必须严格（v0.1.25 修）
            //
            // 之前写的是 200~299 全接受。当代理或镜像**忽略 Range** 直接返回 200 +
            // 整个文件时，这一段的 `written` 会是 55MB 而不是 14MB，于是
            // `totalWritten != length` 抛错 → 重试 → 又下整个文件。
            // 4 段 × 5 次重试 = 最多 1.1GB 流量，表现就是「开了代理还是慢」。
            //
            // 现在拿到非 206 就判定该线路不支持分段，向上抛给 download() 降级单流。
            validateStatus: (s) => s == 206 || s == 200,
          ),
        );
        if (response.statusCode != 206 && !allowSingleStream) {
          throw _RangeUnsupported(source.label);
        }
        // 总大小未知且服务器返回 200（忽略 Range）时，从头写，避免把整包追加到半成品后面。
        if (unknownLength && response.statusCode == 200 && existing > 0) {
          onChunk(-existing);
          await target.writeAsBytes(const <int>[]);
          existing = 0;
        }
        // 续传时用 append，不能覆盖已有字节
        final sink = target.openWrite(
          mode: existing > 0 ? FileMode.append : FileMode.write,
        );
        var written = 0;
        await for (final chunk in response.data!.stream) {
          sink.add(chunk);
          written += chunk.length;
          onChunk(chunk.length);
        }
        await sink.close();
        sw.stop();
        final totalWritten = existing + written;
        if (!unknownLength && totalWritten != length) {
          throw StateError(
            '分段长度不符: ' + totalWritten.toString() + ' != ' + length.toString(),
          );
        }
        // [XY] v0.1.13：把本次实测吞吐反馈给评分板 —— 这是「后半截网络变好」
        // 能被下一段立刻利用的关键。用**网络字节数**（written）而不是总写入量，
        // 因为续传的 existing 那部分不是这次的功劳。
        scoreboard.recordSuccess(source.id, written, sw.elapsedMilliseconds);
        // 吞吐是判断「线路到底多快」的唯一硬指标（KB/s）
        final kbps = sw.elapsedMilliseconds > 0
            ? (written / 1024) / (sw.elapsedMilliseconds / 1000)
            : 0.0;
        XyEvent.log('update.segment', {
          'idx': startIndex,
          'route': source.label,
          'kb': (written / 1024).round(),
          'ms': sw.elapsedMilliseconds,
          'kbps': kbps.round(),
          'single': allowSingleStream,
          'attempt': attempt + 1,
        });
        onLog?.call(
          '[XyUpdate] 段 ' +
              startIndex.toString() +
              ' 完成，线路=' +
              source.label +
              '，' +
              sw.elapsedMilliseconds.toString() +
              'ms/' +
              (written / 1024).toStringAsFixed(0) +
              'KB',
        );
        return;
      } catch (e) {
        sw.stop();
        lastError = e;
        // 线路失败要扣分（不是清零）：一次超时不代表这条线废了，但确实该让位
        scoreboard.recordFailure(source.id);
        XyEvent.log('update.segmentFail', {
          'idx': startIndex,
          'route': source.label,
          'attempt': attempt + 1,
          'errType': e.runtimeType.toString(),
          'err': e.toString().length > 160
              ? '${e.toString().substring(0, 160)}…'
              : e.toString(),
        });
        onLog?.call(
          '[XyUpdate] 段 ' +
              startIndex.toString() +
              ' 第 ' +
              (attempt + 1).toString() +
              ' 次失败（线路=' +
              source.label +
              '）：' +
              e.toString(),
        );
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
            if (!unknownLength && existing >= length) {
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
