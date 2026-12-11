import 'package:flutter/foundation.dart';

/// [XY] v0.1.17：**是否允许星缘与酷狗云端歌单互通**。
///
/// ## 为什么是 false
///
/// 产品决定（2026-12-11）：星缘音乐**不与用户在酷狗的歌单共通**。
/// 酷狗账号只借用登录渠道（手机验证码 / 扫码），不读取也不写入酷狗的：
///
/// - 「我喜欢」歌单
/// - 用户自建歌单
/// - 收藏关系
///
/// ## 为什么会有这个开关
///
/// md3Music 是酷狗概念版的外壳，上游**天生**把歌单与收藏挂在酷狗云上
/// （`FavoritesProvider._syncFavoritesFromKugou` 会把整个「我喜欢」拉进本地，
/// 「我的歌单」列表走 `/user/playlist`）。这不是某次改动引入的，是上游固有行为。
///
/// 全量替换成 `LocalPlaylistRepository` 是分步进行的，这个开关是**第一步**：
/// 先把「读」和「写」都切断，让星缘的数据只属于星缘；UI 换源随后做。
///
/// ## 可逆性（铁律 10）
///
/// 改成 `true` 即回到上游行为（云端互通）。
const bool kKugouCloudPlaylistSync = false;

/// 调试用：当 [kKugouCloudPlaylistSync] 为 false 时，凡是被拦下的调用打一行日志。
void logKugouPlaylistBlocked(String where) {
  if (kKugouCloudPlaylistSync) return;
  debugPrint('[XY] 已阻断酷狗云端歌单访问: $where');
}
