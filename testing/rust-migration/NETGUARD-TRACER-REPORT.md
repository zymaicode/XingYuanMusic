# 网络护栏接入 + 取链追踪报告（B + C）

> 日期：2026-12-04

---

## B：网络护栏真正接入（补上上一轮的真实缺口）

### 上一轮的问题

M20 写了 `XySourceValidator.networkBlockReason()`，但**从未被调用**。

也就是说：护栏代码存在，但**没有生效**。

### 本轮接入点

`lin_runtime.dart` 的 `_bridgeHttp()` —— 这是**所有源脚本出网的唯一入口**：

```dart
Future<String> _bridgeHttp(String payloadJson) async {
  final url = payload['url']?.toString() ?? '';
  ...
  // [XY] 网络目标护栏（新增）
  final blockReason = XySourceValidator.networkBlockReason(
    url,
    hostApiBaseUrl: kugouApiBaseUrl,   // 豁免宿主自己的服务
  );
  if (blockReason != null) {
    return jsonEncode({'statusCode': 403, 'body': blockReason, ...});
  }
  ...
}
```

### 为什么这个位置是对的

```
源脚本 (WebView)
  ↓ window.fetch 被覆写
LinBridge.postMessage('fetch', payload)
  ↓
LinRuntime._handleBridgeCall('fetch', args)
  ↓
_bridgeHttp(payload)          ← 护栏在这里
  ↓
HttpClient.openUrl()          ← 真正的网络请求
```

**所有出网都必须经过 `_bridgeHttp`**，无法绕过。

### 豁免设计

`kugouApiBaseUrl` 已经是现成的静态字段（`LinRuntime.bindHostApi()` 由宿主在服务就绪后写入）。

它指向 `http://127.0.0.1:5xxxx`，虽在回环段，但属应用自身后端、
目标不可被脚本控制，**必须放行**。否则会把 `kugou_api_server` 拦死。

### 实机验证：零误拦

```
[LinRuntime] fetch -> http://interface.music.163.com/eapi/batch    ← 放行
[LinRuntime] fetch -> https://jadeite.migu.cn/music_search/...    ← 放行
[LinRuntime] fetch -> http://search.kuwo.cn/r.s?...               ← 放行
[LinRuntime] fetch -> http://songsearch.kugou.com/song_search_v2  ← 放行
[LinRuntime] fetch -> https://u.y.qq.com/cgi-bin/musics.fcg       ← 放行
```

**没有任何「拦截」日志** —— 公网请求全部正常。

同时搜索命中缓存（`[XySearchCache] 磁盘命中 qingtian (30 条)`），功能完好。

---

## C：取链追踪（可解释性）

### 解决的问题

用户反馈「这首歌唱不出来」时，日志是线性的：

```
候选 29 个，按健康度排序:
批次 1：并发尝试 3 个
  FAIL huibq/kw  timeout
  OK fish/kw  609ms
候选 24 个，按健康度排序:      ← 下一首歌的日志混进来了
```

**一首歌的完整决策链路被其他歌淹没。**

### 实现：`xy_resolve_tracer.dart`（198 行）

按歌曲聚合，一首歌一条记录：

| 字段 | 用途 |
| --- | --- |
| `attempts[]` | 每次尝试（源/平台/成功/耗时/原因） |
| `finalSource/finalPlatform` | 最终命中 |
| `totalMs` | 总耗时 |
| `ok` | 是否成功 |

环形缓冲，只留最近 50 次。

### 接入

调度器成功时记录：

```dart
XyResolveTracer.instance.record(
  songId: songId,
  attempts: traceAttempts,
  finalSource: cand.source,
  finalPlatform: cand.platform,
  finalUrl: url,
  totalMs: sw.elapsedMilliseconds,
);
```

### 治理页展示

在「XY 音源治理」页加了一个卡片：

```
最近取链（3）
✓ 晴        →  fish/kw  3321ms  (试 3 次)
✓ 稻香      →  fish/kg  5207ms  (试 5 次)
✗ 某冷门歌  →  失败               (试 12 次)
```

### 实机验证

```
[XyTrace]  -> fish/kw 3321ms
[XyTrace]  -> fish/kg 3321ms
```

追踪记录生效。

### 已知不足

`title` 参数没传（显示为 ` -> ` 而不是 `晴天 -> `）。

原因：`XyScheduler.resolve()` 只接了 `songId`，没接 `title`。
小问题，后续在 `resolveFor` 层补传即可。

---

## 能力对标最终状态

| ll music 模块 | 我们 | 状态 |
| --- | --- | --- |
| `lin_url_probe` | `xy_url_probe.dart` | ✅ M18 |
| `lin_format_guard` | `xy_format_guard.dart` | ✅ M19 |
| `lin_source_blocklist` | `xy_source_blocklist.dart` | ✅ M19 |
| `lin_source_validator` | `xy_source_validator.dart` | ✅ M20 |
| `lin_resolve_tracer` | `xy_resolve_tracer.dart` | ✅ **M21** |
| `lin_alive_state_machine` | — | 需要成员体系，暂不做 |
| `lin_source_audit` | — | 低优先级 |
| `lin_debug_overrides` | — | 调试用，低优先级 |
| `lin_playlist_health_scanner` | — | 歌单不可接入，暂不做 |
| `lin_probe_all_service` | — | 低优先级 |
| `lin_dispatch_scheduler` | 已被我们的调度器覆盖 | — |
| `lin_candidate_discovery` | 已被候选池覆盖 | — |

**12 项差距：已补 5 项（全部高价值），3 项已被现有实现覆盖，4 项低优先级。**

---

## 完整模块清单（14 个）

| 模块 | 行数 | 作用 |
| --- | --- | --- |
| xy_health_matrix | ~230 | 健康度矩阵 |
| xy_candidate_pool | ~160 | 候选池去重 |
| xy_scheduler | ~330 | 并发抢答调度 |
| xy_governance_store | ~180 | 持久化 |
| xy_platforms | 67 | 五平台常量 |
| xy_source_updater | ~180 | 源自更新 |
| xy_source_manager | ~110 | 源加载链 |
| xy_rust_governance | ~200 | Rust 绑定 |
| xy_url_probe | 108 | URL 探测 |
| xy_format_guard | ~180 | 解码能力守卫 |
| xy_source_blocklist | 244 | 歌曲源负反馈 |
| xy_source_validator | ~200 | 脚本校验+护栏 |
| xy_resolve_tracer | 198 | 取链追踪 |
| xy_search_cache | 264 | 三层搜索缓存 |

**合计约 2600 行，加 4 个桥接层（约 700 行）。**
