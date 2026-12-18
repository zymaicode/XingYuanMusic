# CHANGELOG — 星缘音乐

> 每个版本的「更新了什么」。CI 发布时会把对应段落放进 Release 正文的第一段，
> 应用内更新面板因此能直接看到改动内容，而不是只有安装包信息。
>
> 规则：发版前先在这里写，再改 `pubspec.yaml` 的 version 并打 tag。
>
> v0.2.0 起：本段落会**直接展示在应用内更新面板**。写给用户看：
> 先编号列 3–5 条易懂的「更新摘要」，再在「详细说明」里补充必要的细节；
> 不写代码路径、内部实现、技术术语和理论分析。

---

## v0.3.5

## 更新摘要

1. 公告中心入口移动到「我的」页面顶部公告图标，未登录也可直接查看，并增加未读红点提示。
2. 设置页面归类整理：更新渠道移到「更新最新版本」下方，旧版应用图标移到「外观 → 应用图标」，还原所有设置移到「缓存与数据 → 重置」，配置更新与诊断日志统一归入「配置与诊断」。
3. 修复后台更新下载完成后不弹安装面板的问题：选择「后台运行」后，下载完成会自动重新弹出更新面板；切回前台时也会检查。

## 详细说明

**公告中心**
- 入口从「设置 → 关于」移到「我的」页面顶部，点击喇叭图标进入公告中心。
- 有未读公告时在图标右上角显示红点。

**设置页归类**
- 更新渠道：位于「关于 → 更新最新版本」下方。
- 还原旧版本 App 图标：位于「外观 → 应用图标」。
- 还原所有设置：位于「缓存与数据 → 重置」。
- 检查配置更新、诊断日志：归入「关于 → 配置与诊断」。

**后台更新**
- 更新面板关闭后下载继续，下载和校验完成后自动重新展示安装面板。
- 面板仍打开时不会重复弹出；点击「稍后」后不会反复打扰。
- App 在后台完成下载时，回到前台会检查并补弹面板。

## v0.3.4

## 更新摘要

1. 新增公告功能：普通公告在发现页显示横幅，重要公告会弹窗提醒，可在公告中心查看当前与历史公告。
2. 公告支持 Markdown 正文、图片、视频，以及外链、站内页面、复制、更新入口等跳转动作。
3. 优化冷启动源预热：同时装载全部源并等待更完整的候选源池，避免首次取链只押到慢源而等待 8 秒。
4. 冷启动恢复首播等待时间明显缩短，减少启动后必须去歌单点随机播放才能正常起播的情况。

## 详细说明

**公告中心**
- 重要/紧急公告在启动或回到前台时弹窗；普通公告在发现页显示横幅。
- 公告中心入口位于设置 → 关于 → 公告中心，过期公告标记为已过期，历史公告仍可查看。
- 公告内容从静态 JSON 拉取，支持缓存、失败静默回退和 15 分钟节流，不阻塞播放。
- 公告已读/关闭状态按公告 ID 保存在本地。

**公告内容**
- Markdown 正文支持标题、列表、加粗、链接、代码块等格式。
- 支持图片查看与视频播放。
- 支持外链、站内白名单路由、复制文本、打开更新设置等动作。

**冷启动首播**
- 启用源预热并发从 4 路提高到 8 路，慢源不再阻塞快速源参与候选。
- 首个源就绪后等待至少 5 个源（最多 2.5 秒）再开始首播取链。
- 新增源加载耗时日志，便于定位冷启动源预热问题。

## v0.3.3

## 更新摘要

1. 修复缓存预取失败后高频重复取链的问题，避免请求风暴和播放卡顿。
2. 修复队列中保存的歌曲平台不可用时无法自动换平台的问题，优先使用当前有可用源的平台。
3. 限制连续切歌时自动跳过的范围，避免一次切歌扫描整条播放队列。
4. 后台自动混音和交叉淡化准备不再影响音源健康状态。

## 详细说明

**播放稳定性**
- 卡顿前的 CDN 预取失败后，同一首歌本次播放期间不再按固定周期反复重试。
- 后台预取、自动混音准备和交叉淡化准备失败不再记录为源健康失败，避免误伤可用音源。

**源切换**
- 队列恢复或重复播放时，如果歌曲保存的平台当前没有可用源，会重新跨平台搜索匹配。
- 同一首歌存在多个平台版本时，优先选择当前有可用源的平台。
- 保存的取链信息在源不可用或超时后会正常触发同级搜索回退。

**自动跳过**
- 手动上一首/下一首的自动跳过最多尝试 8 首、最长 6 秒，避免大队列被瞬间扫空。

## v0.3.2

## 更新摘要

1. 冷启动恢复和重复播放优先复用已保存的落雪歌曲信息，省去重复搜索匹配，缩短首播准备时间。
2. 单个源装载超时从 20 秒缩短到 10 秒，完整源预热更快，并记录具体失败源和原因。
3. 搜索请求按平台去重，不再按“源 × 平台”重复发起相同搜索，减少搜索等待和上游限流风险。

## 详细说明

**冷启动与播放**
- 队列恢复或重复播放时，如果歌曲保存了落雪取链元数据和平台信息，直接进入调度取链，不再重新跨平台搜索匹配。
- 复用失败时会自动清除缓存并回退正常搜索匹配，避免旧元数据导致无法播放。
- 没有保存落雪元数据的普通酷狗歌曲仍按原流程搜索。

**音源预热**
- 单源装载超时调整为 10 秒，失效源不再拖长完整预热等待。
- 新增失败源日志，可看到失败的具体源、耗时和错误类型。
- 首个源就绪后的首播快速放行逻辑保持不变。

**搜索**
- 落雪搜索任务按平台去重，每个平台只搜索一次。
- 保留流式结果返回，首批结果仍会先展示。

## v0.3.1

## 更新摘要

1. 修复冷启动首次播放被后台预取失败误导重试的问题，后台预取不再污染当前播放错误状态。
2. 音源预热改为工作池装载，失效源不再阻塞后续好源；冷启动取链前会短暂等待更多候选源。
3. 冷启动第一、二首歌曲有更多可用源参与抢答，减少 8 秒超时和首次播放失败。

## 详细说明

**冷启动首次播放**
- 队列预取、卡顿预取、自动混音和交叉淡化准备失败时，不再把当前歌曲标成解析失败，也不会弹出误导性的错误重试提示。
- 真实播放取链失败仍按原规则提示并进入恢复流程。
- 修复后台预取失败后用户点击重试导致已准备好 URL 被丢弃、重新取链并超时的问题。

**音源预热**
- 启用源改用 4 路工作池装载，单个失效源超时只占用一个工作槽，不再阻塞其它好源。
- 首个源就绪后最多等待 1.8 秒，让至少 3 个源进入取链候选；达到条件立即继续。
- 其它源继续在后台装载，不阻塞首屏和后续播放。

## v0.3.0

## 更新摘要

1. 日志上报阈值从 64KB 调整为 3KB，问题发生后日志更快上传。
2. 更新下载默认线路改为 Gitee 国内直连，新用户和未手动选择线路的用户默认走 Gitee。
3. 已手动选择过 GitHub 直链或镜像加速的用户会保留自己的选择。

## 详细说明

**日志上报**
- 诊断日志累计约 3KB 即触发 gzip 上报，不再等 64KB。
- 写入检查改为按字节累计，避免事件较少时迟迟达不到检查条件。
- 保留 5 分钟周期检查、失败退避和设置页“立即上报”。

**更新下载**
- 更新下载线路默认值改为 Gitee 国内直连。
- 设置页的 Gitee 选项标注为默认线路。
- 用户主动选择过的下载线路偏好保持不变。

## v0.2.7

## 更新摘要

1. 修复冷启动后前两首歌容易播放失败：预取链接的音质判断已修正，降级过的预取链接可以直接播放。
2. 后台预取和歌词预热失败不再计入音源健康度、不再触发熔断，避免误伤可用源。
3. 冷启动后的队列预取改为逐首进行，减少对首个可用源的并发争用。

## 详细说明

**冷启动播放**
- 修复预取链接被误判为过期的问题：Hi-Res 等请求降级为 FLAC 后，点击歌曲不会再次重新取链。
- 冷启动恢复的当前歌曲和预取出的后续歌曲，可以直接复用已准备的播放链接，减少第一、二首歌失败和等待。
- 队列预取从并发 3 首改为逐首串行，避免冷启动早期只有首个源可用时被后台请求占满。

**音源健康保护**
- 后台队列预取失败不再扣源健康度，也不会写入歌曲×源负反馈。
- 歌词预热取链属于辅助请求，其失败不再计入源健康度或触发熔断。
- 实际播放取链失败仍按原规则参与健康度和熔断判断。

## v0.2.6

## 更新摘要

1. 新增冷启动诊断日志：记录首源就绪、完整源装载、恢复解析和队列预取的耗时与成功率。
2. 方便定位“冷启动后点击歌曲缓冲较长”具体卡在音源装载、当前歌准备还是后续预取。
3. 日志只记录歌曲短 ID，不写入歌名、歌手等隐私内容，播放行为不变。

## 详细说明

**冷启动日志**
- 记录音源预热开始、首个源就绪、全部源装载完成的分别耗时和加载数量。
- 记录取链桥接首次放行时间，区分“首个源可用”和“全部源装载完”。
- 记录冷启动恢复当前歌曲的结果、队列长度、耗时和已发起的预取数量。
- 记录队列预取每首歌是否拿到链接、是否写回播放队列、耗时和音质。
- 日志仍走原来的诊断上报通道，只用于分析冷启动效果。

## v0.2.5

## 更新摘要

1. 冷启动取链更快：启动后自动预热音源，只等首个音源就绪就放行，不再等全部脚本装载。
2. 冷启动恢复上次播放后，自动准备当前歌曲并预取后续最多 3 首歌曲的播放链接。
3. 启动预热提前到首帧后启动，减少冷启动后点击歌曲的等待时间。

## 详细说明

**冷启动取链**
- 应用启动后立即在后台预热音源，不再固定等待 3 秒后才开始。
- 音源脚本只等待首个可用源就绪，剩余源继续在后台装载，不阻塞首首歌取链。
- 已加载源列表改为实时更新，后续源装载完成后搜索和歌词链路能立即看到全部源。

**播放预载**
- 开启记忆播放状态时，冷启动会自动恢复上次队列并准备当前歌曲的播放链接。
- 当前歌曲恢复成功后，会继续预取播放队列后续最多 3 首在线歌曲的播放链接。
- 冷启动后点击当前歌曲或队列中已预取的相邻歌曲，可以直接使用准备好的链接，减少重新搜索取链的等待。
- 没有历史队列或点击未预取的歌曲时仍需首次取链，但音源预热已完成，等待时间会缩短。

## v0.2.4

## 更新摘要

1. 落雪音源页视觉重做：提示卡、健康卡、统计条、音源卡片和候选池统一排版，页面更清楚。
2. 健康分、探测进度、播放成功率等关键状态层级更明确，不再挤在一堆小字里。
3. 修复数据滞后：健康度、候选池、播放指标、调度历史变化后自动刷新。
4. 治理页自动刷新，音源启停会保存，重启后仍保持；音源页和治理页状态同步。
5. 候选池为空的原因和候选来源显示更清楚，来源改为中文平台名。

## 详细说明

**落雪音源页排版与视觉**
- 重做音源不足提示卡，减少大面积高饱和色块，操作按钮主次更清楚。
- 重做健康仪表盘和统计条，字体、圆角、间距与卡片边框统一。
- 重做音源健康卡片、平台状态块和趋势曲线区域，信息更容易扫读。
- 重做候选池卡片和音源列表卡片，音源操作按钮触控区域更大。
- 统一分区标题与副标题，减少页面里过于细小的文字和重复标题。

**实时刷新与治理页**
- 健康度、候选池、播放成功率、调度历史变化后，相关页面自动刷新。
- 治理页不再只能手动点刷新，进入后能看到实时数据。
- 治理页切换音源启停会写回本地配置，重启后保持；音源页和治理页的开关状态同步。
- 健康总览只统计当前启用的音源，禁用源的旧失败不再影响总览。

**候选池显示**
- 明确说明候选池为空的原因：只有多平台命中同一首歌且歌手、时长一致时才生成跨源副本。
- 候选来源显示为酷狗、酷我、QQ 音乐、网易云、咪咕等中文平台名。
- 候选超过 20 组时显示当前展示数量和总数。

## v0.2.3

## 更新摘要

1. 音源健康分更准确：只统计当前启用的音源，关闭坏源后分数会回升。
2. 后台巡检未完成时显示「探测中」，不再用半成品数据给出低分或误报音源不足。
3. 健康卡片显示真实在线源和组合数，并补充最近播放成功率，区分「能播放」和「备用源不足」。

## 详细说明

**健康分**
- 健康分只统计当前启用的源和平台，已禁用音源的旧失败不再继续拖分。
- 巡检没有覆盖全部音源组合时，卡片显示「探测中」和已探测进度，探测完成后才给出健康分与状态。
- 修正健康卡片里写死的「2 源在线 · 10 个源×平台」，改为显示实际的在线源和组合数量。
- 新增最近播放成功率，当前歌曲能不能播放和备用音源够不够用分开显示。

