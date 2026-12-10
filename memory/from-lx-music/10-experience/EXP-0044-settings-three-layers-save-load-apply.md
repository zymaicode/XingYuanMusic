# EXP-0044 —— 设置的三个层次：存下来、读回来、真生效

- 日期：2026-11-14 ｜ 关键词：设置持久化, 主题生效, 原子写, 降级标记

## 事件

用户说「设置改完重启就没了，等于不能用」。核对后发现三层只做了一层：

| 层 | 状态 |
| --- | --- |
| 存下来 | ❌ 只有内存态 |
| 读回来 | ❌ 每次启动都是默认值 |
| 真生效 | ❌ 主题改了界面没变 |

## 三层各自的坑

### 1. 存下来：首次启动不能写盘

```
用户没改过任何东西 → 不该产生垃圾文件
```

Windows 侧的 `settings-store-node.mjs` 早就写明了这条，Android 照做：
文件不存在时只返回默认值，不 `mkdirs()`。

验证方式不是看代码，是**真机上确认目录不存在**：

```
adb shell run-as luolin.shell.android ls files/settings/
→ 目录不存在（正确）
```

### 2. 写盘：原子写不是洁癖

```kotlin
tmpFile.writeText(payload)
if (file.exists()) file.delete()
tmpFile.renameTo(file)
```

直接写目标文件，断电会留下半截 JSON —— 下次启动解析失败，
用户的所有设置静默回默认。**先写 .tmp 再 rename 才有回退余地。**

### 3. 读回来：坏数据不覆盖原文件

```
读到损坏 JSON → 回落默认值 → **磁盘上的原文件保持原样**
```

覆盖掉的话用户连手工捡回的机会都没有。

### 4. 真生效：顺序错了等于白存

这是最难发现的一层。正确顺序：

```
① 算默认 token
② 读盘拿用户值
③ 用设置值覆写 token（主题色、字号）
④ **然后**才构造 TokenApplier
```

我把 ③ 放在 ④ 之后试过一次 —— 界面用的是默认配色，
设置读到了、存住了、日志也对，**就是没生效**。

### 5. 生效要能被证明

「生效了」不能靠肉眼看截图。加一条日志：

```kotlin
Log.i("luolin", "设置生效：theme=" + theme + " bg=" + appliedBackground + " fontScale=" + scale)
```

真机实测输出：

```
设置载入：loaded
设置生效：theme=light bg=#FAFAFA fontScale=1
```

**打出的是「实际用的底色」，不是「存的值」** —— 前者才能证明渲染走了这条路。

## 顺带做对的几件事

### 音质降级必须留痕

```js
return { ok: true, url, lv: "320k", wanted: "flac", degraded: true }
```

不标 `degraded` 的话，用户选了无损、实际听 320k，
界面仍显示「无损」—— 这比直接报错更糟，因为它骗人。

### 降级遇到 E_UNSUPPORTED 要立刻停

```
能力未实现 → 所有档位都会同样失败 → 试 4 次只是浪费 4 次超时
```

### LRU 要按「访问」排序

```js
get(key) { map.delete(key); map.set(key, entry) }  // 删了再插 = 移到末尾
```

只在 set 时移动的话，**频繁读取的热数据会被冷数据挤掉**。

### 过期项要在读取时清

只在容量满时清理 → 过期项长期占位 → 「看起来没满」但 map 里全是废数据。

## 落地

| 项 | 值 |
| --- | --- |
| `shell-android/SettingsStore.kt` | 新增：原子写、首次不写盘、坏数据不覆盖、版本迁移 |
| `shell-android/SettingsEffect.kt` | 新增：主题 palette、fontScale 覆写、reduceMotion |
| `ShellActivity.kt` | 顺序修正：读盘 → 覆写 token → 构造 applier；改动即落盘 |
| `main/src/core/search.mjs` | 新增：多源并行、去重标记、稳定排序、单源失败隔离 |
| `main/src/core/cache.mjs` | 新增：LRU + TTL（按访问排序、读时清过期） |
| `main/src/core/playback.mjs` | 新增：降级序列、degraded 标记、E_UNSUPPORTED 短路 |
| 测试 | `core-search-cache-playback.test.mjs` 22 例 |
| 真机 | 点「浅色」→ 落盘 → 重启 loaded → `bg=#FAFAFA` 实际生效 |
| 全量 | 1908 → **1930** |
