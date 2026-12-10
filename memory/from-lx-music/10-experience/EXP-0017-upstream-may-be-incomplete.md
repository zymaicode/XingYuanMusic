# EXP-0017 —— 上游自身可能不完整：引用存在、定义缺失

- 日期：2026-11-12 ｜ 来源：T-191 音量图标缺口 ｜ 关键词：上游缺陷, 图标缺失, 引用悬空, 复刻边界

## 事件

复刻基础壳的音量按钮时，`VolumeBtn.vue` 用了 5 个图标 id：

```js
isMute       -> '#icon-volume-mute-outline'
volume === 0 -> '#icon-volume-off-outline'
volume < 0.3 -> '#icon-volume-low-outline'
volume < 0.7 -> '#icon-volume-medium-outline'
else         -> '#icon-volume-high-outline'
```

把整个上游仓库（排除 node_modules）搜遍：

```
搜 icon-volume-high-outline → 只命中 2 处，都是**引用**：
  src/renderer/components/common/PlaybackRateBtn.vue:49
  src/renderer/components/common/VolumeBtn.vue:50
```

**没有任何 `<g id="icon-volume-*">` 定义。**
`Icons.vue`（51 个图标）只有 `icon-sound`；`renderer-lyric/.../Icons.vue`（13 个）也没有；`plugins/SvgIcon/` 只有装载器。

**结论：上游自身存在缺陷 —— 引用了不存在的图标。**

## 为什么这件事重要

「近像素级复刻」的前提假设是「上游是完整的参照物」。
**这个假设不总成立。** 上游可能有：引用悬空的资源、注释掉的实现、只在特定配置下才走的死分支、以及根本没做完的功能。

遇到时如果**不说**，而是自己编一个像样的替代品，
就会变成「我们比上游还完整」——这句话在评审时是红旗，因为**它意味着我们失去了可比对的基准**。

## 处置规则

1. **先穷尽搜索**：不只搜组件目录，要搜整个上游仓库；不只搜 `icon-xxx`，也要搜 `xxx` 裸名（可能有前缀拼接）。
2. **确认缺失就如实记录**，进「上游缺陷清单」，包含：缺陷描述、影响范围、我们的处置、处置的置信度（原样 / 近似 / 自绘）。
3. **优先选「可辨识的近似」而不是「漂亮的自绘」**：
   - 近似（如 `icon-sound` + 不同 opacity）→ 一眼能看出是同族图标，且诚实说明；
   - 自绘 → 看起来像原样，但实际不是，**反而更危险**。
4. **验收断言要跟着调整**：既然用了替代方案，就**不要断言 icon id**（那会因为找不到定义而永远红，或者被改成假通过），改断言 **opacity 档位 + aria-label 语义**。
5. **在包内 `NOTICE.md` 写明**：哪些资源是原样、哪些是近似、哪些缺失。

## 通用教训

复刻一个产品时，**「上游没做」和「我们没找到」必须区分开**。
前者是产品的边界，后者是我们的失职。
混淆两者的后果是：把调查不足当成设计事实，然后在这个虚假的基础上继续建。
