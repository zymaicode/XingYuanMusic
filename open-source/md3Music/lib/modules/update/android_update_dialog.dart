import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'apk_download_service.dart';
import 'apk_install_bridge.dart';
import 'release_info.dart';
import 'update_notes_view.dart';

/// [XY] v0.1.2 应用内更新对话框（Android）。
///
/// ## 为什么要它
///
/// 之前「更新最新版本」直接跳 GitHub 发布页：用户要在浏览器里找资产、点下载、
/// 等系统下载器、再回文件管理器点安装 —— 四步，且很多机型浏览器下载 55MB 极慢。
/// 现在全部在应用内完成：测速择优 → 分片并发下载 → sha256 校验 → 拉起系统安装器。
///
/// ## 状态机
///
/// ```
/// initial ──点「下载并安装」──> downloading ──> verifying ──> ready ──> 系统安装器
///    ↑                              │                                    │
///    └──────── failed ←─────────────┘                    未授权 ──> needPermission
/// ```
///
/// 任何一步失败都保留「前往发布页」的兜底入口，不会把用户堵死。
enum _UpdatePhase { initial, downloading, verifying, ready, needPermission, failed }

Future<void> showAndroidUpdateDialog(
  BuildContext context,
  ReleaseInfo release, {
  String currentVersion = '',
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => AndroidUpdateDialog(
      release: release,
      currentVersion: currentVersion,
    ),
  );
}

class AndroidUpdateDialog extends StatefulWidget {
  const AndroidUpdateDialog({
    super.key,
    required this.release,
    this.currentVersion = '',
  });

  final ReleaseInfo release;
  final String currentVersion;

  @override
  State<AndroidUpdateDialog> createState() => _AndroidUpdateDialogState();
}

class _AndroidUpdateDialogState extends State<AndroidUpdateDialog> {
  _UpdatePhase _phase = _UpdatePhase.initial;
  int _received = 0;
  int _total = 0;
  String _error = '';
  File? _file;

  // 瞬时速度：每 500ms 采样一次，避免进度回调节流导致数字乱跳
  int _lastSampleMs = 0;
  int _lastSampleBytes = 0;
  double _speedBytesPerSec = 0;

  /// [XY] v0.1.14：最近一条与线路相关的日志（让用户看见「正在用哪条线」）。
  ///
  /// v0.1.13 起下载会在段之间按实测吞吐换线，但换线过程只有日志 ——
  /// 用户体感是「速度忽然变了却不知道为什么」。这里把最近一条线路事件显示出来，
  /// 也让「智能选线」这件事可被验证。
  String? _routeHint;

  bool get _busy =>
      _phase == _UpdatePhase.downloading || _phase == _UpdatePhase.verifying;

  String get _sizeLabel {
    final t = _total > 0 ? _total : (widget.release.androidApkSize ?? 0);
    if (t <= 0) return '未知大小';
    return (t / 1024 / 1024).toStringAsFixed(1) + ' MB';
  }

  String get _progressLabel {
    if (_total <= 0) return '准备中…';
    final got = (_received / 1024 / 1024).toStringAsFixed(1);
    final all = (_total / 1024 / 1024).toStringAsFixed(1);
    final speed = _speedBytesPerSec > 0
        ? ' · ' + (_speedBytesPerSec / 1024 / 1024).toStringAsFixed(2) + ' MB/s'
        : '';
    return got + ' / ' + all + ' MB' + speed + _etaLabel;
  }

  /// [XY] v0.1.5：剩余时间。弱网下 55MB 要十几分钟，只有百分比用户没法判断
  /// 「要不要等」还是「换个网络」。速度是 500ms 采样的瞬时值，会跳，所以
  /// 只在速度稳定下来（>0）时才显示，且上限 1 小时（再久显示出来也没意义）。
  String get _etaLabel {
    if (_total <= 0 || _received <= 0 || _speedBytesPerSec <= 0) return '';
    final remainSec = (_total - _received) / _speedBytesPerSec;
    if (remainSec <= 0 || remainSec > 3600) return '';
    final m = remainSec ~/ 60;
    final s = (remainSec % 60).round();
    if (m <= 0) return ' · 剩余 ' + s.toString() + ' 秒';
    return ' · 剩余 ' + m.toString() + ' 分 ' + s.toString() + ' 秒';
  }

