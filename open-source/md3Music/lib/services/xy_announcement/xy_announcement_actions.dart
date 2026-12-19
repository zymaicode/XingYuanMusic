import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/utils/app_toast.dart';
import 'xy_announcement_models.dart';

/// 公告允许跳转的站内命名路由白名单。
const Set<String> kXyAnnouncementRoutes = <String>{
  '/settings',
  '/search',
  '/library',
  '/user',
  '/personal_fm',
  '/player',
  '/lin_sources',
  '/luoxue_source',
  '/yundu_source',
  '/yundu_governance',
  '/lin_source_health',
  '/lin_governance',
  '/lin_local_playlist',
  '/lin_selfcheck',
  '/xy_selfcheck',
  '/xy_playback_test',
  '/xy_compare',
  '/xy_governance',
  '/xy_gov_view',
};

String? _normalizeRoute(String? raw) {
  if (raw == null) return null;
  var value = raw.trim();
  if (value.startsWith('route:')) value = value.substring(6).trim();
  if (value.isEmpty || !value.startsWith('/')) {
    value = '/$value';
  }
  if (value == '/' || kXyAnnouncementRoutes.contains(value)) return value;
  return null;
}

Future<void> openXyAnnouncementUrl(String raw) async {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    showToast('公告跳转链接无效');
    return;
  }
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) showToast('无法打开链接');
  } catch (_) {
    showToast('无法打开链接');
  }
}

Future<void> openXyAnnouncementRoute(BuildContext context, String? raw) async {
  final route = _normalizeRoute(raw);
  if (route == null) {
    showToast('不支持此跳转目标');
    return;
  }
  try {
    await Navigator.of(context, rootNavigator: true).pushNamed(route);
  } catch (_) {
    showToast('无法打开页面');
  }
}

Future<void> handleXyAnnouncementAction(
  BuildContext context,
  XyAnnouncementAction action,
) async {
  switch (action.type) {
    case 'url':
      await openXyAnnouncementUrl(action.url ?? '');
      return;
    case 'route':
      await openXyAnnouncementRoute(context, action.route);
      return;
    case 'copy':
      try {
        await Clipboard.setData(ClipboardData(text: action.text ?? ''));
        showToast('已复制');
      } catch (_) {
        showToast('复制失败');
      }
      return;
    case 'update':
      await openXyAnnouncementRoute(context, '/settings');
      return;
    default:
      showToast('不支持此跳转方式');
  }
}

/// Markdown 正文内链接：支持 https 外链、route:/xxx 站内跳转。
Future<void> handleXyAnnouncementLink(
  BuildContext context,
  String? href,
) async {
  if (href == null || href.trim().isEmpty) return;
  final value = href.trim();
  if (value.startsWith('route:') || value.startsWith('/')) {
    await openXyAnnouncementRoute(context, value);
    return;
  }
  final uri = Uri.tryParse(value);
  if (uri == null) return;
  if (uri.scheme == 'https') {
    await openXyAnnouncementUrl(value);
    return;
  }
  if (uri.scheme == 'route') {
    await openXyAnnouncementRoute(context, uri.path);
    return;
  }
  showToast('不支持此公告链接');
}
