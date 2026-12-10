# EXP-0042 —— 两套契约并存时，合并比二选一安全

- 日期：2026-11-14 ｜ 关键词：provider 契约, 别名, capabilities 分层, 破坏性变更

## 事件

做 T-039「Provider 共同底座」时，我把三个 provider 的注册键从
`netease-pc` / `kugou-lite` / `qqmusic` 改成了实体 source `wy` / `kg` / `tx`。

结果 **13 条测试立刻红**。

## 为什么

仓库里同时存在两套 provider 契约，各有真实调用方：

| 套 | 用途 | 方法 | id 口径 |
| --- | --- | --- | --- |
| **旧（raw）** | 请求构造，逐字段对齐上游 | `buildSearchRequest` / `buildVkeyRequest` / `buildUnsupported` / `endpoints` / `cgi` | 取证目录名 |
| **新（adapter）** | 对外稳定接口 | `search` / `songUrl` / `lyric` / `toSong` | 实体 source `tx` / `wy` / `kg` |

我直接改名 = 删掉旧套 = 破坏性变更。

## capabilities 也有两个口径

网易云 `search` 到底开不开？

| 口径 | 值 | 回答的问题 |
| --- | --- | --- |
| `capabilities.search` | `true` | 端点**取证**了吗？—— 是 |
| `runtime.search` | `false` | 能力**能用**吗？—— 不，`encSecKey` 的 RSA 段未实现 |

**两个值都对，只是回答不同的问题。** 合并成一个布尔值必然抹掉一方。

## 做法

```js
function mergeProvider(adapter, raw) {
  const merged = Object.assign({}, raw, adapter)   // adapter 优先
  merged.capabilities = { /* 取证口径，来自 raw */ }
  merged.runtime = { /* 运行口径，来自 adapter */ }
  return Object.freeze(merged)
}
```

再加别名表，让旧 id 仍能取到（`netease-pc` → `wy`、`kugou-lite` → `kg`、`qqmusic` → `tx`）。

别名**不写进** `providerOrder`、不出现在 `listCapabilities()` 里 ——
否则「一个 provider 两个名字」会继续扩散。

## 规则

### 1. 改公共标识前先 grep 调用方

provider 的 id、事件名、字段名、文件路径 —— 都算公共标识。
改名之前：grep 整个 tests/ 与 main/，确认没有第二个消费者。

### 2. 保留别名，而不是直接改名

别名是**有成本的**（两个名字并存会让人不知道该用哪个），
但比「静默 13 条测试变红」成本低得多。

### 3. 一个布尔值回答不了两个问题

看到「A 说 true，B 说 false」先别急着判定谁错。
问：**它们回答的是同一个问题吗？**

本例中「端点取证」与「能力可用」是两个问题，硬合并会丢掉信息。

### 4. 测试红不一定是测试错

这 13 条不是「旧测试过时了」，而是**我的改动破坏了既有契约**。
先想清楚哪一方才是该改的，再动手。

## 落地

| 项 | 值 |
| --- | --- |
| `main/src/provider/contract.mjs` | 新增：契约定义 + 校验器（与 tests 同构但互不 import） |
| `main/src/provider/*/adapter.mjs` | 新增 3 个：统一 `search`/`songUrl`/`lyric`/`toSong` |
| `main/src/provider/index.mjs` | 重写：合并 raw+adapter、别名表、`selfCheck()` |
| `tests/20-api-contract/provider-registry.test.mjs` | 新增 12 例 |
| 全量 | 1896 → **1908**，全绿 |
