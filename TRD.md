# TRD — XY Music 技术需求文档

> 版本 v0.0.1 ｜ 更新 2026-12-02
> 只写「怎么实现」。每条能回溯到 PRD 的 FR/NFR 编号。

## 1. 总体架构

```
┌─────────────────────────────────────────────────┐
│ 外壳层（UI 零改动）                               │
│  Android/TV: md3Music (Flutter 6.3.0)           │
│  Windows:    EchoMusic (Electron+Vue)           │
├─────────────────────────────────────────────────┤
│ 适配层（我们写的）                                │
│  KugouProvider（保留，酷狗 API 全留）             │
│  XySourceProvider（新增，落雪六源）               │
├─────────────────────────────────────────────────┤
│ 治理层（我们写的，核心价值）                       │
│  音源健康度 / 歌曲候选池 / 音源候选池 / 智能调度    │
├─────────────────────────────────────────────────┤
│ 内核层（零改动）                                  │
│  落雪 musicSdk 六源 + user_api 脚本沙箱           │
└─────────────────────────────────────────────────┘
```

## 2. 内核接入方案（TRD-01，对应 FR-01/02）

### 2.1 落雪六源能力矩阵（实测）

| 源 | 搜索 | 榜单 | 歌单 | 歌词 | 封面 | 热搜 | 评论 | 专辑 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| kg | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| tx | ✅ | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ❌ |
| kw | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| wy | ✅ | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ❌ |
| mg | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ❌ | ✅ |
| bd | ✅ | ✅ | ✅ | ❌ | ❌ | ✅ | ❌ | ❌ |

**证据**：`open-source/lx-music-mobile/src/utils/musicSdk/{kg,tx,kw,wy,mg,bd}/` 逐目录核验

### 2.2 取址通道（关键事实）

**六源全部无 `musicUrl.js`**，取址统一走 user_api 脚本。

证据：`api-source.js:44-54` —— `apiList` 全被注释，只有 `global.lx.apis[source]` 一条路。

**含义**：必须接入脚本宿主，否则无法播放。

### 2.3 Android 承载方案（已验证）

参照 `ll music` 的 `lin-runtime.js`（402 行）：

| 问题 | 解法 | 验证状态 |
| --- | --- | --- |
| WebView 无 Buffer | Uint8Array + 自实现 base64 | ✅ 11 项验证通过 |
| WebView 无 zlib | 纯 JS inflate | ✅ 与 Node zlib 逐字节一致 |
| WebView 无 crypto | Dart 桥 (md5/aes/rsa) | ✅ |
| 老 WebView 缺 API | AbortSignal.any/.timeout 垫片 | ✅ |
| CORS 限制 | 经 Dart 桥出网 | ✅ |

### 2.4 PC 承载方案

Node 环境直接跑 musicSdk（无 WebView 限制）。

## 3. 治理层设计（TRD-02，对应 FR-01/02、NFR-01）

### 3.1 音源健康度

```
每个源脚本 → 定期探测 → 打分
指标：成功率 / P95 延迟 / 可用音质 / 失效速度
状态机：unknown → healthy → degraded → unavailable
熔断：连续 N 次失败 → 冷却 M 分钟
```

参照：`ll music/main-code/lib/services/lin/lin_alive_state_machine.dart`（112 行）

### 3.2 歌曲候选池

```
一首歌在多源有多版本 → 收集 → 评分 → 择优
评分维度：音质档位 / 时长匹配度 / 来源健康度
键：recordingId（同曲判定）
```

参照：`candidate_pool.dart`（193 行），含 recordingId/variantOf/score/qualityRank

### 3.3 去重规则

| 条件 | 判定 |
| --- | --- |
| 歌名完全相同 | +权重 |
| 歌手有交集 | +权重 |
| 时长差 ≤ 2s | +权重 |
| 综合分 ≥ 阈值 | 判为同曲 |

### 3.4 智能调度

```
播放请求 → 取候选列表 → 按 (健康度 × 音质) 排序
→ 依次尝试 → 成功即返回
→ 全失败则报错（不静默替换版本，红线 R-2）
```

## 4. 外壳适配方案（TRD-03）

### 4.1 md3Music（Android/TV）

| 项 | 现状 | 我们的动作 |
| --- | --- | --- |
| UI | 197 文件 / 约 12 万行 | **零改动** |
| KugouProvider | 3427 行 | **保留** |
| kugou_api/ | 14 文件 / 12252 行 | **保留** |
| kugou_api_server (Rust) | 116 文件 | **保留** |

**接入方式**：新增 `XySourceProvider`，与 `KugouProvider` 并列，由搜索/播放层调用。

### 4.2 耦合面（实测）

`KugouProvider` 被 **55 个文件**引用（563 的 9.8%）：

| 层 | 引用数 |
| --- | --- |
| modules | 39 |
| providers | 6 |
| core | 5 |
| widgets | 4 |
| app.dart | 1 |

### 4.3 数据模型对齐

md3Music 用 `KugouSongDetail`。落雪 kg 源字段天然对齐：

| md3Music | 落雪 kg | 状态 |
| --- | --- | --- |
| hash | FileHash | ✅ |
| songName | OriSongName | ✅ |
| artistName | Singers | ✅ |
| albumName | AlbumName | ✅ |
| albumId | AlbumID | ✅ |
| duration | Duration | ✅ |
| hash320 | HQFileHash | ✅ |
| sqHash | SQFileHash | ✅ |

其他五源需适配层映射（落雪统一实体 `MusicInfoOnline` + `meta._qualitys`）。

## 5. 置空机制（TRD-04，对应 FR-06）

```dart
// 统一不可用占位
Future<T> unavailable<T>(String feature) {
  throw UnsupportedError('$feature 暂不可用，后续版本开放');
}

// 账号
bool get isLoggedIn => false;   // 永远未登录
Future<void> login() async => unavailable('账号登录');
```

**关键**：所有 `isLoggedIn` 分支在未登录时必须功能完整。

## 6. Rust 迁移子区（TRD-05）

| 项 | 约定 |
| --- | --- |
| 位置 | `testing/rust-migration/` |
| 桥接 | flutter_rust_bridge v2 |
| 等价标准 | **逐字节一致**（不放宽浮点容差） |
| 迁移顺序 | 纯函数 → 有状态 → IO |
| **不做** | 迁移 UI |

参照 ll music 已完成的 6 个单元（unit-001~006，全部逐字节验证通过）。

## 7. 技术风险

| # | 风险 | 对策 |
| --- | --- | --- |
| R-1 | 社区脚本质量参差 | 健康度管理 + 熔断 |
| R-2 | 脚本上游失效 | 自更新 + asset 兜底 |
| R-3 | WebView 版本差异 | 垫片 + 最低版本声明 |
| R-4 | 六源字段差异 | 落雪 core 层已统一，适配层只做实体转换 |
| R-5 | UI 改动风险 | 铁律 9：UI 零改动 |

## 8. 技术需求追溯矩阵

| TRD | 对应 PRD |
| --- | --- |
| TRD-01 内核接入 | FR-01, FR-02, FR-03 |
| TRD-02 治理层 | FR-01, FR-02, NFR-01 |
| TRD-03 外壳适配 | 全部 FR |
| TRD-04 置空机制 | FR-06 |
| TRD-05 Rust 迁移 | （技术债，无直接 FR） |

## 变更记录

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| v0.0.1 | 2026-12-02 | 建立 |
