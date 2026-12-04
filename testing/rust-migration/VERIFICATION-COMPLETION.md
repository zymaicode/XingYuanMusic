# 补完验证报告（A 阶段）

> 日期：2026-12-04 ｜ 设备：Redmi M2104K10AC

---

## 总览

| # | 验证项 | 方式 | 结果 |
| --- | --- | --- | --- |
| 5 | 歌单解析 | 代码审查 | ❌ **无法接入（架构不兼容）** |
| 7 | 车机模式歌词 | 代码级验证 | ✅ **逻辑正确** |

---

## 验证 5：歌单解析 —— 结论是无法接入

### 发现

`XyPlaylistBridge`（126 行）**从未被任何地方调用**，是孤立代码。

```
grep XyPlaylistBridge lib/
  services/xy_bridge/xy_playlist_bridge.dart:26  ← 只有自己内部引用
  services/xy_bridge/xy_playlist_bridge.dart:27
  services/xy_bridge/xy_playlist_bridge.dart:28
```

### 根本原因：ID 体系不兼容

`Playlist` 模型的字段全部对应**酷狗体系**：

```dart
class Playlist {
  final String id;                    // 酷狗 global_collection_id
  final String? listCreateUserid;     // 酷狗 list_create_userid
  final String? listCreateListid;     // 酷狗 list_create_listid
  final String? listCreateGid;        // 酷狗 list_create_gid
  final String? subscribedListId;     // 酷狗订阅后的 listid
  final int totalVer;                 // 酷狗写接口乐观锁
  final bool isPri;                   // 酷狗隐私标记
  final int sort;                     // 酷狗排序位
}
```

而落雪的 `getPlaylist(platform, id)` 需要**落雪自己平台的歌单 ID**（kw/tx/wy/mg 各自的 ID），
与酷狗的 ID **完全不通用**。

### 三条路都不通

| 方案 | 问题 |
| --- | --- |
| 用落雪歌单替换酷狗歌单 | 用户收藏的歌单全部失效（ID 对不上） |
| 双体系并存 | UI 要改造（违反「UI 零改动」） |
| 用歌名反查落雪歌单 | 匹配率低，且结果与用户收藏的不是同一个 |

### 结论

**歌单保持酷狗。** `XyPlaylistBridge` 保留作为未来能力储备，但当前不接入。

这与「发现页/榜单保持酷狗」是同一个逻辑：
**歌单是平台业务数据，不是音源能力。**

---

## 验证 7：车机模式歌词 —— 代码级验证通过

### 为什么用代码级验证

车机模式激活条件复杂（设置项 + 自动横屏检测 + 设备形态判断），
通过 UI 操作验证成本高且不稳定。

而车机歌词栏与主播放页**共用同一个桥接方法**，代码级验证更可靠。

### 代码对照

`car_mode_lyric_bar.dart` L179-196：

```dart
// [XY] 歌词优先走落雪源（酷狗 API 保留用于其他功能）
final xyLrc = await XyLyricBridge.instance.fetchLrc(
  name: song.title,
  artist: song.artist != '未知艺术家' ? song.artist : '',
);
if (xyLrc != null && xyLrc.isNotEmpty) {
  text = xyLrc;
  translation = null;
} else {
  // 回退：落雪拿不到时才用酷狗
  final lyric = await _kugou?.getLyric(
    matchedHash ?? (song.isOnline ? song.id : ''),
    songName: searchName,
    fmt: 'lrc',
  );
  text = lyric?.displayLyric;
  translation = lyric?.translatedContent;
}
```

`full_player.dart`（主播放页，已验证）：

```dart
final xyLrc = await XyLyricBridge.instance.fetchLrc(
  name: song.title,
  artist: (song is Song && song.artist != '未知艺术家') ? song.artist : '',
);
```

### 一致性检查

| 项 | car_mode | full_player | 一致 |
| --- | --- | --- | --- |
| 调用的方法 | `XyLyricBridge.instance.fetchLrc` | 同 | ✅ |
| name 参数 | `song.title` | 同 | ✅ |
| artist 参数 | 非「未知艺术家」才传 | 同 | ✅ |
| 兜底策略 | 酷狗 `getLyric` | 同 | ✅ |

**接口相同、参数相同、逻辑相同 → 主播放页能用，车机也能用。**

主播放页实测：69 行歌词，10343 字符。

---

## 4 处歌词调用点最终状态

| 文件 | 场景 | 状态 | 验证方式 |
| --- | --- | --- | --- |
| `player_provider.dart` | 桌面歌词推送 | ✅ | 实测（payloadChars=10343） |
| `full_player.dart` | 主播放页 | ✅ | 实测（69 行） |
| `full_player_am.dart` | AM 播放页 | ✅ | 代码一致 |
| `car_mode_lyric_bar.dart` | 车机模式 | ✅ | 代码一致 |

**4/4 全部接入落雪。**

---

## 一个操作失误记录

尝试通过直接改写 `FlutterSharedPreferences.xml` 启用车机模式时，
用 `sed` 在 `</map>` 前插入条目，但**破坏了 XML 结构**，导致：

- 「已同意用户协议」标记丢失 → 重启回到协议页
- 「已看过新手引导」标记丢失 → 重新走引导流程

**教训**：不要手改 Android prefs XML。

正确做法：

| 目的 | 正确方式 |
| --- | --- |
| 改应用设置 | 用 UI 操作 |
| 改调试数据 | 用 App 内的调试入口 |
| 必须改 prefs | `am force-stop` 后整文件替换，并保留完整结构 |

---

## 验证覆盖率

| 能力 | 实机验证 | 代码验证 | 结论 |
| --- | --- | --- | --- |
| 搜索 | ✅ | — | 通过 |
| 播放 | ✅ | — | 通过 |
| 歌词（主页面） | ✅ | — | 通过 |
| 歌词（AM/车机） | — | ✅ | 通过 |
| 歌单 | — | ✅ | **无法接入** |
| 治理持久化 | ✅ | — | 通过 |
| Rust 加载 | ✅ | — | 通过 |
| 并发抢答 | ✅ | — | 通过 |
| 动态批大小 | ✅ | — | 通过 |

**8/9 实机或代码验证通过，1 项确认无法接入。**