**音源不足提示**
- 巡检完成前不再提示「当前可用音源不足」，避免把探测中误报成音源失效。
- 巡检完成后仍按真实可用组合显示导入或更新音源的引导。

## v0.2.2

## 更新摘要

1. 修复播放页评论：从音源搜索、歌单进入的歌曲，评论又能正常加载了。
2. 评论支持最新、最热和翻页；最热暂无数据时会自动显示最新评论。
3. 评论回复可正常展开；酷狗、咪咕的回复支持继续加载更多。
4. 修复部分 QQ 音乐歌曲评论取不到的问题。
5. 酷狗接口偶尔异常时自动改用内置音源读取评论，减少空白评论页。

## 详细说明

**播放页评论**
- 从星缘音源（酷狗、酷我、QQ 音乐、咪咕）搜索或歌单播放的歌曲，评论改为从对应平台读取，不再误用酷狗评论接口。
- 之前这些歌曲会出现「暂无评论」或加载失败，现在可以正常看到评论。

**浏览与回复**
- 评论支持最新、最热排序和上拉加载更多。
- 最热评论暂时取不到时，会自动展示最新评论，避免首屏空白。
- 评论回复可以展开查看；酷狗、咪咕支持继续加载更多回复。

**稳定性**
- 酷狗评论接口异常或返回空结果时，会自动回退到内置音源的酷狗评论，减少评论页空白。
- 修复部分 QQ 音乐歌曲评论请求异常的问题。

## v0.2.1

## 更新摘要

1. 修复更新提醒：应用发布新版本后，重新打开应用就能及时看到升级提示。
2. 更新检查更灵敏：不会再因为距离上次检查不到一天而被跳过。
3. 检查失败后恢复更快：网络异常后会更早重新尝试。

## 详细说明

**更新提醒**
- 修复了新版本发布后，重新打开应用却没有弹出更新提示的问题。
- 现在每次重新打开应用都会检查一次是否有新版本；从后台切回不会重复检查。
- 发现新版本后仍会弹出更新面板，下载和安装方式不变。

**检查失败重试**
- 检查更新失败后，等待时间从 4 小时缩短为 15 分钟，网络恢复后更快收到新版本提示。

## v0.2.0

## 更新摘要

1. 更新面板更好读：先用编号列出重点，想看细节再往下看。
2. 收藏更可靠：收藏的歌手、专辑和歌曲都能正常显示，重启应用也不会丢。
3. 歌单和收藏只保存在星缘：不会再改动酷狗账号里的歌单和收藏。
4. 播放更稳定：优先使用当前更合适的音源，遇到问题自动切换。
5. 更新说明更清楚：只保留对你有用的内容，不再堆砌技术细节。

## 详细说明

**更新面板**
- 更新内容改为「要点 + 详细说明」：先看 1、2、3 条摘要，需要了解时再看下面的说明。
- 去掉了内部实现和代码细节，内容较长时可以上下滑动查看。

**收藏与歌单**
- 「我的收藏」里的歌手和专辑现在能正确显示名称、头像和封面。
- 「我喜欢」固定在歌单列表，可以正常打开、收藏和取消收藏。
- 歌单、收藏、歌手关注都只保存到星缘自己的数据中，不再写入酷狗账号。
- 修复了本地歌单删除、改名时提示失败的问题。

**播放**
- 音源会按实际表现优先选择；某个音源不可用时会自动切换到其他可用音源。
- 多条线路同时尝试时减少等待，播放更快恢复。

## v0.1.57

### 日志上传与服务端管理优化 + 补全上传身份标识

### 客户端（`diagnostic_reporter.dart`）

**1. 补全上传标识（此前缺失项全部补齐）**

| 标识 | 之前 | 现在 |
| --- | --- | --- |
| 账号 | 无 | `X-Xy-Account`：`kg:<userid>` / `local:guest`（与本地数据隔离同源，不存明文手机号） |
| 设备稳定标识 | 只有安装级 `X-Xy-Device` | 新增 `X-Xy-Device-Stable`：Android ID（跨重装稳定；取不到回退安装 ID） |
| 机型 / 系统 | 无 | `X-Xy-Model` / `X-Xy-Os`（如 Xiaomi 14 / Android 14 API 34） |
| 版本号 | `X-Xy-Version` | 追加 `X-Xy-Build`（build 号）+ `X-Xy-Platform` |
| 分片标识 | 无 | `X-Xy-File` / `X-Xy-Offset` / `X-Xy-End` / `X-Xy-Chunk-Sha256` / `X-Xy-Upload-Id` / `X-Xy-Client-Time` |
| 时间戳 | 每条事件有 `ts` | 保留；新增 `X-Xy-Client-Time`（手机时钟） |

说明：Android 10+ 已无法读取 MAC（返回受限值），因此设备稳定标识用 Android ID，不采集/上报 MAC。手机号原文应用内不留存，不新增明文手机号；账号以酷狗 userid 表示。

**2. 分片按 JSONL 行边界对齐**

旧的 `maxChunkBytes` 纯字节切分会把一条 JSON 记录切成两半（服务端每个分片独立成文件，断行会导致导出分析出现坏行）。
现在：回退到分片内最后一个换行；超长行向后继续读到下一个换行（上限 2 倍 chunk）。

**3. pending 字节数修正**

旧 `_pendingBytes()` 把所有文件长度相加，不扣已发送 offset → 已上报文件仍被算作 pending，事件写入时反复触发无意义上传。
现在扣除了 `xy_diag_offset_*`。

**4. 原生设备信息通道补全**

`MediaStoreService.getDeviceSummary()` 之前调用的原生方法从未在 `MainActivity` 实现（永远返回 null）。
已补上 `getDeviceSummary` 与 `getDiagnosticIdentity`（含 Android ID）。

### 服务端（`xy-logs/3`，已部署到 43.134.40.182）

- 每次上传仍独立落盘：`<日期>/<设备>/<毫秒>-<版本>-<uploadId>.jsonl.gz`，并写同名 `.meta.json` 记录完整上传身份与分片信息（设备、Android ID、账号、版本、build、平台、机型、系统、文件、offset/end、sha256、upload_id、client_time）
- `X-Xy-Upload-Id` 幂等去重：客户端超时重传同一分片，服务端返回 `dup=true`，不再生成重复文件
- 客户端带 `X-Xy-Chunk-Sha256` 时服务端校验 gzip 明文哈希，不一致返回 400
- `/list` 支持 `date/device/account/version/limit/offset` 过滤分页，并附带 `account/version/upload_id/received_at_ms/has_meta`
- 新增 `/stats`：按日期/设备/账号/版本/平台汇总文件数与字节数
- `/export` 同时打包 `.jsonl.gz` 与 `.meta.json`
- 新增 `POST /cleanup`（`days` / `before` / `max_mb`）与 `XY_LOGS_KEEP_DAYS` 自动保留天数（默认 0=关闭）
- `server.py` 已备份旧版为 `server.py.bak-v0.1.56`，重启后 `health` 返回 `xy-logs/3`

### 冷启动版本更新检查：调查结论与埋点

- 代码路径确认：`lib/main.dart:488` 在冷启动 `runBootstrap` 中调用 `UpdateCheckService.instance.scheduleStartupCheck(suppress: needsOnboarding || needsUserAgreement)`，延迟 8 秒后执行 `checkAndNotify`；开关为「新版本提醒」，成功间隔 24h、失败间隔 4h、同版本每天最多提醒一次。
- 旧日志里**查不到**冷启动更新检查：`update.*` 事件都是 APK 下载服务的埋点（update.start/single/done/segment/segmentFail）；版本检查本身只有 `debugPrint`，从未写入 JSONL。
- 已新增 `update.check` 事件（字段 `trigger`（startup）、`outcome`（notified/upToDate/skipped/failed）、`reason`（disabled/fail_backoff/interval/notified_today/fetch_failed/busy）、`cur`、`remote`、`ms`），下个版本起可在日志中直接看到冷启动是否触发检查。
- 顺带：`_source.fetchLatest()` 现在捕获异常返回 `failed` 而不是抛出。

### 测试

- `flutter analyze lib`：0 error
- 服务端本地集成测试通过：ingest / 幂等去重 / meta / list / stats / export / sha 校验 / cleanup
- 说明：`test/modules/update/update_check_service_test.dart` 有 2 个旧断言失败（13 小时期望已过 12 小时门槛、失败要写 lastCheck），与本版无关（代码阈值早已是 24h / 只写 lastFailure），属于历史测试未同步。

## v0.1.56

### 修：6 处本应只写本地、却写了酷狗云端的漏洞

审计 `KugouApiClient` 的所有云写接口，逐个查调用方是否有
`kKugouCloudPlaylistSync` / `isLocalId` 守卫。**6 处漏网。**

### ① `favorites_provider` 红心 —— 最严重

```dart
if (isLoggedIn) {                                    // ← 只判登录
  await api.deletePlaylistTracks(listid, fileIds);   // ← 写酷狗「我喜欢」
}
```

**后果**：用户在星缘点红心 → **酷狗 App 里也多出这首歌**。

CLAUDE.md §5 写的是「酷狗歌单不读取」，但**写比读更严重** —— 读只是看到别人的数据，
写是改了用户的云端资产。

同一个文件里 `loadFavorites` 的云端同步一直有守卫，只有这两处写操作漏了。

### ② `album_detail_page._collectAlbum` 收藏专辑

`album_favorite_button`（列表页入口）v0.1.22 已改本地，**详情页这条路径漏了**：

| 入口 | 行为 |
| --- | --- |
| 列表页点星 | 只存本地 ✓ |
| **专辑详情页点星** | **写酷狗云端** ❌ |

### ③ `playlist_edit_page._save` 改歌单信息

同上，两个编辑入口只改了一个：

| 入口 | 行为 |
| --- | --- |
| `playlist_edit_dialog`（收藏页进） | 有 `isLocalId` 分支 ✓ |
| **`playlist_edit_page`（详情页进）** | **写云端** ❌ |

### ④ `mcp_library_source` 写方法

AI 通过 MCP 建歌单/加歌 → 直接 `client.createPlaylist()` 打到云端。

**为什么改成拒绝而不是改本地**：MCP 工具的契约是「操作酷狗歌单」（返回 listid），
而本地歌单 id 形态是 `local:<micros>`。强行映射会让返回值「有时是酷狗 listid、
有时是本地 id」，调用方无法区分。本地模式下**明确拒绝**比静默写云端或静默失败都好。

### ⑤⑥ `favorites_page` 删歌单 / 删专辑

本地模式下 `_playlists` / `_albums` 来自本地仓库，`listId` 是 `local:` 前缀或专辑 id，
发给云端必然失败 → 用户看到「删除失败」，而本地没删。

### 规律：几乎所有漏洞都长一个样

**同一个功能有两条入口，只改了一条。**

| 功能 | 改过的入口 | 漏掉的入口 |
| --- | --- | --- |
| 收藏专辑 | `album_favorite_button` | `album_detail_page` |
| 编辑歌单 | `playlist_edit_dialog` | `playlist_edit_page` |

这与 v0.1.52「我喜欢点不进去」是同一类问题 —— **改一处时没有全局搜索同类调用**。

### 两个假警报（已确认无害）

**`cloud_outbox_runner`**：有云端写调用，但 `start()` **从未被调用**，整个 runner 是
死代码。`main.dart` 只借用了它的 `currentAccountId()` 静态方法作账号解析器。

**`playlist_page` 的 4 处云端写**：收藏/取消收藏**酷狗歌单**，本来就在云端，合理。

### 验证方法

装新版后测这三个场景，**酷狗 App 里不应该有任何变化**：

1. 在星缘点红心收藏一首歌
2. 从专辑详情页收藏一个专辑
3. 编辑一个本地歌单的名字

## v0.1.55

### 改：源优先级改用动态分数，不再硬编码禁用 + 分层并发让分数真正生效

### 起因：日志暴露两个问题

翻 12-14 的日志发现：

```
gov.rank top:  xinglan 100 次（64.5%）   ← 调度器认为它最优
lin.dispatch:  xinglan  13 次（ 5.4%）   ← 实际只赢这么多
               xinghai 136 次（56.9%）   ← 排第三却赢一半以上
```

**排名第一的源胜率 5.4%，调度判定与实际结果完全脱节。**

同时 `xinghai2` 在 12-14 当天赢了 **33 次** —— 而它在 `kDefaultDisabledSources` 里
被硬编码禁用。日志甚至抓到「`source.pool` 显示它禁用」之后 15 分钟它仍在抢答的记录。

### 问题一：硬编码禁用是静态判断，源的表现是动态的

v0.1.9 把 `xinghai2` 加进禁用列表，理由是「与 xinghai 重复、健康度会分散」。
但实测它在三分之一的取链里生效，**还常常比 xinghai 快**。硬禁用等于白白丢掉一个可用源。

