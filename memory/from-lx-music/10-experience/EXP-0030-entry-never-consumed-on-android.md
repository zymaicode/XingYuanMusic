# EXP-0030 —— Android 从不读 entry：基础设施齐全 ≠ 链路打通

- 日期：2026-11-13 ｜ 关键词：entry 未消费, 链路断点, 双端一致, 死代码

## 事件

做完 Windows 侧的 `DomViewHandle` 后，我检查 Android 侧能否渲染包，结果是：

```
core-kotlin 里 openStream / FileInputStream / 读 desc 的调用：0 次
```

**`entry` 至今只是 `Descriptor` 里的一个数据字段，全仓没有任何地方读它。**

更值得注意的是：**基础设施全都齐了**——

| 组件 | 状态 |
| --- | --- |
| `Validator`（类型白名单、必填 props） | 212 行，有测试 |
| `SchemaBridge`（契约解析） | 209 行，ERR-0015 已修 |
| `Renderer.render`（desc → ViewSpec） | 纯函数 |
| `ViewBinder`（ViewSpec → ViewHandle） | 170 行，有测试 |
| `FilePackageStore`（安全读盘） | 195 行 |

**每一个零件都能跑，但没有人把它们串起来。**

## 为什么这种缺口特别难发现

1. **所有单元测试都是绿的**——每个零件单独测都对；
2. 契约校验通过——`entry` 字段格式正确；
3. 文档里写着「Android 用 Renderer 消费 desc」——听起来已经做了；
4. 门禁查的是「字段有没有」「格式对不对」，**不查「这个字段有没有被消费」**。

这与 ERR-0015（契约从未生效）是同一族：**声明层自洽，执行层空转。**

## 修法：补一层编排，并让门禁能查到「有没有被调用」

新增两个类：

```kotlin
// PackageRender.kt —— 路径判定（与 Windows 的 pkg-render.mjs 同构）
sealed class PackageRender {
    data class Desktop(val path: String)
    data class Logic(val path: String, val descJson: String)
    data class Unavailable(val reason: String)
}

// PackageRenderer.kt —— 四步编排：读 → 解析 → 校验 → 绑定
class PackageRenderer(store, factory, schema) {
    fun render(pkgId, platformSupportDesktop = false): Result
}
```

关键设计：**失败返回 `Result.Failed(stage, reason)` 而不是抛异常**——
包是用户可卸载的外部数据，坏包不能让壳崩掉。

## 顺带踩到的坑：`parse(json)` 不取 root

`Desc.parse(json)` 把**整个文档**当成一个节点解析，不会自动取 `root` 字段。

desc.json 的形态是 `{ version, $evidence, root: {...} }`，直接交给 `parse` 会报
「缺少 type」（因为顶层没有 `type` 键）。

修法：先用**括号配平扫描**（跳过字符串内的花括号与转义）截出 `root` 的原始 JSON 片段，
再交给 `parse`。不「解析再序列化」，避免格式差异。

这条写了 6 个边界用例：嵌套花括号、字符串内的花括号、转义引号、缺 root、root 非对象、未闭合。

## 规则

### 1. 检查「字段是否被消费」，不只看「字段是否存在」

| 只查存在性 | 查消费 |
| --- | --- |
| `entry` 格式合法 | `entry` 被哪段代码读过 |
| 契约有 `platforms` | 平台声明是否真有对应渲染路径 |
| 有 `Renderer` 类 | `Renderer.render` 被谁调用 |

### 2. 基础设施齐全是一种错觉

零件都有测试，会让人以为「功能已实现」。
**判断依据应该是「端到端有没有一条被执行过的路径」**，而不是「零件是否存在」。

### 3. 编排层要显式失败，不抛异常

外部数据（包）的坏格式是常态，不是异常。
返回带 `stage` 的结构化失败，让调用方能决定是跳过、提示还是降级。

## 与既有经验的关联

| 条目 | 关系 |
| --- | --- |
| ERR-0015 | 契约从未生效 —— **同族**：声明自洽、执行空转 |
| EXP-0028 | 有 XML 不等于界面在 XML 里 —— 同族：**有类不等于被调用** |

## 落地

| 交付物 | 路径 |
| --- | --- |
| 路径判定 | `main/core-kotlin/src/main/kotlin/luolin/pkg/PackageRender.kt` |
| 四步编排 | `main/core-kotlin/src/main/kotlin/luolin/renderer/PackageRenderer.kt` |
| 用例（18 例） | `main/core-kotlin/src/test/kotlin/luolin/renderer/PackageRendererTest.kt` |
| Kotlin 总数 | 185 → **203** |
