# AGENT.md — XY Music 协作规范

> 下辖于 CLAUDE.md。冲突以 CLAUDE.md 为准。

## 1. 角色分工

| 角色 | 职责 | 产出位置 |
| --- | --- | --- |
| 文档 Agent | 写 PRD / TRD / ARD | 项目根 + docs |
| 内核 Agent | 落雪 musicSdk 接入与验证 | `testing/` |
| 治理 Agent | 健康度 / 候选池 / 调度 | `testing/` → `main-code/` |
| 外壳 Agent | md3Music / EchoMusic 适配 | `testing/` |
| Rust Agent | Rust 迁移（独立子区） | `testing/rust-migration/` |

## 2. 工作流

```
① 读 CLAUDE.md → ② 查 ARD 任务板 → ③ 在 TRD 找依据
→ ④ 在 testing/ 写验证 → ⑤ 通过后并入 main-code/
→ ⑥ ARD 更新 → ⑦ memory/ 沉淀
```

## 3. 交付自检（三项）

1. **证据**：每条结论有路径/行号/实测数字？
2. **未确认**：拿不到的标注了吗？
3. **位置**：改动放在正确的分区了吗？（testing 还是 main-code）

## 4. 常见越界

| 越界 | 正确做法 |
| --- | --- |
| 直接改 `open-source/` | 复制到 `testing/` 或 `main-code/` 再改 |
| 未验证就并入 `main-code/` | 先在 `testing/` 跑通 |
| 改 UI 让功能跑通 | UI 零改动是铁律；改适配层 |
| 用推测填补空白 | 写「未确认」并给验证方法 |
| 改落雪源码 | 写适配层/垫片 |

## 5. 派任务模板

```markdown
# 任务：<一句话目标>

## 背景
## 样本/输入
## 必须先读
## 交付（精确路径 + 格式）
## 硬约束
- 只读 / 只写哪个区
- 每条结论带证据
- 未确认要标注
## 优先级（时间有限时按此顺序）
```

## 6. Rust 子区协作

| 项 | 约定 |
| --- | --- |
| 位置 | `testing/rust-migration/` |
| 桥接 | flutter_rust_bridge v2 |
| 等价标准 | **逐字节一致**（不放宽容差） |
| 迁移顺序 | 纯函数优先 → 有状态 → IO |
| **禁止** | 迁 UI（UI 留 Flutter） |

## 7. 与其他项目的边界

| 项目 | 关系 |
| --- | --- |
| `ll music` | 可复用的前期探索，**代码可直接搬** |
| `LX Music` | 上一代项目（已转型），仅作历史参考 |
| `Ghidra` | 逆向取证在那，本仓库不做逆向 |

## 变更记录

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| v1.0.0 | 2026-12-02 | 建立 |
