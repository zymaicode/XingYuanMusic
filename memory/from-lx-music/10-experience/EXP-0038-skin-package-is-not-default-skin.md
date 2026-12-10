# EXP-0038 —— 皮肤包 ≠ 默认皮肤：一次把可选皮肤当成默认态的误判

- 日期：2026-11-14 ｜ 关键词：皮肤包, 默认皮肤, 权威来源, 三类色值

## 事件

用户问：「为什么默认是深色主题？」

我先查到 `skin_mask_color=#1E1E1F`、`skin_floor_color=#0D0D0D`，就认定「QQ 音乐默认深色」，
据此写了整套深色 CSS。**这是错的。**

## 真相：两个不同来源被混为一谈

| 文件 | 大小 | 性质 |
| --- | --- | --- |
| `apktool/res/drawable-xhdpi/main_bg.png` | **0.07KB** | App 本体自带，4×4 纯色 `#FAFAFA` |
| `evidence/skin-decoded/.../main_bg.png` | **2.5KB** | 彩色图，来自 `apkFileName: simple-skin.zip` |

`skin-decoded` 目录里的 `apktool.yml` 写着：

```yaml
apkFileName: simple-skin.zip
```

**这是一个用户可选的皮肤包，不是 App 默认皮肤。**

`config_rule.txt` 里那套 `#1E1E1F` 深色配置属于 simple-skin，
而默认皮肤根本没带 `config_rule.txt`，它只有一个 4×4 的纯色 `main_bg.png`。

## 判据（下次如何不犯）

| 检查项 | 含义 |
| --- | --- |
| 文件是否在 `apktool/res/` 下 | 在 → App 本体；不在 → 可能是外挂皮肤 |
| 是否有 `apkFileName: xxx-skin.zip` | 有 → 这是皮肤包 |
| 同资源是否两处都有且大小差异大 | 差异大 → 小的是默认占位，大的是皮肤覆盖 |

## 第二个错误：三类色值混在一起核对

改成浅色后，测试报「tokens 有凭空造的色值」。实际是 tokens 里现在有三类：

| kind | 来源 | 能否由上游算出 |
| --- | --- | --- |
| `skin-token` | `config_rule.txt` | ✅ 必须逐字节一致 |
| `default-surface` | `main_bg.png` 实测像素 | ❌ 上游色表里没有 |
| `derived` | 深色皮肤的色在浅色底上重新取值 | ❌ 是设计决策 |

**把三类混在一起核对，必然产生误报。**

## 规则

### 1. 每个色值必须带 kind 与 evidence

```json
"text-main-on-light": {
  "argb": "#000000",
  "css": "#000000",
  "kind": "derived",
  "evidence": "浅色底等价的可读字色：取 skin_button_text_color=#000000"
}
```

没有 `kind` 就无法判断该用哪套核对规则；没有 `evidence` 就无法追溯。

### 2. 测试按 kind 分支，而不是一刀切

| kind | 断言 |
| --- | --- |
| `skin-token` | `argb` 必须等于上游；`css` 必须等于 `argbToCss(argb)` |
| `default-surface` | 必须能对回某个实测像素／资源 |
| `derived` | 必须写明换算依据；**不要求**等于 `argbToCss(argb)` |

### 3. 「上游有深色配置」不等于「默认是深色」

大型 App 的皮肤体系通常是：默认皮肤（资源内置）+ 可选皮肤（外挂包）。
看到深色配置先问：**这是默认皮肤，还是某个可选皮肤？**

## 顺带修正的图标问题

kugou 的 4 个导航图标是**纯白** `RGB(255,255,255)`（为深色皮肤设计），
在浅色 `#f3f3f3` 上完全不可见（真机复现）。

处理：保留 shape 与 alpha，颜色改为 `#333333`。**这是颜色适配，不是重绘。**

qqmusic 的 `discovery` tab 图标：上游没有 `tab_discovery_*`（已核实全部 `tab_*`），
取 `tab_putoo_normal/selected`（对话气泡，属发现页），标 `tier=approximate`。

## 落地

| 项 | 值 |
| --- | --- |
| tokens.json | 33 项，分 3 类 kind，每项带 evidence |
| qqmusic.css | 变量块由 tokens 生成（`--qq-<key>`），零手抄 |
| kugou 图标 | 4 个转为 `#333333` |
| qqmusic 图标 | +2（discovery normal/selected） |
| 测试 | 0002/0003 按 kind 分支；0011 改为「全部 tab 有图标」；COLOR-0011 跳过 derived 但要求 evidence |
| 全量 | 1890 例全绿 |
