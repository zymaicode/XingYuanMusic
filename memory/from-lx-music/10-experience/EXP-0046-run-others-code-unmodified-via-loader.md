# EXP-0046 —— 让别人的代码原样跑：loader 而非改源码

- 日期：2026-11-14 ｜ 关键词：单向适配, Node loader, 垫片, 落雪音源, RN 环境假设

## 背景

用户要求：**落雪音源 100% 复原，不适配、不重写、不近似**。

这推翻了我此前的思路。前一版方案是「把落雪改成适配我们」——
给 232 处 import 加 `.js`、把 `flac24bit` 改名成 `hires`、把 `singer` 改成数组。

**那不是复原，是重写。**

## 真正的障碍（实测）

落雪是 React Native 项目，它的模块解析依赖 babel 的 `module-resolver`：

| 障碍 | 数量 | Node 为什么不支持 |
| --- | --- | --- |
| 相对 import 无扩展名 | **232 处** | Node ESM 不做扩展名猜测 |
| `@/` 别名 | 5 处 | Node 不认别名 |
| RN 原生模块 | 6 类 | RN 专有 |
| `process.versions.app` | 1 处 | **RN 专有字段** |

## 解法：loader + 垫片，一行都不改落雪

```
main/src/vendor-adapter/
  loader.mjs      resolve hook：补扩展名 + 解析别名
  register.mjs    --import 入口：先补环境再注册 loader
  shim/           9 个垫片（RN 模块 / TS 配置 / 环境变量）
```

落雪源码零改动。所有适配都在 `vendor-adapter/` 里 —— **那是我们的代码**。

## 五个必须记下的技术细节

### 1. Node 24 能直接吃 `.ts`

`utils/index.ts` 是 TypeScript，被所有音源引用。以为要引构建链，
实测 Node 24 的 type-stripping 直接能加载：

```js
await import('.../src/utils/index.ts')  // OK
```

**先测再决定** —— 我差点为此引入整套 tsc。

### 2. `pako` 的 `{ to: "string" }` 选项必须模拟

落雪 `kg/util.js:14`：

```js
const result = pako.inflate(buf_str, { to: 'string' })
```

pako 认这个选项直接返回字符串；`node:zlib` 不认，返回 Buffer。
不处理的话下游 `str.replace(...)` 报 "str.replace is not a function" ——
错误信息完全没提 pako，排查方向会被带偏。

### 3. 垫片里最容易犯的错：自递归

```js
// ❌ 无限递归：导出声明遮蔽了全局 setTimeout
const BackgroundTimer = { setTimeout: (fn, ms) => setTimeout(fn, ms) }
export const { setTimeout } = BackgroundTimer

// ✅ 先抓住全局引用
const g = globalThis
const BackgroundTimer = { setTimeout: (fn, ms) => g.setTimeout(fn, ms) }
export const setTimeout = BackgroundTimer.setTimeout
```

报错是 `Maximum call stack size exceeded`，看起来像落雪的问题，
实际是我垫片的 bug。**栈里全是同一行时，先怀疑自己。**

### 4. CJS 包的默认导出，在 TS 文件里会变形

`he` 是 CJS 包。直接映射到 `he.js` 时，纯 JS 文件拿到的是正确对象，
但 **`.ts` 文件里 `import he from "he"` 拿到的是命名空间包装**，`he.decode` 是 undefined。

解法：加一层转发垫片，用 `createRequire` 拿真正的 CJS 导出作为 default。

### 5. RN 专有环境字段要补

`request.js:143` 读 `process.versions.app`（RN 的 App 版本号）。Node 里是 undefined。

它不在落雪的 bug 范围内 —— 是我们**没提供这个环境**。
补在我们这一侧（`shim/rn-env.mjs`），落雪不动。

## 结果

| 能力 | 状态 |
| --- | --- |
| 搜索 | ✅ 真实数据（发如雪 / 周杰伦 / 4 档音质） |
| 榜单 | ✅ 57 个 |
| 歌词 | ✅ 1451 字符（含 krc 解压） |
| 取址 | ✅ 按设计抛错（脚本未接） |

**关键收获**：落雪实体的 `_types` 带着每档音质的 hash ——
这正是我自研时丢掉的东西。复原拿回了它。

## 规则

### 1. 「不改」不等于「做不到」

不能改源码时，第一反应常是「那就只能重写」。
实际上**运行时（loader / 垫片 / 代理 / 拦截）能解决大部分环境差异**。

### 2. 适配层的代码属于我们，可以随便写

`vendor-adapter/` 是我们的领土。在那里怎么写都行 —— 只要不改被适配方。

**界限清晰：改的是谁的代码。**

### 3. 报错信息会误导方向

`Maximum call stack size exceeded` → 看起来像落雪递归；实际是垫片自递归。
`str.replace is not a function` → 看起来像落雪类型错；实际是 pako 选项未模拟。

**栈里反复出现同一行时，那一行就是你写的。**

## 落地

| 项 | 值 |
| --- | --- |
| `main/src/vendor-adapter/loader.mjs` | resolve hook（扩展名 + 别名 + 转发） |
| `main/src/vendor-adapter/register.mjs` | `--import` 入口 |
| `main/src/vendor-adapter/shim/` | 9 个垫片 |
| `tests/30-platform-compat/lx-restore.test.mjs` | 10 例验收 |
| 落雪 vendor | **零改动** |
| 全量 | 1945 → **1955** 全绿 |