**修法**：`kDefaultDisabledSources` 只保留**确定跑不起来**的源（`helloworld` —— 上游废弃，
冷启动探活必然 8s 超时）。它是**死**的，不是**差**的。差的那个交给健康度评分。

### 问题二：rank 分数只决定「能否进前 4」，进了就完全平等

```dart
for (final id in candidates) {
  usable.add(id);
  if (usable.length >= 4) break;   // ← 只截取前 4
}
for (final id in usable) { /* 全部同时起跑，谁快谁赢 */ }
```

**改成分层并发**：

```dart
final l1 = usable.take(2);   // 高分梯队，立即跑
final l2 = usable.skip(2);   // 补位梯队，延迟 350ms 再起
```

| 场景 | 旧行为 | 新行为 |
| --- | --- | --- |
| 高分源正常 | 4 个全跑，可能被低分源抢先 | L1 赢，**L2 根本不起跑**（省开销） |
| 高分源慢/失败 | 4 个全跑 | L2 在 350ms 后补位，**容错不丢** |

**350ms 怎么定的**：实测取链 p50 ≈ 787ms、p90 ≈ 1148ms。350ms 让 L1 跑完
「dispatch + 探测」的前半段，又不至于 L1 全失败时空等太久。

### 附带修的两个地雷

**① `loadScript` 无条件启用**

`loadScript()` 里 `enabledScripts.add(id)` 是不带条件的。它有三个调用方，
其中 `LinSourceVerifier.verify`（导入/更新源时）**没有禁用过滤** —— 只要走过一次，
被禁用的源就会永久留在 `enabledScripts` 里参与抢答，直到用户手动去音源页开关一次。

加了统一闸门：`loadScript` 后按禁用集合复核，命中则立即 `enabledScripts.remove(id)`。
禁用集合由宿主注入（`disabledResolver`），保持 core 层不依赖 SharedPreferences。

**② `_persistState` 可能写入空禁用列表**

`_move` / `_toggle` 在 `_load` 完成前触发时，`_entries` 还是空列表 → `disabledIds`
算成 `[]` 并写盘 → **等于把所有源全部启用**，用户毫无感知。

加了 `if (_entries.isEmpty) return;` 守卫。

### 新增埋点字段（用于验证分层是否真生效）

`lin.dispatch` 增加：

```json
{"tier": 1, "l2Fired": false, "l1n": 2, "l2n": 2}
```

- `tier` = 赢家所在层（1 高分 / 2 补位）→ **tier=1 占比越高，说明分层越有效**
- `l2Fired` → L2 被拉起说明 L1 不够用，需要观察是否要调 `l2DelayMs`

### 验证方法

装新版本用一段时间后，看这两组数据：

1. **`tier=1` 占比**：理想 > 70%（高分源主导）
2. **`gov.rank` top 与实际 winner 的一致率**：理想 > 50%（调度判定开始有意义）

如果 `tier=1` 占比低，说明健康度评分还没反映真实情况，需要调 `LinDispatchScheduler.score()` 的权重。

## v0.1.54

### 修：收藏歌手/专辑后「我的收藏」页看不到

**读写使用了两个完全不同的数据源。**

| | 写入 | 读取 |
| --- | --- | --- |
| 歌手 | `LocalFollowRepository.toggle(id)` → **本机** | `api.getAllUserFollow()` → **酷狗云端** |
| 专辑 | `LocalFavStore.toggle('album', id)` → **本机** | `_fetchCollections()` → **酷狗云端** |

v0.1.22 把写接口置空（不再写酷狗），改为存本机；但**读取端没跟着改**。
写本地、读云端，两个数据源毫无交集 —— 所以永远是空的。

### 还有第二个问题：只存了 id

两个仓库都只有 `Set<String>`。「我的收藏 → 歌手」页要展示**名字和头像**，
「专辑」页要展示**名字和封面**。拿一堆裸 id 渲染不出来 —— 即使改读本地也只能显示一串乱码。

### 修法：id 集合 + 详情快照

```dart
saveDetail(id, {name, avatar/cover, ...})   // 写入时连同展示字段
details()                                   // 读取：按 id 集合过滤
clearDetail(id)                             // 取消收藏时清掉
```

**id 集合仍是唯一真值**，快照只是展示缓存：

- 可缺失：老数据只有 id → 显示「未知歌手」/「未知专辑」占位，不崩不丢
- 会过滤：`details()` 只返回仍在收藏列表里的条目，取消后的残留快照不会漏出来

### 六处改动

| # | 位置 | 改动 |
| --- | --- | --- |
| 1 | `LocalFollowRepository` | + saveDetail / details / clearDetail |
| 2 | `LocalFavStore` | 同上 |
| 3 | `artist_detail_page._toggleFollow` | 关注时存 name/avatar，取消时清 |
| 4 | `album_favorite_button._toggle` | 收藏时存 name/artist/cover/songCount，取消时清 |
| 5 | `favorites_page._loadArtists` | `!kKugouCloudPlaylistSync` 时读本地 |
| 6 | `favorites_page._loadAlbums` | 同上 |

### 老数据

已收藏但只有 id 的：`details()` 补一条 `{id, name:'', missing:true}`，显示「未知」。
**用户重新点一次关注/收藏即可补全**（快照覆盖写）。

### 与账号口径一致

关注/收藏彻底落在本机（`xy_followed_artists_<account>` 等键，按账号隔离），
完全不碰酷狗云端 —— 与 CLAUDE.md §5 账号策略一致。

## v0.1.53

### chore：落雪内核 v2.12.6 → v2.12.7

上游检查结果：

| 项目 | 本地 | 上游最新 | 处理 |
| --- | --- | --- | --- |
| md3Music | v6.5.0 基线 | v6.5.0 + 30 commit | 不合并 |
| lx-music-desktop | 2.12.7 | 2.12.7 | 已最新 |
| lx-music-mobile | 1.9.3 | 1.9.4 | 已更新 |
| 落雪内核 | v2.12.6 | v2.12.7 | **已更新** |

内核改动（musicSdk 只改了 4 个文件）：

| 文件 | 改动 | 价值 |
| --- | --- | --- |
| `kg/musicSearch.js` | `item.Audioid` → `childItem.Audioid` | 变量名笔误的真 bug |
| `kg/songList.js` | `getSongListDetailByGlobalSpecialId` 从注释恢复为实现 + 分页上限 300 + `while` 循环 | **歌单解析修复**（98.7% 流量在 kg） |
| `wy/songList.js` | +6/-17 | 网易云歌单 |
| `wy/utils/index.js` | `eapiRequest` 支持 `cookie` | 网易云登录态 |

`NOTICE.md` 写明「原样复制，未修改任何一行」→ 无本地 patch，安全覆盖。

执行：下载 4 文件覆盖 vendor → `npm run build` 重新打包 → `verify-lin-bundle.mjs` 全过
（导出面齐全、KRC 解码真实实现、平台 getLyric 实现数 13）。

**md3Music 上游为什么不合**：30 个 commit 集中在 Windows 桌面歌词（6）、a11y（7）、
电台页（2）等，而我们是深度 fork（47 文件改动）且定位 Android lite，重叠少、冲突成本高。

**顺带修**：`gitee-release.ps1` 的 `target_commitish` 曾被误改为 `main`。
实测 Gitee 镜像仓库 `default_branch` **就是 master**（与 GitHub 的 main 不同），已改回并加注释。

## v0.1.52

### 修：「我喜欢」点不进去（v0.1.51 修过头）

**我的错。** v0.1.51 那行写成了：

```dart
final VoidCallback? tapAction = reordering || _isProtected(playlist)
    ? null          // ← 整条三元链的最外层
    : _isManaging ? (勾选) : (打开详情);
```

`_isProtected('我喜欢')` 永远为 true，于是 `tapAction` **恒为 null** ——
不只禁掉了管理态勾选，连**正常点击打开详情**一起没了。用户点整行毫无反应。

### 正确边界

受保护的只是**写操作**（改名/删除/拖拽/批量勾选）。
**读取（打开详情看歌）必须永远可用** —— 那才是这个入口存在的意义。

`_isProtected` 只该下沉到 `_isManaging` 分支里：

```dart
final VoidCallback? tapAction = reordering
    ? null                              // 拖拽态由外层手势接管
    : _isManaging
    ? (_isProtected(playlist) ? null : () { 勾选 })   // ← 只在这里排除
    : () async { 打开详情 };             // ← 无条件可用
```

### 这个错误的教训

「禁止写操作」≠「禁止交互」。把保护判定接到最外层会把读也一起封死。
判断该保护哪一层时，要问的是**这个动作会不会改变持久化状态**，
而不是**这个对象是否受保护**。

## v0.1.51

### 修：「我喜欢」可以被删/改名/重排（常驻歌单保护）

「我喜欢」是**常驻歌单**：不可删、不可改名、不可重排，**空了也不消失**。
查下来发现**七处**没保护。

### 根因

`favorites_page.dart:509`：

```dart
bool _isCreated(KugouPlaylistBrief p) {
  ...
  if (p.name == '我喜欢' || p.name == '默认收藏') return true;   // ← 这一行
  ...
}
```

这行是为了让「我喜欢」出现在「我创建的歌单」分组里。但**同一个 `true` 把
所有写操作一起放开了**：删除、改名、编辑、拖拽重排。

而「我喜欢」是 `asBriefs()` 每次**硬插**的虚拟歌单（存储里没有实体）：

```dart
briefs.insert(0, KugouPlaylistBrief(id: sysFavoriteId, name: '我喜欢', ...));
```

所以：

| 操作 | 实际后果 |
| --- | --- |
| **改名** | 存储里多一条「我的最爱」，列表再硬插「我喜欢」→ **看到两条收藏歌单** |
| **删除** | 调 `deletePlaylist('sys:favorite')` → 云端必报错 → toast「删除失败」 |
| **拖拽排序** | 排了没效果（无持久化），但 UI 表现得像成功了 |
| **勾选批量删** | 能勾上、能点删、得到误导性报错 |

### 修法：把「能否写」与「归到哪个分组」分开

```dart
bool _isProtected(KugouPlaylistBrief p) =>
    p.listId == LocalPlaylistRepository.sysFavoriteId ||
    p.name == '我喜欢';
```

| # | 位置 | 修法 |
| --- | --- | --- |
| 1 | `LocalPlaylistRepository.delete` | `sysFavoriteId` 直接 return（不删） |
| 2 | `LocalPlaylistRepository.rename` | 同上（不改） |
| 3 | `_deleteSelectedPlaylists` | 跳过，不计成功也不计失败 |
| 4 | 编辑按钮 | `_isCreated && !_isProtected` |
| 5 | 管理态勾选 `tapAction` | `_isProtected → null` |
| 6 | 长按进管理 `longPressAction` | `_isProtected → null` |
| 7 | 拖拽 `reordering` ×2 | `_isProtected → false` |

**另外** `isDefaultFavorite` 从「名字等于我喜欢」改为 **id 判定**
（`listId == sysFavoriteId || name == '我喜欢'`）—— 名字可变，id 才是真值。

### 为什么仓储层也要断言

UI 已经藏了入口，但当前「删不掉」只是**偶然安全**（因为它不在存储里）。
一旦将来改成真实存储（比如要支持离线缓存排序），旧代码会立刻变成真删，
用户无感知。显式断言把这个隐患封死。

### 第二轮：不误伤曲目操作（用户指出）

第一轮修保护时把「写操作」全禁了，但**曲目级操作必须照常**。复查发现两处被误伤：

**① 取消红心点了没反应**（v0.1.50 引入）

`forceFavorited: true` 让红心永远红，而 `_onFavoritesChanged` 只重载落雪成员：

```dart
void _onFavoritesChanged() {
  unawaited(_reloadLinFavorites());   // 只更新 _linFavSongs，不动 _songs
}
```

`_songs` 来自父页传入的 `localSongs` 快照，不会自己变 → **取消收藏后歌还在、心还红**。

修法：
· `forceFavorited` 改为「只在 `_songs` 非空且 `favoriteIds` 为空时」兜底（provider 未同步）；
· `_onFavoritesChanged` 里按**活跃收藏集合**过滤 `_songs`（只移除，不重建 —— 避免
  `loadFavorites` 覆盖时把列表删光；加 `favIds.isEmpty` 兜底）。

**② 曲目排序要求登录**

```dart
final showTrackOrder =
    (widget.isUserCreated || widget.isDefaultFavorite) &&
    KugouApiClient().isLoggedIn &&   // ← 未登录就没有排序按钮
    _songs.isNotEmpty;
```

这个 `isLoggedIn` 是为「排序同步到酷狗云端」准备的，但「我喜欢」的排序是**纯本地偏好**，
从不写云端。未登录看不到按钮，与「听歌/收藏不需登录」的定位冲突。

修法：`isDefaultFavorite` 跳过登录校验。

### 曲目操作最终状态

