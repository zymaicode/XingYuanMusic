# 开源项目区（只读）

> 更新：2026-11-28 ｜ 全部同步至上游最新 tag

---

## 铁律

| 规则 | 说明 |
| --- | --- |
| **只读** | 就地修改被禁止 |
| **要改先复制** | 复制到 `main/` 或工作区再改 |
| **登记来源** | 每个项目的仓库/tag/commit/许可 见 `repos.lock.json` |
| **许可纪律** | GPL-3.0 有传染性，衍生作品需开源；Apache-2.0 宽松 |

---

## 当前项目（3 个）

| 项目 | 版本 | 许可 | 文件 | 体积 | 用途 |
| --- | --- | --- | --- | --- | --- |
| **EchoMusic** | 2.3.3-beta.5 | **GPL-3.0** | 1695 | 26.7 MB | 第三方酷狗概念版播放器，**有完整现代播放页** |
| **lx-music-desktop** | 2.12.7 | Apache-2.0 | 817 | 24.5 MB | 落雪桌面版 |
| **lx-music-mobile** | 1.9.3 | Apache-2.0 | 751 | 6.4 MB | 落雪移动版（React Native） |

---

## 技术栈速览

### EchoMusic（最值得参考）

```
Electron 43.7.2 + Vue 3.5 + TypeScript 5.9 + Rust (napi-rs)
平台：macOS / Windows / Linux
许可：GPL-3.0-only（传染性）
子模块：server -> MakcRe/KuGouMusicApi
```

能力：私人 FM、播放队列、淡入淡出切歌、倍速、外部歌单导入（网易云/QQ/酷我/酷狗/汽水/Spotify/Apple Music）

### lx-music-desktop

Electron + Vue，v2.12.7，Apache-2.0。

### lx-music-mobile

React Native (Hermes)，v1.9.3，Apache-2.0。

---

## 已知上游问题

| 项目 | 问题 |
| --- | --- |
| EchoMusic | tag 为 `v2.3.3-beta.5`，但 `package.json` 的 version 仍是 `2.3.3-beta.4`（CHANGELOG 已标 beta.5）—— **上游自身未同步**，不影响使用 |

---

## 如何更新（记录方法，避免下次踩坑）

```powershell
# 1. 查上游最新 tag
gh api repos/<owner>/<repo>/tags --jq '.[].name'

# 2. 克隆指定 tag（浅克隆）
git clone --depth 1 --branch <tag> <url> <tmp>

# 3. 替换本地（不带 .git，保持「本体拷贝」约定）
robocopy <tmp> <dst> /E /XD .git
```

**注意**：本地副本**不带 `.git`**，是纯工作树拷贝。
更新时不能 `git pull`，必须重新 clone 后整体替换。
