# EXP-0028 —— 反编译资源里，「有 XML」不等于「界面在 XML 里」

- 日期：2026-11-13 ｜ 关键词：代码构建视图, 四层间接, RecyclerView, 静态分析上限

## 表面印象

QQ 音乐 APK 有 **5369 个 layout xml**。直觉是「界面都在 XML 里，一个个看就行」。

查「乐馆中心页」的过程推翻了这个印象。

## 实际是一条四层间接链

```
MusicHallCentralFragment.java:139
  └─ inflate(R.layout.zt)          ← 只取根节点 @id/hcx 就返回
       └─ this.y = new o0(...)     ← modular.module.musichall.frames.o0（1708 行）
            └─ o0.java:1308 inflate(R.layout.bvh)   ← 这只是**刷新头**
                 └─ o0.java:1325 D0() → MusicHallCellRecyclerView  ← **代码构建**
                      └─ :1340 x() → CellRecyclerViewAdapter → Cell 运行时创建
```

每一层都「看起来像终点」：

| 层 | 表面 | 实际 |
| --- | --- | --- |
| `R.layout.zt` | 完整布局 | **只是骨架**，3 个 ViewStub 全是空占位 |
| `R.layout.bvh` | 内容布局 | **只是刷新头**：2 个 Lottie + 1 行文案，10 行 |
| `MusicHallCellRecyclerView` | — | 父类方法 `D0()` 返回，**无任何 XML** |
| `CellRecyclerViewAdapter` | — | Cell 运行时创建，每个 Cell 各有 layout |

## 三个空壳 stub

`zt.xml` 的 3 个 ViewStub 指向：

```xml
avu.xml → <ImageView match_parent x wrap_content />   ← 空
avv.xml → <FrameLayout match_parent x wrap_content />  ← 空
b1f.xml → <TMENativeAdContainer 120x157dp gone />      ← 广告容器
```

**「有个 stub 指向 avu」不等于「avu 里有界面」**——avu 是空的 3 行文件。

## 结论：静态分析能给什么、不能给什么

| 层 | 可静态得知 | 手段 |
| --- | --- | --- |
| 子页骨架（banner/内容/广告位） | ✅ | `zt.xml` 10 行 |
| 刷新头 | ✅ | `bvh.xml` 10 行 |
| 列表容器存在 | ✅ | `o0.java:1325` 的 `D0()` 调用 |
| **列表主体结构** | ❌ | 代码构建，无 XML |
| **列表项** | ⚠️ | 每个 Cell 单独找 layout |
| **子页顺序** | ❌ | 服务端下发（EXP-0027） |

## 规则

### 1. 「有 layout 文件」不等于「界面在 layout 里」

判断依据是**这个 layout 被谁 inflate、inflate 后填了什么**，
不是「文件存在且名字像」。

### 2. 追引用链要追到「真正返回视图」的那一行

`inflate(R.layout.zt).findViewById(R.id.hcx)` 这种写法（只取根）意味着
**这个 layout 只是壳**，真正内容在别处。

识别信号：`inflate(...).findViewById(根id)` = 骨架；
`inflate(...)` 直接用 = 完整布局。

### 3. ViewStub 的目标要打开看

`layout="@layout/avu"` 听起来有内容，打开是空 `ImageView`。
**stub 的名字和目标是意图，打开后才是事实**（与 EXP-0025 同族）。

### 4. 代码构建的视图要显式标为「不可 XML 复刻」

不要试图从 XML 推它。本包把 `hall-feed` 标 `demo` 档：
容器位置确证（`@id/hds`），里面的东西不是。

## 与既有经验的关联

| 条目 | 关系 |
| --- | --- |
| EXP-0025 | 文件名是意图，像素是事实 —— 同族：**名称暗示 ≠ 实际内容** |
| EXP-0027 | 服务端下发没有静态答案 —— 本条目是**另一半**：代码构建也没有 |
| EXP-0026 | 尺寸不能靠算术推 —— 同族：**别用自己的推理替代事实** |

**三条合起来是静态分析的三道边界**：
① 服务端数据不可得；② 代码构建视图不可得；③ 运行时组合不可得。

## 落地

| 项 | 处置 |
| --- | --- |
| desc 节点数 | 28 → **32**（新增 zt 骨架 4 节点） |
| demo 占比 | 4% → **6%**（hall-feed + placeholder） |
| 可复刻上限 | 子页骨架 + 刷新头，到此为止 |
| 若要继续 | 只能选**具体 Cell 的 item layout** 逐个做，不能「整个首页一起做」 |
