# 记忆取区索引 / MEMORY INDEX

> 新增记录必须在此追加一行。检索：`pwsh -File toolchain/scripts/memory-find.ps1 -Keyword <词>`

## 经验（EXP）

| 编号 | 标题 | 关键词 | 文件 |
| --- | --- | --- | --- |
| EXP-0001 | 多分区仓库的治理方式：靠脚本执行规矩，不靠自觉 | partition, governance, gate | [EXP-0001](10-experience/EXP-0001-partition-governance.md) |
| EXP-0002 | 参考开源实现的正确姿势：只读 + 复制分叉 | opensource, fork, reference | [EXP-0002](10-experience/EXP-0002-reference-workflow.md) |
| EXP-0003 | 逆向取证怎么组织：先路由、再取证、最后只留结论 | rea, ghidra, routing, findings | [EXP-0003](10-experience/EXP-0003-reverse-routing.md) |
| EXP-0004 | 判断桌面客户端形态：先看 CEF/NTPK，不要默认 Electron | cef, ntpk, asar, weapi | [EXP-0004](10-experience/EXP-0004-desktop-app-shape.md) |
| EXP-0005 | 门禁校验的可靠写法：纯函数规则 + 薄适配层 + 红绿自测 | 门禁, TDD, 纯函数, 自测 | [EXP-0005](10-experience/EXP-0005-gate-design-pure-rules.md) |
| EXP-0006 | 门禁/CI 测试不能依赖「当前仓库状态」 | 门禁, 自引用, 夹具, test-gate | [EXP-0006](10-experience/EXP-0006-gate-tests-must-not-read-live-state.md) |
| EXP-0007 | GUI 验证的环境变量陷阱与音频元素 id 冲突 | electron, GUI, ELECTRON_RUN_AS_NODE, audio | [EXP-0007](10-experience/EXP-0007-gui-electron-pitfalls.md) |
| EXP-0008 | 静态分析用例的三个经典翻车（正则只抓一层/关键字当色值/注释误伤） | 正则, 静态扫描, CSS, 测试 | [EXP-0008](10-experience/EXP-0008-static-analysis-pitfalls.md) |
| EXP-0009 | 截图证据必须人眼确认，尺寸/字节/哈希都不是证据 | 截图, 证据, Electron, BrowserView | [EXP-0009](10-experience/EXP-0009-screenshot-evidence-must-be-seen.md) |
| EXP-0010 | 渲染层静默中断：页面在但内容空 | 渲染层, ReferenceError, IIFE, 静默失败 | [EXP-0010](10-experience/EXP-0010-renderer-silent-abort.md) |
| EXP-0011 | 「状态码正常但没数据」的两类协议层陷阱 | HTTP 200, 空结果, 参数名, 非标准 JSON | [EXP-0011](10-experience/EXP-0011-http-200-but-empty-payload.md) |
| EXP-0012 | 把「没有观测到异常」当成「观测到了正常」 | 验收, CSP, 静默失败, 证据 | [EXP-0012](10-experience/EXP-0012-silent-failure-mistaken-for-success.md) |
| EXP-0013 | pnpm 严格隔离暴露上游漏声明依赖（幽灵依赖 lodash） | pnpm, hoisting, 漏声明, 幽灵依赖 | [EXP-0013](10-experience/EXP-0013-pnpm-strict-isolation-phantom-deps.md) |
| EXP-0014 | 同一份规格写两遍必然分叉；遗留 `main{}` 宽度规则会静默压垮新布局 | 单一来源, 布局副本, 分叉, CSS 作用域 | [EXP-0014](10-experience/EXP-0014-single-source-of-layout.md) |
| EXP-0015 | iframe 不继承 `prefers-color-scheme`，主题必须由父文档显式传递 | iframe, 主题, prefers-color-scheme, Electron | [EXP-0015](10-experience/EXP-0015-iframe-theme-not-inherited.md) |
| EXP-0016 | 同一个状态只能有一个写入者（本项目已踩 4 次同类竞态） | 竞态, 双写入者, 主题, data-phase | [EXP-0016](10-experience/EXP-0016-single-writer-per-state.md) |
| EXP-0017 | 上游自身可能不完整：引用存在、定义缺失（音量图标） | 上游缺陷, 图标缺失, 引用悬空, 复刻边界 | [EXP-0017](10-experience/EXP-0017-upstream-may-be-incomplete.md) |
| EXP-0018 | 「CSS 里写了」不等于「浏览器应用了」，验收必须读 getComputedStyle | CSS 变量, getComputedStyle, 漏抄 | [EXP-0018](10-experience/EXP-0018-css-declared-not-applied.md) |
| EXP-0019 | Android 反编译资源可精确解析（混淆名≠不可用），别急着降级验收口径 | apktool, dimens, 皮肤包, 验收口径 | [EXP-0019](10-experience/EXP-0019-android-resources-precise.md) |
| EXP-0020 | 门禁类工具的典型漏洞：规则对、组合错（跨文件变量误杀） | 门禁, 跨文件, 组合错误, 误报 | [EXP-0020](10-experience/EXP-0020-gate-composition-bug.md) |
| EXP-0021 | 反查 0 命中先问「追到底了吗」，再判「这条路不通」 | 反查, 动态取值, AB test, 过早放弃 | [EXP-0021](10-experience/EXP-0021-search-failure-not-method-failure.md) |
| EXP-0022 | 同一份事实散在五处硬编码清单：一次契约变更暴露四份影子副本 | SSOT, 硬编码清单, 契约变更, 级联失败 | [EXP-0022](10-experience/EXP-0022-same-fact-scattered-in-five-places.md) |
| ERR-0014 | 同一文件事故复发两次：记录教训不足以防错，须转成工具守卫 | 文档事故, 复发, 机制失效, read 上限 | [ERR-0014](20-errors/ERR-0014-same-incident-recurred.md) |
| ERR-0015 | 契约存在但从未生效：降级被写成了「正确行为」 | 契约失效, 静默降级, 测试写反, SSOT | [ERR-0015](20-errors/ERR-0015-contract-never-loaded.md) |
| ERR-0016 | 子串匹配让门禁假通过：`.layout` 命中 `.layout-icons` | 子串匹配, 假通过, 双向断言, 剥注释 | [ERR-0016](20-errors/ERR-0016-substring-match-false-pass.md) |
| ERR-0017 | 把产品参考区当成逆向产物删了 | 误删, 分区职责混淆, 开源项目区 | [ERR-0017](20-errors/ERR-0017-deleted-opensource-by-mistake.md) |
| DEC-0014 | `desc.json` 定位：等价描述（A，当前采用）vs 独立结构（B，保留候选） | desc.json, 等价描述, 独立结构, 薄渲染器 | [DEC-0014](40-decisions/DEC-0014-desc-json-positioning.md) |
| EXP-0023 | 无参照时「可机械验证」的替代不是放宽标准：三重锚定协议 | 无参照, 证据锚定, 假通过防御, PROTO-001 | [EXP-0023](10-experience/EXP-0023-verifiable-without-reference.md) |
| EXP-0024 | 色值必须三方比对：肉眼看不出的一位十六进制漂移 | 三方比对, 色值漂移, 注入验证 | [EXP-0024](10-experience/EXP-0024-three-way-color-verification.md) |
| EXP-0025 | 位图资源要目视确认：文件名是意图，像素才是事实 | webp, 图标提取, 目视确认, 资源误选 | [EXP-0025](10-experience/EXP-0025-bitmap-resource-verification.md) |
| EXP-0026 | 尺寸三个数不等于盒子模型：ConstraintLayout 的层要分开取 | ConstraintLayout, Guideline, 尺寸误读 | [EXP-0026](10-experience/EXP-0026-constraintlayout-dims-not-box-model.md) |
| EXP-0027 | 有些「默认值」没有静态答案：服务端下发的顺序不可静态得知 | 服务端下发, 静态分析边界, 快照陷阱 | [EXP-0027](10-experience/EXP-0027-no-static-answer-for-server-driven-defaults.md) |
| EXP-0028 | 有 XML 不等于界面在 XML 里：代码构建视图的静态分析上限 | 代码构建视图, 四层间接, RecyclerView, 静态分析上限 | [EXP-0028](10-experience/EXP-0028-code-built-views-not-in-xml.md) |
| EXP-0029 | Android ARGB 与 CSS RGBA 字节序相反：抄过去就是错颜色 | ARGB, RGBA, 字节序, 颜色错位, 渲染实测 | [EXP-0029](10-experience/EXP-0029-argb-vs-rgba-byte-order.md) |
| EXP-0030 | Android 从不读 entry：基础设施齐全 ≠ 链路打通 | entry 未消费, 链路断点, 死代码 | [EXP-0030](10-experience/EXP-0030-entry-never-consumed-on-android.md) |
| EXP-0031 | 真实数据测试抓到假包测试抓不到的东西 | 真实夹具, 假包, 空 ImageView, 静态占位 | [EXP-0031](10-experience/EXP-0031-real-fixtures-catch-what-fakes-miss.md) |
| EXP-0032 | 让同一份 Kotlin 源码在桌面与 Android 双端编译 | 双端复用, java.nio, 反射兜底, 拆分 | [EXP-0032](10-experience/EXP-0032-dual-platform-kotlin-reuse.md) |
| EXP-0033 | 真机上第一次跑，暴露三个静态测试全绿的致命缺陷 | 真机验证, 映射不全, 样式未落地, adb push 并入 | [EXP-0033](10-experience/EXP-0033-first-real-device-run-exposed-three-defects.md) |
| EXP-0034 | 自己写 CSS 引擎：真机黑屏的五个「同名不同义」 | CSS 引擎, 同名不同义, 单位, 字节序, 枚举值 | [EXP-0034](10-experience/EXP-0034-hand-written-css-engine-five-semantic-mismatches.md) |
| EXP-0035 | 手写 CSS 引擎走不通：113 个属性只实现了 20 个 | CSS 引擎, WebView, desc→html, 换方案 | [EXP-0035](10-experience/EXP-0035-handwritten-css-engine-is-a-dead-end.md) |
| EXP-0036 | 「内容由代码构建」是错误判断：174 种 Cell 布局全在 XML 里 | Cell 体系, 布局映射, 静态可还原, 误判 | [EXP-0036](10-experience/EXP-0036-content-built-by-code-was-a-misjudgement.md) |
| EXP-0037 | WebView 虚拟源：file:// 与 ERR_CACHE_MISS 的双重坑 | WebView, 虚拟源, 混合内容, INTERNET 权限 | [EXP-0037](10-experience/EXP-0037-webview-virtual-origin.md) |
| EXP-0038 | 皮肤包 ≠ 默认皮肤：一次把可选皮肤当成默认态的误判 | 皮肤包, 默认皮肤, 权威来源, 三类色值 | [EXP-0038](10-experience/EXP-0038-skin-package-is-not-default-skin.md) |
| EXP-0039 | 公开接口能给真实内容，签名算法不必碰 | 公开接口, 无需登录, 签名边界, 真实数据 | [EXP-0039](10-experience/EXP-0039-public-api-gives-real-content.md) |
| EXP-0040 | 用 CDP 把「看起来坏了」变成「哪个盒子多宽」 | CDP, 盒模型, svg 尺寸, 高度链 | [EXP-0040](10-experience/EXP-0040-cdp-measures-what-guessing-cannot.md) |
| EXP-0041 | 电脑端和手机端必须分开验证，不能互推 | 平台分离, visual-gate, SSIM 基准, 调试面板 | [EXP-0041](10-experience/EXP-0041-verify-per-platform-never-cross-infer.md) |
| EXP-0042 | 两套契约并存时，合并比二选一安全 | provider 契约, 别名, capabilities 分层 | [EXP-0042](10-experience/EXP-0042-two-contracts-coexist-merge-not-choose.md) |
| EXP-0043 | 「统一」不是同一份架构，是同一份事实源 | 设置页统一, schema 驱动, 键名漂移 | [EXP-0043](10-experience/EXP-0043-unity-means-one-source-of-truth.md) |
| EXP-0044 | 设置的三个层次：存下来、读回来、真生效 | 设置持久化, 主题生效, 原子写, 降级标记 | [EXP-0044](10-experience/EXP-0044-settings-three-layers-save-load-apply.md) |
| EXP-0045 | 门禁站在文档一侧：检查了不存在的目录 | 门禁空转, 目录契约分叉, 分层失效 | [EXP-0045](10-experience/EXP-0045-gate-checks-nonexistent-dir.md) |
| EXP-0046 | 让别人的代码原样跑：loader 而非改源码 | 单向适配, Node loader, 垫片, 落雪音源 | [EXP-0046](10-experience/EXP-0046-run-others-code-unmodified-via-loader.md) |
| EXP-0047 | 五源复原：四个环境语义差异 | 落雪五源, AES/RSA 编码, CJS 混写, NoPadding | [EXP-0047](10-experience/EXP-0047-five-source-restore-four-semantic-diffs.md) |
| EXP-0048 | 项目转型：7 GB 砍到 20 MB | 转型, 归档, 分区收缩, Ghidra 工作区 | [EXP-0048](10-experience/EXP-0048-project-transition-7gb-to-20mb.md) |