| 操作 | 状态 | 说明 |
| --- | --- | --- |
| 改名 / 删歌单 / 歌单拖拽 | ❌ 禁止 | 常驻虚拟歌单 |
| **加歌** | ✅ 点红心 | 「添加到歌单」对话框有意排除它（`add_to_playlist_dialog:151`） |
| **删歌** | ✅ 取消红心 | 修好「点了没反应」 |
| **曲目排序** | ✅ 可用 | 修好登录依赖 |

### 空歌单不会消失

`asBriefs()` 每次 `insert(0, ...)` 强制插入，`songCount` 取自
`FavoritesRepository` 实际条数 —— **0 首时显示「0 首」，歌单仍在列表**。
这条本来就对，无需改动。

## v0.1.50

### 修：「我喜欢」里的歌红心全是空心

进「我喜欢」看到 4 首歌，每首红心都是**空心** —— 但这 4 首就在这个歌单里，
按定义必然是已收藏的。

### 根因（三层）

**第一层：`localSongs` 分支提前 return**

```dart
// playlist_page.dart:322
if (widget.localSongs != null) {
  setState(() { _songs = widget.localSongs!; ... });
  return;                    // ← 跳过 _fetchSongs()
}
```

红心初始化在 `_fetchSongs()` 末尾（`isDefaultFavorite` 时把全部 hash 喂给
`FavoritesProvider.addFavoriteIds`）。而「我喜欢」是本地歌单，
`favorites_page` 打开时传了 `localSongs` → **走这个分支 → 永远执行不到红心初始化**。

**第二层：`loadFavorites()` 会覆盖**

即使补了 `addFavoriteIds`，`FavoritesProvider.loadFavorites()` 第 31 行：

```dart
_favoriteIds = _favorites.map((s) => s.id).toSet();   // 整体覆盖，不是合并
```

它是异步的，若在本页之后完成，刚加进去的 id 会被清掉。

**第三层（根本）：两个数据源**

| 用途 | 数据源 |
| --- | --- |
| 歌曲列表（你看到的 4 首） | `LocalPlaylistRepository` |
| 红心状态 | `FavoritesRepository` → `_favoriteIds` |

两者**本来就不保证一致**。让收藏态依赖前者渲染后者，属于跨源耦合。

### 修法

发现 `SongListItem` 有个 `forceFavorited` 参数：

```dart
// song_list_item.dart:709
final isFavorited = forceFavorited
    ? true
    : (song.isOnline ? ... : ...);
```

**它从 v0.1.x 起就是死代码 —— 没有任何调用方传过。** 显然当初就是为这个场景设计的。

```dart
// playlist_page.dart
SongListItem(
  song: song,
  forceFavorited: widget.isDefaultFavorite,   // ← 新增
  ...
)
```

**同时保留** `_load` 里的 `addFavoriteIds`（数据层同步，供其他页面用）。视觉与数据双保险。

### 取消收藏会怎样

仍然正常：点红心 → `toggleFavorite` → 从「我喜欢」移除该曲 → 列表刷新，
那首歌直接消失。**不会出现「强制红了却已取消」的矛盾态。**

## v0.1.49

### 埋点全覆盖：48 → 100+ 处，事件名 36 → 55

目标是「任何用户操作、任何网络请求、任何决策，日志都能还原」。

### 新增统一埋点 API

之前 48 个埋点散在 18 个文件，每个手写 `XyEvent.log(...)`。要补几百处时会有三类问题：
事件名飘（`page.open` vs `pageOpen`）、字段名飘（`ms` vs `elapsed`）、忘判空。

`xy_event.dart` 新增收口方法：

```dart
XyEvent.pageOpen(page, from:)   / pageClose(page, ms:)
XyEvent.action(name, target:)
XyEvent.setting(key, from, to)
XyEvent.spanStart(name) / spanEnd(name, sw)
XyEvent.fail(name, error)
```

### 补齐的盲区（按重要性）

| # | 盲区 | 事件 | 之前 → 现在 |
| --- | --- | --- | --- |
| 1 | **治理层决策** | `gov.rank` / `gov.circuit` | 0 → 记录候选池排序、被剔除源、熔断开/关 |
| 2 | **卡顿判定输入** | `stall.check` | 只在触发时 debugPrint → 每 60s 采样记 advanced/headroom/decision |
| 3 | **写操作网络** | `net`(m=POST) / `net.fail` | `_post` **完全没有埋点** → 收藏/关注/建歌单/登录全程可见 |
| 4 | **登录流程** | `login.captcha` / `login.success` / `login.tab` | 0 → 发码成败、登录方式、切换 TAB |
| 5 | **上报链路** | `report.batch` / `diag.switch` | 0 → 每次上传的 KB/成败/错误类型、开关变更 |
| 6 | **搜索** | `search.begin` / `search.end` / `search.tab` | 0 → 词 hash（不记原文）、耗时、两源结果数、TAB 切换 |
| 7 | **设置变更** | `settings.change` ×12 | 0 → 12 个开关的 from/to |
| 8 | **音源池** | `source.pool` | 0 → 源总数/启用数/禁用 id |
| 9 | **播放入口** | `player.entry` | 0 → 单曲/整单、起点、在线数 |
| 10 | **页面生命周期** | `page.open` / `page.close` | 0 → `XyNavObserver` 一处覆盖所有路由 |
| 11 | **歌词** | `lyric.load` | 0 → LRU 命中 / 负缓存命中 / 持久化恢复 |
| 12 | **一起听 / 远程扫描** | `together.*` / `remote.scan` | 0 → 建房、加入、扫描 |

### 关键设计决定

**页面生命周期用 `NavigatorObserver` 而不是逐页加**：项目 60+ 模块页，逐页手写必然漏、
且 `dispose` 在路由动画后才跑（时长多几百毫秒）。Observer 在路由层触发，天然全覆盖。

**`stall.check` 采样而非全量**：判定每 5 秒跑一次，全记一小时 720 条。改为「位置过半阈值 +
每 60 秒一条」，正常播放一天约 10~20 条，但接近卡顿时数据密集 —— 正好是排查需要的。

**搜索词只记 hash**：FNV-1a 取 6 位十六进制，能区分不同词但反推不出原文（R-5）。

**上报埋点会自我累积**：`report.batch` 写进当前文件，下次上报带上。净效果是每次多一条，可接受。

### 覆盖结果

```
埋点调用点   48 → 100+
涉及文件     18 → 29
唯一事件名   36 → 55
```

## v0.1.48

### 修：歌单点击应该进详情页，不是直接播放

v0.1.47 把歌单做成「点一下整单开播」，**逻辑不对**：

| TAB | v0.1.47 行为 | 应该的行为 |
| --- | --- | --- |
| 专辑 | 进 `AlbumDetailPage` ✅ | 进详情页 |
| 歌手 | 进 `ArtistDetailPage` ✅ | 进详情页 |
| **歌单** | **直接播放全部** ❌ | 进详情页看列表 |

三个 TAB 的交互不一致，而且用户无法先浏览曲目再决定听什么。

**修法**：拉完曲目后构造 `Playlist` 对象，打开 `PlaylistPage`：

```dart
PlaylistPage(
  playlist: Playlist(id: ..., name: ..., songCount: songs.length, songs: songs),
  localSongs: songs,   // ← 传了就直接渲染，不走云端加载
)
```

**为什么复用 `PlaylistPage` 而不是新写一个页面**：它已经有曲目列表、播放全部、
单曲点击、收藏、多选等完整能力，且 `localSongs` 参数本来就是为「本地混合歌单」
设计的（T-093），语义正好匹配。

**仍然不写持久化数据** —— 与「导入歌单」（落盘成 `LocalPlaylistRepository`）区分开。

## v0.1.47

### 修：歌单页卡片点不动 + 歌手卡片显示「0 首歌曲 · 0 张专辑」

**歌单**：搜索「jay」能搜到 194 首、635 首的歌单，**但点击完全没反应** ——
`_SearchAlbumCard` 在歌单 TAB 里**根本没有传 `onTap`**。

现在点击会：

```
LinRuntime.getPlaylist(platform, id)  →  data['list'] 转 Song
                                     →  playPlaylist() 直接开播
                                     →  toast「已开始播放 N 首」
```

**不新建页面**：`PlaylistPage` 是本地歌单（有增删改），不是在线歌单详情。
**不写任何持久化数据**：点一下就能听整张歌单，与「导入歌单」区分开。

**歌手**：`searchArtists()` 只返回 id/name/avatar，不含曲目数与专辑数，
于是每条渲染成「0 首歌曲 · 0 张专辑」，看起来像数据缺失。

改为：两个计数都为 0 时不显示副标题（不引入 -1 哨兵值，调用方无需额外约定）。

### 三个 TAB 的最终状态

| TAB | 状态 |
| --- | --- |
| 歌曲 | 落雪（不变） |
| 专辑 | ✅ 酷狗 `searchAlbums` 真实搜索 → 可点进 `AlbumDetailPage` |
| 歌手 | ✅ 酷狗 `searchArtists` 真实搜索 → 可点进 `ArtistDetailPage` |
| 歌单 | ✅ 落雪 `songList.search` + **点击 `getPlaylist` 直接开播** |
| 歌词 | 复用歌曲结果（歌词必须进播放页看） |

## v0.1.46

### 修：专辑 / 歌手搜索是「摆设」——现在接真实接口

搜索「jay」时，专辑页显示：

```
叶惠美        1 首 · 落雪聚合
十一月的萧邦   3 首 · 落雪聚合
七里香        2 首 · 落雪聚合
```

**这些不是真实专辑，是从歌曲搜索结果里按 albumId 反推的碎片** —— 只有搜索命中的
那几首，点进去也看不到完整曲目。

### 根因

`_performSearchByType()` 这个方法**整个是空的**：

```dart
Future<void> _performSearchByType(String query, String type) async {
  if (query.trim().isEmpty) return;
  // [XY] 只做落雪源：不再调用酷狗搜索接口。
  // 类型页签切换时落雪结果已在内存，无需再请求。
}
```

v0.1.x「只做落雪源」时把酷狗搜索清掉了。而落雪 vendor **只暴露**
`musicUrl` / `lyric` / `pic` / `songList.search`，**没有 album.search /
artist.search** —— 于是这两个 TAB 只能拿歌曲结果聚合。

### 修法

按 CLAUDE.md §4「落雪接不上但酷狗有的 → 保持酷狗」（其中明确列出**歌手/专辑详情**）：

| TAB | 之前 | 现在 |
| --- | --- | --- |
| 歌曲 | 落雪 | 落雪（不变） |
| **专辑** | 歌曲结果聚合 | **`searchAlbums()` 真实搜索** → 可点进 `AlbumDetailPage` 拉完整曲目 |
| **歌手** | 歌曲结果聚合 | **`searchArtists()` 真实搜索** → 可点进 `ArtistDetailPage` |
| 歌单 | 落雪 `songList.search` | 落雪（本来就是真实结果） |
| 歌词 | 复用歌曲结果 | 不变（歌词必须进播放页看） |

**保留聚合作为降级**：真实接口返回空时仍显示聚合结果，不空屏。

### 「只做落雪源」的边界说明

那条约束指的是**歌曲播放链路**（取链、歌词、封面），不约束「找不到就别给」的
元数据检索。歌曲 TAB 仍然只有落雪结果；专辑/歌手 TAB 用酷狗元数据
（不带播放地址），点进详情页也走酷狗 —— 与首页发现页的处理方式一致。

## v0.1.45

### 新：卡顿换源的调试触发开关

卡顿换源依赖「播放速率 <50% + 缓冲余量不足」两个条件同时成立。**正常网络下几乎
不可能满足** —— 缓冲动辄 50+ 秒，而断网又会让播放器直接报错停止
（`platformPlaying == false`，整段逻辑跳过）。实测断网 55 秒都打不动它。

**所以这个机制长期无法验证。** 加一个调试开关：

```json
"stall": { "debugForceStallAfterMs": 12000 }
```

播放到 12 秒时**无条件触发一次** `_handleCdnStall()`，跳过速率/缓冲判定。

**能验证什么**：

| 验证点 | 怎么看 |
| --- | --- |
| 播放位置是否保留 | 换源后进度条不回退 |
| 新 URL 取链是否成功 | 日志 `recovery.begin` → 后续 `fetch.attempt` ok |
| 用户是否真的「无感」 | 声音有没有断、界面有没有跳 |

**默认 `0`（关闭），零副作用。** 每首歌只触发一次，换歌后重置。

新增埋点 `stall.debugFire`（`song` / `pos` / `threshold` / `buffered`）。

## v0.1.44

### 修：`stall.*` 配置项加了但没接线

v0.1.42 在 `RemoteConfig.defaults` 里声明了 `stall.minPositionSec` /
`stall.minBufferedHeadroomMs`，但 `player_provider` **仍然读硬编码常量**：

```dart
static const int _stallMinPositionSec = 45;
static const Duration _minBufferedHeadroomForStallWait = Duration(seconds: 10);
```

所以配置怎么改都不生效 —— 卡顿补位依旧无法触发的真正原因在这里，
**不是机制坏了，是阈值调不动**。

改为 getter：

