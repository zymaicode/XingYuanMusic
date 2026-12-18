import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/xy_event.dart';
import '../../../core/theme/app_dimens.dart';
import 'apk_install_bridge.dart';
import 'release_info.dart';
import 'update_download_controller.dart';
import 'update_notes_view.dart';

/// 展示更新面板。
///
/// ## [XY] v0.1.15 重构：面板变成「视图」
///
/// v0.1.2 ~ 0.1.14 里下载逻辑长在这个 State 的 `_start()` 中，
/// 于是用户一关面板下载就断。现在下载归 [UpdateDownloadController] 全局持有，
/// 这里只负责画，并允许随时关闭（下载继续、通知栏可看进度）。
bool _androidUpdateDialogVisible = false;

/// 当前是否已有安卓更新面板在屏幕上。后台下载完成时用这个防止重复弹窗。
bool get isAndroidUpdateDialogVisible => _androidUpdateDialogVisible;

Future<void> showAndroidUpdateDialog(
  BuildContext context, {
  required ReleaseInfo release,
  bool startupCheck = false,
}) async {
  if (_androidUpdateDialogVisible) return;
  _androidUpdateDialogVisible = true;
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: !startupCheck,
      builder: (_) => AndroidUpdateDialog(release: release),
    );
  } finally {
    _androidUpdateDialogVisible = false;
  }
}

class AndroidUpdateDialog extends StatefulWidget {
  const AndroidUpdateDialog({super.key, required this.release});

  final ReleaseInfo release;

  @override
  State<AndroidUpdateDialog> createState() => _AndroidUpdateDialogState();
}

class _AndroidUpdateDialogState extends State<AndroidUpdateDialog> {
  final UpdateDownloadController _ctl = UpdateDownloadController.instance;

  @override
  void initState() {
    super.initState();
    _ctl.addListener(_onChanged);
  }

