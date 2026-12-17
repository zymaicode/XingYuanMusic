# docs — 文档索引

> 本目录分两类：**可复用的方法论** 与 **历史归档**。
> 现行产品文档不在这里，见下方「现行文档」。

---

## 现行文档（唯一事实源）

星缘音乐当前的产品/技术/进度文档仍在仓库根目录：

| 文档 | 路径 | 说明 |
| --- | --- | --- |
| PRD | [`../PRD.md`](../PRD.md) | 星缘音乐产品需求 |
| TRD | [`../TRD.md`](../TRD.md) | 技术需求 |
| ARD | [`../ARD.md`](../ARD.md) | 进度与任务板 |
| AGENT | [`../AGENT.md`](../AGENT.md) | 协作规范 |
| CLAUDE | [`../CLAUDE.md`](../CLAUDE.md) | 项目宪法 |
| ENV | [`../ENV.md`](../ENV.md) | 开发环境 |

## 进行中的计划

| 计划 | 路径 | 说明 |
| --- | --- | --- |
| Windows 端（EchoMusic 外壳） | [`plans/WINDOWS-ECHO-PLAN.md`](plans/WINDOWS-ECHO-PLAN.md) | 方案已固定，实施未开始；许可证与首版范围待确认 |

**为什么不搬进 docs/**：这几份被 README 与彼此交叉引用，挪位没有收益，只会制造断链。

---

## `reference/` — 可复用的方法论

来自上一轮项目（洛林音乐 / LX Music）沉淀的**通用方法**，与具体产品无关，仍然适用：

| 文档 | 用途 |
| --- | --- |
| [PIXEL-FIDELITY-PROTOCOL.md](reference/PIXEL-FIDELITY-PROTOCOL.md) | 像素级还原第三方 UI 的可执行规程（测量、比对、验收标准） |
| [SPEC-QQMUSIC.md](reference/SPEC-QQMUSIC.md) | QQ 音乐 Android 播放页规格（逐字歌词、布局参数） |
| [PROTO-001-desc-without-reference.md](reference/PROTO-001-desc-without-reference.md) | 没有参照物时如何验证一个描述/规格 |
| [QUALITY-REPORT.md](reference/QUALITY-REPORT.md) | 质量报告的模板与判定口径 |

适合在「播放页 / 歌词动效」这类需要对着具体规格实现的工作里翻。

---

## `archive/lx-music-era/` — 历史归档

⚠️ **这些文档描述的是一个已放弃的产品方向**（洛林音乐：QQ/网易云/酷狗三个互斥子应用 + 落雪兜底）。

| 文档 | 当时的定位 |
| --- | --- |
| PRD.md | 互斥子应用形态的产品需求 |
| TRD.md | 双端外壳 + core 的技术方案（115KB，最厚） |
| ARD.md | 那轮的进度与任务板 |
| DECISION-QUEUE.md | 待决策清单 |
| TRANSITION-ARCHIVE-PLAN.md | 转型归档方案 |

**只作历史参考，不要照着做。** 当前产品是「落雪内核 + md3 外壳」的单源去重形态。

---

## 没有搬进来的东西

| 内容 | 原因 |
| --- | --- |
| `LX Music/reverse/`（129 文件，含 25 份逆向结论） | 本仓库**已公开**，第三方平台的签名/协议逆向结论不宜公开 |
| `LX Music/tests/`（214 文件） | 属于已删除的旧代码体系，无对应实现 |
| `LX Music/main/`（42 文件） | 同上 |
| `LX Music/toolchain/`（69 文件） | 门禁脚本绑定了旧分区结构 |

逆向结论如需长期保存，放在仓库之外（如 `D:\key\` 同一类私密位置）。

