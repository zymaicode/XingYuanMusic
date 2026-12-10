# ERR-0012 —— git push 被阻断，改用 GitHub REST API 推送

- 日期：2026-11-11 ｜ 现象：`git push https://github.com/...` 报 `Recv failure: Connection was reset`；`git clone` 同样失败（此前靠 `ghfast.top` 镜像克隆成功）
- 但 `gh api` 正常（repo 创建、contents 查询均成功）→ 说明 HTTPS API 路径可用，仅 git 协议被干扰

## 处理

新增 `toolchain/scripts/public-push-api.ps1`：逐文件 `POST /git/blobs`（base64）→ `POST /git/trees`（全量快照）→ `POST /git/commits` → `PATCH /git/refs/heads/main`。
实测推送 60 个文件成功（commit a751f89）。

## 约束

- 该脚本只用于**公开快照**（脱敏后），内部仓库仍走本地提交；
- 大文件（>50MB）不适合走 API，需另找方案；
- push 前必须先跑 `public-sync.ps1` 扫描（黑名单）。