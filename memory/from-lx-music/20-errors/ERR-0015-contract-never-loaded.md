# ERR-0015 —— 契约存在但从未生效：降级被写成了「正确行为」

- 日期：2026-11-13 ｜ 关键词：契约失效, 静默降级, 测试写反, SSOT

## 事件

排查「契约类型枚举与实现不一致」时，发现更底层的问题：

**main/contracts/schema.json 从来没有被真正加载过。**

## 证据

SchemaBridgeTest.kt:56-63：

```kotlin
@Test
fun realSchemaWithoutEntityDegradesToBuiltin() {
    val info = SchemaBridge.load()
    assertTrue(info.degraded, "当前契约里没有 screen-desc 实体，必须降级而不是抛错")
    assertEquals(SchemaBridge.BUILTIN.types, info.types)
    assertEquals("builtin", info.source)
}
```

**这条用例断言「降级是正确行为」，等于把 bug 固化成了规格。**

## 为什么降级（真实原因）

extractTypes 取的是：

```kotlin
entity["properties"]["type"]["enum"]
```

但 schema 里 entities.screen-desc 的结构是：

```json
"screen-desc": {
  "properties": {
    "root": { "$ref": "#/nodes/screen-node" },
    "version": {...},
    "warnings": {...}
  }
}
```

它的类型在 properties.root.$ref 指向的 nodes.screen-node 里，而 SchemaBridge 不解 $ref（全文 $ref 出现 0 次）。

于是 extractTypes 返回空集 → 走 degraded() → 回落到 BUILTIN_TYPES。

## 后果：契约与实现各说各话，且无人察觉

| 来源 | 节点类型枚举 |
| --- | --- |
| 契约 nodes.screen-node.type.enum | window, page, section, row, column, stack, text, image, button, input, list, component（12） |
| 实际生效 Validator.BUILTIN_TYPES | row, stack, text, image, list, button, input, video, record, lyric, waveform（11） |

差异不是「缺 4 个」那么简单：

| 只在契约里（实现会拒绝） | 只在实现里（契约会拒绝） |
| --- | --- |
| window page section column component | video record lyric waveform |

**5 个合法类型被实现拒绝，4 个非法类型被实现接受。**

## 更深一层：那 4 个非法类型违反契约设计意图

契约 L11 的 mediaComponents 注释写得很明确：

> 需要逐帧自绘或直接操作音视频会话的界面能力（录制、歌词、波形、视频、手势、浮层）
> 一律由 type=component 的预置组件承载，通过 props.kind 指定，不新增节点类型。

即正确写法是 {type:component, props:{kind:video}}，不是 {type:video}。

Validator.BUILTIN_TYPES 里的 video/record/lyric/waveform 是设计违规。

## 一个反直觉的发现

main/pkgs/basic/desc.json 用的是 window / column / list / button / text —— 全是契约合法类型，没有那 4 个非法的。

**也就是说：契约一旦真的生效，desc.json 反而能过；现在能过只是因为一直降级到 BUILTIN，而 BUILTIN 恰好也包含那些类型。**

「碰巧能过」比「明确失败」更危险。

## 规则

### 1. 「优雅降级」不能降级掉 SSOT

降级适合可选依赖失败（网络、缓存、扩展）。
但契约是 SSOT，它的失败不能静默降级到内置默认——那等于允许实现脱离契约运行。

正确做法：
- 开发/测试环境：契约解析失败 → 直接失败，逼你修；
- 生产环境：可降级，但必须报警 + 记录 degraded 状态，且降级行为本身要能被观测。

### 2. 测试不能断言「已知缺陷是正确行为」

这条用例的命名 realSchemaWithoutEntityDegradesToBuiltin 暴露了问题：
名字里就写着「真实契约没有这个实体」，但事实是有的。

写测试时如果发现自己在给一个「看起来不对但没报错」的行为找理由，
应该先怀疑实现，而不是给缺陷写规格。

### 3. 契约测试必须断言「契约真的被加载」

最低要求：

```kotlin
assertFalse(info.degraded)
assertEquals("schema", info.source)
```

只要这两行存在，本 bug 一天都活不下来。

### 4. 集合一致性要用「包含」而非「相等」

```kotlin
assertTrue(contractTypes.containsAll(BuiltinTypes))
```

这条会立刻失败，指出「实现有契约没有的类型」。

## 与既有经验的关联

| 条目 | 同一族 |
| --- | --- |
| EXP-0012 | 静默失败（状态码 200 但无数据） |
| EXP-0018 | CSS 声明了但没生效 |
| ERR-0015 | 契约存在但没生效，且被测试固化为正确 |

共同点：系统在「看起来正常」的状态下运行错误逻辑。

## 补充（platform-docs 的实测，2026-11-13）

### 修复后的验证数据

`extractTypes` 增加 `$ref` 解析路径后：

```
契约 entities.screen-desc.properties.type        → 不存在（确认不是直接写）
契约 entities.screen-desc.properties.root.$ref   → "#/nodes/screen-node"
解析结果 types（12 种）                          → window page section row column stack
                                                    text image button input list component
Validator.BUILTIN_TYPES（12 种）                 → 与上完全一致
双向差集                                         → 均为空集
```

`SchemaBridge.load()` 实测 `degraded=false`、`source="schema"`。

### 一个诊断方向反了的实例（值得记）

我第一次的判断是「**契约缺 4 个类型，该给契约补上**」。若照那个方向做：

```
契约 type enum += video, record, lyric, waveform
```

**那就把违反契约意图的设计正式写进了契约，从此再也纠不回来。**

正确的方向是从 `BUILTIN` 删掉那 4 个。判断依据不是「哪边数量少」，而是**契约 L11 的意图段**：
数据结构告诉你「两边不一样」，意图告诉你「哪边错」。

### 落地时的三个具体守卫

| 守卫 | 位置 | 作用 |
| --- | --- | --- |
| `$ref` 解析只支持 `#/nodes/<name>` | `SchemaBridge.resolveNodesRef` | 故意不做通用 JSON Pointer——契约只用这一种形态，通用实现会掩盖结构漂移 |
| `realSchemaLoadsSuccessfully` | `SchemaBridgeTest` | 断言**不得降级**且 `source=="schema"`，这两行就能让本 bug 存活不过一天 |
| 双向差集断言 | `node-types.contract.test.mjs` + `builtinTypesMustBeSubsetOfContractEnum` | 同时断言 `BUILTIN ⊆ 契约` 和 `契约 ⊆ BUILTIN`，任一侧漂移立刻报错 |

### 顺带修正一条方法论

「降级了但不抛错」这个观察**不能**用来证明「降级是对的」。
要问的是：**降级的前提成立吗？** 本例前提是「契约缺失」，而契约文件在、实体在、枚举在——
前提从未成立，所以那不是降级，是**解析器缺陷被包装成了设计**。
