# 播放器接入报告（B 阶段）

> 日期：2026-12-03 ｜ 设备：Redmi M2104K10AC

---

## 结论：落雪取址已完整接入播放器

```
点歌 → XyBridge 加载源 → 多源搜索 → 候选池 → 健康度调度 → 取址成功 → 拿到 URL
```

**实机日志（完整链路）**：

```
[17:16:41] [XyBridge] 源就绪: huibq
[17:16:41] [XyBridge] 候选组 <<变态的爱>> 候选1
[17:16:41] 尝试 huibq/kg ...
[17:16:43]   ✅ huibq/kg  1632ms
[17:16:43] [XY-DBG] xyResult=ok=true url=http://panspace.kuwo.cn/04c91a14237e6b3d0da0e70692...
```

**1.6 秒拿到真实播放 URL。**

---

## 已完成的改动

### 1. 新增桥接层

`lib/services/xy_bridge/xy_playback_bridge.dart`（154 行）

| 职责 | 说明 |
| --- | --- |
| `ensureReady()` | 加载健康度最高的可用源 |
| `resolveFor()` | 歌曲名+歌手 → 多源搜索 → 候选池 → 调度取址 |
| `mapQuality()` | md3Music 音质 → 落雪音质 |

### 2. 播放器取址改为纯落雪

修改两处：

| 位置 | 场景 |
| --- | --- |
| `playOnlineSong` L4493 | 单曲播放 |
| `playOnlinePlaylist` L4798 | 列表播放（首页点击走这里） |

**酷狗 API 保留**，不再参与取址。

### 3. 账号置空（绕过 5 处登录检查）

| 位置 | 改动 |
| --- | --- |
| `playOnlineSong` L4419 | 删除登录检查块 |
| `playOnlinePlaylist` L4747 | `if (false)` |
| `playOnlinePlaylist` L4974 | `if (false)` |
| `playOnlinePlaylist` L6034 | `if (false)` |
| `app.dart` L2943 | `_showLoginRequiredDialog` 直接 return |

**效果**：不弹登录框，无账号可播放。

---

## 发现的重要问题

### P1：构建缓存混入 ll music 旧代码（已解决）

某次构建后日志出现 `[LinBoot]`、`[LinGov]`，但源码中**不存在这些字符串**。

原因：`build/` 和 `.dart_tool/` 缓存了 ll music 时期的产物。

**解法**：`flutter clean` + 删 `.dart_tool`。

**教训**：切换代码来源时**必须清缓存**，否则新旧代码混编，排查极困难。

### P2：UI 点击坐标校准困难

Flutter 无原生节点，uiautomator 拿不到。截图坐标与实际 tap 坐标存在偏移。

**教训**：开发期验证页应在 `initState` 里自动运行，避免依赖点击。

### P3：状态同步（未解决）

取址成功但界面仍显示「无法获取播放链接」。

底部播放条显示的是**上一次的歌曲**，说明 `_currentSong` 状态没同步。

**下一轮排查方向**：`_setUrlAndPlay` 的调用路径。

---

## 文件清单

| 文件 | 行数 | 说明 |
| --- | --- | --- |
| `lib/services/xy_bridge/xy_playback_bridge.dart` | 154 | 播放桥接层 |
| `lib/providers/player_provider.dart` | 改动 | 取址改落雪 + 登录置空 |
| `lib/app.dart` | 改动 | 登录弹窗禁用 |
