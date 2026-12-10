# EXP-0033 —— 真机上第一次跑，暴露了三个静态测试全绿却致命的缺陷

- 日期：2026-11-13 ｜ 关键词：真机验证, 类型映射不全, 样式未落地, adb push 并入

## 背景

Android 渲染链路此前所有测试都是绿的：

| 测试 | 结果 |
| --- | --- |
| Kotlin 220 例（PackageRenderer / ShellRender / RealPackage） | 全 PASS |
| JS 1880 例（含 android-capability-parity 6 例） | 全 PASS |
| 门禁（evidence / layers / docs / DoD） | 全 PASS |

**但真机上第一个包就渲染不出来。**

## 缺陷一：类型映射只覆盖 6/12

```
包渲染失败（bind）：未知节点类型: window
  （已知: text, image, row, stack, list, component）
```

`AndroidWidgetMap.TYPE_TO_KIND` 只有 6 类，契约允许 12 类。
**任何真实包的根节点都是 `window`，所以一个都渲染不出来。**

为什么测试没抓到：
- Kotlin 单测只测了**已映射的那 6 类**——自己测自己，必然绿；
- 没有任何断言说「映射表必须覆盖契约枚举」。

## 缺陷二：`class` 属性被当普通属性丢掉

渲染成功后，界面显示的是**无样式的裸文本**。

原因：`desc.json` 里每个节点都带 `class`（CSS 类名），
但 `AndroidWidgetMap.propSetter` 没有 `class` 的映射，于是它进了 `unmappedProps` 被忽略。

后果：**所有视觉样式全部失效**，包括颜色、间距、字号。
结构对、视觉全错 —— 而 logcat 说「渲染成功」。

## 缺陷三：`adb push` 是并入不是替换

验证 kugou 时，日志说 `包渲染成功：pkg=kugou`，但界面显示的是 qqmusic 的内容。

根因：

```powershell
adb push main/pkgs/kugou /data/local/tmp/luolin-pkg
# 目标已存在时，会把 kugou/ 放进 luolin-pkg/kugou/，而**不清空原有文件**
# 于是 luolin-pkg/desc.json 还是上一次 qqmusic 的，
# cp -r luolin-pkg/* 就把 qqmusic 的 desc.json 盖到了 kugou 目录
```

**这不是「截图串了」，是磁盘上的数据真的被污染了。**
查证方式：读 `files/packages/kugou/desc.json` 的第一个字段，
发现是 `main-desk-root`（qqmusic 的根 id）而不是 `kg-nav`。

修法：每个包用**独立临时目录** + push 时用 `源目录/.`，并先 `rm -rf`。

## 规则

### 1. 映射表的完整性必须由「对照契约」的用例保证

```
自己测自己 → 必绿
对照契约测 → 才能发现漏项
```

落地：`tests/50-e2e/android-capability-parity.e2e.test.mjs`（6 例），
从 `schema.json` 读枚举，逐个断言 Kotlin 映射表里有对应项。

### 2. 「渲染成功」不等于「界面正确」

| 层次 | 证据 |
| --- | --- |
| 结构渲染 | logcat：`包渲染成功` |
| **视觉落地** | **截图 + 像素级观察** |

渲染日志只能说「节点树建起来了」，说不出「看起来对不对」。
**必须看图。**

### 3. adb push 到已存在目录会并入

用在真机部署上的通用规则：

```powershell
$tmp = "/data/local/tmp/pkg-" + $pkg
adb shell "rm -rf $tmp"              # 先清
adb push "main/pkgs/$pkg/." $tmp     # 用 /. 表示「内容」而非「目录」
adb shell "run-as $app mkdir -p files/packages/$pkg"
adb shell "run-as $app sh -c 'cp -r $tmp/* files/packages/$pkg/'"
```

## 一个持续存在的边界（已记录，不假装解决）

当前 Android 样式落地**不支持 `grid-template-columns`**：
酷狗的 2×2 网格布局在真机上仍是纵排。

这是 Android 原生 View 系统的限制（要真网格得用 GridLayout 或 ConstraintLayout），
不是解析器缺陷。`CssClassRules` 遇到不支持的选择器会整条跳过，不会错误套用。

## 落地

| 项 | 值 |
| --- | --- |
| 修 1 | `AndroidWidgetMap` 补至 12 类 + `WidgetKind` 补 BUTTON/EDIT_TEXT |
| 修 2 | `AndroidViewHandle` 保留 `declaredType`（kind 是多对一的）+ 新增 `applyStyle` |
| 修 3 | 新增 `CssClassRules.kt`（纯 JVM CSS 类规则解析） |
| 新增测试 | `android-capability-parity` 6 例（JS）+ `CssClassRulesTest` 16 例（Kotlin） |
| 真机证据 | `tests/_reports/device/` 下 8 张截图 |
| 用例 | JS 1874 → **1880**；Android 单测 22 → **38** |