```dart
static int get _stallMinPositionSec =>
    RemoteConfig.instance.getInt('stall.minPositionSec');
static Duration get _minBufferedHeadroomForStallWait =>
    RemoteConfig.instance.getDuration('stall.minBufferedHeadroomMs');
```

用 getter 而非 const 的理由：const 编译期定死，配置改不动；getter 每次读最新值，
**配置应用后无需重启**。

顺带把预取位置绑定到同一配置（`minPositionSec + 7`），避免只调起点不调预取导致
预取早于检测。

### 验证记录（v0.1.43 实测）

| 项 | 结果 |
| --- | --- |
| 冷启动自动弹面板 | ✅ 3 项变更全部正确显示 |
| 点「应用」生效 | ✅ 面板关闭、配置落盘 |
| 重启不再弹 | ✅ 已验证 |
| 卡顿补位触发 | ❌ 仍不触发（本版修复的正是这个） |

## v0.1.43

### 新：冷启动总是检查配置 + 手动检查按钮

v0.1.41 的配置检查只在「冷启动 + TTL 到期」时发生，而 TTL 是 6 小时 ——
改完服务端配置想验证只能等半天。

**两处补上**：

1. **冷启动总是检查**（和「冷启动查新版本」同一思路）
   - 节流从「6 小时 TTL」改为「5 分钟防抖」
   - 防抖是为连续重启（调试、崩溃恢复、切账号）—— 配置本身只有 500 字节
   - 超过 5 分钟就拉，拉到了有变更照常弹面板

2. **设置 → 关于 → 检查配置更新**（手动触发）
   - 点一下立刻 `load(force: true)`，不等防抖
   - 无变更提示「已是最新配置」
   - 有变更直接弹面板

```
检查配置更新
点击检查是否有新的运行参数              [刷新]
```

现在改配置的验证闭环是：

```
改服务端 config.json → 点「检查配置更新」→ 看面板 → 点「应用」→ 立即生效
```

## v0.1.42

### 修：Gitee 线路会先白跑一轮分段才降级单流

Gitee 的 Release 下载**忽略 Range 头** —— 实测 `-r 0-1048575` 直接返回完整 55.7MB
（不是 416，不是 206，是 200 全量）。

原来的流程是：

```
规划 4 段 → 并发请求 → 拿不到 206 → 抛 _RangeUnsupported
         → 删掉半成品 → 整包单流重下
```

**所以用户一旦选了 Gitee，就必然先浪费一轮分段请求和几秒。**

**修法**：给 `UpdateRoute` 加 `supportsRange` 能力标记，Gitee 标 `false`。
下载器在**规划分段之前**就判断：所有候选线路都不支持 Range → 直接走单流。

```dart
final canSegment = routes.any((r) => r.supportsRange);
final segments = canSegment ? _planSegments(totalBytes) : [(0, totalBytes - 1)];
```

混合模式（mirror）里 Gitee 已被排除（v0.1.40），所以这里只影响 Gitee 独立模式。

### 顺带：单流改用开区间 Range

单流原来发 `Range: bytes=0-58452437`（闭区间），改成标准的 `bytes=N-`（开区间）。
闭区间要求服务端知道文件总长才能校验边界；开区间语义就是「从这里到末尾」。
对 Gitee 这种忽略 Range 的线路无害，对支持 Range 的线路更规范。

### 日志查证：Gitee 从未被实际使用过

```
update.start: 7 次，全部 mode=direct routes=1（GitHub 直链）
update.segment: 28 段，全部 GitHub 直链，平均 3119 KB/s
```

**所以这个 Range 问题一直没暴露** —— 用户默认走 GitHub 直链（有代理时最快，
3 MB/s），从没切到 Gitee。另外这也印证 v0.1.25 的分段修复有效。

## v0.1.41

### 改：配置下发改为**用户确认后生效**

v0.1.35~v0.1.40 的配置是**静默应用**：拉到就覆盖。问题是 **App 的行为会莫名改变**
—— 下载突然变快/变慢、取链超时变了，用户无从知晓，出问题也无法把「改过什么」
和「App 表现」对上。

现在流程是：

```
拉取配置 → 比对当前生效值 → 有变更则暂存（不落盘）
         → 首帧后 1.5 秒弹「配置更新可用」面板
         → 用户点「应用」才真正生效；点「暂不更新」则保持原样
```

面板样子对齐版本更新对话框（`AndroidUpdateDialog`），列出每一项变更：

```
配置更新可用
有 3 项运行参数发生变化

更新内容
  下载并发数        2 → 4
  线路探测块大小    64KB → 256KB
  取链超时          8000 → 6000

更新只影响运行参数（网络超时、并发数等），不改界面、不加功能。
                          [暂不更新]  [应用]
```

**关键设计**：

| 场景 | 行为 |
| --- | --- |
| **首次安装**（本机无生效配置） | 静默应用，**不弹窗**（否则一装上就弹，用户不知道这是什么） |
| 有配置且无变更 | 静默刷新时间戳 |
| **有变更** | 弹面板等用户确认 |
| 用户选「暂不更新」 | 记住这份配置，**同一版本不再骚扰** |

### 新增两个可配置项（用于验证卡顿补位）

```json
"stall": { "minPositionSec": 45, "minBufferedHeadroomMs": 10000 }
```

v0.1.40 的压测结论是：正常网络下缓冲余量远大于 10 秒，卡顿换源几乎不可能触发
（断网 55 秒都没触发，因为断网会让播放器直接报错而不是变慢）。

把 `minPositionSec` 调成 8、`minBufferedHeadroomMs` 调成 2000，就能在正常网络下
触发该机制 —— **改配置即可，不用发版**。这也是配置下发能力的第一次实战用途。

## v0.1.40

### 修：设置页看不到 Gitee 下载线路

v0.1.37 把 Gitee 加进了 `kUpdateRoutes`，但设置页只有两项：
「GitHub 直链下载」「GitHub 镜像加速下载」—— **完全看不到 Gitee**。

**原因**：`UpdateRouteMode` 只有 `direct` / `mirror` 两个值，而 `_routesForMode` 用
`isDirect` 二分。Gitee 是 `RouteKind.template`（`isDirect == false`），于是被并进
`mirror` 与三个 gh 反代混排，UI 上自然没有它的位置。

**修法**：`UpdateRouteMode` 增加 `gitee`，线路表三选一：

| 选项 | 候选线路 |
| --- | --- |
| GitHub 直链下载 | `github` |
| **Gitee 国内直连下载**（新） | `gitee` |
| GitHub 镜像加速下载 | `gh-proxy` / `ghfast` / `ghproxy.net`（不再含 gitee） |

顺带把 `mirror` 里的 Gitee 排除掉 —— 它有了独立选项后混在镜像里，会让
「镜像加速」的行为随 Gitee 可用性漂移，不好排查。

### 压测结论：卡顿换源机制无法用「断网」验证

实测两次（设备已装 0.1.40，播放位置越过 45 秒阈值）：

| 断网时长 | 缓冲余量 | 结果 |
| --- | --- | --- |
| 8 秒 | 53 秒 | 未触发 |
| 55 秒 | 20 秒 → 0 | **仍未触发** |

**根因**：看门狗前置条件是 `platformPlaying == true`，而断网会让播放器
**直接报错停止**，整段逻辑被跳过。

```dart
if (platformPlaying &&              // ← 停播即跳过
    watchdogPos.inSeconds >= 45 &&
    !_insideRateCheckGrace()) {
  // advanced < elapsed*0.5 且 bufferedHeadroom <= 10s → refreshSource
}
```

**结论**：「无感补上」针对的是 **CDN 限速**（仍在播但变慢），不是断网。
用 adb 关网络制造的是断网，触发路径不同 —— 这不是功能缺陷，是测试手段不对。

后续可用 v0.1.35 的远程配置把 `_stallMinPositionSec` 调低来验证（不走发版）。

## v0.1.39

### 新：候选池抢答埋点（`lin.dispatch`）

此前 `LuolinSourceService.resolve()` **内部完全没有埋点** —— 日志里只能看到赢家
（`fetch.attempt` 的 `src`），看不到「有几个源在抢、谁输了、慢多少」。
所以「候选池是否真的并发工作」这件事**一直无法验证**。

现在每次真实播放的取链都会记一条：

```json
{"evt":"lin.dispatch","song":"0344894D","plat":"kg","q":"flac24bit",
 "raced":3,"winner":"builtin:xinghai","lost":2,"ms":808,"failLog":2}
```

| 字段 | 含义 |
| --- | --- |
| `raced` | 参与抢答的源数量 |
| `winner` | 胜出源（超时时为空） |
| `lost` | 落败源数量 |
| `failLog` | 失败尝试条数（输掉的原因数量） |
| `timeout` | 预算耗尽仍无源成功 |

有了 `raced` 和 `lost` 就能直接回答：**候选池里到底几个源在并发、命中率如何**。

### 查证：播放中卡顿换源从未触发

| 机制 | 代码位置 | 日志触发次数 |
| --- | --- | --- |
| 取链时多源并发抢答 | `LuolinSourceService.resolve` | 61 次（`source.resolve.*`） |
| **播放中卡顿换源** | `player_provider._handleCdnStall` | **0 次** |
| 卡顿降音质续播 | `player_provider._downgradeOnStall` | **0 次** |

触发条件（`_stallMinPositionSec = 45`）：**播放位置 ≥45 秒 + 速率归零 + 缓冲不足**
三个条件同时成立。日常切歌频繁，很少单曲播过 45 秒还卡住 —— **机制在，没机会表现**。

**这不等于它工作正常，只是尚未被验证。**

### 查证：35 次 `no_url` 的分布

| 时间 | 次数 |
| --- | --- |
| 12-12 17:00 | 2 |
| 12-13 12:00 | 1 |
| **12-13 14:00** | **32** |

`elapsedMs` 多为 **8002ms**（等满预算）—— 源真的超时，不是快速拒绝。
集中在 14:00，与同期 568 次重试风暴是**同一次源故障**。
失败详情已由 v0.1.38 的 `fetch.attempt.fail/detail` 记录，下次日志可直接定位。

## v0.1.38

### 修：源全不可用时，音质降级链空跑四遍（单曲重试 568 次）

日志里抓到一次极端案例：`song=0344894D` 累计 **568 次**取链尝试，**566 次失败**。

```
14:04:34  req=flac24bit  ms=0  src=空   ┐
14:04:34  req=flac       ms=0  src=空   │ 同一瞬间，源为空、耗时 0ms
14:04:34  req=128k       ms=0  src=空   │ 四档全部白跑
14:04:34  req=320k       ms=0  src=空   ┘
```

**根因**：`LuolinSourceService.resolve()` 有三条**立即返回**路径（源已关闭 / 无源支持 /
全部熔断），都返回 `scriptId=''` + `elapsedMs=0`，上层看不出「换音质档没用」。
于是降级链（flac24bit→flac→320k→128k）在**一个源都没有**的情况下空跑四遍；
叠加调用方重试，单曲炸到 568 次。

**全局影响**：797 次 attempt 中 **688 次（86.3%）是 `src=空 + ms=0` 的立即失败**，
672 次耗时 0ms。6 首歌占了 656 次（82.3%）。

**修法**：
1. `LinResolveResult.sourceLevelFailure` —— `无源 + 耗时<100ms` 判定为「源层面失败」，
   与音质档无关（零风险推导 getter，不改任何现有构造点）
2. 命中后**立即 break 整条降级链**，并发一条 `fetch.abort{reason:'source_unavailable'}`
3. `fetch.attempt` 补 `fail` / `detail` / `srcLevel` 字段 —— 此前只有 `ok=false`，
   分不清「源报错」「全部熔断」「无源支持」，三者修复方向完全不同

### 查证：`builtin:xinglan` 几乎不用不是故障

| 源 / 平台 | 成功次数 |
| --- | --- |
| `builtin:xinghai` / kg | 85 |
| `builtin:fish` / kg | 19 |
| `builtin:fish` / kw | 4 |
| `builtin:xinglan` / **tx** | **1** |

98.7% 流量在 `kg` 平台，而 `xinglan` 只在 `tx` 出现过一次 —— 它没有注册 kg 能力
（`candidatesFor` 要求该平台 `actions` 含 `musicUrl`）。属于正常分工，不需要处理。

## v0.1.37

### 新：Gitee 国内分发接入更新通道

更新线路增加一条 **Gitee（国内）**，不依赖代理、不受 GitHub 域名影响：

```
① GitHub 直链
② Gitee（国内）  https://gitee.com/zymaicode/XingYuanMusic/releases/download/{tag}/{file}
③ 镜像 gh-proxy.com / ghfast.top / ghproxy.net
```

**同时补了更新检查的兜底**：原来两条链都依赖 GitHub 域（`api.github.com`、
`github.com` 的 302、各类镜像），国内移动网络下这几条可能同时不可用 —— 那时用户
看到「检查更新失败」，而 Gitee 上明明有同一版。

现在 `fetchLatest` 的顺序是：
```
GitHub API → gh-proxy API → 302 Location → **Gitee API**
```

