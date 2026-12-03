# 歌词 + 搜索接入报告（A + B 阶段）

> 日期：2026-12-03 ｜ 设备：Redmi M2104K10AC

---

## 结论：两项都已接入并实机验证

| 项 | 状态 | 证据 |
| --- | --- | --- |
| **搜索** | ✅ | `[XySearch] huibq 返回 30 条，合计 30 条（已去重）` |
| **歌词** | ✅ | `[DesktopLyric] lyrics ready: lines=44` / `payloadChars=6217` |

---

## 一、搜索接入（B）

### 新增

`lib/services/xy_bridge/xy_search_bridge.dart`（153 行）

### 字段映射（落雪 → KugouSongDetail）

| 落雪 | md3Music |
| --- | --- |
| hash | hash |
| name | songName |
| singer | artistName |
| albumName | albumName |
| albumId | albumId |
| _interval(秒) | duration(毫秒) |
| types[].hash | hash128/320/hq/sq |

### 去重规则

`歌名|歌手|时长(按2秒归并)` 作为唯一键，多源结果自动合并。

### 接入点

`kugou_provider.dart` 的 `search()` 方法，`type == 'song'` 分支：

```dart
final xySongs = await XySearchBridge.instance.searchSongs(keywords, limit: 30);
if (xySongs != null && xySongs.isNotEmpty) {
  _searchResults = KugouSearchResult(songs: xySongs, total: xySongs.length);
} else {
  // 回落酷狗
}
```

---

## 二、歌词接入（A）

### 新增

`lib/services/xy_bridge/xy_lyric_bridge.dart`（109 行）

### 落雪歌词协议

```ts
data: { source, action: 'lyric', info: { type, musicInfo } }
// 返回 { lyric: '...LRC 文本...' }
```

### 接入点（2 处）

| 文件 | 场景 |
| --- | --- |
| `player_provider.dart` | Lyricon 推送（桌面歌词/车机） |
| `full_player.dart` | 播放页歌词显示 |

### 歌词格式

落雪返回 LRC，md3Music 的 `LyricParserChain.parse()` 直接支持，**无需转换**。

---

## 三、实机验证

### 搜索

```
[17:58:50] [XyBridge] 源就绪: huibq
[17:58:51] [XySearch] huibq 返回 30 条
[17:58:51] [XySearch] 合计 30 条（已去重）
```

界面：周杰伦 30 首歌曲，含歌名/歌手/专辑，全部正确。

### 歌词

```
[18:05:02] [DesktopLyric] lyrics ready: lines=44
[18:05:02] LyricInfo updated payloadChars=6217
```

界面：搜索「qingtian」，播放《晴天（超盛大弦乐）》，44 行歌词加载。

---

## 四、当前完整架构

```
搜索关键词
  ↓
XySearchBridge.searchSongs()    ← B
  ↓ 多源搜索 + 去重 + 字段映射
KugouSearchResult → 搜索 UI
  ↓ 用户点歌
_resolveUrlByXy()                ← M3
  ↓ 候选池 + 健康度调度
XyPlaybackBridge.resolveFor()
  ↓
播放 URL → just_audio
  ↓
XyLyricBridge.fetchLrc()         ← A
  ↓
LRC 歌词 → LyricParserChain
```

---

## 五、文件清单

| 文件 | 行数 | 职责 |
| --- | --- | --- |
| `xy_search_bridge.dart` | 153 | 搜索桥接 |
| `xy_lyric_bridge.dart` | 109 | 歌词桥接 |
| `xy_playback_bridge.dart` | 154 | 播放桥接 |
| `xy_health_matrix.dart` | 171 | 健康度矩阵 |
| `xy_candidate_pool.dart` | 155 | 候选池 |
| `xy_scheduler.dart` | 160 | 智能调度 |
| `xy_source_updater.dart` | 178 | 源自更新 |
| `xy_source_manager.dart` | 83 | 源加载链 |

**合计 1163 行。**