  Future<void> _start() async {
    final url = widget.release.androidApkUrl;
    if (url == null || url.isEmpty) {
      setState(() {
        _phase = _UpdatePhase.failed;
        _error = '这次 Release 没有附带 APK 资产';
      });
      return;
    }
    setState(() {
      _phase = _UpdatePhase.downloading;
      _received = 0;
      _total = widget.release.androidApkSize ?? 0;
      _error = '';
      _speedBytesPerSec = 0;
      _lastSampleMs = 0;
      _lastSampleBytes = 0;
    });
    try {
      final file = await ApkDownloadService.instance.download(
        githubUrl: url,
        totalBytes: widget.release.androidApkSize ?? 0,
        sha256Hex: widget.release.androidApkSha256,
        onProgress: (received, total) {
          if (!mounted) return;
          final now = DateTime.now().millisecondsSinceEpoch;
          setState(() {
            _received = received < 0 ? 0 : received;
            if (total > 0) _total = total;
            if (_lastSampleMs == 0) {
              _lastSampleMs = now;
              _lastSampleBytes = _received;
            } else if (now - _lastSampleMs >= 500) {
              final delta = _received - _lastSampleBytes;
              final ms = now - _lastSampleMs;
              if (ms > 0) _speedBytesPerSec = delta * 1000 / ms;
              _lastSampleMs = now;
              _lastSampleBytes = _received;
            }
          });
        },
        onLog: (m) {
          debugPrint(m);
          // 只把「线路级别」的事件抬到 UI（段完成/失败、初始评分），逐字节日志不抬
          if (m.contains('线路') || m.contains('评分')) {
            if (!mounted) return;
            setState(() => _routeHint = m.replaceFirst('[XyUpdate] ', ''));
          }
        },
      );
      if (!mounted) return;

      // [XY] v0.1.2：安装前自检（移植自 dsh-Go 的 ApkInstaller.inspect）。
      // 镜像链路多一层第三方转发，SHA-256 只能证明「拿到的是这个文件」，
      // 证明不了「这个文件该装在这台机器上」。包名/版本/签名在这里卡一道。
      final inspect = await ApkInstallBridge.inspect(file.path);
      final problem = _inspectProblem(inspect);
      if (problem != null) {
        setState(() {
          _phase = _UpdatePhase.failed;
          _error = problem;
        });
        return;
      }

      setState(() {
        _file = file;
        _phase = _UpdatePhase.ready;
      });
      await _install();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.failed;
        _error = _classifyFailure(e.toString());
      });
    }
  }

  /// [XY] v0.1.3：失败原因分类。
  ///
  /// 之前所有失败都只给一句 `e.toString()`，用户分不清「网络断了」和「包被改了」。
  /// 分类只影响文案与「重试」是否有意义，不改变重试行为本身。
  String _classifyFailure(String raw) {
    final t = raw.toLowerCase();
    if (t.contains('sha256') || t.contains('校验') || t.contains('大小不符')) {
      return '安装包校验未通过（可能下载不完整或被中间节点改动），已删除，可重试';
    }
    if (t.contains('包名') || t.contains('签名') || t.contains('不是本应用')) {
      return '安装包与本机不一致，已拒绝安装：' + raw;
    }
    if (t.contains('timeout') ||
        t.contains('socket') ||
        t.contains('connect') ||
        t.contains('network')) {
      return '网络中断或镜像无响应，可换个网络后重试：' + raw;
    }
    if (t.contains('no space') || t.contains('磁盘') || t.contains('存储')) {
      return '存储空间不足，清理后重试';
    }
    return raw;
  }

  /// 返回 null 表示可以装；否则返回给用户看的原因。
  ///
  /// 三条都不放行：解析不出、包名不符、签名不符。版本号只做提示（降级安装系统自会拒绝）。
  String? _inspectProblem(ApkInspectResult info) {
    if (!info.valid) {
      return '安装包无法解析' + (info.reason == null ? '' : '：' + info.reason!);
    }
    if (!info.samePackage) {
      return '安装包不是本应用（包名 ' + (info.packageName ?? '未知') + '），已放弃安装';
    }
    if (info.signatureMatches == false) {
      return '安装包签名与当前版本不一致，系统会拒绝覆盖安装';
    }
    return null;
  }

  /// 下载彻底失败时的兜底：回 Release 页用手动方式下载，不把用户堵死。
  Future<void> _openFallback() async {
    final uri = Uri.tryParse(widget.release.htmlUrl);
    if (uri == null) return;
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  Future<void> _install() async {
    final file = _file;
    if (file == null) return;
    final can = await ApkInstallBridge.canRequestInstall();
    if (!can) {
      await ApkInstallBridge.openInstallSettings();
      if (!mounted) return;
      setState(() => _phase = _UpdatePhase.needPermission);
      return;
    }
    final ok = await ApkInstallBridge.install(file.path);
    if (!mounted) return;
    if (!ok) {
      setState(() => _phase = _UpdatePhase.needPermission);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final body = widget.release.body.trim();
    final progress = (_total > 0 && _received > 0)
        ? (_received / _total).clamp(0.0, 1.0)
        : null;

    return AlertDialog(
      title: Text('发现新版本 ' + widget.release.tagName),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.currentVersion.isEmpty
                  ? '安装包 ' + _sizeLabel
                  : '当前 v' + widget.currentVersion + ' → 新版 ' + _sizeLabel,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 12),
              // [XY] v0.1.3：Release 正文是 Markdown，原来原样显示（`## 安装包`、
              // `| 项 | 值 |` 全都裸奔）。改用轻量渲染，不引第三方解析器。
              UpdateNotesView(markdown: body, maxHeight: 240),
            ],
            if (_busy) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: progress),
              const SizedBox(height: 8),
              Text(
                _phase == _UpdatePhase.verifying ? '校验安装包完整性…' : _progressLabel,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              // [XY] v0.1.14：让「正在用哪条线」可见 —— 换线是自动的，
              // 但用户体感是「速度忽然变了」，不给线索会以为卡了。
              if (_routeHint != null) ...[
                const SizedBox(height: 4),
                Text(
                  _routeHint!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ],
            if (_phase == _UpdatePhase.needPermission) ...[
              const SizedBox(height: 16),
              Text(
                '需要先允许「安装未知应用」，授权后返回本页面再点安装。',
                style: tt.bodySmall?.copyWith(color: cs.error),
              ),
            ],
            if (_phase == _UpdatePhase.failed) ...[
              const SizedBox(height: 16),
              Text(
                '下载失败：' + _error,
                style: tt.bodySmall?.copyWith(color: cs.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(_phase == _UpdatePhase.ready ? '稍后安装' : '稍后'),
        ),
        if (_phase == _UpdatePhase.initial)
          FilledButton(
            onPressed: _start,
            child: const Text('下载并安装'),
          ),
        if (_phase == _UpdatePhase.failed) ...[
          TextButton(
            onPressed: _openFallback,
            child: const Text('前往发布页'),
          ),
          FilledButton(
            onPressed: _start,
            child: const Text('重试'),
          ),
        ],
        if (_phase == _UpdatePhase.needPermission)
          FilledButton(
            onPressed: _install,
            child: const Text('重新安装'),
          ),
        if (_phase == _UpdatePhase.ready)
          FilledButton(
            onPressed: _install,
            child: const Text('安装'),
          ),
      ],
    );
  }
}
