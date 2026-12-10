# PROTO-001 —— 无 html 参照时的 desc 验证协议

- 版本：1.0.0 ｜ 日期：2026-11-13 ｜ 关键词：desc.json, 无参照, 证据锚定, 三档可信度

## 问题

DEC-0014 方案 A 的验证前提是「有一份 `index.html` 可机械派生与双向断言」。
`basic` 满足这个前提（生成器 + 0012/0013 用例）。

但三个目标模式（QQ 音乐 / 网易云 / 酷狗概念版）**没有源码级 html 参照**——
规格只能从反编译资源提取。这意味着：

| 机制 | basic | 三个模式 |
| --- | --- | --- |
| `gen-desc.mjs` 派生 | 可用 | **不可用**（无 html） |
| 0012 双向 class 断言 | 可用 | **不可用**（无参照侧） |
| 0013 生成器同步 | 可用 | **不可用** |

若直接手写 desc，就会重演 ERR-0016 的问题：**写出来的东西没人能机械验证，
只能「看着像」**。这不是可接受的验收。

## 协议：三重锚定

替代方案不是「放宽标准」，而是**换一种同样可机械检查的标准**：
让每一条 desc 声明都必须锚定到一条**可复核的证据**。

### 锚定 1：证据引用（必须）

`desc.json` 的`$evidence` 段声明本包的结构来源：

```json
{
  "version": "2.0.0",
  "$evidence": {
    "source": "reverse/50-findings/FIND-7102.md",
    "resources": ["z_.xml", "zc.xml"],
    "tier": "approximate",
    "anchors": {
      "container": { "evidence": "FIND-7102 §3.2 行 2", "type": "RelativeLayout @id/container" },
      "main-desk-pager": { "evidence": "FIND-7102 §3.2 行 8", "type": "MainDeskViewPager" }
    }
  },
  "root": { ... }
}
```

**门禁检查**：
1. `$evidence` 必须存在，且 `source` 指向的文件真实存在；
2. `anchors` 的每个 key 必须能在 `root` 树里找到同 id 的节点；
3. 每个**非装饰节点**都必须在 `anchors` 里有条目——**没有证据节点的结构不允许写进 desc**。

第 3 条是关键：它把「手写」变成「先取证再写」。写不出来的节点意味着没证据，
那就不能出现在 desc 里。

### 锚定 2：三档可信度（沿用 PIXEL-FIDELITY-PROTOCOL §3.13）

每个节点标一个档位，写在 `props["data-fidelity"]`：

| 档 | 含义 | 判据 |
| --- | --- | --- |
| `source` | 源码级：有 layout xml 的行级证据 | `anchors[x].evidence` 指向具体行号 |
| `approximate` | 近似：有截图或资源佐证，但无 xml | `anchors[x].evidence` 指向截图或资源文件 |
| `demo` | demo：仅按产品常识摆放，无证据 | `anchors[x].evidence` 为空字符串（显式承认） |

**门禁检查**：`demo` 档的节点数量必须记录进报告，且**超过阈值时 FAIL**。
阈值初值：`demo` 节点占比 ≤ 30%。超过说明这个包名不副实。

### 锚定 3：结构不变量（替代 0012 的双向断言）

没有参照侧，但有**可从证据独立推导的不变量**：

| 不变量 | 依据 | 检查方式 |
| --- | --- | --- |
| 节点总数与证据的布局行数一致 | z_.xml 全文 10 行 | `evidence.expectedNodeCount` |
| 必须存在的 id 集合 | 证据里出现的 `@id/xxx` | `evidence.requiredIds`，逐一断言存在 |
| 层级深度不超过上游 | 证据里的缩进/嵌套 | `evidence.maxDepth` |
| 类型必须合法 | 契约 12 种 | 复用 Validator |
| class 必须有对应 CSS | 包内 css | 复用词法边界检查 |

**这些不变量全部可机械检查**，且**每一条都能追溯到证据**。

## 与方案 A 的关系

本协议不是 A 的替代，是 **A 在没有 html 时的退化形式**：

```
有 html  →  A：生成器派生 + 双向断言（最强）
无 html  →  本协议：证据锚定 + 不变量（次强）
两者都无 →  不允许产出 desc（只能写 demo 包，且 platforms 必须只列实际验证过的端）
```

**关键原则：宁可承认「这是 demo」，也不假装「这是还原」。**

## 落地清单

| # | 交付物 | 状态 |
| --- | --- | --- |
| 1 | `toolchain/scripts/lib/evidence.mjs`（校验逻辑） | 待建 |
| 2 | `toolchain/scripts/check-desc-evidence.ps1`（门禁入口） | 待建 |
| 3 | `tests/00-unit/desc-evidence.test.mjs`（规则单测） | 待建 |
| 4 | QQ 音乐包的 `$evidence` 段 | 随包建 |

## 变更记录

| 版本 | 日期 | 变更 | 作者 |
| --- | --- | --- | --- |
| 1.0.0 | 2026-11-13 | 建立三重锚定协议（证据引用 / 三档可信度 / 结构不变量），明确「无证据不得写进 desc」 | Lead |
