# DEC-0011 —— 公开仓库 ll-music 与版本号审批制

- 日期：2026-11-11 ｜ 决策者：用户（YG）｜ 执行：Lead

## 背景

项目需要对外仓库，但**逆向过程与仿写第三方客户端的实现细节不得公开**；同时版本号需要人工把关。

## 决策

1. 公开仓库：`https://github.com/zymaicode/ll-music`（当前 **private**）；
2. 公开内容仅限**脱敏骨架**：README/VERSION/CHANGELOG/LICENSE/docs(概览与架构)/main(目录骨架)/tools/tests/.github；
3. **严禁**进入公开仓库：`reverse/`、`restore/`、`memory/`、`opensource/`、`backup/`，以及任何提及逆向、仿写、第三方平台名称的内容；
4. 由 `toolchain/scripts/public-sync.ps1` 做**黑名单扫描 + 推送**，命中即阻断；
5. **版本号变更必须经用户批准**；当前基线 `v0.0.1`（根 `VERSION` 与 `main/contracts/version.json` 同步）。

## 后果

- 公开仓库体积极小、无敏感信息，可安全转 public；
- 内部工作区仍是完整 SSOT；同步是**单向**（内部 → 公开快照），公开侧不接受回写；
- 每次发版前必须跑 `public-sync.ps1` 校验。