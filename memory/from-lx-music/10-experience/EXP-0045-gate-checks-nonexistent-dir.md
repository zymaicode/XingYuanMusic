# EXP-0045 —— 门禁站在文档一侧：检查了不存在的目录

- 日期：2026-11-14 ｜ 关键词：门禁空转, 目录契约分叉, 分层失效, 审计

## 事件

项目做了大半，门禁一直报 `error 0`。用户要求暂停核查，两份审计发现：

**`main/pkgs/`（4 个包、30 个文件）全部落在分层门禁的 `other` 层，完全不受约束。**

## 为什么

```
CLAUDE.md 写：  main/packages/
实际在用：      main/pkgs/
layers.mjs 写： if (path.startsWith("main/packages/")) → PACKAGES
```

`main/packages/` 是个**空目录**（只有 .gitkeep）。
所以门禁每次都在检查一个不存在的东西，然后报告「没问题」。

我亲自验证了：

```
classifyPath("main/packages/basic/index.html") → packages   ← 空目录，受约束
classifyPath("main/pkgs/basic/index.html")     → other      ← 真包，不受约束
classifyPath("main/src/core/search.mjs")       → other      ← 审计都没发现的第三处
```

修复后扫描文件数：**81 → 102**。
数字的变化就是证据：之前有 21 个文件根本没被看过。

## 这类问题的特征

| 表象 | 实际 |
| --- | --- |
| 门禁 PASS | 检查的是空目录 |
| error 0 | 真的，但它没在看 |
| 分层约束生效 | 只对 81 个文件生效，漏了 21 个 |

**「没有报错」和「检查通过」是两件事。**

## 规则

### 1. 门禁的「扫描范围」要和门禁的「判定规则」一起改

这次有两处要改，我只改了第一处就以为完事：

```
layers.mjs          classifyPath()       ← 判定规则
check-layers.ps1    -ScanRoots           ← 采集范围  ← 差点漏掉
```

改完判定规则后跑门禁，还是「扫描 81 个文件」。
**判定规则再对，没采集到文件也是空转。**

### 2. 「有实现」不等于「被使用」

同一批审计还发现：`health.mjs`（290 行）实现了完整健康状态机，
grep 全仓**零引用**。写了不接线，等于没写。

判断一项能力是否存在，不看文件在不在，看**有没有调用方**。

### 3. 文档与实现的目录名分叉，会让门禁站在错误的一侧

门禁是「按文档写的规则」去检查代码。
所以**文档写错了，门禁就会保护错误的东西**。

这次的修法是让两边都认（`pkgs` + `packages` 都映射到 PACKAGES），
而不是只改文档 —— 改了文档但代码里的旧路径还在，同样的坑会再踩。

### 4. 审计要跑 classifyPath 这类「活代码」，不是读注释

如果只读 `layers.mjs` 的源码，会看到 `main/packages/ → PACKAGES`，
觉得「有映射，没问题」。

**只有真跑一遍 `classifyPath("main/pkgs/...")` 才知道它返回 `other`。**

## 落地

| 项 | 值 |
| --- | --- |
| `toolchain/scripts/lib/layers.mjs` | 加 `main/pkgs/`、`main/src/` → 新层 `SHARED_SRC`；补 PACKAGES 与 SHARED_SRC 的禁止依赖边 |
| `toolchain/scripts/check-layers.ps1` | `-ScanRoots` 加 `main/pkgs`、`main/src` |
| `toolchain/scripts/verify-structure.ps1` | 必须存在的目录加 `main/pkgs`、`main/src/{provider,core}` |
| `CLAUDE.md` | 分区契约补 `main/pkgs`、`main/src`、`tools/` 三行；铁律 3 的路径改对 |
| 效果 | 扫描 81 → **102** 文件；error 仍 0（说明修完是真的干净） |
