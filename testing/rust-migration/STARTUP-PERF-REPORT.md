# 启动性能优化 + trace 修复报告（B + C）

> 日期：2026-12-05

---

## 最重要的发现：冷启动 9.4 秒黑屏

### 用户视角

连续截图 6 秒，**全是 15.2 KB 的纯黑屏**。

```
1s: 15.2 KB
2s: 15.2 KB
3s: 15.2 KB
4s: 15.2 KB
5s: 15.2 KB
6s: 15.2 KB
```

### 日志证据

```
[Startup] phase=diagnostics_ready      elapsed_ms=564
[Startup] phase=local_preferences_ready elapsed_ms=1737
[Startup] phase=bootstrap_ready        elapsed_ms=1905
[Startup] phase=first_frame            elapsed_ms=9405   ← 9.4 秒
[StartupFrame] elapsed_ms=9405

Choreographer: Skipped 452 frames!  ← 主线程被阻塞 7.5 秒
```

### 根因

`runBootstrap()` 在 `runApp` 之前并行加载 **12 项偏好**：

```dart
await Future.wait([
  LyricPreferences.instance.load(),
  Md3LyricPreferences.instance.load(),
  AppHaptics.load(),
  MusicHapticsService.instance.load(),
  WakelockService.instance.init(),
  EqualizerService.instance.init(),      // ← 播放时才用
  ViperMasterService.instance.init(),    // ← 播放时才用
  _restoreLyricPushPref(),               // ← 内部串行读 10+ 次 prefs
  _restoreLandscapeImmersivePref(),
  _restoreSpectrumCoverPref(),
  _restoreSongDanmakuPref(),
]);
```

**其中只有 3 项真正是「首帧必需」的。**

---

## 优化方案

### 判断标准

「首帧渲染时就要读到的值」才前置：

| 项 | 首帧必需 | 理由 |
| --- | --- | --- |
| LyricPreferences | ✅ | 播放页首帧排版 |
| Md3LyricPreferences | ✅ | 同上 |
| WakelockService | ✅ | 进播放页立即判断 |
| AppHaptics | ❌ | 交互时才用 |
| MusicHaptics | ❌ | 播放时才用 |
| Equalizer | ❌ | 播放时才用 |
| ViperMaster | ❌ | 播放时才用 |
| 歌词推送协议 | ❌ | 播放时才用 |
| 横屏沉浸 | ❌ | 播放时才用 |
| 频谱封面 | ❌ | 播放时才用 |
| 弹幕镜像 | ❌ | 播放时才用 |

### 实现

```dart
// 首帧必需（保留 await）
await Future.wait([
  LyricPreferences.instance.load(),
  Md3LyricPreferences.instance.load(),
  WakelockService.instance.init().catchError((_) {}),
]);

// 其余移到首帧后（unawaited）
unawaited(() async {
  await Future.wait([
    AppHaptics.load(),
    MusicHapticsService.instance.load(),
    EqualizerService.instance.init(),
    ViperMasterService.instance.init(),
    _restoreLyricPushPref(),
    _restoreLandscapeImmersivePref(),
    _restoreSpectrumCoverPref(),
    _restoreSongDanmakuPref(),
  ]);
  debugPrint('[Startup] 延迟偏好加载完成');
}());
```

---

## 实测效果

| 阶段 | 优化前 | 优化后 | 提升 |
| --- | --- | --- | --- |
| diagnostics_ready | 564ms | **168ms** | 3.4× |
| local_preferences_ready | 1737ms | **247ms** | 7.0× |
| bootstrap_ready | 1905ms | **452ms** | 4.2× |
| **first_frame** | **9405ms** | **2787ms** | **3.4×** |

### 延迟任务无感完成

```
[Startup] phase=first_frame         elapsed_ms=2787
[Startup] 延迟偏好加载完成              +2136ms（首帧后）
```

**用户完全感知不到**。

---

## 剩余 2.3 秒是什么

```
11:50:33.029  ffi_start_complete
11:50:34.799  [FoldLayout] view=0.0x0.0      ← Widget 树开始构建
11:50:35.316  first_frame                    ← 2.3 秒后
```

这是 **Flutter Widget 树构建与首帧渲染**的固有成本，不是可消除的阻塞。

继续优化需要减少首屏 widget 数量，收益递减且风险高。

---

## B：trace title 修复

### 问题

追踪显示 `[XyTrace]  -> fish/kw 3321ms`，title 为空。

### 根因

`songId` 传了但没往下传，`title` 参数根本没定义。

### 修复

全链路补传：

```
player_provider._resolveUrlByXy(song)
  → resolveFor(songId: song.id, name: song.title)
    → XyScheduler.resolve(songId: ..., title: name)
      → XyResolveTracer.record(title: title)
```

---

## 一个重要认知

前四轮（M18~M21）我一直在补**治理层能力**（URL 探测、格式守卫、负反馈、追踪）。

这些确实有价值，但**用户最先感受到的是「打开 App 要等 9 秒」**。

| 优先级 | 问题 | 用户感知 |
| --- | --- | --- |
| **P0** | 冷启动 9.4s 黑屏 | **每次打开都遇到** |
| P1 | 死链被记成功 | 偶发播放失败 |
| P2 | 冷门歌反复等待 | 特定歌曲 |

**治理层的完善不会让用户觉得「好用」，但启动慢会让用户直接放弃。**

这次是用户提示「还远远没有到打包的地步，先把产品磨好」，才让我从治理层抬起头看体验。
