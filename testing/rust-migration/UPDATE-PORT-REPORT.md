# 应用内更新：调研与移植报告（v0.1.2）

> 日期：2026-12-10 ｜ 对应版本：v0.1.2
> 参考项目：`ccch1mneyyy/dsh-Go`（commit `4dc4a26`，2026-12-10）
> 结论：**借鉴设计、自己实现**；未复制其代码表达（许可原因见 §7）。

---

## 1. 问题

v0.1.1 的「更新最新版本」是**跳转浏览器**：

```
用户点更新 → 打开 GitHub 发布页 → 在浏览器里找资产 → 系统下载器下载 55MB
→ 下载完从通知栏/文件管理器点开 → 允许未知来源 → 安装 → 再回到 App
```

四步跳转，而且实测 GitHub 直连只有约 **1.04 MB/s**（55MB 包约 55 秒，弱网更久）。

目标：**全部在应用内完成**，并且把「慢」这件事解决掉。

---

## 2. 参考对象

| 项 | 值 |
| --- | --- |
| 仓库 | `github.com/ccch1mneyyy/dsh-Go` |
| 版本 | `1.8.1+1`（Flutter Android/iOS/鸿蒙） |
| 许可 | **AGPL-3.0**（强传染，见 §7） |
| 体积 | 11088 文件 / 459.8 MB |
| 本地位置 | `open-source/dsh-Go/`（**已 gitignore，不入库**） |

### 2.1 它的更新体系（本次读过的文件）

| 文件 | 行数级 | 职责 |
| --- | --- | --- |
| `app/lib/update/release.dart` | 320 | Release/资产/补丁模型，APK flavor 与资产命名规则 |
| `app/lib/update/update_config.dart` | ~400 | 渠道（stable/beta/preview）、自建镜像 origin、公共镜像表 |
| `app/lib/update/update_http.dart` | 106 | 可注入的 HTTP 缝（测试不联网），响应体大小上限 |
| `app/lib/state/update_state.dart` | ~1400 | 状态机：检查→下载（断点续传）→SHA-256→安装；失败原因枚举 |
| `app/lib/ui/update/update_sheet.dart` | ~900 | 更新面板 UI（阶段、进度、重试、取消） |
| `app/android/.../update/UpdatePlugin.kt` | ~250 | MethodChannel `dsh/update`：info/inspect/install/权限 |
| `app/android/.../update/privileged/*` | 8 文件 | Shizuku/ADB 特权静默安装、APK split、策略与恢复 |
| `app/test/update/*` | 25+ 文件 | 覆盖面板 golden、断点取消、摘要绑定、大小守卫、重定向超时等 |
| `docs/design/delta-update.md` | — | 增量补丁（`DSHDLT01`）设计 |

### 2.2 值得抄的五条设计（思想，不是代码）

1. **镜像用「前缀拼接」而不是各写一套解析**：`https://ghfast.top/` + 完整 GitHub URL。
2. **公共镜像只作回退，主力是自建 CDN**：它自己有 `go.chimneys.ai` / `dl.chimneys.ai`（R2 桶）
   提供 `update.json` 清单 + 文件，GitHub 只是兜底。
3. **下载要能续、要能取消、要有大小守卫**：`update_download_size_guard_test` 就是在防「镜像返回
   一个 HTML 错误页却被当成 APK 写入」。
4. **安装前 inspect**：读 APK 自己声明的包名/版本/签名，与本机对比，别把错包交给系统安装器。
5. **失败要有名字**：状态机里失败原因是枚举（网络/校验/签名/版本/权限/存储），面板据此给不同文案。

---

## 3. 镜像实测（本机，2026-12-10）

对 `v0.1.1` 的 55MB APK 取 `Range: bytes=0-4194303`（4MB）测吞吐：

| 源 | 结果 | 吞吐 |
| --- | --- | --- |
| 直连 GitHub | 206 | 1.04 MB/s |
| **ghfast.top** | 206 | **1.29 MB/s** |
| **gh-proxy.com** | 206 | **1.30 MB/s** |
| ghproxy.net | 500 | — |
| ghproxy.cc / gh.moeyy.xyz / gh.301.moe | SSL 失败 | — |
| ghp.ci / mirror.ghproxy.com | SSL 失败 | — |
| gh-proxy.net | 异常 | — |
| gh.llkk.cc | 10s 超时 | — |
| gh-proxy.cn | 503 | — |

