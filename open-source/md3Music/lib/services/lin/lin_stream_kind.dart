// [Luolin] T-057 / TRD §31.2 流类型判定（file | hls）。
//
// 为什么要区分：HLS 是**分片流**，不是单文件。
//   · 下载：把 m3u8 当音频文件存下来是个坏掉的半成品，必须禁用；
//   · seek：只能按分片/关键帧跳，不能精确到毫秒；
//   · 投屏/转封装：HLS 需要先转（后续）。
//
// 判定依据（按可信度排序）：
//   ① Content-Type（服务端亲口说的，最准）：x-mpegurl / vnd.apple.mpegurl / dash+xml；
//   ② URL 路径后缀：.m3u8 / .m3u / .mpd（先剥 query，否则 '?token=...' 会骗过后缀判断）；
//   ③ 都不匹配 → 按单文件处理（fail-open：绝大多数是 mp3/flac）。
//
// 铁律 10（可逆）：删本文件 + 移除调用即回到「不区分流类型」。
enum LinStreamKind {
  /// 单文件（mp3/flac/m4a…），可下载、可精确 seek。
  file,
  /// 分片流（HLS / DASH），不可当文件下载、只能按分片 seek。
  hls;

  String get label => this == LinStreamKind.hls ? 'HLS 流' : '单文件';
}

class LinStreamKindDetector {
  LinStreamKindDetector._();

  /// 判定流类型。contentType 优先，其次看 url 路径后缀。
  static LinStreamKind detect({String? url, String? contentType}) {
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('mpegurl')) return LinStreamKind.hls;
    if (ct.contains('dash+xml')) return LinStreamKind.hls;

    final u = url ?? '';
    if (u.isEmpty) return LinStreamKind.file;
    // 只取 path 部分：'a.m3u8?token=xxx' 不能被 query 骗过
    var path = u;
    final q = path.indexOf('?');
    if (q >= 0) path = path.substring(0, q);
    final h = path.indexOf('#');
    if (h >= 0) path = path.substring(0, h);
    final lower = path.toLowerCase();
    if (lower.endsWith('.m3u8') ||
        lower.endsWith('.m3u') ||
        lower.endsWith('.mpd')) {
      return LinStreamKind.hls;
    }
    return LinStreamKind.file;
  }

  /// 该流类型能否作为文件下载。HLS 一律不可（半成品无意义）。
  static bool isDownloadable(LinStreamKind kind) => kind == LinStreamKind.file;

  /// seek 语义：HLS 只能按分片/关键帧跳（播放器内部行为），UI 不应承诺精确 seek。
  static bool supportsPreciseSeek(LinStreamKind kind) => kind == LinStreamKind.file;
}