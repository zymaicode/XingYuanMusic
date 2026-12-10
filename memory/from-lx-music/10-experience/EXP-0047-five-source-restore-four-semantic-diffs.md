# EXP-0047 —— 五源复原：四个环境语义差异

- 日期：2026-11-14 ｜ 关键词：落雪五源, AES/RSA 编码, CJS 混写, NoPadding

## 结果

| 源 | 加载 | 搜索 | 说明 |
| --- | --- | --- | --- |
| kw | ✅ | ✅ 3 条真实数据 | 需处理 CJS 混写 |
| kg | ✅ | ✅ 3 条 | 榜单 57 个 |
| tx | ✅ | ✅ 3 条 | 需 pako.constants |
| wy | ✅ | ⚠️ 加密链路通 | 搜索需服务端 cookie（上游限制） |
| mg | ✅ | ✅ 4 条 | — |

**落雪源码零改动。**

## 四个环境语义差异（都踩过）

### 1. 混写文件：既 require 又 export

`kw/decodeLyric.js` 第 1 行 `const { inflate } = require('pako')`，
但文件末尾是 `export default`。Babel/Metro 能跑，原生 ESM 不能。

我的判据一开始写「有 require 且无 import/export → CJS」，
结果这个文件**两个都有**，落到了未处理分支。

正确做法：对混写文件**注入 require**（用 createRequire），不改内容：

```js
const injected = 'import { createRequire } from "node:module";' +
  'const require = createRequire("' + fileUrl + '");' + source
```

### 2. createRequire 不经过 loader

注入的 `require` 走 CJS 解析，**loader 的 resolve hook 管不到它**，
所以 `require('pako')` 直接 MODULE_NOT_FOUND。

做法：注入的 require 先查垫片表：

```js
const require = (id) => {
  const target = shrms[id]
  if (target) return req(target)
  return req(id)
}
```

**另一个坑**：`createRequire` 要**文件路径**，不是 `file://` URL。
传 URL 报 "Cannot find module 'file:///...'"。

### 3. base64 字符串当密钥时，要先解码

落雪 `wy/utils/crypto.js:5-10`：

```js
const iv = btoa('0102030405060708')        // → base64 字符串
const presetKey = btoa('0CoJUm6Qyw8W8jud') // → base64 字符串
```

原生层收到的是 **base64 字符串**，会先解码成字节再当 AES key。

我按 UTF-8 处理 → 24 字节的 key（不是 16/24/32）→ 报
"Invalid initialization vector" / "wrong final block length"。

**同理 RSA**：落雪把补零后的 128 字节转 base64 传进去，
按 UTF-8 处理会把 172 字符当 172 字节 → "data too large for key size"。

判据：先 base64 解码，长度合法（16/24/32 或等于模长）就用解码结果。

### 4. NoPadding 要自己补零

Java 的 Cipher 在 `NoPadding` 下，Android Provider 会替调用方补齐到块边界。
Node 的 `setAutoPadding(false)` **只关闭填充，不补零** ——
长度不是 16 的倍数时 `cipher.final()` 抛 "wrong final block length"。

实测：eapi 的 data 是 115 字节 → 必须补到 128。

## `btoa` 的语义陷阱

```js
// ❌ 参数是字符串时会被当字节数组
export const btoa = fromByteArray = (x) => Buffer.from(x).toString('base64')

// ✅ 浏览器的 btoa：每个字符 = 一个字节（latin1）
export const btoa = (str) => Buffer.from(String(str), 'latin1').toString('base64')
```

`btoa` 和 `fromByteArray` **不是同一个东西**。混用会让 IV 变成错的字节，
而报错信息只说 "Invalid initialization vector"，完全不提 btoa。

## 规则

### 1. 加密垫片必须逐项验证中间值

不能只看「最后有没有报错」。要验：
- key 解出多少字节
- IV 解出多少字节
- 明文多少字节、是否对齐块边界
- 密文 base64 后多长

`encSecKey` 长度 256 是 RSA 1024 位的硬判据 —— 这条断言救了我。

### 2. 报错信息会指向错误的位置

| 报错 | 看起来像 | 实际是 |
| --- | --- | --- |
| `Maximum call stack size exceeded` | 落雪递归 | 垫片自递归 |
| `str.replace is not a function` | 落雪类型错 | pako 选项未模拟 |
| `Invalid initialization vector` | 落雪传错 IV | btoa 语义错了 |
| `data too large for key size` | key 太小 | 输入没 base64 解码 |

**共同点：错都在我这一侧。**

### 3. 上游限制要如实标注，不要硬凑

wy 的搜索需要服务端 cookie —— 这是**上游的访问控制**，不是我们没做对。
加密链路（weapi/eapi）已验证正确，就应该如实写「加密通、搜索需 cookie」。

## 落地

| 项 | 值 |
| --- | --- |
| `loader.mjs` | 加 CJS 识别 + 混写文件 require 注入（含垫片表） |
| `shim/pako.mjs` | 补 `constants` 全表 + `finishFlush` + `to:string` |
| `shim/native-crypto.mjs` | key/iv base64 解码 + NoPadding 手动补零 + RSA 输入解码 |
| `shim/quick-base64.mjs` | `btoa` 改 latin1 语义 |
| 测试 | `lx-restore-fivesrc.test.mjs` 7 例 |
| 全量 | 1955 → **1962** 全绿 |
