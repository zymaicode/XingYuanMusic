# 暂停点：T-027 歌词校准（未完成）

> 日期：2026-12-06 23:18
> 状态：**进行中，编译通过，待完成最后一步接线**

---

## 已完成

### 1. 54 个「ll music 更多」文件全部判定完毕

见 `54-FILES-JUDGMENT.md`：**9 个值得补，45 个不补**。

### 2. 发现的关键事实

| 我原以为缺 | 实际情况 |
| --- | --- |
| lyric_offset_calibration.dart | **已在项目里**（62 行，整体复制时带入） |
| lyric_offset_learner.dart | **已在项目里**（95 行） |
| lin_candidate_discovery.dart | **已在项目里**（73 行） |
| lin_stream_kind.dart | **已在项目里**（54 行） |
| restored_queue_verifier.dart | **已在项目里**（69 行） |
| lin_source_guidance.dart | **已在项目里**（34 行） |
| lin_source_registry.dart | **已在项目里**（113 行） |

**结论：缺的不是「实现」，是「调用」。**

### 3. 我方已有的成熟能力（不需要补）

| 能力 | 我方状态 |
| --- | --- |
| 自愈会话 _engageNetworkRecovery | 已有（3 处调用） |
| 失败分类 _failResolution | 已有（含确定性/瞬时区分） |
| 失败原因 6 分类 | 已有 XyUnplayableReason |
| 音质降级链 | 已有 qualityChain |
| 并发抢答 + 熔断 | 已有 LuolinSourceService |

### 4. T-027 歌词校准：已加入 3 处

文件：`lib/providers/player_provider.dart`

- **字段**（约 L421）：`LyricOffsetCalibration? _lyricCalibration;`
- **三个方法**（约 L1134，_failResolution 之前）：
  - `_beginLyricCalibration()` 换源成功后开窗口
  - `_feedLyricCalibration(int ms)` 喂位置样本
  - `_cancelLyricCalibration()` 切歌时作废
- **import**（L85-86）：两个 services/lin 的模块

---

## 下一步（明天从这里继续）

### 剩余 1 处接线：_updatePosition 喂样本

**当前状态**：`_feedLyricCalibration` 已定义但**无人调用**，校准窗口打开后永远收不到样本。

**位置**：`player_provider.dart` L1080-1086

方法体最后一行是 `positionNotifier.value = value;`，
在它之后加一行 `_feedLyricCalibration(value.inMilliseconds);`

### 为什么上次没改成功

文件是 **CRLF 行尾**（反斜杠r反斜杠n），用反斜杠n 拼接的字符串匹配失败。

**正确做法**：按行号 splice，不要做字符串替换。

```javascript
const idx = lines.findIndex(l => l.includes('positionNotifier.value = value;'));
lines.splice(idx + 1, 0, '    _feedLyricCalibration(value.inMilliseconds);');
```

### 还需接 2 处（第 2 步）

| 位置 | 要加什么 | 触发时机 |
| --- | --- | --- |
| 换源成功后 | `_beginLyricCalibration()` | 音质降级链切换到不同源时 |
| 切歌时 | `_cancelLyricCalibration()` | `_playSong` 开头 |

**注意**：只有当「新源 ≠ 旧源」时才算跨源切换。同一源内换音质没有起点差问题。

---

## 剩余待办（54 文件判定里还有 8 项）

| 优先 | 项 | 状态 |
| --- | --- | --- |
| **P0** | T-027 歌词校准 | **进行中**（3/4 步） |
| **P0** | favorite_lists_cache 账号切换清云缓存 | 待做（真实串号风险） |
| P1 | song_list_item 来源徽章 + 分级引导 | 待做 |
| P1 | lyrics_view 两级确认（单击选中不跳转） | 待做 |
| P2 | songs_page 排序持久化 | 待做 |
| P2 | platform_capabilities 能力说明 | 待做 |
| P3 | import_playlist_page | 待做 |
| — | player_provider 的 C 方案候选重试 | **判定不补**（依赖落雪成员体系，与单一去重冲突） |

---

## 当前编译状态

`flutter analyze lib` → **0 error**
