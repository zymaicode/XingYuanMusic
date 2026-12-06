# C：音源管理 UI 全量复用

> 日期：2026-12-06

---

## 一、复用什么

| 文件 | 行数 |
| --- | --- |
| `luolin_source_pool_page.dart` | 1064 |
| `lin_governance_page.dart` | 223 |
| `lin_dev_console_page.dart` | 208 |
| `lin_source_health_page.dart` | 189 |
| `local_playlist_page.dart` | 160 |
| `lin_resolve_trace_sheet.dart` | 92 |
| **合计** | **1936 行** |

### 配套依赖

| 文件 | 行数 |
| --- | --- |
| `widgets/lin_source_visualization.dart` | 231 |
| `data/repositories/local_playlist_repository.dart` | 217 |
| `pubspec` 新增 `file_picker: ^13.4.1` | — |

---

## 二、页面能力（实测截图确认）

```
洛林音源                                    +
┌─────────────────────────────────────────┐
│ 💡 当前可用音源不足                       │
│ 社区音源会随服务下线而失效，属正常现象。   │
│ 可以导入新的音源脚本，或先重新探测一次。   │
│                                          │
│ [📄 导入音源文件]  [🔗 从链接导入]        │
│ 🔄 重新探测                               │
└─────────────────────────────────────────┘

洛林源健康度                                🔄
│ ● 暂无数据 / 等待首次探测 / 每15分钟巡检  │

  8        40        0        0
在线源  源×平台    熔断   候选副本

音源健康度（按源聚合·含趋势）
┌────────────────────────────────────┐
│ F  fish                             │
│    kw·kg·tx·wy·mg                   │
│    趋势采集中…                       │
│ [kw][kg][tx][wy][mg]                │
└────────────────────────────────────┘
```

### 对比我之前自研的「自有音源」卡片

| 能力 | 我的卡片 | ll music 页面 |
| --- | --- | --- |
| 源列表 | ✅ | ✅ |
| 启停开关 | ✅ | ✅ |
| 删除 | ✅ | ✅ |
| 文本粘贴导入 | ✅ | ✅ |
| **从链接导入** | ✅ | ✅ |
| **导入音源文件**（file_picker） | ❌ | ✅ |
| **重新探测** | ❌ | ✅ |
| **健康度矩阵** | ❌ | ✅ |
| **趋势图** | ❌ | ✅ |
| **熔断计数** | ❌ | ✅ |
| **候选副本数** | ❌ | ✅ |
| **每 15 分钟自动巡检** | ❌ | ✅ |
| **调试面板** | ❌ | ✅ |
| 代码量 | 约 120 行 | **1936 行** |

---

## 三、接入方式

### 主导航一等公民（ll music 原设计）

```dart
// tab_config_provider.dart
TabItem(id: 'lin_sources', label: '音源', pinnedTitle: true),
```

ll music 的口径：

> 音源治理必须与内容页同权重，用户一进入就能看到。
> 不是「我的」里的卡片、也不是设置里的二级页。

### 路由

```dart
'/lin_sources':         (_) => const LuolinSourcePoolPage(),
'/lin_source_health':   (_) => const LinSourceHealthPage(),
'/lin_governance':      (_) => const LinGovernancePage(),
'/lin_local_playlist':  (_) => const LocalPlaylistPage(),
```

### 底部导航

从 5 个标签增加到 **6 个**，音源页在第 5 位（拼图图标）。

---

## 四、附带修复

`Playlist` 模型缺 `ownerAccount` / `guestAccount` 字段，
导致 `local_playlist_page` 无法编译。已用 ll music 的版本替换（124 → 137 行）。

---

## 五、验证

| 项 | 结果 |
| --- | --- |
| 编译错误 | **0** |
| 底部导航 | 5 → **6** 个标签 |
| 音源页 | ✅ 完整渲染 |
| 源统计 | 8 在线源 / 40 源×平台 |
| fish 源 | ✅ 显示 5 平台能力 |

---

## 六、累计复用统计

| 类别 | 规模 |
| --- | --- |
| `services/lin/` | 30 文件 4114 行 |
| `services/cloud/` | 4 文件 606 行 |
| `modules/lin_source/` | 6 文件 1936 行 |
| `data/`（db/model/repo） | 4 文件 868 行 |
| `widgets/` | 1 文件 231 行 |
| **合计** | **45 文件 7755 行** |

**删除的自研代码：1450 行 → 剩余委托层 320 行。**
