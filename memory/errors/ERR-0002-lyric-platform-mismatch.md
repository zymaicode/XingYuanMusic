# ERR-0002 — 歌词桥接硬编码平台导致全部源失败

- **发现时间**：2026-12-04（M12 系统化验证）
- **影响**：歌词功能完全失效（5 个源全部返回失败）
- **严重度**：高（用户可见的功能缺失）

---

## 现象

播放页歌词区域空白，日志：

```
[XyLyric] huibq      返回失败: action not support
[XyLyric] fish       返回失败: action not supported
[XyLyric] changqing  返回失败: failed
[XyLyric] huanyin    返回失败: 不支持
[XyLyric] xinghai    返回失败: Cannot read properties of null
```

5 个源全部失败，无一例外。

---

## 根因

`xy_lyric_bridge.dart` 硬编码用 `'kg'` 平台搜索：

```dart
// 错误代码
final sr = await rt.search('kg', keyword, ...);
final r = await rt.dispatch(src, {
  'source': 'kg',              // ← 写死
  'action': 'lyric',
  'info': {'type': '128k', 'musicInfo': hit},
});
```

两个问题叠加：

1. **`huanyin` 不支持 kg**（实测只支持 kw/tx/wy/mg）
2. **落雪要求 `source` 与 `musicInfo` 同一平台**
   - 用 kg 的 `musicInfo` 调 kw 的源 → `action not support`

---

## 为什么之前「看起来正常」

M4 阶段曾记录「歌词 44 行成功」。

**那是巧合**：当时 `huibq/kg` 恰好可用。

**单次成功不等于方案正确** —— 这是最关键的教训。

---

## 修复

按 `(源 × 它支持的平台)` 逐个试：

```dart
for (final src in sources) {
  final platforms = bridge.platformsOf(src);   // 它实际支持的平台
  for (final pf in platforms) {
    final sr = await rt.search(pf, keyword, ...);   // 用对应平台搜索
    final r = await rt.dispatch(src, {
      'source': pf,                    // 平台与 musicInfo 必须一致
      'action': 'lyric',
      'info': {'type': '128k', 'musicInfo': hit},
    });
  }
}
```

---

## 验证

```
[DesktopLyric] lyrics ready: lines=69
LyricInfo updated payloadChars=10343
```

修复前 0 行 → 修复后 69 行 10343 字符。

---

## 适用范围

**所有涉及落雪 `dispatch` 的地方都要遵守这条**：

| 位置 | 状态 |
| --- | --- |
| `xy_lyric_bridge.dart` | ✅ 已修 |
| `xy_playback_bridge.dart` | ✅ 本来就按平台遍历 |
| `xy_search_bridge.dart` | ✅ 本来就按平台遍历 |
| `xy_playlist_bridge.dart` | ✅ 传参时校验 |

---

## 检查清单

新增任何落雪调用时，确认：

- [ ] `source` 参数来自 `bridge.platformsOf(src)`，不是硬编码
- [ ] `musicInfo` 来自**同一平台**的搜索结果
- [ ] 遍历 `(源 × 平台)` 而不是只遍历源