Gitee 返回后会重新拼成 **GitHub 格式的虚拟 assetUrl**，这样所有线路都能用同一套
`{tag}`/`{file}` 解析逻辑 —— `gitee` 线路解析出真实 Gitee 地址，其它线路失败只降权。

### 实测数据（55.7MB 全量下载）

| 平台 | 状态 | 速度 | 用时 |
| --- | --- | --- | --- |
| Gitee（匿名） | 200 | **1,892 KB/s** | 30.2s |
| GitHub | 200 | 6,729 KB/s | 8.5s |

注：GitHub 那个数字走代理测的，不代表国内直连；Gitee 是匿名直连。

### 配套工具

- `release-both.ps1`（项目根）：一次发版同时铺 GitHub + Gitee
- `gitee-release.ps1`（`Server/deploy/gitee/`）：对齐 `gh release` 的 Gitee 封装

### 踩坑记录

1. **新仓库默认私有** —— `POST /user/repos` 传 `private=false` 仍建成私有，
   匿名下载 403。需额外 `PATCH /repos/{owner}/{repo}` 明确改公开。
2. **空仓库不能建 Release** —— 返回 400（tag 无处可指）。
   先 `POST /contents/README.md` 产生首个 commit + master 分支。

## v0.1.36

### 新：远程配置 + 音源镜像的埋点

上一版加了「远程配置」和「自建音源镜像」，但看不到实际运行效果。这版补上：

| 事件 | 字段 | 回答什么问题 |
| --- | --- | --- |
| `config.load` | `ok` / `ms` / `cached` / `changed` / `keys` | 配置拉到了吗？改的键生效了吗？ |
| `source.update` | `name` / `ok` / `from` / `chars` / `ms` | **每个源来自自建还是 GitHub？各花多久？** |
| `source.refresh` | `total` / `updated` / `fromSelf` / `ms` | 一轮更新里自建镜像命中率多少？ |
| `source.update.xy` | `name` / `ok` / `from` / `ms` | 另一个更新器（`XySourceUpdater`）的实际表现，用于对比两套实现 |

有了 `from` 字段就能直接算「自建镜像 vs GitHub 链」的成功率和耗时差，不用猜。

## v0.1.35

### 新：**远程配置下发** —— 改参数不用发版

以前调一个数字（下载并发、探测超时、取链预算）要走完整发版流程：
改代码 → 构建 3 分钟 → CI 12 分钟 → 用户手动更新。**改一个数字半小时。**

现在这些参数从服务器拉，改完 6 小时内对所有设备生效：

```json
https://chuanyunyunzang.art/xy-sources/config.json
{
  "download": { "segmentCount": 4, "maxConcurrentSegments": 4,
                "probeBytes": 262144, "probeTimeoutMs": 8000 },
  "fetch":    { "searchBudgetMs": 6000, "sourceBudgetMs": 8000 },
  "import":   { "timeoutMs": 20000 }
}
```

**安全设计**：默认值写死在代码里（`RemoteConfig.defaults`），网络失败 / 配置缺失 /
解析异常全部回退默认值；只接受已在 `defaults` 声明过的键，配置里塞未知项会被忽略。

已接入的可调参数：

| 模块 | 参数 | 默认 | 服务端当前 |
| --- | --- | --- | --- |
| 下载 | `segmentCount` | 4 | 4 |
| 下载 | `maxConcurrentSegments` | 2 | **4** |
| 下载 | `probeBytes` | 64KB | **256KB** |
| 下载 | `probeTimeoutMs` | 12000 | **8000** |
| 取链 | `searchBudgetMs` | 6000 | 6000 |
| 取链 | `sourceBudgetMs` | 8000 | 8000 |
| 取链 | `searchLimit` | 20 | 20 |
| 导入 | `timeoutMs` | 20000 | 20000 |

### 新：自建音源镜像（GitHub 保留兜底）

音源脚本现在**优先从自建服务器拉**，失败才回退 GitHub 链：

```
① https://chuanyunyunzang.art/xy-sources/<name>.js     ← 自建（快、可控）
② https://gh-proxy.com/...                              ← 镜像                
③ https://ghfast.top/...                                ← 镜像                
④ https://ghproxy.net/...                               ← 镜像                
⑤ https://raw.githubusercontent.com/...                 ← 直连（最终兜底）     
```

**服务器侧**：
- `/opt/xy-sources/live/` 每 6 小时从上游同步（systemd timer）
- `/opt/xy-sources/mirror/` 永久镜像一份（上游停更也不怕）
- `/opt/xy-sources/locked.txt` 里列出的源跳过更新（保留你手改的版本）
- `/opt/xy-sources/manifest.json` 记录每个源的 sha256 / bytes / locked 状态

**两个更新器都改了**（`LinSourceUpdater` 实际生效、`XySourceUpdater` 自检页用），
都指向同一个自建目录，避免「改了一个另一个还是老样子」。

## v0.1.34

### 新：音质「自动（最高可用）」档，并作为默认

**问题**：默认音质是「标准」（128k），而取链的降级链是从请求档往下试：

```dart
const chain = ['flac24bit', 'flac', '320k', '128k'];
qualityFallback('128k')  // → ['128k']   ← 只剩一档，等于降级链被砍掉
```

所以「请求能拿到的最高音质」这个机制其实一直存在，只是**默认档位把它废掉了**。
想听好音质必须手动切到 Hi-Res，而且音质按网络分两套存（WiFi / 移动），
换网络后又打回 128k —— 这就是「每次都要手动切换」的原因。

现在新增 **「自动」** 档（默认值）：从 `flac24bit` 起请求，源给不了自动降级。
设置页音质按钮组与播放页音质弹窗都加了这一档。

### 修：冷启动装载两遍，预热白做

真机日志每次冷启动都有两条 `fetch.ready`：

```
13:23:58  ms=0      sources=3    ← 启动预热那次
13:24:17  ms=20902  sources=6    ← 用户点播放又装了一遍
```

`_ready` 要等装载完成才置 true，所以预热开始装（20 秒）后，用户点播放时
`_ready` 仍是 false → **又启动一次完整装载**，两次并行。
现在缓存装载中的 Future，后来者 await 同一个。

### 真机验证结果（本轮日志 4055 事件）

**音质机制已查清**：

| 用户选择 | 实际请求 | 实际拿到 | 源 |
| --- | --- | --- | --- |
| 标准 | `128k` | `128k` | `builtin:fish` |
| 高品质 | `320k` | `320k` | 缓存 |
| 无损 | `flac` | `flac` | `builtin:xinghai` |
| Hi-Res | `flac24bit` | **`flac`** | `builtin:xinghai` |

结论：**落雪源最高到无损（flac），Hi-Res（flac24bit）当前源不提供**。
这不是 bug，是音源能力边界 —— 但降级链正确工作，如实返回 `got=flac`、`downgraded=true`。

**取链黑洞已改善**：冷启动头两次仍是 21 秒（撞上装载），之后全部 1 秒内。
本版修并发重复装载后，冷启动应该只装一次。

**首屏慢的元凶**：`/top/album`（新歌速递）单接口占用 5 秒，占首屏 8.8 秒的大半。

## v0.1.33

### 修：选 Hi-Res / 蝰蛇母带，实际请求的是 128k（违反红线 R-1）

`AudioQuality` 枚举的 value 与 `mapQuality` 的判断对不上：

| 用户选择 | 传入 value | 原 mapQuality 结果 |
| --- | --- | --- |
| 标准音质 | `128` | `128k` ✓ |
| 高音质 | `320` | `320k` ✓ |
| 无损音质 | `flac` | `flac` ✓ |
| **Hi-Res** | `high` | **`128k` ✗** |
| **蝰蛇母带** | `viper_tape` | **`128k` ✗** |

`mapQuality` 只认 `24bit`/`hires`/`flac`/`sq`/`320`，而这两个值的字符串里一个都不含，
全部掉进 `return '128k'` 兜底。**界面显示 Hi-Res，耳朵听到 128k。**

现在按枚举 value 精确匹配：`high` / `viper_tape` → `flac24bit`（落雪最高档）。

### 修：音质胶囊显示「128k」而不是「标准音质」

落雪返回的音质码是 `128k`/`320k`/`flac24bit`，而 `KugouQuality.labelOf` 的映射表
key 是酷狗码 `128`/`320`/`flac`/`high` —— 匹配不上就 `?? quality` 原样返回。
现在 `labelOf` 兼容落雪码。

### 新埋点：音质三档一次记全

`fetch.attempt` 增加三个字段，直接回答「源到底支持到哪一档」：

```json
{"evt":"fetch.attempt", "set":"high", "req":"flac24bit", "got":"320k", "downgraded":true}
```

| 字段 | 含义 |
| --- | --- |
| `set` | 用户设置（128/320/flac/high/viper_tape） |
| `req` | 本次请求的落雪码（降级链中的某一档） |
| `got` | 源**实际**返回的落雪码（可能低于 req） |
| `downgraded` | 源给的比要的低 → 该源不支持这一档 |

另外 `quality.set` 记录用户切换音质的动作（原值/新值/映射后的落雪码/是否 WiFi）。

### 关于「落雪是不是都只有最低音质」

不是。落雪支持四档：`flac24bit` → `flac` → `320k` → `128k`（见 `qualityFallback` 的降级链）。
真机日志里 73 次取链全是 `q=128k` 且 `degraded=false`，说明**请求本身就是 128k** ——
原因正是上面那个映射 bug（或用户设置就是标准音质）。下版日志能给出每个源的实际能力。

## v0.1.32

本轮把 3621 条日志（66 文件 / 2 台设备）**全部维度分析完**，一次性修掉剩下的三个问题。

### 修：导入 376 首白等 46 秒

```
import.probe  n=376  hit=367  ms=46241
```

`probeKugou` 为每首歌调一次酷狗 `/search` 判断「有无同源」，但结果**只影响 `sourceTag`**
（null=酷狗成员 / lin:=落雪成员），而播放时治理层会自己选源，跟这个标记无关。
46 秒换来的信息对播放毫无影响，还顺带打出 376 次 `/search`（占全部 `/search` 的 42%）。

现在直接标为落雪成员，导入 376 首从 **46 秒降到约 2 秒**。

### 修：`/search` 关键词摘要永远为空（0/903）

酷狗搜索的参数名是 `keywords`（复数），我写的取的是 `keyword`（单数）。
903 次请求一条摘要都没记到 —— 埋点白加。已修正。

### 修：首屏埋点加错文件（`home.load` 0 条）

首页是 `discover_page`，不是 `home_page`。后者是「我的」页的加载函数，
所以 v0.1.27 加的埋点一条都没触发。

现在改为 `discover.load`，并带**逐区块耗时**（`homeDiscoverMs` / `newSongsMs` /
`newAlbumsMs` …），能直接定位是哪个接口拖慢首屏。

### 本轮完整分析结论

| 项 | 数据 | 结论 |
| --- | --- | --- |
| 下载 | 58MB / 9.5s = **6 MB/s**，无降级 ×3 次 | ✅ v0.1.25 生效 |
| QQ音乐导入 | `raw=376` → `hit=367` → 本地 376 首 | ✅ v0.1.30 生效 |
| 歌单一致性 | `listCount=376 / songsInMemory=376` | ✅ v0.1.28 生效 |
| `/search` 903 次 | 15点导入478 + 23点导入376 + 日常49 | 全是导入探测（本次修） |
| 取链端到端 | 21–47s（单次仅 0.6–1.2s） | ✅ v0.1.31 预热修复 |
| 源超时 | 8001ms + 7999ms + 0ms | ✅ v0.1.31 止损修复 |
| 播放序列 | `load.begin` 39 / `load.end` 41，未完成 **0** | ✅ 健康 |
| 资源快照 | `audioPlayers:1, providerSubscriptions:7` 稳定 | ✅ 无泄漏 |
| 网络失败 | **0 / 2324** | ✅ 健康 |
| `error` 事件 | **0 条** | ✅ 健康 |
| 首屏 `/home/discover` | 平均 2068ms，最大 9117ms | ⏳ 接口本身慢，待分区块加载 |

## v0.1.31

### 修：取链端到端 21–47 秒（单次取链只要 0.6–1.2 秒）

真机日志实证差额全在 `XyPlaybackBridge.ensureReady()` —— 9 个 JS 源经 WebView
分批装载（batchSize=2）。7 次黑洞分布在 7 个不同时间点，正好对应 7 次冷启动。
原来这步发生在**用户点播放的那一刻**，所以第一首歌要干等二三十秒。

- **启动预热**：App 启动 3 秒后在后台装载音源，用户浏览首页的时间足够装完，
  点播放时已经是就绪状态。失败不影响功能，`ensureReady()` 会在真正需要时再试。
- 新增 `fetch.ready` 埋点（装载耗时 + 源数量），下次能确认预热是否生效。

### 修：源超时后仍硬等剩余音质档

