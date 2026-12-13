import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/remote_config.dart';
import '../../core/theme/app_dimens.dart';

/// [XY] v0.1.41：配置更新确认面板。
///
/// ## 为什么需要它
///
/// v0.1.35~v0.1.40 的配置是**静默应用**：拉到就覆盖。问题是 App 的行为会莫名改变
/// —— 下载突然变快/变慢、取链超时变了，用户无从知晓，出问题也无法把
/// 「改过什么」和「App 表现」对上。
///
/// 现在变更必须先经过这个面板，用户点「应用」才落盘。
///
/// ## 样式对齐
///
/// 复用 `AndroidUpdateDialog` 的视觉结构（Dialog + 标题 + 说明 + 底部按钮），
/// 让「配置更新」和「版本更新」看起来是同一类事情。
Future<void> showConfigUpdateDialog(
  BuildContext context,
  PendingConfigUpdate update,
) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ConfigUpdateDialog(update: update),
  );
}

class ConfigUpdateDialog extends StatelessWidget {
  const ConfigUpdateDialog({super.key, required this.update});

  final PendingConfigUpdate update;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final changes = update.changes;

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
              '配置更新可用',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              changes.length == 1
                  ? '有 1 项运行参数发生变化'
                  : '有 ${changes.length} 项运行参数发生变化',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Text(
              '更新内容',
              style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final c in changes) _changeRow(cs, tt, c),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '更新只影响运行参数（网络超时、并发数等），不改界面、不加功能。',
              style: tt.labelSmall?.copyWith(
                color: cs.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () async {
                    await RemoteConfig.instance.declinePending();
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  child: const Text('暂不更新'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    await RemoteConfig.instance.confirmPending();
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  child: const Text('应用'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _changeRow(ColorScheme cs, TextTheme tt, ConfigChange c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 4,
            height: 34,
            margin: const EdgeInsets.only(right: 10, top: 2),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.label,
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  c.display,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
