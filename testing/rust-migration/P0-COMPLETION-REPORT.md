# P0 完成：T-027 歌词校准 + 账号切换清云缓存

> 日期：2026-12-08

---

## P0-1：T-027 换源歌词位置校准

### 解决的问题

`lyric_offset_calibration.dart` 原注释：

> 漂移的真正来源：同一 Recording 的不同源，音频**起点**不同（片头静音/前奏被裁）。
> 换源时播放器把 position seek 到同一数值，但新源实际发声点已偏移，歌词就慢慢错位。

### 4 处接线

| # | 位置 | 作用 |
| --- | --- | --- |
| 1 | L437 `LyricOffsetCalibration? _lyricCalibration;` | 校准窗口字段 |
| 2 | L442 `String? _lastResolvedSource;` | 上次命中的源（判断是否换源） |
| 3 | L1140 `_beginLyricCalibration()` | 开窗口（记 expected） |
| 4 | L1150 `_feedLyricCalibration(int ms)` | 喂位置样本 |
| 5 | L1165 `_cancelLyricCalibration()` | 切歌作废 |
| 6 | L1089（`_updatePosition` 内，gate **之前**） | 喂样本调用点 |
| 7 | L7920（`_resolveUrlByXy` return 前） | 换源检测 → 开窗口 |
| 8 | L4361（`playSong` 开头） | 切歌作废调用点 |

### 关键技术细节：喂样本必须在 rewind gate 之前

```dart
void _updatePosition(Duration value) {
  if (_isDisposed) return;
  // gate 会拦截换源期间的位置跳动（防进度条闪回），
  // 但校准恰恰需要这些新源的真实位置来测偏移量。
  _feedLyricCalibration(value.inMilliseconds);   // ← 必须在 gate 之前
  if (_positionRewindGate.shouldSuppress(value)) return;
  ...
}
```

### 实测验证

```
[XyBridge] 目标 <<美丽武汉欢迎你>> 源=kg 平台=kg
[XyLyric] 开校准窗口 expected=5668ms    ← 换源触发校准
[XyLyric] 开校准窗口 expected=52987ms
```

**校准窗口在真实换源时成功开启。**

### 校准的采纳闸门（宁可漏判不误判）

| 条件 | 阈值 |
| --- | --- |
| 同源内位置稳定 | ±120ms |
| 最小样本数 | 2 |
| Δ 下限（太小是噪声） | 100ms |
| Δ 上限（太大疑似 seek 未生效） | 2000ms |

---

## P0-2：账号切换清云缓存

### 解决的问题（真实串号风险）

ll music 原注释：

> T-037：账号切换必须清理云缓存，避免 A 的云歌单显示给 B（TRD §18.2-5）。
> 只清「云端快照」，不动本地歌单（本地混合歌单是设备资产）。

**场景**：A 登录同步私人歌单 → A 退出 → B 登录 → B 看到 A 的歌单列表。

### 实现

1. `favorite_lists_cache.dart` 新增 `clearAll()`（清 5 个 key）
2. `kugou_provider.dart` 的「切换账号」处调用（L2158，`_clearAvatarCacheIfUserChanged` 之后）

```dart
// [XY] T-037：云缓存必须隔离——否则 A 的云歌单/收藏会显示给 B
//
// 只清「云端快照」，不动本地歌单（本地混合歌单是设备资产，不随账号走）。
await FavoriteListsCache.clearAll();
```

---

## 中途遇到的一个错误（已修复）

### 事故

我加诊断日志时用了 `lines.splice(idx, 3)` 删除错误的行范围，**破坏了类结构**：

```
error - The final variable '_failedRecoveryBudget' must be initialized.
error - The final variable '_audioSourceLoadTimeout' must be initialized.
```

### 处理

1. `git checkout -- player_provider.dart` 恢复到上次提交
2. 发现恢复后 T-027 只剩 3/4 步（上次 WIP 提交只存了部分）
3. 重新补齐 4 处接线

### 教训

**删除行前必须先打印确认要删的内容**，不能凭索引盲删。

---

## 验证

| 项 | 结果 |
| --- | --- |
| 编译错误 | **0** |
| 构建 | ✅ 成功 |
| 播放 | ✅ 正常（底部播放条显示） |
| 崩溃 | 无 |
| 校准窗口 | ✅ 换源时开启 |

---

## 累计完成（54 文件判定中的 9 项）

| 优先 | 项 | 状态 |
| --- | --- | --- |
| **P0** | T-027 歌词校准 | ✅ **完成** |
| **P0** | 账号切换清云缓存 | ✅ **完成** |
| P1 | song_list_item 来源徽章 + 分级引导 | 待做 |
| P1 | lyrics_view 两级确认 | 待做 |
| P2 | songs_page 排序持久化 | 待做 |
| P2 | platform_capabilities 能力说明 | 待做 |
| P3 | import_playlist_page | 待做 |
