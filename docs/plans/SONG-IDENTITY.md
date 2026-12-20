# 曲目同一性验证（方案 B：元数据 + 音频指纹）

> 状态：核心模块已实现并通过单测/真机解码冒烟；**按用户决策后置，暂不接入候选池/搜索/播放链路**。分布式曲库指纹采集计划同步后置，当前不采集、不上报。
> 日期：2026-12-20

## 1. 目标与边界

为未来真正的候选池提供唯一的“是否同一录音”判定层，输出证据与置信等级，
而不是简单 true/false。候选池、搜索匹配、歌词候选暂不修改，后续统一改为消费本模块。

模块位置：`open-source/md3Music/lib/services/xy_identity/`

| 文件 | 职责 |
| --- | --- |
| `xy_identity_models.dart` | 结论枚举、证据、输入/规范化模型、指纹与判定结果、PCM 模型 |
| `xy_song_normalizer.dart` | 标题/版本标签/歌手/ISRC/MBID 归一化 |
| `xy_metadata_identity_engine.dart` | 纯元数据证据判定与阈值策略 |
| `xy_audio_fingerprint.dart` | 纯 Dart：PCM → 对数频带谱 → 地标哈希 → 时间差对齐比对 |
| `xy_recording_identity_verifier.dart` | 元数据 + 可选指纹的总入口（含按需 URL 解码） |
| `xy_fingerprint_provider.dart` | URL → 声学指纹的提供器接口与端侧实现 |
| `xy_pcm_head_decoder.dart` | Android 曲首 PCM 解码通道适配（复用 automix_analysis） |
| `xy_song_identity_adapter.dart` | Song / MusicDlTrack → SongIdentityInput 的纯搬运适配 |

## 2. 三层身份与结论

- **Work**：词曲作品；由基础标题 + 歌手集合判断。
- **Recording**：具体录音版本；由版本标签 + 时长 + 权威 ID / 音频指纹判断。
- **SourceOffer**：来源副本；暂由调用方保存 sourceTag / sourceTrackId。

结论 `IdentityVerdict`：

- `confirmedSameRecording`：权威 ID（ISRC/MBID）一致，或声学指纹匹配；
- `probableSameRecording`：标题/歌手/版本/时长都通过，但缺指纹，最高只到疑似；
- `sameWorkDifferentVariant`：版本标签冲突（Live/伴奏/DJ/翻唱/Remix/Remaster 等）；
- `sameWorkDifferentRecording`：同作品但时长明显不同、ISRC/MBID 不同或指纹不匹配；
- `differentWork`：基础标题或歌手冲突；
- `insufficientEvidence`：缺时长/歌手/未知版本标签/时长边缘差/证据冲突，等待指纹或人工复核。

判定结果包含 `evidence`、`conflicts`、`policyVersion`、可选 `fingerprint`，不把原始标题/歌手写入日志。

## 3. 归一化规则

- 标题：全角转半角、小写、去标点/空白；括号内已知版本词独立成 `VersionTag`，基础标题保留。
- 版本词表：Live、伴奏/纯音乐/Karaoke、清唱、Cover、DJ、Remix、加速/快放、慢放/减速、降调/升调/变速、Nightcore、Reverb、钢琴、不插电、吉他、八音盒、Demo、Radio Edit、Extended、Remaster、女声/男声等。
- 英文版本词按词边界匹配（`Alive` 不会被识别成 Live）；括号外只剥离尾部版本词，且剥离后必须保留非空基础标题。
- `Remaster/重制` 默认作为不同版本处理；括号里的电影主题曲、官方版、完整版等说明不当作版本差异。
- 未识别但形似版本的括号说明（如“戏腔版”）进入 `unknownVersionQualifiers`，元数据阶段返回证据不足。
- 歌手：按 `/`、`、`、`&`、`,` 等拆分；`feat/ft/with` 区分主要歌手与全部歌手；`未知歌手/未知艺术家/群星` 视为缺失。
- 权威 ID：ISRC 规范化并校验 12 位格式；MusicBrainz Recording ID 校验 UUID。

## 4. 元数据策略（xy-id-meta-v1）

- 时长容差：
  - 一致：`Δ ≤ 2000ms 且 Δ/max ≤ 2%`；
  - 边缘：`Δ ≤ 4000ms 且 Δ/max ≤ 4%` → 证据不足，等待指纹；
  - 超出边缘：同作品不同录音。