  @override
  void dispose() {
    _ctl.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final release = widget.release;
    final phase = _ctl.phase;
    final sizeMb = release.androidApkSize == null
        ? ''
        : (release.androidApkSize! / 1024 / 1024).toStringAsFixed(1) + ' MB';

    // 更新内容只取正文里「---」之前的部分：后面是安装包表格（版本/渠道/大小/签名），
    // 那属于元数据，塞进面板只会让内容显得冗杂。大小单独用一行小字给。
    final notesBody = _stripMeta(release.body);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.lg,
          AppSpacing.xl,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '发现新版本 v${release.version}',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              sizeMb.isEmpty ? '有可用更新' : '下载大小 $sizeMb',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (notesBody.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('更新内容', style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              UpdateNotesView(markdown: notesBody, maxHeight: 260),
            ],
            if (phase == UpdatePhase.downloading || phase == UpdatePhase.verifying)
              _progressBlock(cs, tt),
            if (phase == UpdatePhase.failed) ...[
              const SizedBox(height: 12),
              Text(
                '下载失败：${_ctl.error ?? '未知原因'}',
                style: tt.bodySmall?.copyWith(color: cs.error),
              ),
            ],
            if (phase == UpdatePhase.needPermission) ...[
              const SizedBox(height: 12),
              Text(
                '需要先允许「安装未知应用」，授权后返回本页面再点安装。',
                style: tt.bodySmall?.copyWith(color: cs.error),
              ),
            ],
            const SizedBox(height: 18),
            _actions(context, phase),
          ],
        ),
      ),
    );
  }

  Widget _progressBlock(ColorScheme cs, TextTheme tt) {
    final total = _ctl.total;
    final received = _ctl.received;
    final progress = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        LinearProgressIndicator(value: progress),
        const SizedBox(height: 8),
        Text(
          _progressText(),
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        if (_ctl.routeHint != null) ...[
          const SizedBox(height: 4),
          Text(
            _ctl.routeHint!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: tt.labelSmall?.copyWith(
              color: cs.onSurfaceVariant.withValues(alpha: 0.75),
            ),
          ),
        ],
      ],
    );
  }

  String _progressText() {
    final total = _ctl.total;
    if (total <= 0) return '准备中…';
    final got = (_ctl.received / 1024 / 1024).toStringAsFixed(1);
    final all = (total / 1024 / 1024).toStringAsFixed(1);
    final speed = _ctl.speedBytesPerSec > 0
        ? ' · ${(_ctl.speedBytesPerSec / 1024 / 1024).toStringAsFixed(2)} MB/s'
        : '';
    final remain = _etaText(total);
    return '$got / $all MB$speed$remain';
  }

  String _etaText(int total) {
    final speed = _ctl.speedBytesPerSec;
    if (speed <= 0 || _ctl.received <= 0) return '';
    final remainSec = (total - _ctl.received) / speed;
    if (remainSec <= 0 || remainSec > 3600) return '';
    final m = remainSec ~/ 60;
    final s = (remainSec % 60).round();
    return m <= 0 ? ' · 剩余 $s 秒' : ' · 剩余 $m 分 $s 秒';
  }

  /// 更新前后的按钮组（与 dsh-Go 的 `pair()` 同构：左次要、右主要）。
  Widget _actions(BuildContext context, UpdatePhase phase) {
    void dismiss(String action) {
      XyEvent.log('update.dialog.close', {
        'version': widget.release.version,
        'phase': _ctl.phase.name,
        'action': action,
      });
      Navigator.of(context).pop();
    }

    void close() => dismiss('later');
    final size = const Size.fromHeight(44);

    Widget pair(String secondary, VoidCallback? onSecondary, String primary,
        VoidCallback? onPrimary) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: size),
              onPressed: onSecondary,
              child: Text(secondary),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: size),
              onPressed: onPrimary,
              child: Text(primary),
            ),
          ),
        ],
      );
    }

    switch (phase) {
      case UpdatePhase.idle:
      case UpdatePhase.failed:
        // 更新前：稍后 / 立即更新（失败时「重试」= 立即更新）
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pair('稍后', close, phase == UpdatePhase.failed ? '重试' : '立即更新',
                () => _ctl.start(widget.release)),
            if (phase == UpdatePhase.failed)
              TextButton(
                onPressed: () => _openFallback(context),
                child: const Text('前往发布页手动下载'),
              ),
          ],
        );
      case UpdatePhase.downloading:
      case UpdatePhase.verifying:
        // 下载中：后台运行（关面板不中止）/ 取消
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pair(
              '取消下载',
              () => _ctl.cancel(),
              '后台运行',
              () => dismiss('background'),
            ),
            const SizedBox(height: 6),
            Text(
              '切到后台或锁屏都不会中断下载，通知栏可看进度。',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        );
      case UpdatePhase.ready:
        return pair('稍后', close, '安装', () => _install(context));
      case UpdatePhase.needPermission:
        return pair('稍后', close, '重新安装', () => _install(context));
    }
  }

  Future<void> _install(BuildContext context) async {
    final file = _ctl.file;
    if (file == null) return;
    XyEvent.log('update.install.start', {'version': widget.release.version});
    try {
      final ok = await ApkInstallBridge.install(file.path);
      XyEvent.log('update.install.result', {
        'version': widget.release.version,
        'stage': ok ? 'installer_opened' : 'need_permission',
      });
      if (!ok) {
        _ctl.setNeedPermission();
        return;
      }
      if (context.mounted) Navigator.of(context).maybePop();
    } catch (e) {
      debugPrint('[XyUpdate] 拉起安装器失败: $e');
      XyEvent.log('update.install.result', {
        'version': widget.release.version,
        'stage': 'failed',
      });
      _ctl.markFailed('拉起系统安装器失败：$e');
    }
  }

  Future<void> _openFallback(BuildContext context) async {
    final url = widget.release.htmlUrl;
    if (url == null || url.isEmpty) return;
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('[XyUpdate] 打开发布页失败: $e');
    }
  }

  /// 去掉 Release 正文里 `---` 之后的安装包元数据表。
  static String _stripMeta(String body) {
    final idx = body.indexOf('\n---');
    if (idx > 0) return body.substring(0, idx).trim();
    return body.trim();
  }
}