## 错误点（ERR）

| 编号 | 标题 | 关键词 | 文件 |
| --- | --- | --- | --- |
| ERR-0001 | icacls 的 deny 会自动带上 Synchronize，把只读区锁成不可读 | acl, icacls, readonly, synchronize | [ERR-0001](20-errors/ERR-0001-icacls-deny-synchronize.md) |
| ERR-0002 | 中文路径在跨工具链场景下的隐性故障 | path, encoding, chinese | [ERR-0002](20-errors/ERR-0002-chinese-path.md) |
| ERR-0003 | PowerShell 双引号字符串里的三个反引号会吃掉结尾引号 | powershell, escape, backtick, parse | [ERR-0003](20-errors/ERR-0003-powershell-backtick-quote.md) |
| ERR-0004 | 用绝对路径做排除/匹配：脱敏扫描归零 + 泄漏误报全命中 | path, relative, exclude, false-positive | [ERR-0004](20-errors/ERR-0004-absolute-path-matching.md) |
| ERR-0005 | PowerShell 对字符串用 @ 展开会按字符拆参数 | powershell, splatting, cli | [ERR-0005](20-errors/ERR-0005-powershell-splat-string.md) |
| ERR-0006 | pwsh -File 会把 --flag 参数拆坏 | powershell, args, dash | [ERR-0006](20-errors/ERR-0006-pwsh-file-arg-mangling.md) |
| ERR-0007 | jadx 默认按 70% 内存预留堆，并发直接把系统打爆 | oom, jadx, java, memory | [ERR-0007](20-errors/ERR-0007-jadx-heap-oom.md) |
| ERR-0008 | 安卓动态分析三堵墙：ABI 不匹配、加固壳、arm 翻译层 | android, emulator, abi, packer | [ERR-0008](20-errors/ERR-0008-android-dynamic-walls.md) |
| ERR-0010 | 酷狗签名写错为单侧拼接（实为双侧包裹 md5(secret+canonical+secret)） | kugou, signature, md5 | [ERR-0010](20-errors/ERR-0010-kugou-sign-double-wrap.md) |
| ERR-0009 | android-30 x86 镜像 remount+reboot 后设备永久 offline；改用 bind mount 免重启装证书 | adb, offline, overlayfs, remount | [ERR-0009](20-errors/ERR-0009-adb-offline-after-remount.md) |
| ERR-0011 | 21 dex 的 APK 一次性 jadx 全量跑必 OOM（7g 堆在 75% 处崩） | jadx, OutOfMemoryError, per-dex | [ERR-0011](20-errors/ERR-0011-jadx-oom-per-dex.md) |
| ERR-0012 | git push 被阻断，改用 GitHub REST API 推送 | git, push, rest, api | [ERR-0012](20-errors/ERR-0012-git-push-blocked-use-api.md) |
| ERR-0013 | 用 read 结果重建大文件导致内容截断（read 有行数上限） | 文档事故, read 上限, 文件重建 | [ERR-0013](20-errors/ERR-0013-truncated-file-rebuild.md) |