质量降级链（320k→128k）尝试的是**同一个源**。日志里出现过同一首歌连等
`8001ms + 7999ms + 0ms` —— 前两档白等 16 秒。现在首档超时即跳过剩余档，
并记 `fetch.abort` 事件。

### 本轮日志分析的完整结论

| 项 | 数据 | 判断 |
| --- | --- | --- |
| **下载速度** | 58MB / 9.5 秒 = **6 MB/s**，无降级 | ✅ v0.1.25 修复完全奏效 |
| **QQ 音乐导入** | `raw=376` → `hit=367` → 本地歌单 376 首 | ✅ v0.1.30 修复生效 |
| 歌单一致性 | `listCount=376 / songsInMemory=376` | ✅ v0.1.28 修复生效 |
| 取链端到端 | 21–47 秒（本次修） | 🔧 |
| 导入探测 | 376 首耗时 46 秒 | ⏳ 待优化（可提到 8 路并发） |
| 首屏 `/home/discover` | 平均 2068ms，最大 9117ms | ⏳ 接口本身慢 |
| `/search` 903 次 | 探测 376 首造成 | 随探测优化而下降 |
| 网络失败 | **0** | 健康 |

## v0.1.30

- 修：**导入歌单后星缘列表里没有**（真因：导到酷狗账号去了）。

  导入页有三个方式，前两个调的是**酷狗自己的云端导入**：

  | 方式 | 原来调用的接口 | 结果去了哪 |
  | --- | --- | --- |
  | ① 链接导入 | `_api.importPlaylistByUrl(url)` | **酷狗账号** |
  | ② 截图导入 | `_api.importPlaylistByImages(...)` | **酷狗账号** |
  | ③ 智能导入 | 落雪解析 + `LocalPlaylistRepository` | 星缘本地 ✓ |

  用①或②会看到「导入成功」，但歌单进了酷狗云，星缘只读本地 —— 所以找不到。
  这违反 v0.1.19 定的双向切断口径。

  现在 ① 改走和 ③ 同一条链路：落雪 `songList` 解析 → 探测音源 →
  `LocalPlaylistRepository.create()` + `addSong()`，全在本地，不需要登录酷狗。
  ② 暂停使用并给出明确提示（代码保留未删，等做到「截图识别后本地建歌单」再开放）。

## v0.1.29

- 修：**导入第三方歌单显示成功、但列表里没有**。

  日志里完全没有 `playlist.create` 事件，说明导入逻辑根本没执行。追下来是三处串在一起：
  ```
  ① 解析：落雪返回 data['list'] 为空，但 data['info'] 有歌单名 → 判定「解析成功」
  ② 探测：songs 为空 → candidates 为空
  ③ 导入：if (_importCandidates.isEmpty) return;   ← 静默返回，用户零反馈
  ```
  现在：解析到 0 首直接判失败并给出原因；导入按钮在候选为空时明确提示，
  不再让用户以为成功了。

- 修：**歌单导入探测卡 48 秒**。

  `probeKugou` 原来是逐首 `await search` + `Future.delayed(150ms)`：
  50 首至少 7.5 秒纯等待。日志实证一次导入让播放请求 `totalMs` 涨到 **48230ms**。
  改成 4 路限流并发，50 首约 4~5 秒。

  顺带解开一个悬案：`/search` 高频调用的来源就是这里 —— 每探测一首歌发一次酷狗搜索。

- 新埋点：`import.parse`（记录落雪返回的 `data` keys、`list` 长度、有无 info）、
  `import.probe`（探测数量/命中数/耗时）、`import.empty`（空歌单导入尝试）。

  下次再导入失败，日志能直接回答「是落雪返回了空 list，还是字段名变成 songs 了」。

## v0.1.28

- 修：**歌单显示 N 首、点进去「暂无歌曲」**（v0.1.27 没修对，这次是真正的根因）。

  埋点证明数据是通的：`playlist.open` 记到 `listCount=3, songsInMemory=3`，
  说明 3 首歌确实传进了详情页。问题在**渲染层**：

  ```dart
  // 页面首次 build 时 _songs 还是空 → _displaySongs 算出空列表并缓存
  // 之后 localSongs 赋了 3 条，但缓存没失效 → UI 一直读旧的空列表
  setState(() {
    _songs = widget.localSongs!;
    _isLoading = false;
    _error = null;
    // 缺了 _invalidateDisplaySongs()
  });
  ```

  已给 `localSongs` 分支和 `_loadCachedSongs` 分支补上失效调用。
  现在文件里全部 4 处 `_songs =` 赋值（169 / 325 / 358 / 1333）都紧跟失效。

## v0.1.27

### 修

- **「我喜欢」显示 N 首、点进去 N-1 首**。

  日志实证（`playlist.open` 事件）：
  ```
  listCount=1, songsInMemory=0    ← 显示 1 首、点进去 0 首
  listCount=2, songsInMemory=1
  listCount=3, songsInMemory=2
  ```
  列表页的数量来自 `FavoritesRepository`（读盘），详情页原来读 `FavoritesProvider.favorites`（内存），
  两者差一条。现在详情页也用磁盘真值，两边必然一致。

### 埋点（一次性铺开，不等出问题再补）

- **更新下载全链路**：`update.start` / `update.probe` / `update.segment` / `update.segmentFail` /
  `update.degrade` / `update.done`。每条都带**吞吐 KB/s** —— 这是判断线路快慢的唯一硬指标。
  降级单流会单独记 `update.degrade`，下次你测代理就能确认是不是触发了。

- **歌单 CRUD**：`playlist.create` / `rename` / `delete` / `remove` / `add` / `open`。
  `add` 与 `open` 都记数量，两者对比即可发现「数量与内容不一致」。

- **首屏加载**：`home.load`，带**分项耗时**（`playlistMs` / `rankMs` / `dailyMs`）——
  能直接看出是哪个接口拖慢首屏，而不是只知道「首屏慢」。

- **搜索缓存**：`search.cache`（命中与否 + 条数）。

- **网络**：搜索类接口额外记关键词摘要（`长度:hash前6位`，**不记原文**，符合 R-5），
  用于区分「同一个词被反复搜」和「不同词各搜一次」。

### 构建提速

- `org.gradle.parallel` / `caching` / `configureondemand` 打开。
  实测 Gradle 任务 **245.5s → 185.9s（快 24%）**。
  之前 16 核机器上 Gradle 是单线程跑的。

- Kotlin 增量编译**保持关闭**：实测在 Windows + 含空格路径下会失败
  （`AssertionError: Could not close incremental caches`），清缓存重试仍失败，属已知文件锁问题。

## v0.1.26

- 修：**歌单显示数量、点进去却是空的**。

  原因：`FavoriteListsCache` 缓存的是**酷狗云端歌单**（id 是酷狗 listid）。
  本地模式下如果本地列表慢一步或加载失败，界面会停在缓存上 —— 数量是真的（云端快照），
  点进去 `isLocalId` 为 false → 走云端加载 → 被 API 门拦断 → 空列表。
  现在本地模式不再加载云端歌单缓存。

- 修：**私人 FM 一分钟打 50 次 `/album/detail`**。

  `kugou_provider._fillPersonalFmAlbumNames` 的注释写着「限制并发数避免请求过多」，
  代码却是 `Future.wait(全部)` —— 全量并发。FM 列表里每首没有专辑名的歌都会发起一个请求。
  现在按 3 个一批串行推进。

- 新：歌单操作埋点（`playlist.add` / `playlist.open`），记录 listid、歌曲数、
  列表显示数量 vs 内存实际数量，便于定位「数量与内容不一致」。

## v0.1.25

- 新：**更新下载线路改成自己选**（设置 → 关于 → 帮助）。

  · **GitHub 直链下载** —— 开了代理时选它最快
  · **GitHub 镜像加速下载** —— 没开代理时选它最快

  之前是「智能分流」（开局测速 + 实时择优），实测开局探测严重低估速度
  （探测 15KB/s，实测 856KB/s，差 57 倍），初始评分不可信，经常选到慢线路。
  你比自己清楚有没有开代理，让你选比我们猜准。

  智能分流的代码**保留未删**（`kSmartRouteSelection`），改回 `true` 即恢复。

- 修：**分段下载的 Range 校验**（这可能是「开了代理还是慢」的真凶）。

  之前 `validateStatus` 接受 200~299，于是当代理或镜像**忽略 Range** 直接返回
  整个文件时，每段都会把 55MB 全下下来 → 长度校验失败 → 重试 → 再下 55MB。
  4 段 × 5 次重试 = 最多 1.1GB 流量。

  现在严格只认 206；拿到非 206 就判定该线路不支持分段，**自动降级为单流**
  （一个请求下完整包），不再反复重下。

## v0.1.24

- 新：**诊断日志自动上报**。App 运行时的结构化事件会攒够 64KB 后 gzip 上报到开发服务器，
  用于定位问题与分析各模块实际运行情况。WiFi 与移动网络都会传（数据量很小）。

  设置 → 关于 → 「上报诊断日志」（开关，默认开）+「立即上报诊断日志」（手动触发，显示上次结果）。

- 新：**结构化事件层**（JSONL）。与原来的文本日志并行，一条一行，可直接用 jq 聚合：
  ```
  {"ts":...,"evt":"net","path":"/top/album","status":200,"ms":419,"ok":true}
  {"ts":...,"evt":"fetch.attempt","song":"7f3a2c91","src":"xinghai","plat":"kg","q":"320k","ms":1830,"ok":true}
  {"ts":...,"evt":"player","event":"engine.ready","outcome":"initialized"}
  ```

- 埋点覆盖：
  · **网络**：所有酷狗 API 请求（路径模板、状态码、耗时、成败）
  · **取链**：每次尝试的源/平台/音质/耗时/成败/是否降级
  · **播放**：全部播放事件（复用已有的 `_logPlaybackEvent` 收口，一处接线全覆盖）
  · **错误**：所有 `DiagnosticLogger.error` 自动转结构化事件（覆盖被 catch 吞掉的异常）

- 技术说明：上报用 `responseType: ResponseType.bytes`。之前漏设导致 Dio 按 JSON 解析响应、
  把 Map 强转 `List<int>` 崩掉，表现是「上报失败: DioException [unknown]: null」——
  这个报错信息本身也是坑，现在会把 `type` / `inner` / `uri` 全打出来。

## v0.1.23

- 新：**歌单删歌、歌单改名、一起听选歌**全部改到本地**。

  · 歌单内多选删除 → 直接删本地库（保留原有的撤销窗口与乐观更新）
  · 歌单改名 / 改简介 → 本地；本地歌单没有标签/封面/隐私位，这些字段忽略
  · 一起听的「我的歌单」标签页 → 列本地歌单；「我喜欢」标签页 → 用本机收藏

- 至此，歌单相关的读、写、增、删、改全部在本地完成，一条酷狗歌单接口都不再调用。

## v0.1.22

- 新：**把上一版置空后失效的功能，在本地重新实现**。

  上一版把酷狗侧的写接口全断了，代价是这几个动作点了没反应。它们本身是星缘的功能，
  不该因为「不写酷狗」就消失 —— 现在改成写本机：

  · **往歌单加歌**：「添加到歌单」对话框列出本地歌单，选中即落本地库（自动去重）
  · **关注歌手**：新增本地关注表，按账号隔离（换账号各看各的）
  · **收藏专辑**：新增本地收藏表，同样按账号隔离

- 说明：「我喜欢」不在「添加到歌单」列表里 —— 收藏走红心机制，不走歌单。

## v0.1.21

- 修：**播放历史和听歌事件一直在往酷狗上传**。

  `uploadPlayHistory`（听了什么歌、什么时间）、`reportListenEvent`（真实播放时长）、
  `reportPersonalFmAction`（FM 行为）三个上报接口默认开着 —— 一登录就往外发。
  这违反项目红线 R-5「不外泄用户数据」。现在全部置空。

- 改：**所有「写用户酷狗数据」的接口置空**（不删代码，将来可复用）：
  改歌单排序、改歌单信息、改/上传歌单封面、收藏专辑、关注/取关歌手、
  改酷狗昵称/头像/偏好。

  累计已置空 21 个接口；全部「置空而非删除」，改 `kKugouCloudPlaylistSync = true` 即恢复。
  被拦下会打 `[XY] 已阻断酷狗云端歌单访问: <接口名>`。

- 保留不动：云盘、评论、一起听、已购、视频收藏 —— 这些功能本身就基于酷狗能力。

## v0.1.20

- 修：**「我喜欢」歌单回来了**。上一版切断云端后，点红心能收藏但找不到入口看。

  现在「我喜欢」是**虚拟歌单**：列表顶部永远有它，曲目数实时跟随收藏，
  点进去直接显示所有红心歌（走本地，零网络）。

  为什么不把红心同时写进本地歌单：那会变成两处存同一批歌，删一边另一边不动，早晚不一致。
  现在收藏的唯一真值是 `FavoritesRepository`（按账号隔离），「我喜欢」只是它的入口。

## v0.1.19

