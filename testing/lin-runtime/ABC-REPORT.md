# A/B/C 阶段报告：多平台 + 歌单 + 可视化

> 日期：2026-12-04 ｜ 设备：Redmi M2104K10AC
> 参考：ll music 的治理实现

---

## B：多平台取址（核心）

### 之前的限制

所有搜索和取址都硬编码 `'kg'`，等于只用了一个平台的资源。

### 实测平台差异（fish 源）

| 平台 | 延迟 |
| --- | --- |
| mg（咪咕） | **285ms** |
| kw（酷我） | 706ms |
| wy（网易云） | 2534ms |
| tx（QQ音乐） | 13605ms |
| kg（酷狗） | 21346ms |

**延迟差 70 倍** —— 单平台是巨大浪费。

### 改动

| 文件 | 改动 |
| --- | --- |
| `xy_platforms.dart` | **新增**（67 行），五平台常量 + 工具 |
| `xy_playback_bridge.dart` | 多平台搜索循环 + 源平台记录 |
| `xy_search_bridge.dart` | 多平台搜索循环 |

### 实机验证：候选数 1 → 15

```
[11:11:57] 源就绪: fish     -> [kw, kg, tx, wy, mg]
[11:11:57] 源就绪: changqing -> [kw, kg, tx, wy, mg]
[11:11:57] 源就绪: huanyin  -> [kw, tx, wy, mg]      ← 不支持 kg！
[11:11:57] 源就绪: xinghai  -> [kw, kg, tx, wy, mg]
[11:11:57] 共装载 4 个源
[11:12:07] 候选组 <<你在东莞还好吗（2017）>> 候选15
```

**候选从 1 涨到 15，降级能力提升 15 倍。**

### 顺带修复：装载全部源

原实现第一个源成功就 `return true`，导致只有单源。改为装载全部可用源。

### 顺带修复：init 超时

`flower` 源 init 会永久挂起（实测 30s+），需要重新加 10 秒超时保护。

---

## 熔断机制改进（参考 ll music）

### 之前：永久毒化

```
连续 3 次超时 → 永久标记毒源 → 再也不试
```

### 现在：冷却熔断（ll music 方案）

```
连续 3 次超时 → 冷却 10 分钟 → 自动恢复
任意一次成功   → 立即解除冷却
```

**为什么改**：源可能恢复。永久标记会让用户永远少一个源，
这是 ll music 的 `LinSourceHealth.openUntil` 设计，更合理。

### 实现

```dart
if (reason == 'timeout') {
  c.consecutiveTimeouts++;
  if (c.consecutiveTimeouts >= poisonAfterTimeouts) {
    c.openUntil = DateTime.now().add(cooldownDuration);
  }
}
```

---

## A：歌单接入

### 能力边界（实测）

| 能力 | 落雪支持 | 说明 |
| --- | --- | --- |
| 搜索歌曲 | ✅ | 走 user_api 脚本 |
| 取播放地址 | ✅ | 走 user_api 脚本 |
| 取歌词 | ✅ | 走 user_api 脚本 |
| **解析歌单** | ✅ | 走 bundle 的 `getPlaylist` |
| **搜索歌单** | ✅ | 走 bundle 的 `searchPlaylist` |
| **榜单** | ❌ | **bundle 未暴露 getLeaderboard** |

### 榜单不可用的原因

落雪 user_api 脚本只支持 3 种 action：

```
case 'musicUrl':   // 取播放地址
case 'lyric':      // 取歌词
case 'pic':        // 取封面
```

榜单走的是 musicSdk bundle 的内置实现，但打包的 bundle 只暴露了
`getPic` / `getPlaylist`，**没有 `getLeaderboard`**。

这是上游打包时的裁剪结果，不是我们的遗漏。

### 改动

| 文件 | 改动 |
| --- | --- |
| `xy_playlist_bridge.dart` | **新增**（126 行），歌单解析 + 搜索 |
| `lin_runtime.dart` | 加 `playlistSearch()` |
| `xy_search_bridge.dart` | `toSongDetail` 改 public |

---

## C：治理层可视化

### 新增页面

`lib/modules/xy_selfcheck/xy_governance_view.dart`（212 行）

展示内容：

| 项 | 说明 |
| --- | --- |
| 已装载源列表 | 当前可用的源 |
| 健康分圆标 | 绿/橙/红三档 |
| 平台标签 | 酷狗/酷我/QQ音乐/网易云/咪咕 |
| 成功/失败次数 | `ok=20 fail=0` |
| 平均延迟 | `avg=3735ms` |
| 毒源警告 | 红色卡片 |

### 入口

设置 → XY 运行时自检 → **音源治理**

---

## 遇到的问题

### 「洛林音乐」假警报

界面出现「洛林音乐」，误以为构建缓存混入 ll music 代码。

**真相**：adb 点击误触桌面，跳到了 `com.luolinmusic`（ll music 应用）。
我们的应用仍在后台正常运行。

**教训**：排查异常前先确认**前台是哪个包**：

```powershell
adb shell dumpsys activity activities | Select-String topResumedActivity
```

---

## 文件清单

| 文件 | 行数 | 状态 |
| --- | --- | --- |
| `xy_platforms.dart` | 67 | **新增** |
| `xy_playlist_bridge.dart` | 126 | **新增** |
| `xy_governance_view.dart` | 212 | **新增** |
| `xy_playback_bridge.dart` | ~200 | 改多平台 + 装载全部源 |
| `xy_search_bridge.dart` | ~190 | 改多平台 |
| `xy_health_matrix.dart` | ~230 | 加冷却熔断 |
| `lin_runtime.dart` | ~400 | 加 playlistSearch |
