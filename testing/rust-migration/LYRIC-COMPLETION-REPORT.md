# 残留排查 + 歌词补完报告（B + C）

> 日期：2026-12-04 ｜ 设备：Redmi M2104K10AC

---

## B：LinBoot 残留排查 —— 结论是「无需清理」

### 现象

日志里出现：

```
[LinBoot] 探活 builtin:fish/kg => OK (词=晴天 样本1 音质=128k)
[LinBoot] 巡检 builtin:fish/mg => OK
```

看起来像 ll music 残留逻辑拖慢启动。

### 排查过程

| 步骤 | 操作 | 结果 |
| --- | --- | --- |
| 1 | 搜 `lib/**/*.dart` 里的 `LinBoot` | **0 处** |
| 2 | 搜整个项目（排除 build/.dart_tool） | **0 处** |
| 3 | 查当前进程日志 | 无 `LinBoot` |
| 4 | 查是否有多个进程 | **发现旧进程还在跑** |

### 真相

`install -r` 后，旧进程没有立即退出，继续往 logcat 写日志。

```
旧进程 4026  →  LinBoot 日志（旧代码）
新进程 4299  →  无 LinBoot       （新代码）
```

**源码里从来没有 `LinBoot`，是新旧进程日志混杂造成的误判。**

### 教训

```powershell
# 排查日志问题前，先确认是哪个 PID
adb shell pidof com.zymaicode.xingyuan
adb logcat -d --pid=<PID>

# 彻底清理：
adb shell am force-stop com.zymaicode.xingyuan
adb shell pkill -f com.zymaicode.xingyuan
```

### 验证

清理后重启，PID 6148：

```
[XyBridge] 共装载 5 个源
[XyGov] Rust 治理层已加载 v0.1.0
候选 19 个，按健康度排序:
动态批次大小: 3（候选 19 个）
```

**无任何 LinBoot 输出。**

---

## C：歌词补完（真正的遗漏）

### 之前的状态

M4 阶段以为歌词只改了 1 处，实际上有 **3 处**调用点：

| 文件 | 场景 | M4 时状态 |
| --- | --- | --- |
| `player_provider.dart` | Lyricon 推送（桌面歌词） | ✅ 已改 |
| `full_player.dart` | 主播放页 | ✅ 已改（D 阶段） |
| **`full_player_am.dart`** | **AM 播放页** | ❌ **遗漏** |
| **`car_mode_lyric_bar.dart`** | **车机模式** | ❌ **遗漏** |

### 本次修复

两处都改为「落雪优先 + 酷狗兜底」：

```dart
// [XY] 歌词优先走落雪源（酷狗 API 保留用于其他功能）
final xyLrc = await XyLyricBridge.instance.fetchLrc(
  name: song.title,
  artist: song.artist != '未知艺术家' ? song.artist : '',
);
if (xyLrc != null && xyLrc.isNotEmpty) {
  text = xyLrc;
} else {
  // 回退：落雪拿不到时才用酷狗
  final lyric = await _kugou?.getLyric(...);
}
```

### 一个结构坑

用文本锚点替换时，删除范围算错，连带删掉了 `if (mounted && generation == ...)` 块，
导致 `lyricText` 作用域错乱、类结构破坏（8 个 error）。

**教训**：删除式替换必须先用行号确认起止位置，不要依赖文本锚点的「看起来连续」。

修复后 `flutter analyze lib` 全绿。

---

## 逐项核实：仍用酷狗的地方是否合理

| 位置 | 功能 | 保持酷狗的理由 |
| --- | --- | --- |
| `player_provider.dart:7260` | **伴奏（KTV 伴唱）** | 伴奏是酷狗独占资源，落雪源没有 |
| `kugou_provider.getSongUrl` | 平台业务方法 | 保留给榜单/歌单等业务调用 |
| `dlna_provider.dart:201` | DLNA 投屏 | 需酷狗原始地址 |
| `mcp_*` | MCP 工具 | 内部查询，非播放路径 |

**这些都是合理保留，符合「酷狗 API 全面保留，留作他用」。**

---

## 最终状态

### 播放链路：全部走落雪

| 能力 | 来源 | 调用点 |
| --- | --- | --- |
| 搜索 | 落雪（4源×5平台） | 1 处 |
| 取址 | 落雪（并发抢答） | 11 处 |
| 歌词 | 落雪（4 处全改） | **4 处** |
| 歌单 | 落雪 bundle | 2 处 |

### 保持酷狗（合理）

| 能力 | 理由 |
| --- | --- |
| 发现页/榜单/热搜 | 平台运营数据，落雪无接口 |
| 搜索建议 | 同上 |
| 歌手/专辑详情 | 同上 |
| 伴奏（KTV） | 酷狗独占资源 |
| 评论/用户/会员 | 账号体系 |
