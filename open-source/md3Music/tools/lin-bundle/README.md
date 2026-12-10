# lin-bundle — 构建 `assets/lin/musicsdk.bundle.js`

> 这个目录存在的唯一理由：**让 bundle 可复现**。

---

## 为什么必须要有它

`musicsdk.bundle.js` 是 esbuild 预编译产物，把落雪内核 `musicSdk` 与 WebView shim 内联成单个 IIFE。

历史上没有留下构建脚本，导致过一次 P0 事故：

```
shim/lyric-utils-kg.js  升级成真实 decodeKrc
        ↓
bundle 里仍是旧的 throw 占位（没人重新打包）
        ↓
歌词全链路死掉：所有歌显示「暂无歌词」
```

当时的补救是**手工**把 `decodeKrc` 补丁进 bundle（316KB）。手工作业不可复现，
下次改 shim 还会掉进同一个坑。现在把构建固化成脚本。

---

## 用法

```bash
cd open-source/md3Music/tools/lin-bundle
npm install      # 首次（只装 esbuild）
npm run build    # 产出 assets/lin/musicsdk.bundle.js
```

构建后**必须**跑校验：

```bash
cd ../../..                      # 仓库根
node testing/rust-migration/verify-lin-bundle.mjs
```

校验会挡住 5 类问题：导出缺失、KRC 解码退化回占位、zlib 缺失、平台覆盖不足。

---

## 目录结构

```
tools/lin-bundle/
  entry.js                    ← 导出面（search/getLyric/getPic/getPlaylist/searchPlaylists/sources）
  build.mjs                   ← esbuild 配置
  shims/
    process-shim.js           ← 注入 process（内核读 process.env / platform）
    renderer-store.js         ← @renderer/store 占位
    renderer-utils.js         ← @renderer/utils 转发到 vendor
  vendor/lx-kernel-desktop/   ← 落雪内核源码（只读，93 文件 0.43MB）
```

---

## 别名映射（内核是 Node / Electron 代码）

| 内核 import | 映射到 | 原因 |
| --- | --- | --- |
| `node:zlib` / `zlib` | `assets/lin/musicsdk-shim/zlib.js` | WebView 无 Node zlib |
| `node:crypto` / `crypto` / `crypto-js` | `musicsdk-shim/crypto.js` | 无 Node crypto |
| `node:dns` / `dns` | `musicsdk-shim/dns.js` | 无 DNS |
| `@common/utils/lyricUtils/kg` | `musicsdk-shim/lyric-utils-kg.js` | KRC 解码 |
| `@renderer/store` | `shims/renderer-store.js` | Electron 状态占位 |
| `@renderer/utils` | `shims/renderer-utils.js` | 转发 vendor |

**内核源码一字不改**（这是项目的硬约束：不改 vendor）。所有适配都在别名层完成。

---

## 产物验证记录（2026-12-10）

| 项 | 值 |
| --- | --- |
| 构建大小 | 300.8KB（手工补丁版 316.1KB） |
| 防复发脚本 | 10/10 通过 |
| 真机源装载 | `builtin:fish -> kw,kg,tx,wy,mg` |
| 真机搜索 | 84 条，1662ms |
| 真机歌词 | `内置 kg 命中 382 字符`，页面正常渲染 |

---

## 注意

- `vendor/` 是落雪内核的只读副本。**不要改里面任何文件**，需要适配请加别名或 shim。
- `node_modules/` 不入库（已在 .gitignore）。
- 改完 `assets/lin/musicsdk-shim/*.js` **必须**重新 `npm run build`，否则运行时用的是旧内联版本。
