import 'package:flutter/material.dart';

import '../../core/theme/app_dimens.dart';
import '../login/login_page.dart';

/// [XY] v0.1.16：统一的「需要登录」引导。
///
/// ## 为什么统一成一个函数
///
/// 账号启用后，凡是「歌单 / 收藏 / 未来的多端同步」都会在未登录时被拦下。
/// 如果每处各写一套文案与按钮，用户会看到三种不同的登录提示。
///
/// 用法：`showLoginRequiredSheet(context, feature: '收藏歌曲')`。
Future<void> showLoginRequiredSheet(
  BuildContext context, {
  String feature = '这个功能',
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      final tt = Theme.of(ctx).textTheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.sm,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.cloud_sync_outlined, size: 36, color: cs.primary),
              const SizedBox(height: 12),
              Text(
                '登录后才能使用$feature',
                textAlign: TextAlign.center,
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '登录后歌单与收藏会跟着你的账号走，换设备也不会丢。\n'
                '不登录也可以正常听歌、搜索和播放。',
                textAlign: TextAlign.center,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                ),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute<void>(builder: (_) => const LoginPage()),
                  );
                },
                child: const Text('去登录'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('先不登录'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
