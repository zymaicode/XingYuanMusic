// 复刻 bundle 内在用的 process shim（见 musicsdk.bundle.js L45-56）。
//
// 内核 musicSdk 是 Node/Electron 代码，`request.js` 等会读 process.env / process.platform。
// WebView 没有 process，用 esbuild inject 注入本文件。
//
// 版本号 2.12.6 是当年打包时落雪桌面端的版本，保持不变以免改动上游 User-Agent 行为。
export const process = globalThis.process || {
  versions: { app: '2.12.6' },
  env: { NODE_ENV: 'production' },
  platform: 'android',
  nextTick: fn => setTimeout(fn, 0),
};