**与 dsh-Go 的公共镜像表完全一致**（它也只列 `ghfast.top` / `gh-proxy.com`）—— 两边独立测出同一个结果。

> 注意：换镜像只能提升约 25%。真正的加速来自**分片并发**（见 §4.1）。

---

## 4. 本轮移植了什么

### 4.1 镜像择优 + 分片并发下载

`lib/modules/update/apk_mirror.dart`、`apk_download_service.dart`

| 步骤 | 做法 |
| --- | --- |
| 测速 | 每个源取 `Range: bytes=0-131071`（128KB），按 `bytes/ms` 排序 |
| 分片 | 4 段并发（`<1MB` 不分片），每段按排序轮转取源 |
| 容错 | 单段失败换下一个源，最多 3 次；失败重试会回退已报进度，进度条不会超 100% |
| 拼接 | 每段写独立 `.partN` 临时文件，最后按序 `addStream` 拼接（避免并发写同一文件错位） |
| 校验 | 用 Release 资产的 `digest`（`sha256:`）流式校验，不整包读内存 |

**为什么每段写独立文件**：`RandomAccessFile` 的 `writeFrom` 是异步的，两个 await 之间别的段可能
改写文件指针，导致**静默写错位置**。独立文件 + 拼接是一次 55MB 额外磁盘换绝对正确。

### 4.2 安装前 APK 自检

`XyUpdatePlugin.kt` 的 `probeApk`、`apk_install_bridge.dart`

| 检查 | 不通过时 |
| --- | --- |
| `getPackageArchiveInfo` 能读出包信息 | 「安装包无法解析」 |
| 包名 == `com.zymaicode.xingyuan` | 「不是本应用，已放弃安装」 |
| 签名者集合与已安装包一致 | 「签名不一致，系统会拒绝覆盖」 |

签名只比**当前签名者集合**：本项目自签名分发、不做密钥轮换，不需要参考实现里的
`signingCertificateHistory` 轮换链判断。

### 4.3 阶段式更新面板

`android_update_dialog.dart`：`initial → downloading → verifying → ready → 系统安装器`，
失败分支保留「前往发布页」兜底（不把用户堵死）。下载中展示百分比、已下/总量、瞬时速度。

---

## 5. 没有移植的部分（及原因）

| 项 | 为什么不做 |
| --- | --- |
| **自建 CDN 镜像** | 需要对象存储与清单托管；v0.1.2 先用公共镜像 + 分片，等用户量上来再上 |
| **增量补丁 `DSHDLT01`** | 需要发布侧生成补丁与客户端 bsdiff 实现。55MB 全量在分片下已可接受 |
| **`PackageInstaller` 会话安装** | 比 `ACTION_VIEW` 稳（能拿安装结果、不需用户点两次），但要 BroadcastReceiver + `PendingIntent` + Android 14 确认弹窗适配；v0.1.3 再上 |
| **Shizuku/ADB 特权静默安装** | 依赖 Shizuku 或 adb 授权，属于进阶用户场景；与「普通用户双击就更新」不是同一层需求 |
| **断点续传（跨进程）** | 当前是「进程内分段重试」；应用被杀后要重下。v0.1.3 与 PackageInstaller 一起做 |

---

## 6. 真机验证（v0.1.2，小米 HyperOS + 4G）

### 6.1 先修的两个「一直是坏的」问题

| # | 现象 | 根因 | 修法 |
| --- | --- | --- | --- |
| 1 | 检查更新 100% 失败 | 请求头 `User-Agent: 星缘音乐` 含中文；dart:io 只接受 Latin-1，请求**发出前**就抛异常，Dio 只报 `[unknown]: null` | 改 ASCII + 打印 Dio 的 cause |
| 2 | 直连 `api.github.com` 在手机网络下完全不通 | 网络环境（开发机可通） | API 与 302 两条链路都加 `gh-proxy.com` 镜像回退 |

