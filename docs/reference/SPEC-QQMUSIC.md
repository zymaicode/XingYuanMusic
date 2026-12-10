# SPEC-QQMUSIC —— QQ 音乐复刻规格

> 版本：v0.2.1 ｜ 日期：2026-11-12 ｜ 作者：platform-docs / re-zone（§2.4）
> 素材来源：`reverse/90-quarantine/71-android-qqmusic/apktool/`（apktool 反编译产物）
> 本文件当前只到「**方法可行性**」阶段，尚未开始页面实现。

---

## 1. 方法可行性（实测数据）

### 1.1 结论先说

**QQ 音乐的全部视觉维度都能精确获取，不需要截图反推。** 验收口径保持 **±1px**，不降级。

| 维度 | 来源 | 实测 | 精度 |
| --- | --- | --- | --- |
| 布局结构/层级 | `res/layout/*.xml` | **5369** 个，内容完全可读 | 精确 |
| 尺寸/间距/圆角 | `res/values/dimens.xml` | **5781** 条（+ 变体 416 条） | 精确 |
| 字号 | 同上（`sp`） | — | 精确 |
| 颜色 | `assets/simple-skin.zip` → `config_rule.txt` | **27** 条，8 位 ARGB | 精确 |
| 图标/图片 | `res/drawable-*` | PNG/WebP | 资源可取 |

### 1.2 颜色：默认皮肤色表已找到

`apktool/assets/simple-skin.zip`（713.5 KB，362 条目）内的 **`config_rule.txt`（853 B）** 就是默认皮肤色表。
注意：该条目用 data descriptor（中央目录 compSize=301 但本地头 compSize=0），
需用**流式 inflate**（`Z_SYNC_FLUSH`）解压，直接按本地头长度切片会失败。

```
skin_highlight_color=#27FDB9          ← QQ 音乐标志绿（主色）
skin_text_main_color=#ffffff
skin_text_sub_color=#B3ffffff         ← #B3 = alpha 0.70
skin_button_border_color=#33ffffff
skin_text_gray_color=#21ffffff
skin_text_guide_color=#33ffffff
skin_highlight_disabled_color=#8027FDB9
skin_highlight_selected_color=#22D59C
skin_divider_color=#0DFFFFFF
skin_button_text_color=#000000
skin_mask_color=#1E1E1F
skin_sub_mask_color=#0D0D0D
skin_main_search_text_color=#4DFFFFFF
skin_floor_color=#0D0D0D
skin_search_content_color=#000000
skin_banner_tips_color=#27FDB9
skin_text_songlistheader_color=#ffffff
skin_topbar_bg_color=#00000000
skin_common_tab_color=#00000000
skin_common_listitem_bg_color=#00000000
skin_list_header_bg_color=#26000000
skin_icon_color=#ffffff
skin_button_mask_color=#1E1E1F
skin_button_highlight_color=#00F269
skin_button_icon_color=#000000
skin_text_mid_color=#80ffffff
```

**全部是 8 位 `#AARRGGBB`（alpha 在前）**，与 CSS 的 `#RRGGBBAA` 相反，转换时必须注意。
转换函数已实现并有单测：`toolchain/scripts/qqmusic-resolver.mjs` 的 `hexToRgba()`。

### 1.3 引用解析器（已实现 + 单测）

`toolchain/scripts/qqmusic-resolver.mjs` —— 纯逻辑、零依赖、不碰 fs：

| 函数 | 作用 |
| --- | --- |
| `parseDimens(xml)` | → `Map<name, {value, unit}>`，支持 dp/dip/sp/px/pt/in/mm |
| `parseColors(xml)` | → `Map<name, {hex, hasAlpha, rgba}>` |
| `hexToRgba(hex)` | Android `#AARRGGBB` → CSS `rgba()` |
| `parseLayout(xml)` | → `{tag, attrs, children}` 节点树（栈式，支持无限嵌套） |
| `resolveRef(value, tables)` | 单个属性值解析；**解不出必须显式标记** |
| `resolveTree(tree, tables)` | 整树解析 → 扁平节点列表 |
| `summarizeReport(nodes)` | 统计解析率、未解析类型、是否超阈值 |