- 改：**与酷狗云端歌单彻底双向不通**（这是之前没做到位的地方）。

  酷狗只用来解决「你是谁」——登录渠道借它的，除此之外星缘与它无关：
  不读你的云端歌单、不读你的「我喜欢」、不往里写任何东西。

  五个接口在客户端层直接拦断（请求根本不发出去）：
  `getUserPlaylist`（我的歌单列表）、`createPlaylist`（新建/收藏歌单）、
  `deletePlaylist`（删除/取消收藏）、`addPlaylistTracks`（加歌，含收藏单曲）、
  `deletePlaylistTracks`（删歌，含取消收藏）。

  被拦下会打 `[XY] 已阻断酷狗云端歌单访问: <方法名>`。

- 改：**取消首次登录时的云端歌单导入**（v0.1.18 的导入已关）。
  星缘的歌单从零开始，只会装你自己在星缘里建的。

- 待办：往本地歌单**加歌/删歌**还没接上（现在会被拦断，表现为加歌不生效）。
  这是下一步。

## v0.1.18

- 新：**歌单系统切到本地**。星缘的歌单从此只存在你自己的设备里，
  不再读写酷狗云端的 `/user/playlist`。

  升级时会把酷狗云端现有的歌单**只读复制一份**到本地（每个账号只做一次）：
  全程只调读取接口，不写、不删、不改酷狗那边 —— 万一哪里不对，酷狗还是原样。

- 改：「我的歌单」列表、新建歌单、歌单详情读的都是本地数据。
  新建的歌单 id 形如 `local:<微秒>`，与酷狗云歌单互不相干。

- 待办：**往本地歌单里加歌/删歌**还没切（现在点加歌会尝试调酷狗接口并失败）。
  这一步涉及「选歌 → 落库 → 去重」三处，单独一版做，避免半成品更难用。

## v0.1.17

- 修：**登录后自动把酷狗云端「我喜欢」整表拉进星缘**的问题。

  这是 md3Music 上游的固有行为（它是酷狗概念版外壳，收藏本来就挂在酷狗云上），
  不是 v0.1.16 引入的 —— 但确实违背「星缘不与酷狗歌单共通」的口径，必须切。

  现在：星缘的收藏只包含**你在星缘里点过的**，酷狗那边的红心不会流进来。
  「原子随身听收藏树」「一起听选歌器」的云端整表同样返回空，退化成 App 内红心。

  开关集中在 `lib/core/config/xy_cloud_playlist_policy.dart`（`kKugouCloudPlaylistSync`），
  改回 `true` 即恢复上游行为。被拦下的调用会打 `[XY] 已阻断酷狗云端歌单访问: ...`。

- 待办：**歌单列表**目前仍走酷狗 `/user/playlist`（新建/改名/加歌都写酷狗云）。
  切换成本地 `LocalPlaylistRepository` 需要先把现有云端歌单导入本地一次，
  否则用户会看到「歌单全没了」—— 这一步单独做，见下一版。

## v0.1.16

- 新：**账号正式启用**。用酷狗账号作为星缘的账号（手机验证码 / 酷狗扫码 / 微信 / QQ 都能登），
  **不读取你酷狗账号里的任何歌单** —— 星缘的歌单始终是我们自己的。

  登录后：歌单与收藏跟着账号走，换账号看到的是各自的；换设备登录也能找回来。
  不登录：照常听歌、搜索、播放。

- 新：**游客歌单自动并入账号**。你之前没登录时建的歌单，第一次登录后会整体归到该账号名下，
  不弹窗、不丢数据（只改归属字段，歌单内容一字不动）。

- 改：**歌单与收藏需要登录**。未登录时点「收藏」「新建歌单」会弹出统一的登录引导，
  说明「登录后歌单与收藏跟着账号走」，而不是一句干巴巴的「请先登录」。

- 修：歌单的账号归属此前一直是「游客」（`accountResolver` 没接线），导致登录后新建的歌单
  仍算游客资产、换账号也不隔离。现在接到酷狗账号口径（`kg:<uid>`）。

## v0.1.15

- 新：**自动检查更新**。每次冷启动 + 每天一次自动探测，有新版直接弹更新面板
  （之前只 toast 一句，还得你自己去设置里点「检查更新」）。节流：成功 24 小时、
  失败 4 小时重试、同一版本每天最多自动弹一次。
- 新：**下载不怕切后台**。新增 `dataSync` 前台服务，通知栏显示进度；用户点了更新之后
  切去微信、锁屏、划掉任务列表都不会中断（只要没被手动杀进程）。
- 新：**关掉面板下载继续**。下载状态从面板里搬进全局控制器 —— 之前面板一关，
  下载跟着断。「后台运行」按钮就是干这个的，重新点开能看到当前进度。
- 改：面板按钮按阶段分化——更新前「稍后 / **立即更新**」，下载中「取消下载 / **后台运行**」，
  下好后「稍后 / 安装」。
- 改：更新内容只留正文的改动条目，安装包元数据（版本/渠道/大小/签名）不再塞进面板，
  大小合并成标题下的一行小字。

## v0.1.14

- 新：下载面板显示**当前线路**（如「段 2 完成，线路=镜像 gh-proxy.com，38.2s/27MB」）。
  换线是自动的，但之前只有日志 —— 用户体感是「速度忽然变了却不知道为什么」。

  这一版本身也是 v0.1.13 智能选线的**验证载体**：你更新到本版时，跑的是 0.1.13 里的
  实时择优逻辑，面板上能直接看到每段选了哪条线、切换发生在哪。

## v0.1.13

- 改：**下载线路从「开局测速一次」升级成「每段实时择优」**。
  你实测的「前半截国内好、后半截国外好」正是旧实现的死穴：它只在开始前测一次速排序，
  之后全程按那个顺序用 —— 开局排序在 30 秒后就已经不代表现实了。

  现在每条线路都有**滚动评分**（EWMA，α=0.45）：每段下载完把实测吞吐反馈回去，
  下一段直接按最新评分选最快的。段失败则扣分（×0.5，不清零）并换线重试。
  段数 2 → **4**（切换粒度更细），但并发仍限制在 **2**（不抢带宽）。

- 新：线路抽象成 `UpdateRoute`，支持三种形态，以后加线路只改一行配置：
  · 直链（GitHub）
  · 前缀反代（gh-proxy / ghfast / ghproxy.net）
  · **模板**（Gitee / Gitlink / 自建 CDN，`{tag}` / `{file}` 占位）

  目前内置 4 条：GitHub 直链、gh-proxy.com、ghfast.top、ghproxy.net。

## v0.1.12

- 改：图标白底换成浅蓝满铺（`RGB(162,201,231)`，从圆盘边缘取色），与系统里其它满铺色图标风格一致。
  做法是从四角对「圆盘外部的白色」做 flood fill，圆盘内部的白色星空区不受影响。
  工具留在 `tool/fix_icon.dart`，可复用。
- 修：**换了图标却不生效**。桌面图标由两个 `activity-alias` 决定（`LauncherModernIcon` /
  `LauncherLegacyIcon`），它们的启用状态由系统持久化、**覆盖安装不会重置**。于是：
  · 你之前在某台设备上切过「还原旧版本 App 图标」→ 之后每次更新桌面都还是旧图；
  · 或者偏好里是「关」、系统里却残留 legacy 启用（清过应用数据、早期版本切换留下的状态）
    → 桌面显示旧图，而设置页开关显示「关」。

  现在启动时按偏好校正一次：状态一致就不写（避免每次都让桌面图标闪一下），
  不一致才自愈。日志标签 `LauncherIcon`。

## v0.1.11

- 新：**换成我们自己的应用图标**（浅蓝唱片 + 星座心形 + 金色星芒），
  不再用上游 md3Music 的图标。资源在 `mipmap-nodpi/ic_launcher.png`（768×768）。
  「设置 → 关于 → 还原旧版本 App 图标」那条仍然是上游旧图，不动（给你留个对照）。

## v0.1.10

- 新：**取链耗时与成功率指标**。音源页现在显示 `取链 P50 / P90 / 成功率 / 最慢的源×平台`，
  样本是最近 200 次真实播放取链（不含搜索着色、批量体检这类观测性调用）。

  为什么重要：之前只有「可用 / 不可用」，用户体感里的「点了半天才响」完全不可量化，
  改优也就没有基线。现在「13/34 可用」这句话之外，还能回答：那 13 个平均多快、慢在哪个源。

## v0.1.9

- 修：**内置音源脚本的在线更新，覆盖只有 2 个源，而且其中一个是旧版快照**。
  原来只更新 `fish` 和 `xinghai2`；而 `xinghai2.js`（21572B）与仓库 `xinghai/3.2.18.js`
  字节数完全一致 —— 它是 `xinghai` 好几个版本之前的快照。结果：真正在用的 `xinghai`
  **从来没被更新过**，而被更新的 `xinghai2` 拉的是 `xinghai/latest.js`，等于把最新版写成旧文件名。
  现在覆盖全部 9 个内置源，路径逐个核对过仓库真实结构。
- 新：脚本更新走**镜像回退**（直连 → gh-proxy → ghfast → ghproxy.net），失败会明确告知，
  不再只有一行 debugPrint。
- 新：音源页提示卡的第一个动作改成「**在线更新脚本**」——多数失效拉一次最新脚本就能恢复，
  不必让用户自己跑去外面找源。

  真机实测（2026-12-11）：更新 `9/9 个源` 成功；重启后巡检可用组合从 **4 → 13**
  （`xinghai` / `xinglan` 从「全部平台失败」恢复到各有 3 个平台可用）。

## v0.1.8

- 审计：扫了 677 个 dart 文件，把所有「可选参数但其实必须有」的签名列出来逐个判定。
  命中 69 条，真正要动的 2 条（1 条 v0.1.7 已改），其余 67 条保留可选并写明理由。
  报告：[`testing/rust-migration/AUDIT-OPTIONAL-PARAMS.md`](testing/rust-migration/AUDIT-OPTIONAL-PARAMS.md)
- 修：**取歌词会先跑一次全网搜索 + 一次取链**。取链时明明已经把元数据存进缓存
  （注释都写着「供歌词请求直连复用」），但 `fetchLrc` 第一步就跑最慢的 `_primeForLyric`，
  第 128 行才轮到查缓存 —— 缓存等于没建。现在按「显式入参 → 缓存 → 预热 → 搜索兜底」重排，
  行为等价，只是不再白跑一遍。

## v0.1.7

- 改：取链主入口 `resolveFor` 的 `songId` 从可选改成 **必填**。
  上一版修的那个「缓存一直是 0」就是它引起的 —— 默认值 `''` 让三个调用点
  漏传也不报错，一个静默的默认值关掉了直链缓存、歌曲×源负反馈、探测统计三件事。
  现在改由编译器盯着，同类问题不会再悄悄回归。
- 修：更新面板里 Markdown 的水平线（`---`）不再显示成一条孤零零的「—」。

## v0.1.6

- 修：**直链缓存从来没生效过** —— 三处取链调用都漏传 `songId`，缓存表永远为空，
  播放每次都要重新取链（跨会话缓存形同虚设），音源探测里的「缓存」也就永远显示 0/0。
- 新：**更新面板先显示本版更新了什么**。Release 正文改为「更新内容优先」，
  数据源就是本文件；安装包信息（版本/渠道/大小/签名）挪到后面。
- 新：下载进度补剩余时间；断点续传在本版继续打磨（见 v0.1.5）。

## v0.1.5

- 新：断点续传 —— 同一版本固定目标文件、分段保留、失败从断点 `Range` 续写。
- 新：下载进度显示剩余时间。
- 新：恢复搜索结果可播性预演，并在预演前等源就绪（v0.1.4 关掉的那次误标的根因）。

## v0.1.4

- 修：搜索结果整屏误标「全源失联」（冷启动首次搜索时源未就绪，预演必然全失败）。

## v0.1.3

- 新：更新说明 Markdown 渲染（标题/表格/行内代码），不再把 `## 安装包` 裸奔显示。
- 新：更新失败原因分类（校验/包不一致/网络/存储）。
- 修：灰化标记只写不清 —— 播放成功的歌仍显示红色失败标签。

## v0.1.2

- 新：**应用内更新**。不再跳浏览器：测速择优 + 分片下载 + sha256 校验 + 安装前 APK 自检 + 系统安装器。
- 修：更新检查一直失败（请求头 User-Agent 用了中文，dart:io 只接受 Latin-1）。
- 修：弱网下载参数（探测失败源保留兜底、分片 4→2、超时放宽）。

## v0.1.1

- 修：首次搜索/播放不再等失效音源 8 秒（首个源就绪即放行，helloworld 默认禁用）。
- 修：直链缓存不再虚报音质（回填实际 quality）。
- 修：缓存失效自愈（同曲 60 秒内重复取链即作废旧直链）。
- 修：13 处关键静默失败补诊断日志；首页错误态不再甩异常原文。

## v0.1.0

- 首个公开发布：落雪内核 + md3 外壳，搜索/取链/歌词全链路走落雪。
- 治理层：健康度、候选池、并发抢答、冷却熔断、负反馈。
- Rust 治理层 7 单元 / 4 ABI。
