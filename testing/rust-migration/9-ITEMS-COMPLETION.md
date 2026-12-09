# 54 文件判定：9 项全部处理完毕

> 日期：2026-12-09

---

## 完成情况

| 优先 | 项 | 结果 |
| --- | --- | --- |
| **P0** | T-027 歌词校准 | ✅ **实施**（4 处接线） |
| **P0** | 账号切换清云缓存 | ✅ **实施**（补 clearAll） |
| **P1** | song_list_item 来源徽章 | ✅ **实施**（实测 9 行全部显示） |
| **P1** | lyrics_view 两级确认 | ✅ **实施**（useTwoStep=true 已确认） |
| P2 | songs_page 排序持久化 | ⏭ **我们已有且更好** |
| P2 | platform_capabilities | ⏭ **我们已有且更完整** |
| P3 | import_playlist_page | ✅ **实施**（整体替换 964 行） |
| — | player_provider C方案候选重试 | ⏭ 判定不补（架构冲突） |

---

## P2 两项的详细判定

### songs_page 排序持久化：我们已有且架构更好

| 项 | ll music | 我们 |
| --- | --- | --- |
| key | `local_songs_sort_by` | **同名** |
| 存储 | 页面内部 `_sortBy` | `SongsToolbarController` **外部持有** |
| 状态共享 | 无（页面私有） | **controller 共享真值** |
| 参数 | 无 toolbar/topInset | **支持 toolbar / showHeaderActions / topInset** |

**我先尝试整体替换，结果 6 个错误** —— 我们的调用方传了 ll music 不支持的参数。

这说明我方是**重构后的增强版**，不该替换。已回滚。

### platform_capabilities：我们更完整

| 能力 | ll music | 我们 |
| --- | --- | --- |
| `supportsSystemAudioEffects` | `isAndroidPlatform` | **`isAndroidPlatform \|\| isWindowsDesktop`** |
| `supportsViperMaster` | `isAndroidPlatform` | **`isAndroidPlatform \|\| isWindowsDesktop`** |

ll music 只支持 Android，我们**同时支持 Windows**（说明我们做了 Windows 端等价实现）。

ll music 的原注释说明了为什么必须隐藏入口：

> ⚠️ 危险之处：**它不会报错**。`setEnabled(true)` 照样返回成功、持久化也照样写入，
> 但 `tryBind()` 早已 return false ⇒ 没有任何音效被挂载。
> 用户看到"已开启"却听不出变化，是典型的假成功。

我们既然 Windows 有实现，就不该照抄它的限制。

---

## P3：import_playlist_page（964 行）

带回的能力：

| 能力 | 说明 |
| --- | --- |
| 第三方分享链接解析 | WebView 跑落雪 `songList` |
| 酷狗音源探测 | 对候选逐个探测可用性 |
| 源选择模式应用 | 全酷狗 / 全落雪 / auto / custom |
| 导入到本地混合歌单 | |

依赖全部齐备（8 个内部文件），编译零错误。

---

## 全部验证

| 项 | 结果 |
| --- | --- |
| 编译错误 | **0** |
| 构建 | ✅ 成功 |
| 首帧 | 2905ms |
| 崩溃 | 无 |

### 真机确认的功能

```
来源徽章：晴天 [落雪·KG]           ← 搜索页 9 行全部显示
两级确认：useTwoStep=true           ← 运行时日志确认
歌词校准：开校准窗口 expected=5668ms ← 换源时触发
源装载：共装载 7 个源
```

---

## 累计成果（M25~M32）

| 里程碑 | 内容 |
| --- | --- |
| M25 | 全面复用 ll music（55 文件 14712 行） |
| M26 | 音源管理 UI（6 页面 1936 行） |
| M27 | 直链缓存 + playlist/search 页 |
| M28 | modules 逐目录对齐 |
| M29 | 54 文件判定（9 补 45 不补） |
| **M30** | **T-027 歌词校准 + 账号清缓存** |
| **M31** | **来源徽章 + 失败标记** |
| **M32** | **两级确认 + import_playlist** |