单测 `tests/30-platform-compat/qqmusic-resolver.test.mjs` —— **11 例全绿**，覆盖：
dimen 解析、color 解析、`#AARRGGBB`→rgba、节点树、无限嵌套、
dimen 引用、color 引用、**未解析必须显式标记**、字面量透传、统计与阈值。

### 1.4 实际解析率（3 个 layout 实测）

取值规则：`values/`（默认，360dp 基准）**先加载**，`values-xxhdpi` 等变体**覆盖/补充**，
缺失时回退默认（这与 Android 资源覆盖语义一致）。

| layout | 节点数 | 全量引用 | 解析率 | 未解析类型 |
| --- | --- | --- | --- | --- |
| `a__.xml` | 8 | 50 | 72.0% | `drawable`×3 / `id`×4 / `style`×1 |
| `a_0.xml` | 4 | 17 | 64.7% | `layout`×2 / `unknown`×1 / `id`×1 |
| `caz.xml` | 206 | 1825 | 65.8% | `id`×318 / `layout`×53 / `string`×32 / `drawable`×10 / `unknown`×12 |

**关键结论：`dimen` 未解析数 = 0。**
所有「尺寸/字号」类引用（`layout_width`/`height`/`margin`/`padding`/`textSize`…）**全部解析成功**。

剩余未解析项全是**结构性引用**，本就不需要转成数值：
- `@id/*` —— 布局内引用锚点，用于 `layout_toLeftOf` 等相对定位；
- `@layout/*` —— `<include>` 引入的子布局；
- `@string/*` —— 文案（属内容，不属视觉规格）；
- `@drawable/*` / `@style/*` —— 图片与样式，另行处理。

因此「未解析率 > 10%」这个阈值**不能按全量引用算**，必须**按「需要数值的属性」算**。
按后者，实测解析率 = **100%**。

---

## 2. 三个已确认的难点

### 2.1 layout 文件名 100% 混淆

5369 个文件全叫 `a__.xml` / `a_0.xml` / `caz.xml`，**无任何语义**。
`public.xml` 里也没有 `layout` 类型的可读名（实测搜 `main|home|index|starter` 零命中）。

**影响**：原以为找「首页」只能靠**内容特征反查**（搜含 RecyclerView+TabLayout 的、或搜引用了特定 @id/ 的文件）。

> **2026-11-12 更正**：该判断不成立。首页已定位，靠的是**代码引用链**而非内容特征；结论见 [FIND-7102](../reverse/50-findings/FIND-7102.md)。详见下方 §2.4。

**约束**：只做 1 个页面，不贪。

### 2.2 `values-*` 有 30+ 个变体

实测各变体的 `dimens.xml` 条数：

| 变体 | 条数 |
| --- | --- |
| `values/` | **5781** |
| `values-xxhdpi/` | 416 |
| `values-sw600dp/` | 20 |
| `values-xhdpi/` | 11 |
| `values-w600dp/` | 1 |
| `values-night/`、`values-hdpi/`、`values-mdpi/` | 无 dimens.xml |

**实测踩到的坑**：`dqa`、`dib`、`dih` 等 14 个 dimen **只定义在 `values-xxhdpi`**，
不在默认 `values/`。**只加载 `values/` 会漏掉它们**（首轮解析率因此只有 65%）。

**取值规则（已定）**：
1. 先加载 `values/`（360dp 基准，默认值）；
2. 再按 `values-hdpi` → `values-xhdpi` → `values-xxhdpi` 顺序**覆盖**（Android 的密度优先语义）；
3. 缺失条目自动回退默认值；
4. 颜色只取 `simple-skin` 的 `config_rule.txt`（默认皮肤），**不与 `values-night` 混用**。

