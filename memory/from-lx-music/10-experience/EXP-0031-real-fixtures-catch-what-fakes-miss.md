# EXP-0031 —— 真实数据测试抓到假包测试抓不到的东西

- 日期：2026-11-13 ｜ 关键词：真实夹具, 假包, 空 ImageView, 静态占位

## 事件

给 Android 侧补了 `PackageRenderer` 后，我先用**内存假包**写了 18 条用例，全绿。
然后把 `ShellIntegration.render` 接上，又写了 8 条，也全绿。

接着写第三组：**用仓库里的真实包**（`main/pkgs/*`）跑一遍。

第一条就红了：

```
qqmusic 应渲染成功，实际：
Failed(stage=validate,
  reason=MISSING_PROP @ $/children[1]/children[0]/children[0]/children[0]/children[0]/children[0]
         ：类型 image 缺少必需属性：src)
```

## 根因：空 ImageView 在 desc 里必须有静态占位值

`qqmusic` 的 `hall-top-banner` 来自 `zt.xml` 行 3：

```xml
<ViewStub android:id="@id/l_e" android:layout="@layout/avu" ... />

<!-- avu.xml 全文： -->
<ImageView android:layout_width="match_parent" android:layout_height="wrap_content" />
```

**上游就是一个空 ImageView**——`src` 由运行期填入。

但 desc 是**静态定义**，契约要求 `image` 必须有 `src`。所以要么给占位值，要么把类型改掉。

修法：给 `src: "placeholder:banner"`，并在锚点里写明「上游是空 ImageView，src 运行期填入」。

## 为什么假包测试没抓到

| 测试组 | 覆盖什么 | 漏什么 |
| --- | --- | --- |
| 内存假包（18 例） | 编排逻辑：路径判定、四步顺序、失败归类 | **真实 desc.json 的字段完整性** |
| ShellIntegration（8 例） | 接线：render 真的调了 PackageRenderer | 同上 |
| **真实包（4 例）** | **真实 desc 能被真实契约校验通过** | — |

假包是我自己写的，它满足契约——因为我写它的时候就知道契约要求什么。
**真实包是别人（上一轮的我）写的，它记录了当时没意识到的要求。**

## 这类缺陷的隐蔽性

- JS 侧用例全绿（`qqmusic-package.e2e.test.mjs` 12/12）；
- 证据锚定门禁通过（`PASS qqmusic 32 节点 demo 6%`）；
- 只有**真正走一遍 Kotlin 的 Validator** 才暴露。

因为三方检查的都是「结构完整性 / 证据 / 颜色」，**没有一方检查「这个 desc 能不能被渲染器接受」**。

## 规则

### 1. 每个消费方都要用自己的校验器跑一遍真实数据

| 消费方 | 校验器 |
| --- | --- |
| Windows 渲染 | `DomViewHandle` + 0001-0013 用例 |
| **Android 渲染** | **`Validator` + `PackageRenderer`**（本轮补的） |
| 证据门禁 | `evidence.mjs` |
| 契约校验 | `loader.validate` |

**同一个 desc，四个消费方，四套规则。** 任一方没跑过真实数据，就有一片盲区。

### 2. 假包测编排，真包测契约

两者不能互相替代：
- 假包能精确构造边界（缺 root、非法 JSON、坏类型），真包做不到；
- 真包能暴露「你以为满足契约、其实没有」，假包做不到。

### 3. 「上游是空占位」要在 desc 里显式表达

`<ImageView>` 无 `src` 在 Android 里合法（运行期填），在声明式描述里不合法。
处理方式：给占位值 + 锚点写明「上游为空，运行期填入」。
**不要为了让校验通过而删掉这个节点**——它是真实结构的一部分。

## 与既有经验的关联

| 条目 | 关系 |
| --- | --- |
| EXP-0030 | 基础设施齐全 ≠ 链路打通 —— **本轮是它的下一步**：接上链路后才发现数据不合规 |
| EXP-0028 | 有 XML 不等于界面在 XML 里 —— 同族：**上游形态与目标形态的差异** |
| ERR-0015 | 契约从未生效 —— 同族：**校验器没跑过真实数据** |

## 落地

| 项 | 值 |
| --- | --- |
| Kotlin 用例 | 203 → **215**（+8 ShellRender +4 RealPackage） |
| 修复 | `qqmusic` 的 `hall-top-banner` 补 `src: placeholder:banner` |
| 新增测试 | `main/core-kotlin/src/test/kotlin/luolin/shell/RealPackageRenderTest.kt` |