- 2:04 vs 2:05 同歌手同版本：Δ=1000ms、0.8% → `probableSameRecording`。
- 相同有效 ISRC/MBID → `confirmedSameRecording`（冲突证据保留在 evidence/conflicts）。
- 两者均有有效但不同的 ISRC/MBID → `sameWorkDifferentRecording`。
- 缺歌手或时长、未知版本标签 → `insufficientEvidence`。
- 阈值需用真实标注曲库继续校准；修改策略时同步提升 `policyVersion`。

## 5. 声学指纹（xy-fp-v1）

算法：单声道 PCM → 线性重采样到 11025Hz → 1024 点 FFT/512 hop → 32 个对数频带
→ 帧内去均值 + 时域 [1,2,1] 平滑 → 3×3 时频局部峰值 → 相邻峰值对哈希
→ 比对时按时间差投票，要求最大票数达到阈值且时间偏移/重叠满足要求。

初始参数（`XyAudioFingerprintConfig` / `XyFingerprintMatchPolicy`）：

- 目标采样率 11025Hz，FFT 1024，hop 512，频带 32（80–3800Hz）
- 每帧最多 4 个峰，fanout 3，最大配对帧差 16
- 指纹窗口最长 45s，最短 1.5s
- 匹配：最小 18 个对齐哈希、对齐比例 ≥8%、偏移 ≤±64 帧（约 ±3s）、最小重叠 80 帧（约 3.7s）

**注意**：以上为工程初始值；还需用真实曲库（不同码率/编码/前端静音/翻唱/加速版）校准
误合并率与漏合并率。指纹版本变更时旧缓存必须失效。

## 6. 解码适配

- 复用已有 Android `com.md3music.md3music/automix_analysis` 原生通道的 `decodeHead`；
- `AutomixAnalysisPlugin` 新增可选 `headers`（Referer/User-Agent 等），旧调用不传保持原行为；
- 非 Android 或解码失败返回 null，调用方回退元数据结论；
- 本阶段没有新增 APK 依赖。

## 7. 测试与验证

- 单测：`test/services/xy_identity/` 共 52 项通过，模块行覆盖率 98.1%（561/572）：
  - 归一化/版本词/歌手/ISRC/MBID；
  - A 2:04 vs B 2:05、版本冲突、歌词候选边界、未知版本、feat 歌手、权威 ID 优先级；
  - 合成 PCM 指纹：增益+噪声+尾部静音、前导 800ms 静音偏移、不同旋律不匹配、JSON 往返；
  - provider 与 verifier 的按需解码、指纹冲突处理；
  - Android 解码器 MethodCall 参数/小端解析、异常/畸形返回、空 PCM、指纹参数/偏移/重叠边界；
  - 模型 JSON 往返与非法输入拒绝、正常化边界（全角、尾部版本词、未知版本词）。
- 真机冒烟（Android，lite flavor）：
  `integration_test/xy_identity_smoke_test.dart` 通过：原生 MediaExtractor/MediaCodec
  解码本地 WAV → 提取指纹 → 同录音变体匹配成功、不同旋律匹配失败。

## 8. 尚未完成（明确边界）

1. 候选池/搜索/歌词/评论链路尚未消费本模块（按用户要求后置）。
2. 真实曲库阈值校准与长音频/压缩编码样本验证尚未做。
3. 外部 MusicBrainz/AcoustID 在线查询未接入（仅预留输入字段）。
4. 指纹缓存（按 source+trackId+版本）与跨端服务化尚未做。

## 9. 后置决策（2026-12-20）

- 歌曲归一验证模块保持独立，**不接入搜索、播放、歌词、评论和候选池**；正常听歌链路不调用。
- 曲库指纹采集计划同步后置：当前不做客户端自动上报。
- 将来若启动采集，采用「明示同意（opt-in）+ 端侧归一/指纹 + 本地去重 + 异步批量上报 + 服务端观测库校验聚类」；
  不关联账号、搜索词、URL、Token，不记录原始 IP；数据量、阈值与误合并率达标且用户明确批准后才讨论接入。
- 五项文档已同步：CLAUDE v1.19.0、AGENT v1.18.0、PRD v0.5.6、TRD v0.5.6、ARD v0.4.7。
