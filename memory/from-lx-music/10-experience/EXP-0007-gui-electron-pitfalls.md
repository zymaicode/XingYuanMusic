# EXP-0007 —— GUI 验证的环境变量陷阱与音频元素 id 冲突

- 日期：2026-11-12 ｜ 来源：T-139/T-142 ｜ 关键词：electron, GUI, ELECTRON_RUN_AS_NODE, audio

## 坑 1：`ELECTRON_RUN_AS_NODE=1`

本机环境长期存在 `ELECTRON_RUN_AS_NODE=1`，导致 `electron .` 以**纯 Node 模式**运行：
`require('electron')` 返回字符串路径而非模块，`ipcMain` 为 undefined，报 `Cannot read properties of undefined (reading 'on')`。

**解决**：spawn 前 `delete env.ELECTRON_RUN_AS_NODE`（已在 `_gui-shot.mjs` 的 `buildElectronEnv` 固化）。

## 坑 2：`<audio>` 的 id 与已有元素重名

页面里已有 `<dd id="player">`（播放状态标签），音频元素也用了 `id="player"`，
`document.getElementById('player')` 取到的是 `<dd>`，`.play()` 静默失效、无报错。

**解决**：音频元素改名 `player-audio`，并写进 HTML 注释防回归。

## 坑 3：真实 socket 才暴露的 GET body 限制

注入桩永不报错，真实 `fetch` 明确拒绝 `GET` 带 body（`Request with GET/HEAD method cannot have body`）。

**解决**：provider 请求改 POST；服务端按 `pathname` 分派（query 会让整串匹配 404）。

## 通用规则

| 场景 | 检查点 |
| --- | --- |
| 启动 Electron | 清 `ELECTRON_RUN_AS_NODE`、`NODE_OPTIONS` |
| 元素 id | 先 grep 同名 id，再决定命名 |
| 注入桩通过但真实失败 | 优先怀疑协议层限制（method/body/header） |