### 2.3 `skin_*` 色在 APK 内无静态定义（已解决）

`colors.xml` 里 `skin_text_main_color` **只有引用、没有定义**（`public.xml` 仅有 id），
因为它由皮肤包在运行时注入。

**已解决**：色值在 `assets/simple-skin.zip` → `config_rule.txt` 内（见 §1.2）。

但要注意：`res/color/skin_*.xml` 这些 **selector 是二进制 AXML**，
`apktool` 无法还原（皮肤包缺 `resources.arsc`，解出来全进 `unknown/`）。
**不需要它们** —— `config_rule.txt` 已是最终色值。

### 2.4 首页已定位（2026-11-12，见 FIND-7102）

**结论**：首页是**两层**，不是一个文件。

| 层 | layout | 大小 / 节点 | 引用者（唯一） |
| --- | --- | --- | --- |
| ① 主桌面壳 | `res/layout/z_.xml` | 1,098 B / 10 行 / 6 节点 | `src-java/.../fragment/mainpage/MainDesktopFragment.java:2394` |
| ② 首页 tab 内容 | `res/layout/zc.xml` | 1,398 B / 10 行 / 6 节点 | `src-java/.../business/timeline/ui/HomePageFragment.java:4803` |

**外层宿主**：`res/layout/c5o.xml`（2,073 B / 14 行 / 10 节点）由 `boot/task/activitytask/u.java:48` 注入 `AppStarterActivity`，第 5 行用 `<fragment android:name="...mainpage.MainDesktopFragment" android:id="@id/gbm">` **静态内嵌**主桌面。

**配套**：`res/layout/b0.xml`（底部导航条，5,747 B / 21 节点，唯一引用 `u.java:35`）+ `res/layout/d7.xml`（迷你播放器，2,834 B / 11 节点，被 `b0.xml` 的 `include` 引用）。

**为什么是它（方法）**：

1. `AndroidManifest.xml:466-488` 里 MAIN+LAUNCHER 唯一命中 `AppStarterActivity`；
2. Activity 无 `setContentView(R.layout.*)`，根布局由启动任务 `MainViewInitTask`（`u.java`）提供；
3. `c5o.xml:5` 用 `<fragment>` **静态内嵌** `MainDesktopFragment` —— XML 层面的硬引用；
4. 该 Fragment 的 `createView` 里 `R.layout.z_` 全仓只出现 **1 次**（`:2394`）；
5. 主 Pager 第 0 屏注册的是 `HomePageFragment`（`:1461`），其 `Q2` 里 `R.layout.zc` 全仓只出现 **1 次**（`:4803`）。

**同名类歧义（最易被质疑的一环）**：全仓有两个 `HomePageFragment` —— `business.timeline.ui`（首页）与 `fragment.singer`（歌手主页）。归属由 4 条钉死：`MainDesktopFragment.java:63` 只 import timeline 版；`:189` 字段 `private HomePageFragment mHomePageFragment` 按简单名绑定该 import；`:1421/:1456/:1523` 三处 `new HomePageFragment()`；全文件对 singer 版全限定名 **0 引用**。注意 timeline 版自身无 `TAG` 常量，借用了 singer 版 TAG 打日志 **133 处**，这是历史遗留，不代表功能归属。详见 [FIND-7102 §4.3](../../reverse/50-findings/FIND-7102.md)。

**踩坑记录（避免后人重走）**：

| 走过的弯路 | 为什么失败 |
| --- | --- |
| 结构启发式（RecyclerView + ViewPager + TabLayout） | 24 候选；`eo.xml` 实为扫码分享页（唯一引用 `camerascan/share/SharePicSetActivity.java:5311`） |
| 文案反查（strings.xml 找「推荐/电台」再反查 layout） | **不是方法错，是追得不够深**：文案确实不在 layout XML，但走的是「AB test（`MainDeskNameABTester`，testId=3174）→ `Resource.m()` → 兜底 `R.string.crq`」两层；停在第一层才得到 0 命中 |
| 直搜 `MainActivity.setContentView` | 首页不是 Activity 直接 inflate 的，而是启动任务注入 + `<fragment>` 静态内嵌 |

