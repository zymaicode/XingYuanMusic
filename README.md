# XY Music（星缘音乐）

> 以**落雪音源**为内核、**酷狗概念版**为外壳的双端音乐平台。
> 自研**音源治理层**，让多源聚合对用户无感 —— 用起来跟原生客户端一样，但曲库更广。

---

## 定位

| 层 | 内容 |
| --- | --- |
| 外壳 | md3Music（Android/TV）+ EchoMusic（PC）—— **UI 零改动** |
| 治理 | 音源健康度 / 歌曲候选池 / 音源候选池 / 智能调度 / 去重 |
| 内核 | 落雪 musicSdk 六源（kg/tx/kw/wy/mg/bd）+ user_api 沙箱 |

---

## 文档

| 文档 | 内容 |
| --- | --- |
| [CLAUDE.md](CLAUDE.md) | 项目总纲：定位、分区、铁律、红线 |
| [AGENT.md](AGENT.md) | 协作规范：分工、流程、派任务模板 |
| [PRD.md](PRD.md) | 产品需求：功能 FR-xx、置空清单 |
| [TRD.md](TRD.md) | 技术需求：架构、接入方案、治理层设计 |
| [ARD.md](ARD.md) | 进度：里程碑、任务板、可复用资产 |

---

## 分区

```
main-code/     主代码（仅通过测试的）
testing/       测试区（含 rust-migration/ 子区）
toolchain/     工具链
open-source/   开源项目（只读）
backup/        备份（source-history / private-sensitive）
memory/        记忆（tasks / lessons / errors / decisions）
```

---

## 当前阶段

**v0.0.1 — 建仓与骨架搭建**

下一步：跑通 md3Music 原始构建 → 内核跑通 → 治理层落地

---

## 致谢与许可

本项目使用以下开源项目作为参考/外壳，在此致谢：

| 项目 | 许可 |
| --- | --- |
| [lx-music](https://github.com/lyswhut/lx-music-mobile) | Apache-2.0 |
| [md3Music](https://github.com/zzyoxml/md3Music) | 见其仓库 |
| [EchoMusic](https://github.com/hoowhoami/EchoMusic) | GPL-3.0 |

各项目原始许可文件保留在 `open-source/` 对应目录内。