## 处理方法（SOL）

| 编号 | 标题 | 关键词 | 文件 |
| --- | --- | --- | --- |
| SOL-0001 | 正确的只读 ACL 方案：显式 mask + 排除 .git | acl, readonly, dotnet, mask | [SOL-0001](30-solutions/SOL-0001-readonly-acl.md) |
| SOL-0002 | 本地脱敏版本快照：bare 仓库 + 强制 sanitize | backup, snapshot, sanitize, git | [SOL-0002](30-solutions/SOL-0002-sanitized-local-vcs.md) |
| SOL-0003 | 测试门禁：用退出码而不是口头承诺 | test, gate, ci, exitcode | [SOL-0003](30-solutions/SOL-0003-test-gate.md) |

## 决策（DEC）

| 编号 | 标题 | 关键词 | 文件 |
| --- | --- | --- | --- |
| DEC-0001 | 所有分区目录名使用英文 | naming, ascii, path | [DEC-0001](40-decisions/DEC-0001-english-paths.md) |
| DEC-0002 | 五项文档作为唯一事实源 | docs, ssot, prd, trd, ard | [DEC-0002](40-decisions/DEC-0002-five-documents.md) |
| DEC-0003 | 以 lx-music 系实现作为参考而非基底 | lx-music, reference, license | [DEC-0003](40-decisions/DEC-0003-lx-music-reference.md) |
| DEC-0004 | 测试口径分两阶段：M0 用 node --test，M1 之后才谈 vitest | test, runner, node-test, vitest | [DEC-0004](40-decisions/DEC-0004-test-runner-phases.md) |
| DEC-0005 | 逆向区独立成区，外部工具只引用不复制 | reverse, tooling, external, quarantine | [DEC-0005](40-decisions/DEC-0005-reverse-zone-external-tools.md) |
| DEC-0006 | 只有 FIND 结论可被 main/ 采信，置信度分三档 | findings, evidence, confidence | [DEC-0006](40-decisions/DEC-0006-findings-only.md) |
| DEC-0007 | 两端源码整树复制进 main/src/vendor（冻结分叉 + 来源台账） | vendor, fork, copy, license | [DEC-0007](40-decisions/DEC-0007-vendor-fork.md) |
| DEC-0008 | 冻结上游代码不参与脱敏改写，但保留显式审计入口 | sanitize, vendor, scope | [DEC-0008](40-decisions/DEC-0008-vendor-sanitize-scope.md) |
| DEC-0009 | 样本级逆向子区编号 71–79，样本只进隔离区 | samples, zones, quarantine | [DEC-0009](40-decisions/DEC-0009-sample-zones.md) |
| DEC-0010 | 源码还原区用 junction + 三档标注（真实/等效/不可得），不复制反编译树 | restore, junction, quarantine, three-tier | [DEC-0010](40-decisions/DEC-0010-restore-zone.md) |
| DEC-0011 | 公开仓库 ll-music 与版本号审批制：只同步脱敏骨架，版本变更需用户批准 | public-repo, version, approval, sanitize | [DEC-0011](40-decisions/DEC-0011-public-repo-version-approval.md) |
| DEC-0012 | NFR-01/02/03 实测与预算修订：预算 450/750 后全达标；判定逻辑未被放松 | nfr, startup, memory, budget, revision | [DEC-0012](40-decisions/DEC-0012-nfr-measurement.md) |
| DEC-0013 | 设置持久化与壳级 token 应用：单文件 {version,values}，读失败不覆盖磁盘 | 设置, 持久化, mergeTokens, 原子写 | [DEC-0013](40-decisions/DEC-0013-settings-persistence.md) |

