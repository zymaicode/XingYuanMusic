import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/services/xy_event.dart';
import '../../services/xy_announcement/xy_announcement_actions.dart';
import '../../services/xy_announcement/xy_announcement_media.dart';
import '../../services/xy_announcement/xy_announcement_models.dart';
import '../../services/xy_announcement/xy_announcement_service.dart';

/// 公告详情页：打开即视为已读，仍保留在公告中心历史中。
class XyAnnouncementDetailPage extends StatefulWidget {
  const XyAnnouncementDetailPage({super.key, required this.announcement});

  final XyAnnouncement announcement;

  @override
  State<XyAnnouncementDetailPage> createState() =>
      _XyAnnouncementDetailPageState();
}

class _XyAnnouncementDetailPageState extends State<XyAnnouncementDetailPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final service = XyAnnouncementService.instance;
      unawaited(service.markSeen(widget.announcement.id));
      XyEvent.log('announcement.open', {
        'id': widget.announcement.id,
        'type': 'detail',
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.announcement;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('公告详情')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Row(
            children: [
              XyAnnouncementLevelBadge(level: item.level),
              const SizedBox(width: 8),
              if (item.isExpired(DateTime.now().toUtc()))
                Text(
                  '已过期',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            item.title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          if (formatXyAnnouncementDate(item.publishedAt).isNotEmpty)
            Text(
              '发布于 ' + formatXyAnnouncementDate(item.publishedAt),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 18),
          XyAnnouncementContentView(announcement: item),
        ],
      ),
    );
  }
}

/// 公告中心：显示当前及历史公告（过期公告仍保留可查看）。
class XyAnnouncementCenterPage extends StatelessWidget {
  const XyAnnouncementCenterPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final service = XyAnnouncementService.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('公告中心'),
        actions: [
          ListenableBuilder(
            listenable: service,
            builder: (context, _) => IconButton(
              tooltip: '刷新公告',
              onPressed: service.fetching ? null : () => service.fetch(force: true),
              icon: service.fetching
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: service,
        builder: (context, _) {
          if (!service.initialized) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = service.visibleItems;
          if (items.isEmpty) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 160),
                Icon(
                  Icons.campaign_outlined,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Center(
                  child: Text(
                    '暂无公告',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            );
          }
          return RefreshIndicator(
            onRefresh: () => service.fetch(force: true),
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final item = items[index];
                final expired = item.isExpired(DateTime.now().toUtc());
                final unread = !service.isSeen(item.id);
                return Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    leading: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          item.isImportant
                              ? Icons.campaign
                              : Icons.campaign_outlined,
                          color: item.isImportant
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        if (unread)
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.error,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                    title: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              formatXyAnnouncementDate(item.publishedAt),
                              if (item.plainSummary.isNotEmpty) item.plainSummary,
                            ].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (expired)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '已过期',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              XyAnnouncementDetailPage(announcement: item),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// 首页普通公告横幅：只显示未读的 normal 公告。
class XyAnnouncementBanner extends StatelessWidget {
  const XyAnnouncementBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final service = XyAnnouncementService.instance;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final item = service.bannerItem;
        if (item == null) return const SizedBox.shrink();
        final normalCount = service.activeItems
            .where((a) => a.level == XyAnnouncementLevel.normal)
            .length;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        XyAnnouncementDetailPage(announcement: item),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                child: Row(
                  children: [
                    Icon(Icons.campaign_outlined, color: colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          if (item.plainSummary.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                item.plainSummary +
                                    (normalCount > 1
                                        ? '（共 $normalCount 条公告）'
                                        : ''),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '略过此公告',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        unawaited(service.markSeen(item.id));
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 重要公告弹窗。
class XyAnnouncementDialog extends StatelessWidget {
  const XyAnnouncementDialog({super.key, required this.announcement});

  final XyAnnouncement announcement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 620, maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  XyAnnouncementLevelBadge(level: announcement.level),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      announcement.title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              if (formatXyAnnouncementDate(announcement.publishedAt).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: Text(
                    formatXyAnnouncementDate(announcement.publishedAt),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(right: 10),
                  child: XyAnnouncementContentView(
                    announcement: announcement,
                    onAction: (action) => Navigator.of(context).pop(action),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('知道了'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool _announcementDialogOpen = false;

/// 在根 Navigator 上尝试弹出下一条未读重要公告；有其他弹窗/引导时自动跳过。
Future<void> presentPendingXyAnnouncement(
  GlobalKey<NavigatorState> navigatorKey,
) async {
  if (_announcementDialogOpen) return;
  final nav = navigatorKey.currentState;
  final ctx = navigatorKey.currentContext;
  if (nav == null || ctx == null || !ctx.mounted) return;
  final route = ModalRoute.of(ctx);
  if (route != null) {
    if (!route.isCurrent) return;
    final name = route.settings.name;
    if (name == '/onboarding' || name == '/user_agreement') return;
  }
  final service = XyAnnouncementService.instance;
  final item = service.pendingPopupItem;
  if (item == null) return;
  _announcementDialogOpen = true;
  try {
    XyEvent.log('announcement.show', {
      'id': item.id,
      'level': item.level.name,
    });
    final action = await showDialog<XyAnnouncementAction?>(
      context: nav.context,
      barrierDismissible: true,
      builder: (_) => XyAnnouncementDialog(announcement: item),
    );
    await service.markSeen(item.id);
    XyEvent.log('announcement.dismiss', {
      'id': item.id,
      'action': action == null ? 'close' : action.type,
    });
    if (action != null) {
      final actionContext = navigatorKey.currentContext;
      if (actionContext != null && actionContext.mounted) {
        await handleXyAnnouncementAction(actionContext, action);
      }
    }
  } finally {
    _announcementDialogOpen = false;
  }
}
