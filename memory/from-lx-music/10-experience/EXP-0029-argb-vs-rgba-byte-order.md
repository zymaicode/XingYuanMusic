# EXP-0029 —— Android ARGB 与 CSS RGBA 字节序相反：抄过去就是一个错颜色

- 日期：2026-11-13 ｜ 关键词：ARGB, RGBA, 字节序, 颜色错位, 渲染实测

## 事件

把 QQ 音乐的皮肤色表接入 CSS 后，`tokens.json` 与 `qqmusic.css` 三层比对**全绿**
（EXP-0024 那套三方一致性用例 9/9 通过）。

然后用真实 Electron 渲染，量 `getComputedStyle`：

```
tab 的 color = rgb(179, 255, 255)      ← 一个错误的青色
```

期望是 `rgba(255, 255, 255, 0.7)`（白色 70%）。

## 根因：两端 8 位十六进制字节序相反

| 平台 | 格式 | `#B3ffffff` 的含义 |
| --- | --- | --- |
| Android | `#AARRGGBB` | alpha=`B3`(179)，RGB=`ffffff` → 白 70% |
| CSS | `#RRGGBBAA` | R=`B3`(179)，G=`ff`，B=`ff`，alpha=`ff` → 青色不透明 |

**同一个字符串，两端解释完全不同。**

## 为什么三方比对没抓到

因为三方比对的是**同一个字符串**：

```
config_rule.txt:  skin_text_sub_color=#B3ffffff
tokens.json:      "text-sub": "#B3ffffff"
qqmusic.css:      --qq-text-sub: #B3ffffff;     ← 三者完全一致
```

**三层一致，但三层都错。** 三方比对能防「抄错」，防不了「抄对了字符串、用错了语义」。

## 这是本轮最危险的错误类型

| 错误 | 可见性 |
| --- | --- |
| class 名写错 | 界面塌，立刻可见 |
| 变量未定义 | 浏览器报错 |
| 尺寸差 1px | 需要量化测量 |
| **颜色字节序错** | **看起来「还是个颜色」，肉眼几乎无法判断** |

而且因为 `#B3ffffff` 恰好是个合法 CSS 颜色，**浏览器不报错、不降级，静默渲染成错的**。

## 修法：显式换算 + 双向往返测试

新增 `toolchain/scripts/lib/color-convert.mjs`：

```js
argbToCss('#B3ffffff')  →  'rgba(255, 255, 255, 0.702)'
argbToCss('#8027FDB9')  →  'rgba(39, 253, 185, 0.502)'
argbToCss('#FF27FDB9')  →  '#27fdb9'   // alpha=FF 时退化成 6 位，更易读
cssToArgb('rgba(255,255,255,0.702)')  →  '#B3FFFFFF'
```

`tokens.json` 改成双字段，把**上游原值与换算值都留着**：

```json
"text-sub": { "argb": "#B3ffffff", "css": "rgba(255, 255, 255, 0.702)" }
```

这样：「有没有换算」和「换算对不对」都能分别检查。

## 顺带发现的两个盒子模型缺陷

同一次实测还暴露了：

| 症状 | 根因 |
| --- | --- |
| `minibar` 写 46px 渲染成 **47px** | CSS 默认 content-box，1px 边框加在外面 |
| `tab` 写 `height:100%`+padding 渲染成 **61px** | content-box 下 58+3，溢出父容器 58px |

**Android 的 `layout_height` 是含 padding/border 的总高（等价 border-box）**，
CSS 默认相反。已加全局 `box-sizing: border-box`。

修正后实测：`minibar 46`、`tab 58`、`tabbar 58`、`bottom 105`。

## 规则

### 1. 跨平台搬值，先问「同一串字符两边语义一样吗」

十六进制颜色、日期格式、坐标顺序（`xy` vs `yx`）、字节序——
**这些都是「长得一样但语义不同」的高危区**。

### 2. 三方一致 ≠ 正确

三方比对防的是「抄写漂移」。若三处都用了错的解释，它会一致地绿。
**必须有一层是「按目标语义重新计算」，不能只是复制。**

### 3. 渲染实测是不可省的最后一关

纯文本级的一致性检查全部通过，仍可能整体错。
**量 `getComputedStyle` 的实际值**，而不是检查「CSS 里写了什么」。

### 4. 盒子模型是跨平台搬布局的隐形税

Android `layout_height` = border-box；CSS 默认 = content-box。
不统一，每个带 padding/border 的节点都会偏 2~3px，且**逐个查很费时**。

## 与既有经验的关联

| 条目 | 关系 |
| --- | --- |
| EXP-0024 | 色值三方比对 —— **本条是它的边界**：三方一致仍可能语义全错 |
| EXP-0026 | 尺寸不能靠算术推 —— 同为「跨平台数值语义」 |
| ERR-0016 | 子串匹配假通过 —— 同族：**检查方式本身有盲区** |

## 落地

| 交付物 | 路径 |
| --- | --- |
| 换算纯逻辑 | `toolchain/scripts/lib/color-convert.mjs` |
| 单测（11 例，含双向往返） | `tests/00-unit/color-convert.test.mjs` |
| tokens 双字段 | `main/pkgs/qqmusic/tokens.json`（26 条，argb + css） |
| 盒子模型统一 | `main/pkgs/qqmusic/qqmusic.css` 的 `box-sizing: border-box` |
| 渲染实测数据 | minibar 46 / tab 58 / tabbar 58 / color rgba(255,255,255,0.7) |