## 任务点（TASK）

| 编号 | 标题 | 关键词 | 文件 |
| --- | --- | --- | --- |
| TASK-0001 | 项目初始化：分区、五项文档、开源区、工具链、备份与记忆区 | bootstrap, partition, docs | [TASK-0001](50-tasks/TASK-0001-bootstrap.md) |
| TASK-0002 | 建立逆向区：工具只引用不复制 + 双端取证基线 | reverse, rea, ghidra, external | [TASK-0002](50-tasks/TASK-0002-reverse-zone.md) |
| TASK-0003 | 把两端源码导入主代码区（冻结分叉 + PROVENANCE） | vendor, import, fork | [TASK-0003](50-tasks/TASK-0003-vendor-import.md) |
| TASK-0004 | 五个真实样本的并行逆向（APK×3 + PC×2） | samples, apk, nsis, jadx | [TASK-0004](50-tasks/TASK-0004-sample-reverse.md) |
| TASK-0005 | 主项目方向猜测（待用户确认） | intent, direction | [TASK-0005](50-tasks/TASK-0005-intent-guess.md) |
| TASK-0006 | 洛林音乐：子应用（互斥插件）架构讨论记录 | subapp, cordis, architecture | [TASK-0006](50-tasks/TASK-0006-subapp-cordis-discussion.md) |