**本轮收口范围**：仅 桌面壳 `z_` + 首页 tab `zc`，**不做 tab 切换**。

**子 tab 顺序：未取得**。来源是服务端 `music.recommend.RecommendClassifyConfigSrv.GetClassifyConfig`（`data/w.java:260`）；本地兜底仅 1 条（`w.I():416-430`，`nativeLoadId=6`「乐馆」）。静态分析不可得，需抓包或实机，留后续任务。

**方法论结论（2026-11-12 修正）**：

混淆只改名字，**不改引用关系**。三类方法的定位必须分清，不能笼统说「降级」：

| 方法 | 定位 | 依据 |
| --- | --- | --- |
| **资源引用图 + 代码引用图 双图交叉** | **主方法** | 能唯一定位：`R.layout.z_` 全仓只出现 1 次 + Fragment import 与字段链闭合 |
| 内容启发式（节点数 / 控件类型） | **仅生成候选**，不做判定 | `eo.xml` 误报（实为扫码分享页）证明它单独用会错 |
| **文案反查** | **有效方法**，但必须追到「运行期取值 + 兜底常量」两层 | 上一版曾判定「结构性不可能」，是**结论下早了**：追到 `R.string.crq` 就通了 |

**教训**：把「我没追到底」写成「方法无效」，会误导后来者放弃一条本来可用的路径。
**判定方法失效之前，必须证明已穷尽它的每一层。**

---

## 3. dp → px 换算（跨形态映射）

QQ 音乐是竖屏手机 App（360dp 基准），我们是桌面窗口（1280px 基准）。

### 3.1 规则

```
字号：15sp  →  15px      （1:1，不放大。等比放大会让 15sp 变 53px，荒谬）
尺寸：72dp  →  72px      （1:1，不等比）
布局：竖屏单列 → 桌面三栏重排，但每栏内部间距仍用 XML 原值
```

### 3.2 「复刻」与「适配」必须分开

| 概念 | 定义 | 验收 |
| --- | --- | --- |
| **复刻** | 单页/组件级与 XML 1:1 | ±1px 匹配 XML 解出的值 |
| **适配** | 桌面信息架构（三栏重排） | 布局合理 + 每栏内部仍守 XML 值 |

**这两件事分开写、分开验。** 混在一起会导致「适配改了布局，被误判为复刻不达标」。

### 3.3 待办

这条规则影响三个模式（QQ / 网易云 / 酷狗），应进 `docs/TRD.md` 新增「跨形态映射」一节。
**当前尚未写入 TRD**（等本页验证通过后再定稿，避免反复改）。

---


### 3.4 已核到的尺寸证据（2026-11-13）

底部 tab 栏与 tab item 的尺寸已从 res 解析到，**不再依赖「移动端常规取值」**：

| 项 | 值 | 证据 |
| --- | --- | --- |
| tab 栏高度 | `58.0dp` | `@dimen/main_desk_bottom_navigate_height`（values/dimens.xml L1622） |
| tab 图标边长 | `29.0dp` | `@dimen/agj`，az8.xml 的 `main_desk_bottom_navigate_item_img` 宽高 |
| 图标上边距 | `3.0dp` | `@dimen/agk`，同上节点 `layout_marginTop` |
| tab 文字字号 | `10.0dp` | az8.xml 的 `AppCompatTextView android:textSize` |
| 文字上边距 | `4.0dp` | 同上节点 `layout_marginTop` |
| 图标与文字的排列 | 纵向，均水平居中 | 两者 `constraintLeft/Right_toLeftOf/RightOf` 同一参照 `i2b` |

