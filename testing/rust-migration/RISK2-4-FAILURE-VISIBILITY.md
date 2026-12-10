# 风险 2 / 4 修复：失败可见 + 缓存 TTL

> 日期：2026-12-10

---

## 风险 4：`_musicInfoCache` 无过期（已修）

### 问题

这个缓存给歌词桥接复用「播放时拿到的取链元数据」，原来只有「满 100 条清空」，
没有时间上限。长时间运行后会用到很久以前的结构。

风险场景：上游脚本升级换了 id/hash 体系 → 旧结构静默取链失败 → 歌词又没了，
而且看不出原因（和 P0 那次一模一样的失败形态）。

### 修复

```dart
class _MusicInfoEntry {
  final Map<String, dynamic> musicInfo;
  final String platform;
  final String scriptId;
  final DateTime at;          // ← 新增
}

static const Duration _kMusicInfoTtl = Duration(minutes: 30);

_MusicInfoEntry? musicInfoOf(String name, String artist) {
  final entry = _musicInfoCache[_cacheKey(name, artist)];
  if (entry == null) return null;
  if (DateTime.now().difference(entry.at) > _kMusicInfoTtl) {
    _musicInfoCache.remove(key);   // 顺手清掉
    return null;
  }
  return entry;
}
```

TTL 取 30 分钟：比搜索结果缓存（10 分钟）长，因为它只服务同一次播放的歌词请求；
但不设上限就等于永久缓存，那个更危险。

---

## 风险 2：歌词链路失败不可见（已修关键 4 处）

### 问题

全项目 1238 处 `catch`，关键文件内 116 处，`player_provider.dart` 占 91 处。
大量 `catch (_) {}` **完全静默** —— 歌词 P0 能潜伏那么久，就是因为整条调用被
静默 catch 包住，连一行日志都没有。

### 修复（只动关键路径，不动其他 87 处）

`player_provider.dart` 歌词链路的 4 处 `catch (_) {}` 改为留痕：

| 位置 | 标签 |
| --- | --- |
| 落雪取词 | `[XyLyric] 落雪取词失败` |
| 酷狗兜底取词 | `[XyLyric] 酷狗兜底取词失败` |
| 歌词解析/装配 | `[XyLyric] 歌词解析/装配失败` |
| 歌词推送整体 | `[XyLyric] 歌词推送整体失败` |

```dart
} catch (e) {
  // [XY] 不再静默吞掉：至少留一条错误痕迹，否则这类问题无法定位。
  if (kDebugMode) debugPrint('[XyLyric] 落雪取词失败: ' + e.toString());
}
```

只加 `kDebugMode` 守卫：release 版本零开销，debug 版本能定位问题。

---

## 回归验证

| 项 | 结果 |
| --- | --- |
| 编译 | 0 error |
| 播放 | 正常 |
| 歌词 | `内置 kg 命中 1051 字符`，页面正常渲染 |
| 新增错误日志 | 0 条（本次未触发失败，属正常） |
| 崩溃 | 无 |

---

## 四项风险最终状态

| # | 风险 | 状态 |
| --- | --- | --- |
| 1 | 无 bundle 构建流程 | ✅ 已修（vendor + esbuild + 校验脚本） |
| 2 | 失败不可见 | 🟡 关键 4 处已修，其余 87 处仍静默 |
| 3 | 一次播放重复取链 | ✅ 已修（搜索结果缓存） |
| 4 | `_musicInfoCache` 无 TTL | ✅ 已修（30 分钟） |

### 风险 2 剩余部分为什么先不动

其余 87 处分布在播放/音源/UI 各处，不是同一类问题，逐个加日志需要先判断
「这个失败是否该被用户看见」。盲目加会让 debug 日志淹没成噪声。

建议做法：等下次出现具体问题时，在哪条链路上加哪一段，而不是一次性刷全。
