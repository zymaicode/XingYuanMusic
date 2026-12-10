# EXP-0043 —— 「统一」不是同一份架构，是同一份事实源

- 日期：2026-11-14 ｜ 关键词：设置页统一, schema 驱动, 键名漂移, 构建期同步

## 事件

用户强调过多次「设置页面必须统一」。我一开始以为架构已经统一了 ——
三端（TS 核心 / Windows 渲染 / Android）都有设置实现，都有 schema 校验。

实际核对后发现：**只有 Android 读 schema，另外两端各写各的**；
而且 Android 读的那份还夹着硬编码。

## Android 的四处硬编码，键名全对不上

| Android 硬编码 | 统一 schema | 结果 |
| --- | --- | --- |
| `playback.crossfade`（BOOLEAN） | `playback.crossfadeMs`（number） | 键名不同、类型不同 |
| `playback.bufferSeconds` | **不存在** | 手机上有、电脑上没有 |
| `playback.quality`（标准/较高/无损） | `playback.quality`（low/standard/high） | 值域完全不同 |
| `appearance.compactList` | **不存在** | 手机上有、电脑上没有 |

**用户切到另一个模式，设置项就换了一套。** 这是「统一」最直接的破坏。

## 做法

### 1. schema 补齐「给人看的字段」

schema 原来只有 `label`（标题），没有：

| 字段 | 缺了会怎样 |
| --- | --- |
| `optionLabels` | 界面显示 `dark` / `standard` 而不是「深色」/「标准 320k」 |
| `unit` | 显示 `8000` 而不是 `8000 ms` |

`loadSettingsSchema` 的白名单把它们过滤掉了 —— 所以补 schema 还不够，**还要改校验器收**。

### 2. Android 改为解析同一份 JSON

```kotlin
fun loadFromAssets(context: Context): List<SettingGroup> {
    val text = context.assets.open("settings-schema.json")...
    return parse(text)
}
```

读不到时**抛错而不是返回空列表**：空设置页看起来像「还没做」，
实际是资源没打进包 —— 两者必须能区分。

### 3. 构建期同步，不手工放一份

```kotlin
copy {
    from(layout.projectDirectory.dir("../contracts"))
    include("settings-schema.json", "schema.json")
    into(layout.projectDirectory.dir("src/main/assets"))
}
```

手工放进 assets 的那份会与 `main/contracts` 漂移 ——
表现是「电脑端有 5 个分组、手机端还是旧 2 个」，**且没有任何报错**。

### 4. 测试用同构 fixture，不走另一条路径

`SettingsSchema.fixture()` 内置一份**与真实 schema 同构的最小 JSON**，
走同一条 `parse()`。这样单测验证的是解析器与渲染器，
而不是「一份手写的、可能与真实 schema 漂移的数据」。

## 规则

### 1. 「有实现」不等于「统一」

三端都有设置页 ≠ 三端看到的是同一套设置。
**判据只有一个：它们是否读同一份事实源。**

### 2. 硬编码的数据，键名会先分叉

看 Android 那四项：两个键名变了（crossfade→crossfadeMs）、
两个键**根本不存在**、一个值域完全不同。

手写的数据不会立刻错，但会以每次改动为一步慢慢漂移，且不报警。

### 3. 显示文案也是事实源的一部分

「深色」这个词不该出现在任何一端的代码里，只该出现在 schema。
否则改口径要改三处，且必然漏一处。

### 4. 资源缺失要抛错，不要静默空

```
读不到 assets → 空列表 → 界面空白 → 看起来像「功能没做」
读不到 assets → 抛错 → 日志明确 → 立刻知道是打包问题
```

空列表把「配置问题」伪装成「未实现」，这是最难排查的一类。

## 落地

| 项 | 值 |
| --- | --- |
| `contracts/settings-schema.json` | v1.0.0 → v1.1.0，13 项全部带 `optionLabels`/`unit` |
| `core-ts/src/settings.mjs` | 白名单收 `optionLabels`（要求覆盖所有 options）与 `unit` |
| `shell-android/SettingsSchema.kt` | 新增：JSON 解析 + `loadFromAssets` + `fixture` |
| `shell-android/SettingsScreen.kt` | 删除全部硬编码；enum 显示 label 回传存储值；数值按 step 分档 |
| `shell-android/build.gradle.kts` | 构建期从 `main/contracts` 同步两份 JSON 到 assets |
| 真机 | 主题「深色/浅色」、音质「流畅 128k/标准 320k/无损 FLAC」、淡入淡出「0 ms」，与电脑端一致 |
| 全量 | 1908 例全绿 |