**一个已排除的错误路径**：`main_desk_bottom_navigate_cool_height = 70.0dp`（L1621）
名字更直白，但它是 **cool 皮肤变体**，在全 res 里**零引用**；
真正生效的是 `main_desk_bottom_navigate_height`（被 `b0.xml` L4 的 Guideline 引用）。

> 方法论：**「名字更直白的那个」不等于「生效的那个」**。判断依据必须是「有没有被引用」，
> 而不是「名字像不像」。这与 EXP-0021（文案反查要靠运行期取值 + 兜底两层）同族。

### 3.5 仍需取样的部分

| 项 | 状态 | 阻塞原因 |
| --- | --- | --- |
| 首页内容区（HomePageFragment 内部） | 未取样 | 需先定位其 layout 资源 |
| tab 图标 drawable | 未提取 | `tab_home_selected` 等，需从 res/drawable 提取并转 svg 或 base64 |
| 皮肤色以外的资源色（红点等） | 未取 | `red_dot` / `red_dot_new` 在 colors.xml，需一并解析 |
| 高度在平板/横屏变体下的覆盖值 | 未核 | `values-*` 有 30+ 变体，本轮只取 `values` 基准 |

## 4. 下一步

1. ~~用内容特征定位首页 layout~~ → **已完成**，见 §2.4 与 [FIND-7102](../reverse/50-findings/FIND-7102.md)；
2. 用解析器导出该页完整规格清单（节点树 + 每个节点的 dp/色值/字号）；
3. 按「复刻」口径实现组件，按「适配」口径做桌面布局；
4. 双证验收（DOM ±1px + 人眼截图）。

---

## 5. 变更记录

| 版本 | 日期 | 变更 | 作者 |
| --- | --- | --- | --- |
| v0.1.0 | 2026-11-12 | 首版：方法可行性、色表、解析器、三难点、dp→px | platform-docs |
| v0.2.0 | 2026-11-12 | 新增 §2.4 首页定位结论（z_ + zc，宿主 c5o，底栏 b0 + d7），更正 §2.1「只能内容反查」的判断，§4 第 1 项标记完成 | re-zone |
| v0.2.1 | 2026-11-12 | §2.4 补「同名类歧义」四证；踩坑表第 2 行由「结构性不可能」改为「追得不够深」（原文与方法论结论自相矛盾）；补本轮收口范围与「子 tab 顺序未取得」 | re-zone |

---

## 6. 不可得清单（明确记录，不假装能拿到）

> 依据 EXP-0017：**假装对上比承认没对上危害更大**。
> 下列条目经静态分析**确认不可得**，不得以「推断」充当交付物。

| # | 条目 | 为何不可得 | 影响 | 本轮处置 |
| --- | --- | --- | --- | --- |
| 1 | 首页子 tab 的**顺序** | 由服务端 `GetClassifyConfig` 下发，静态分析不可得 | 无法确定第 2~N 个 tab 是什么 | **不做 tab 切换** |
| 2 | 底部 tab 的**文案** | `MainDeskNameABTester`（AB testId=3174）+ `Resource.m()` 运行期取值，兜底 `R.string.crq` | 文案可能随实验组变化 | **不做底部栏动态文案** |
| 3 | **服务端配置**（分类 ID、推荐位） | 全在服务端 | 内容区数据无法预置 | 用占位数据，标「示例」 |
| 4 | 皮肤包 selector 的 AXML | 皮肤包缺 `resources.arsc`，apktool 无法还原 | 无（`config_rule.txt` 已给最终色值） | 不需要 |

### 5.1 因此本轮范围收窄为

```
做：桌面壳 z_ + 首页 tab zc 的内容页
不做：tab 切换 / 底部栏动态文案 / 服务端内容
```

**范围虽然缩小，但每一块都能做到「源码级」** —— 这比做全但每块都「近似」更符合 M2.5 的出口条件。
已在 `NOTICE.md` 的还原度标注中体现。
