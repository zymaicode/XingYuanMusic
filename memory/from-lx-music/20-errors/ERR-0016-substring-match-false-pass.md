# ERR-0016 —— 子串匹配让门禁假通过：`.layout` 命中 `.layout-icons`

- 日期：2026-11-13 ｜ 关键词：子串匹配, 假通过, 用例写弱, class 对齐

## 事件

准备写 Windows 的 `DomViewHandle`（把 `desc.json` 渲染成 DOM，复用 `basic.css`）时，
先做了「不依赖实现的基准比对」，把 `basic/index.html` 与 `desc.json` 逐节点对照。

结果：

```
DOM 节点（有 id 或 class）: 112
DESC 节点:                   47
只在 DESC 的 id:  35 个（brand / nav / btn-add / pic-content ...）
只在 DOM 的 id:   42 个（basic-search-box / basic-add-to / icon-search ...）
只在 DESC 的 class: layout, btn
只在 DOM 的 class:  30 个（title-btn / popup-btn / play-btn / nav-link ...）
```

**`desc.json` 不是 html 的等价表达，是另起名字重写的一份。**

## 而「对齐」用例一直是绿的

`TC-E2E-PKG-ENTRY-0012`（desc.json 的 class 名与 basic.css 对齐）：

```js
const missing = [...new Set(classes)].filter(function (c) { return !css.includes('.' + c) })
```

实测：

```
css.includes('.layout')  -> true    ← 命中的是 .layout-icons
css.includes('.btn')     -> true    ← 命中的是注释里的 '.btn'
regex '\.layout'         -> 0 次    ← 真正的选择器一次都没有
regex '\.btn'            -> 0 次
```

**`.layout` 和 `.btn` 在 basic.css 里根本没有作为选择器存在过。**

用例通过，是因为 `String.includes` 做的是**子串**匹配：
- `.layout` 是 `.layout-icons` 的前缀 → 命中；
- `.btn` 出现在注释 `/* ... 的 .btn：24px 宽 ... */` 里 → 命中。

## 为什么这是「假通过」而不是「弱断言」

弱断言是「验得不够多但仍然验了真的」。
假通过是「**验的东西根本不是要验的那个**」——它给出的绿色是**反向信号**：
让人以为 desc.json 与 CSS 对齐了，实际上渲染出来会完全没有样式。

如果先写 `DomViewHandle` 再验证，会得到「渲染出来了但界面全白」，
然后花时间怀疑渲染器，而真实原因在**一个从未生效的 class 名**上。

## 规则

### 1. 检查「符号是否存在」必须按词法边界，不能用子串

| 错（子串） | 对（边界） |
| --- | --- |
| `css.includes('.' + cls)` | `new RegExp('\\.' + cls + '(?![\\w-])')` |
| `text.includes('entry')` | `text.includes('"entry"')` 或词法解析 |
| `src.includes('fs')` | `/(^|[^\w.])fs\b/` |

**通用形式**：短标识符做子串匹配，几乎必然命中更长标识符的一部分。

### 2. 「A 与 B 对齐」必须双向断言

0012 只验了 `DESC ⊆ CSS`（desc 里出现的 class 在 css 里有定义）。
**漏了 `CSS 中该页用到的 ⊆ DESC`**，也漏了「DOM 实际渲染的 class 是否都在 DESC 里」。

这次正是反向差异最大（30 个 class 只在 DOM 有）。

**一个「对齐」关系有两侧，就有两个漂移方向**——与 ERR-0015 的双向断言是同一条规则。

### 3. 注释会污染文本搜索

`.btn` 的命中来自注释。任何对源码做文本匹配的检查，**都应先剥离注释**
（与 EXP-0020 里 CSS 变量检查剥离注释是同一处理）。

## 与既有经验的关联

| 条目 | 同一族 |
| --- | --- |
| ERR-0015 | 契约从未生效，测试断言了错误行为 |
| EXP-0020 | 门禁规则对、组合错 |
| **ERR-0016** | **门禁匹配方式错，给出反向信号** |

**共同点：门禁绿了，但绿的理由不是「制品对」，而是「检查方式本身有缺陷」。**

这类缺陷比「门禁报错」危险得多——报错至少会让人去看。
