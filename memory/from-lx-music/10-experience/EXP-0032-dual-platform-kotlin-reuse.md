# EXP-0032 —— 让同一份 Kotlin 源码在桌面与 Android 双端编译

- 日期：2026-11-13 ｜ 关键词：双端复用, java.nio 不可用, 反射兜底, 拆分而非分叉

## 问题

Android 要渲染包，必须用 core-kotlin 的 `PackageRenderer`。但它依赖的三个文件在 Android 上编译不过：

| 文件 | 不可用的 API |
| --- | --- |
| `Validator.kt` | `Files.readString`（Java 11，API 26 无）、`SchemaBridge.defaultPath()` 的 `Path` |
| `PackageStore.kt` | 同文件的 `PackageInstaller` 依赖 `ShellIntegration`（`CompletableFuture`） |
| `SchemaBridge.kt` | `Path` / `Paths` |

**目标：不要分叉。** 分叉意味着两端各有一份 `Validator`，然后它们必然漂移。

## 三种做法与取舍

| 做法 | 问题 |
| --- | --- |
| A. 复制一份 Android 专用 `Validator` | **分叉**：两份逻辑，改一处漏一处 |
| B. 用 reflection 包住所有 `java.nio` 调用 | 过度设计，每个 IO 点都要包一层 |
| C. **把纯逻辑与平台 IO 拆开，复用纯逻辑** | 需要一次性的结构拆分 |

选 **C**。落地成四处改动：

### ① `Files.readString` → `readAllBytes` + 显式解码

```kotlin
String(Files.readAllBytes(path), StandardCharsets.UTF_8)
```

语义完全等价，`readAllBytes` 在 Android API 26 上可用。

### ② `PackageStore.kt` 拆成 `PackageStoreApi.kt`（接口）+ 原文件（`PackageInstaller`）

Android 只需要 5 个方法的接口，不需要安装器。

### ③ `SchemaBridge.kt` 拆出 `SchemaInfo.kt`（纯数据类）

`SchemaInfo` 无任何 IO 依赖，`Validator` 需要它。

### ④ `Validator` 的契约来源改为可注入

```kotlin
Validator.installContractSource { loadContractInfoFromText(assetsText, "assets/schema.json") }
```

**关键：解析逻辑不分叉** —— 两端都走 `loadContractInfoFromText(text, source)`，
只有「怎么拿到 text」不同（桌面读文件 / Android 读 assets）。

## 踩到的坑：`SchemaBridge` 在 Android 编译期不存在

`cachedContract` 的原实现是 `lazy { loadContractInfo(SchemaBridge.defaultPath()) }`。
`SchemaBridge` 不在 Android 的复制清单里 → **编译期就 Unresolved reference**。

方案：默认来源用**反射**调用。

```kotlin
private fun defaultDesktopSource(): SchemaInfo = try {
    val bridge = Class.forName("luolin.renderer.SchemaBridge")
    val instance = bridge.getField("INSTANCE").get(null)
    val p = bridge.getMethod("defaultPath").invoke(instance) as java.nio.file.Path
    loadContractInfo(p)
} catch (error: Throwable) {
    degradedInfo(...).copy(source = "unset")
}
```

**这里必须用反射，不能直接引用**：否则 shell-android 编译失败。
代价是桌面端多一次反射（结果被缓存），收益是**同一份 `Validator.kt` 两端都能编**。

## 一个中途走错的判断

改完注入后我先写的是：

```kotlin
if (source == null) degradedInfo("契约来源未注入").copy(source = "unset")
}
```

结果 **2 条既有用例立刻失败**（`contractTypesAreUsedNotBuiltinFallback`、
`contractEnumMatchesValidatorWhitelist`）。

原因：我把「Android 需要显式注入」错当成了「所有平台都必须显式注入」。
桌面端 250+ 条用例与所有既有调用方都依赖「不注入也能拿到契约」。

**修法**：保留桌面默认（反射），只在 Android 侧显式覆盖。

**这两条用例失败是本轮最有价值的信号** —— 它们拦住了一个会让所有桌面调用方
静默降级到 BUILTIN 的改动（正是 ERR-0015 的形态）。

## 规则

### 1. 复用靠拆分，不靠复制

| 复制 | 拆分 |
| --- | --- |
| 两份 `Validator`，改一处漏一处 | 一个 `Validator`，IO 从入口注入 |
| 编译都能过 | 编译都能过 |
| **必然漂移** | 不会漂移 |

### 2. 平台差异收敛到「入口」，不要扩散到「逻辑」

三个差异点全部收敛为「怎么拿到数据」：
- 契约文本：读文件 vs 读 assets；
- 包内容：`FilePackageStore` vs `AndroidPackageStore`；
- 契约默认来源：直接引用 vs 反射。

**解析、校验、绑定三步完全共用。**

### 3. 反射是双端编译的合法手段，但要写明代价

反射解决的问题是「编不过」，不是「设计不好」。
使用时必须注释：为什么不能直接引用、代价是什么、什么情况下该去掉。

## 落地

| 项 | 值 |
| --- | --- |
| 新增 | `PackageStoreApi.kt`、`SchemaInfo.kt`（core-kotlin） |
| 新增 | `AndroidPackageStore.kt`、`AndroidPackageRenderer.kt`（shell-android） |
| 改动 | `Validator` 契约来源可注入 + `readAllBytes`；`ShellActivity` 支持包渲染 |
| 复制清单 | `Desc/ViewBinder/Validator/PackageRenderer/SchemaInfo` + `PackageStoreApi/PackageRender` |
| 用例 | Kotlin 215 → **220**（+5 契约注入） |
| APK | 899KB，`assets/schema.json` 已打入，`launchable-activity` 可启动 |