### 6.2 完整链路（时间取自设备日志）

```
22:50:56  源测速  直连 34 KB/s / gh-proxy 10 KB/s / ghfast 超时→保留兜底  (3 个可用源)
22:55:21  段 1 完成  源=gh-proxy.com  264899ms   ← 探测只有 10KB/s 的源，长连接实下 27MB
23:02:45  段 0 完成  源=直连 GitHub   708946ms
23:02:47  校验 sha256…
23:02:48  **sha256 校验通过**
23:02:50  系统安装器拉起（MIUI「安装未知应用」授权 → 确认 → 安装）
23:03:57  **versionName=0.1.2，lastUpdateTime=23:03:57，本地数据保留**
```

### 6.3 弱网参数是这次调出来的，不是拍脑袋

| 参数 | 初版 | 真机问题 | 调整后 |
| --- | --- | --- | --- |
| probeBytes | 128KB | 34KB/s 下要 3.8s，卡在探测超时边缘 | 64KB |
| probeTimeout | 6s | 镜像首包常 8~12s，被误判为「不可用」 | 12s |
| 探测失败源 | 直接剔除 | 只剩直连，等于没有回退 | **保留为兜底** |
| 分片数 | 4 | 弱网下互相抢带宽，段 1/2 连续 3 次 15s 连接超时 | 2 |
| connectTimeout | 15s | 移动网络握手经常 20s+ | 30s |
| receiveTimeout | 60s | 低速流中间长时间无数据，段 0 跑满 60s 被砍 | 150s |
| 换源重试 | 3 次 | 弱网需要更多耐心 | 5 次 |

调整后同样网络：0.04 MB/s → 0.26 MB/s（峰值），55.1MB 约 12 分钟完成。

### 6.4 未验证

| 项 | 状态 |
| --- | --- |
| `PackageInstaller` 会话安装 | 未做（本轮用 `ACTION_VIEW`，用户需在系统弹窗点「继续」） |
| 极端弱网（<10KB/s） | 未测 |
| 应用被杀后断点续传 | 未做，会从头下 |

---

## 7. 许可与合规（重要）

**dsh-Go 是 AGPL-3.0**，比 GPL-3.0 更严格（网络服务条款）。把它的代码并入本项目会造成许可冲突。

因此本轮的处理是：

| 做法 | 说明 |
| --- | --- |
| ✅ 只读参考 | 克隆到 `open-source/dsh-Go/`，`.gitignore` 排除，不入库、不修改 |
| ✅ 取设计思想 | 镜像拼接方式、分片下载、安装前自检、阶段式面板 —— 这些是方法与思路 |
| ✅ 自己实现 | 命名、结构、注释按本项目语境重写；签名比对按其实际需求简化 |
| ⚠️ 历史痕迹 | 首个提交（`8736ebb`）里曾有过结构更接近参考实现的版本，随后 `f48d587` 改写。**若需彻底清除，可 squash 该段历史** |

给后续开发者的规则：

1. 引用 dsh-Go 的**结论**可以（例如「公共镜像只剩 ghfast.top 和 gh-proxy.com」），注明来源。
2. 引用它的**代码**不行。
3. 若将来要改用它的某个组件（例如 PackageInstaller 封装），先在 Issue 里过一遍许可。

---

## 8. 后续（v0.1.3+ 候选）

| 优先级 | 项 | 依赖 |
| --- | --- | --- |
| P0 | 更新说明 Markdown 渲染（现在把 `## 安装包 \| 项 \| 值 \|` 原样显示，难看） | 轻量渲染或剥离标记 |
| P1 | `PackageInstaller` 会话安装（拿安装结果、少一次点击） | Android 14 确认弹窗适配 |
| P1 | 断点续传（跨进程保留已下分段） | 分段文件命名与清理策略 |
| P2 | 失败原因枚举化（网络/校验/签名/版本/权限/存储） | 面板文案分叉 |
| P3 | 自建分发（对象存储 + `update.json` 清单） | 需要域名与存储 |
