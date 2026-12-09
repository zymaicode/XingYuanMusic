# 歌词问题：调研结论（未修完）

> 日期：2026-12-09 23:10
> 状态：**根因已定位，未修完**

---

## 用户的明确要求

> 落雪音源的歌词必须优先，这样才能保证歌词歌曲统一性

已按此要求把 `player_provider.dart` 改为**落雪优先 → 酷狗兜底**。

---

## 最新实测日志（关键）

```
[XyLyric] 预热缓存成功 builtin:fish/kg
        ^^^ 预热机制工作正常！

[XyLyric] builtin:kg/kg 失败: handler not loaded: builtin:kg
        ^^^ 新 bug：scriptId 拼错（拼成了平台名）

[XyLyric] builtin:fish/kg     失败: action not supported
[XyLyric] builtin:changqing/kg 失败: failed
[XyLyric] builtin:helloworld/kg 失败: 不支持
[XyLyric] 所有源均无歌词
```

### 明天第一个要修的 bug（5 分钟）

`_MusicInfoEntry.scriptId` 拼接错误。当前代码：

```dart
scriptId: parts.length >= 2 ? 'builtin:' + parts[1] : '',
```

日志显示 `builtin:kg` —— 说明 `parts[1]` 是平台名而不是脚本名。

**改法**：直接用 `resolve` 返回的 `r.scriptId`（`LinResolveResult.scriptId` 是准确值），不要自己拼。

---

## 真正的根因（读脚本源码得到，非猜测）

### 根因一：歌词解码 shim 是占位实现，调用即抛错

`assets/lin/musicsdk-shim/lyric-utils-kg.js`（0.7KB）原文：

```js
/**
 * 本轮目标是**搜索**，歌词解码暂不需要真实实现；
 * 但不能让 import 失败（会拖垮整个 bundle）。
 * 因此提供同名导出并明确抛错。
 */
export function decodeKrc(...args) {
  throw new Error('decodeKrc: 歌词解码尚未移植到 WebView（搜索功能不依赖）');
}
```

**这是 M25 复用落雪内核时为「搜索优先」做的取舍，歌词解码从未移植。**

### 根因二：ll music 也没有这个实现

ll music 的 `lyric-utils-kg.js` 同样是 0.7KB 占位。

所以 ll music 的歌词**根本不走落雪**，走酷狗：

```dart
// core/services/desktop_lyric_service.dart:1877
final result = await _kugou!.getLyricResult(
  matchedHash ?? (song.isOnline ? song.id : ''),
  songName: searchName, fmt: 'lrc', ...
);
```

### 根因三：落雪源的 lyric 是被动 action（只读缓存）

`assets/lin/sources/xinghai.js` 原文：

```js
// 取链成功时顺带写缓存
extraCache.set(id, { lyric: result.lyric, cover: result.cover });

// lyric action 只读缓存，自己不发请求
const cached = extraCache.get(id);
if (action === 'lyric') return cached?.lyric ? { lyric: cached.lyric, tlyric: '' } : null;
```

必须先用同一脚本取链填充缓存，单独请求 lyric 永远是 null。

### 根因四：并非所有源都有 lyric

| 源 | 声明 lyric |
| --- | --- |
| xinghai.js | 有 |
| xinghai2.js | 有 |
| helloworld.js | 有 |
| huibq.js | 无 |
| changqing.js | 无 |
| huanyin.js | 无 |
| xinglan.js | 无 |
| fish.js | 无 |

---

## 已改动（编译 0 error）

| 文件 | 改动 |
| --- | --- |
| `xy_playback_bridge.dart` | `_loadedSources` 改用 `LuolinSourceService.enabledScripts`（修 ID 不一致）；新增 `_musicInfoCache` + `musicInfoOf()`，`resolve` 成功后写入 |
| `xy_lyric_bridge.dart` | `fetchLrc` 增加直连参数；新增 `_dispatchLyric()`；兜底搜索从 8x5=40 次降到 8 次；新增 `_primeCacheByResolve()` |
| `player_provider.dart` | 歌词链路改为落雪优先 → 酷狗兜底；T-027 歌词偏移校准 4 处接线 |

---

## 明天从这里继续

### 第 1 步：修 scriptId（5 分钟）

用 `r.scriptId` 替换自己拼的 `'builtin:' + parts[1]`。

### 第 2 步：确认脚本是否真的拿到了歌词

`xinghai.js` 取链返回 `{ url, lyric, cover }`，`lyric` 有两种可能：

- (a) 脚本自己从上游 API 拿到歌词文本 → 填缓存即可读
- (b) 脚本依赖 decodeKrc/decodeTlrc 解码 → 必然抛错（根因一）

验证：修好 scriptId 后再 dispatch lyric，看错误变成什么。

| 错误 | 处理 |
| --- | --- |
| 报 `decodeKrc 尚未移植` | 移植真实 KRC 解码（参考 lx-music 的 lyricUtils/kg） |
| 仍然 null | 该源上游确实不回词 → 用酷狗兜底（已实现） |

### 第 3 步：源顺序（落雪优先）

按用户要求保证来源统一性：

1. 播放时命中的同一源（首选）
2. 其它声明 lyric 的源（xinghai / xinghai2 / helloworld）
3. 酷狗官方兜底

---

## 另一个待修问题（走查中发现）

一次播放触发 **6 次目标匹配 + 7 次完整 4 平台搜索**，后台约 4.1 秒。

队列歌元数据已知不该重复搜索。`_musicInfoCache` 已铺好路，但预取路径还没接。
