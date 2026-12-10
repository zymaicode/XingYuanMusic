# P0 级问题审计（同类排查）

> 日期：2026-12-10
> 出发点：歌词 P0 的成因是「占位未移植 + 导出缺口 + 架构假设」，按同一模式全量排查

---

## 一、本轮已修

### 1. 搜索页双源标签（P1，产品定位冲突）

**现象**：搜索后出现「酷狗源 / 洛林源」两个按钮。

**成因**：整体复用 ll music 的 `search_page.dart` 时，带入了它的 R35「两源同级并列」设计。
这和我们「单一去重结果」的核心定位直接冲突。

**修复**：

| 改动 | 说明 |
| --- | --- |
| `kHeight 56 → 0` + 返回 `SizedBox.shrink()` | 分段控件消失，且不留 56px 空隙 |
| `_sourceTabIndex 0 → 1` | 固定落到落雪面板 |
| `_performSearchByType` 去掉 `kugouProvider.search` | 搜索只走 `LuolinSearchService` |
| 移除 `_showLin` 筛选按钮 | 它只能隐藏唯一内容 |

**实测**：双源标签消失，类型页签（歌曲/专辑/歌手/歌单/歌词）保留，单一列表每条带「落雪·KG」徽章。

### 2. 失败分类依赖酷狗登录态（P1，逻辑错误）

**位置**：`player_provider.dart` 两处

```dart
authenticationRequired: !KugouApiClient().isLoggedIn,
```

**后果**：取链已 100% 走落雪，但分类仍看酷狗登录态。用户未登录酷狗时，
任何落雪取链失败都会被判成「鉴权失败」→ 确定性失败 → 不重试、弹错误条、跳歌。

**修复**：两处改为 `authenticationRequired: false`（并删掉因此不再使用的 `apiClient`）。

### 3. 三个取词入口缺 `kgHash`（P1，功能缺口）

4 个歌词入口只有 `player_provider` 传了 `kgHash`，其余 3 个没传：

| 文件 | 状态 |
| --- | --- |
| `player_provider.dart` | ✅ 原有 |
| `full_player.dart` | ✅ 已补 |
| `full_player_am.dart` | ✅ 已补 |
| `car_mode_lyric_bar.dart` | ✅ 已补 |

没有 hash，内置 kg 歌词只能按歌名匹配 → 容易命中翻唱。

### 4. 品牌命名不一致（P2）

124 处用户可见「洛林」→ 统一改「落雪」（24 个文件，0 残留）。

### 5. 失效文案（P1）

`luolin_source_pool_page.dart` 里两段仍在描述已删除的双源行为：

```
「落雪源与酷狗源同级并列：搜索结果里两边都会出现」
「落雪源与酷狗源同级，不是备用或兜底；两边结果并列展示」
```

改为：

```
「落雪源是唯一的取链来源：搜索与播放都走这里。同曲多源都有时只显示一条，按匹配度取最优。」
```

### 6. 新增防复发脚本

`testing/rust-migration/verify-lin-bundle.mjs`

检查 5 类：

| 检查 | 防的是什么 |
| --- | --- |
| 6 个导出齐全 | `getLyric` 缺失那次事故 |
| KRC 解码非占位 | 占位 `throw` 事故 |
| KRC 解码真实实现 | 同左 |
| zlib inflate 存在 | 解码依赖 |
| 平台 getLyric ≥ 5 | 平台覆盖 |

实测：10 项全部通过。

---

## 二、已排查、确认无害

| 项 | 结论 |
| --- | --- |
| `depth_cover_cache.dart` 的 `on UnimplementedError` | 平台路径异常兜底，正常 |
| `lin-runtime.js` 的「deflate 仅占位」 | 歌词只用 inflate，不影响 |
| `server_bundle.js` 的「not implemented」 | 第三方压缩代码，误报 |
| bundle 导出 vs runtime 调用 | 6 个导出 ↔ 6 个调用，无缺口 |
| 源脚本是否含旧 shim | 不含，shim 只内联在 bundle |

---

## 三、潜伏风险（已记录，未修）

### 风险 1：没有 bundle 构建流程（高）

`musicsdk.bundle.js` 是 esbuild 预编译产物，仓库里找不到构建脚本。
本轮是我**手工补丁**进去的（`decodeKrc` + `getLyric` 导出）。

**后果**：以后任何人改 `musicsdk-shim/*.js`，bundle 都不会自动更新。
这正是歌词 P0 的另一半成因。

**缓解**：已加 `verify-lin-bundle.mjs`，提交前跑一次能挡住。
**根治**：需要把那次一次性打包的 esbuild 配置补回仓库。

### 风险 2：失败不可见（中高）

| 范围 | 数量 |
| --- | --- |
| 全项目 `catch` | 1238 处 |
| 关键文件内 | 116 处 |
| `player_provider.dart` | 91 处 |

大量 `catch (_) {}` 完全静默。歌词 P0 这么久没被发现，就是因为整条调用被 `catch (_) {}` 包住。

**建议**：关键路径至少 `debugPrint` 一行错误类型。

### 风险 3：一次播放重复取链（中）

实测一次播放触发：

```
目标匹配 6 次
全平台搜索 7 次（各平台并发，后台约 4.1 秒）
```

队列里的歌元数据已知，不该每次都「搜索→匹配→取链」。
`_musicInfoCache` 已铺路，但预取路径没接。

### 风险 4：`_musicInfoCache` 无 TTL（低）

只做「满 100 条清空」，没有过期。长期运行可能用到陈旧元数据。

---

## 四、验证

| 项 | 结果 |
| --- | --- |
| 全项目编译 | **0 error** |
| 构建 | ✅ 成功 |
| 搜索页双源标签 | ✅ 已消失 |
| 播放 | ✅ 正常 |
| 歌词 | ✅ `内置 kg 命中 1051 字符`，页面正常滚动高亮 |
| 崩溃 | 无 |
| 防复发脚本 | ✅ 10/10 通过 |
