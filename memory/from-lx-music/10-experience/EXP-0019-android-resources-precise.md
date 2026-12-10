# EXP-0019 —— Android 反编译资源是可精确解析的，别急着降级验收口径

- 日期：2026-11-12 ｜ 来源：QQ 音乐模式方法论验证 ｜ 关键词：apktool, dimensions, 皮肤包, 混淆, 验收口径

## 事件

要为「QQ 音乐模式」找 UI 规格，我先断言「没源码只能靠截图反推，精度要降级」。
实际侦察后发现**这个前提是错的**，而且错了两次。

## 第一次错：以为 layout 混淆就没法用

```
71-android-qqmusic/apktool/res/layout/  ->  5369 个文件，100% 叫 a__.xml / a_0.xml
```

看起来完全不可用。但打开内容：

```xml
<RelativeLayout android:layout_width="match_parent"
                android:layout_height="@dimen/bni"
                android:minHeight="@dimen/bni">
  <RelativeLayout android:id="@id/i4i"
                  android:layout_width="@dimen/bn6"
                  android:layout_height="@dimen/bn6"
                  android:layout_marginLeft="12.0dp" />
  <TextView android:textSize="@dimen/b3c"
            android:textColor="@color/skin_text_main_color" />
</RelativeLayout>
```

**结构、层级、引用全都在，只有文件名混淆。** 节点名的语义（`TextView`/`RecyclerView`）也没混淆。

## 第二次错：以为 `skin_*` 色是运行时变量，拿不到

`skin_text_main_color` 在 `colors.xml` 里确实没有静态值（只有 `public.xml` 的 id `0x7f06084c`）。
我据此判断「色值由皮肤包运行时注入，只能截图取色」。

**实际上色表是一个纯文本文件**：

```
71-android-qqmusic/apktool/assets/simple-skin.zip   (713.5KB, 362 条目)
  └─ config_rule.txt   (853B)
       skin_highlight_color=#27FDB9
       skin_text_main_color=#ffffff
       skin_text_sub_color=#B3ffffff
       skin_button_border_color=#33ffffff
       ... 共 27 条
```

**27 条色值，全是 8 位 ARGB（`#AARRGGBB`），干净可解析。**

## 实际可解析度

| 维度 | 来源 | 精度 |
| --- | --- | --- |
| 布局结构/层级 | `res/layout/*.xml` | 精确 |
| 尺寸/间距/圆角 | `res/values/dimens.xml`（5781 条） | 精确（混淆名可解） |
| 字号 | 同上（`sp`） | 精确 |
| 颜色 | `assets/simple-skin.zip` → `config_rule.txt` | 精确 |
| 图标/图片 | `res/drawable-*` | 资源可取 |

**没有一维需要靠截图反推。验收口径不必降级。**

## 规则

### 1. 别把「名字混淆」当成「内容不可用」

ProGuard/R8 混淆的是**标识符**，不是**结构**。
Android 的 layout XML 里：
- 文件名被混淆 → 但内容可读；
- `@dimen/xxx` 的名字被混淆 → 但 `<dimen name="xxx">72dp</dimen>` 的值在 `dimens.xml` 里，**求个映射就能解**；
- 类名被混淆 → 但 `android:layout_width` 这些**系统属性名不可能被混淆**。

**先读内容，再判断可用性。**

### 2. 降级验收口径前，先穷尽「能拿到什么」

我差点就把「±1px 匹配 XML 常量」降成「±Npx 匹配截图」。
如果真的降了，会：
- 让本来能做到 1px 的部分被放松；
- 让「做不到」变成制度化的许可；
- 再也发现不了精度回归。

**降级应该是对「确实拿不到」的部分做局部豁免，不是全局放松。**

### 3. 分包资源要单独找：`assets/` 里可能有 zip

换肤类 App 的色值常放在 `assets/*.zip` 里，**不在** `res/values/colors.xml`。
apktool 解开 APK 后，`assets/` 下的 zip **不会自动解**，需要自己 ExtractToDirectory。

### 4. 注意多配置变体

```
values/                     <- 默认（360dp 基准）
values-night/               <- 深色
values-sw600dp/             <- 平板
values-1280x720/            <- 特定分辨率
values-h720dp/              <- 特定高度
```
同一 `@dimen/x` 在不同变体下值不同。
**必须显式规定「按哪个变体取」，并且全局统一**，否则数据对不上还查不出原因。

## 换算规则（dp/sp → 桌面 px）

```
字号：15sp -> 15px（1:1，不放大）
尺寸：72dp -> 72px（1:1，不等比）
布局：竖屏单列 -> 桌面三栏重排，栏内间距仍用 XML 原值
```

**等比放大是错的**：360dp × 3.56 = 1280px 会让 15sp 的字变成 53px。
**「复刻」（组件级 1:1）与「适配」（桌面信息架构）必须分开写、分开验。**
