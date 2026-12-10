# EXP-0018 —— 「CSS 里写了」不等于「浏览器应用了」

- 日期：2026-11-12 ｜ 来源：T-191 音量弹层滑块不可见 ｜ 关键词：CSS 变量, getComputedStyle, 变量未定义, 规则未命中

## 事件

音量弹层的滑块按源码写了：

```css
.slider {
  width: 100%;
  height: 5px;
  border-radius: 20px;
  background-color: var(--color-primary-alpha-700, var(--color-primary-alpha-100));
}
```

grep 源码全部命中，看起来完全正确。但运行时实测：

```
sliderStyle: { bg: "rgba(0, 0, 0, 0)", h: "5px", radius: "0px" }
```

**背景全透明、圆角为 0 —— 整个滑块看不见。**

两个独立原因：
1. **`--color-primary-alpha-700` 从未定义**（只抄了 `-alpha-100` 和 `-alpha-900`），而 fallback 也没兜住；
2. **`border-radius: 20px` 没被应用到元素上**（规则未命中或被覆盖）。

**上游是有 `--color-primary-alpha-700` 的**（`rgba(77,175,124,0.30)`），所以这是漏抄，不是上游缺失。

## 规则

### 1. 验收必须读 `getComputedStyle`，不能只 grep 源码

| 弱验证（会漏） | 强验证（能抓到） |
| --- | --- |
| `grep "border-radius: 20px" basic.css` | `getComputedStyle(el).borderRadius === '20px'` |
| `grep "var(--color-primary-alpha-700)"` | `getComputedStyle(el).backgroundColor !== 'rgba(0, 0, 0, 0)'` |
| 断言 CSS 文本里有某规则 | 断言**元素最终计算值** |

### 2. CSS 变量要「定义 + 使用」成对校验

写一个一劳永逸的检查：遍历样式表里所有 `var(--x)`，确认 `--x` 在某处被定义过。
本项目已有工具能做（`check-layers` 的模式可复用），值得加一条门禁。

### 3. `var(a, b)` 的 fallback 不能当「保险」

fallback 只在 **a 未定义**时生效，看起来能兜底。
但如果 fallback 本身也是错的（比如指向另一个不存在的变量），就变成**双重失效**，而且 CSS 完全不报错。

## 为什么这类 bug 特别隐蔽

- 不报错、不警告；
- DOM 结构对、尺寸对、位置对（本例 `slider` 的 `w:100 h:15 x:973 y:606` 全对）；
- 只有**颜色/圆角这些视觉属性**错了，而且错成「透明」时会表现为「元素不存在」；
- 截图里看到一个 180×63 的框，里面只有「70%」和一个「静音」复选框，**滑块完全看不见**——如果只看 DOM 数值会以为一切正常。

## 与既有经验的关联

这是同一族的第 N 次：
| EXP | 表面正常 | 实际错误 |
| --- | --- | --- |
| 0009 | 截图尺寸不同 | 全黑 |
| 0012 | 状态码 200 | 无数据 |
| 0016 | 两个写入者都成功 | 值被覆盖 |
| **0018** | **CSS 声明齐全** | **计算值全错** |

**共同点：验证的是「输入/声明」，而不是「输出/效果」。**
