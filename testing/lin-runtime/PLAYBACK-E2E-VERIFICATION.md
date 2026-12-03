# 端到端播放验证报告（M3 里程碑）

> 日期：2026-12-03 ｜ 设备：Redmi M2104K10AC (Android 13, arm64-v8a)

---

## 结论：出声了。完整链路跑通。

```
落雪脚本 → 搜索 → 取址(musicUrl) → just_audio.setUrl → play → 持续播放
```

---

## 实机证据

### 完整日志

```
[14:42:43] 1) 初始化运行时...
[14:42:44]    isReady=true
[14:42:44] 2) 加载源 xinghai ...
[14:42:44]    init ok, sources=[kw, kg, tx, wy, mg]
[14:42:44] 3) 搜索「晴天 周杰伦」...
[14:42:44]    命中: 晴天 - 周杰伦
[14:42:45] 4) 取址（320k）...
[14:42:45]    URL: http://fsandroid.tx.kugou.com/202612031423/...mp3
[14:42:45] 5) just_audio 加载播放...
[14:42:46]    时长: 269s
```

### 进度推进（关键证据）

| 时刻 | 进度 |
| --- | --- |
| 14:43:13 | `00:26` |
| 14:44 | **`02:04`** |

**1 分 38 秒持续推进，进度条走到接近一半。**

### 音频输出确认

```
AudioPlaybackConfiguration piid:287 deviceId:3 type:android.media.AudioTrack
  state:started
12-03 14:42:46:487 player piid:287 state:started DeviceId:0
```

---

## 踩的关键坑：播放器构造参数

### 现象

第一次验证时：

| 项 | 状态 |
| --- | --- |
| URL 加载 | ✅ 成功（HttpDataSource 200，audio/mpeg，10.8 MB） |
| 时长识别 | ✅ 269s |
| ExoPlayer 状态 | ✅ `state=3`（READY） |
| **实际出声** | ❌ **进度停在 00:00** |

日志：

```
ExoPlayerImplInternal: player: state=3 pwr=false posUs=0 isLoading=false allowPlayback=true
MediaCodecRenderer: feed: no-input-buffer ...
```

`state=3`（READY）却 `posUs=0`、`no-input-buffer` —— 解码器反复尝试但拿不到数据。

### 根因

**md3Music 的 just_audio 是本地 fork**（`third_party/just_audio`），注入了 USB 独占的 RenderersFactory，且有自定义的音频焦点策略。

用默认 `AudioPlayer()` 构造会得到错误的焦点行为。

### 正解

必须照抄 `core/services/audio_service_io.dart:261-300` 的构造：

```dart
AudioPlayer(
  handleInterruptions: false,
  handleAudioSessionActivation: false,
  androidApplyAudioAttributes: true,   // 主播放器：请求音频焦点
  androidAuxPlayer: false,
  audioLoadConfiguration: AudioLoadConfiguration(
    androidLoadControl: AndroidLoadControl(
      minBufferDuration: Duration(seconds: 15),
      maxBufferDuration: Duration(seconds: 60),
      bufferForPlaybackDuration: Duration(seconds: 2),
      bufferForPlaybackAfterRebufferDuration: Duration(seconds: 5),
    ),
  ),
);
```

改完立即出声。

### 教训

**这个 fork 的默认参数不可用。** 任何新建 AudioPlayer 的地方都必须照抄标准构造，
否则表现为「加载成功但不响」—— 极难排查，因为所有指标都显示正常。

---

## 交付物

| 文件 | 行数 | 职责 |
| --- | --- | --- |
| `lib/modules/xy_selfcheck/xy_playback_test_page.dart` | 220 | 端到端播放验证页 |
| 路由 | `/xy_playback_test` | |

---

## 意义

这一验证证明：

1. 落雪音源方案**真的能做播放器**
2. 不需要改 md3Music 的 8444 行 `player_provider.dart`
3. 后续接入正式播放器时，只需把「取址结果」喂给既有播放流程

---

## 遗留

| # | 项 | 说明 |
| --- | --- | --- |
| 1 | 正式播放器未接 | `player_provider` 还在用酷狗数据 |
| 2 | 未做多源降级 | 单源成功即可，未测失败切换 |
| 3 | 未测 flac | 只验证 320k |
