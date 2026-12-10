# EXP-0021 —— 同一份事实散在四处：一次契约变更暴露的四份硬编码清单

- 日期：2026-11-13 ｜ 关键词：SSOT, 硬编码清单, 契约变更, 波及面, manifest

## 事件

把 `package-manifest.entry` 从字符串改为对象、新增 `platforms` 数组。
**契约改一处，实现里却有四处各自硬编码了同一份字段清单**，逐处碰壁。

## 四份清单（全部在同一次改动中被发现）

| # | 位置 | 清单 | 症状 |
| --- | --- | --- | --- |
| 1 | `main/contracts/schema.json` | `package-manifest.properties` | 契约本身（唯一事实源） |
| 2 | `main/core-ts/src/packages.mjs` `SIGNED_MANIFEST_FIELDS` | 参与签名的字段 | 漏 `platforms` → 平台声明可被篡改而不影响验签 |
| 3 | `main/core-ts/src/packages.mjs` `CONTRACT_FIELDS` | 送进 `validateShape` 的字段 | 漏 `platforms` → 校验视图缺字段 |
| 4 | `tools/pkgpack/index.mjs` `serializeManifest` | 确定性序列化的字段 | 漏 `platforms` → 不进 manifest |
| 5 | `main/core-ts/src/catalog.mjs` `manifestOf` | 无快照条目的构造 | `entry` 仍是字符串、缺 `platforms` |
| 6 | `main/core-ts/src/packages.mjs` `checkManifest` | 手工字段校验 | `typeof entry !== 'string'` 直接拒 |

**共 5 处实现 + 1 处契约。**

## 为什么难发现

每一份清单单独看都是「对的」——它列的是「我这个函数关心的字段」。
**只有当契约变更时，才暴露出它们其实是同一份事实的五个副本。**

而且失败方式是**级联的**：改完 1 和 4，仍然 `E_MANIFEST_INVALID`，
因为 2、3、5、6 还各挡一道。每修一处，失败数从 106 → 34 → 5 → 0，
**每一轮都以为「应该好了」**。

## 规则

### 1. 契约变更必须「按引用清单搜一遍」

改契约字段前，先搜代码里是否**手动列举过该字段集合**：

```bash
# 搜字段名相邻出现的地方（硬编码清单的特征）
rg "entry.*capabilities|capabilities.*minCoreVersion" --type js
```

本项目里这个模式一次命中了 4 处。

### 2. 白名单应当从契约派生，不该手抄

理想形态：

```js
const CONTRACT_FIELDS = Object.keys(schema.entities['package-manifest'].properties)
```

手抄的白名单是「契约的影子」，影子和本体必然分叉。

**但注意**：签名白名单**不能**直接派生——它要排除「打包后派生」的字段
（`sha256`/`sizeBytes`），否则形成 `manifest→zip→sha→manifest` 循环。
所以准确说法是：**能派生的派生，必须手写的写明理由并加用例钉住**。

### 3. 契约变更的验收要「双向」

正向：契约接受 ⇒ 实现接受。
反向：契约拒绝 ⇒ 实现拒绝。

本项目已有 `schema-sync.test.mjs` 做双向，因此最终收敛是可靠的
（它一开始也红了，因为 fixture 没跟上）。

## 级联失败的排查方法

不要看「第一个失败」，要看**失败消息的分布**：

```
106 → 34 → 5 → 0
```

每次收敛后**重新统计分布**，能立刻看出「还剩几道独立的闸门」。
只看单个报错会陷入「修一个冒一个」的错觉。

## 相关

- EXP-0020（门禁误报：逐文件判定）
- ERR-0015（契约从未生效）
- 用例：`manifest-entry.contract.test.mjs`（5 例）、`schema-sync.test.mjs`（8 例）
