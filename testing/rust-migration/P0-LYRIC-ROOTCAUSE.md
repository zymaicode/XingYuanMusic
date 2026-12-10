# P0 根因复盘：为什么歌词功能整条链路是死的

> 日期：2026-12-10
> 结论：**三层叠加的架构误判 + 一个拼错的 ID + 一个占位文件**

---

## 一、落雪原版的歌词到底怎么走

读了 `open-source/lx-music-desktop` 源码，真实链路：

```
getLyricInfo(musicInfo)
  → handleGetOnlineLyricInfo           (core/music/utils.ts:472)
      → musicSdk[musicInfo.source].getLyric(toOldMusicInfo(musicInfo))
      → 失败 → getOtherSource() → 换源再试
```

`musicSdk` 是**内置平台实现**，每个平台一套：

```
src/renderer/utils/musicSdk/kg/lyric.js   4.1KB
src/renderer/utils/musicSdk/kw/lyric.js   8.6KB
src/renderer/utils/musicSdk/tx/lyric.js   9.1KB
src/renderer/utils/musicSdk/wy/lyric.js   9.7KB
src/renderer/utils/musicSdk/mg/lyric.js   3.2KB
```

kg 的实现是两步 HTTP + 解码：

```js
searchLyric  → http://lyrics.kugou.com/search?ver=1&man=yes&client=pc&keyword=...
getLyricDownload → http://lyrics.kugou.com/download?ver=1&client=pc&id=...&accesskey=...
  switch (body.fmt) {
    case 'krc': return decodeKrc(body.content)
    case 'lrc': return { lyric: Buffer.from(body.content,'base64').toString() }
  }
```

`decodeKrc` 在 `src/common/utils/lyricUtils/kg.js`（2.3KB）：

```js
const enc_key = Buffer.from([0x40,0x47,...,0x6e,0x69], 'binary')
const decodeLyric = str => {
  const buf_str = Buffer.from(str, 'base64').subarray(4)   // 切 KRC 头
  for (i...) buf_str[i] ^= enc_key[i % 16]                 // XOR
  inflate(buf_str, ...)                                    // zlib
}
```

**关键结论：歌词来自内置 musicSdk，不来自音源脚本。**

---

## 二、三个错误叠加成了 P0

### 错误 1：歌词解码从未移植（占位文件）

`assets/lin/musicsdk-shim/lyric-utils-kg.js` 原内容（0.7KB）：

```js
/**
 * 本轮目标是**搜索**，歌词解码暂不需要真实实现；
 * 但不能让 import 失败（会拖垮整个 bundle）。
 * 因此提供同名导出并明确抛错。
 */
export function decodeKrc(...args) {
  throw new Error('decodeKrc: 歌词解码尚未移植到 WebView（搜索功能不依赖）');
}
```

这是 M25 复用落雪内核时为「先跑通搜索」做的取舍。文件里写得很清楚，
但后续没人读这段注释，于是它成了埋在链路里的地雷。

**bundle 里是同一个占位**（`musicsdk.bundle.js:2092`）。
只改 shim 源文件无效——必须同时改 bundle（esbuild 预编译产物）。

### 错误 2：bundle 根本没导出 getLyric

`musicsdk.bundle.js` 的 `entry_exports` 只有 4 个：

```js
getPic, getPlaylist, search, searchPlaylists, sources
```

**没有 `getLyric`。** 而各平台的 `getLyric` 实现其实都在 bundle 里
（kg@2379、kw@3748、tx@6001、wy@7207、mg@8224），只是没接出来。

所以即使想走 lx 的原生路径，当时也走不通。

### 错误 3：我把它改成「只走音源脚本的 lyric」

ll music 的 `services/lin/` 里**根本没有歌词层**（只有偏移校准）。
我抄了全套 `services/lin/`，然后写下这行注释：

```dart
// [XY] 歌词只走落雪音源（酷狗 API 保留用于其他功能）
```

把唯一能用的链路（酷狗官方 `getLyricResult`，我方 201KB 完整实现含 KRC 解码）切断了，
换成一条从未被验证过的路。

### 附加错误：scriptId 拼错，遮蔽了真相

`sourceTag` 格式是 `lin:<platform>:<platform>`（`LuolinSearchService:159`），
**不含脚本名**。我写了：

```dart
scriptId: parts.length >= 2 ? 'builtin:' + parts[1] : '',
```

结果拼出 `builtin:kg`（平台名当脚本名），dispatch 必然 `handler not loaded`。

更糟的是它**遮蔽了真实症状**：预热用的是正确 scriptId（`builtin:fish`，成功），
dispatch 用错的，于是每次看到 `builtin:kg 失败`，
让人以为是「源不支持歌词」，而不是「ID 拼错了」。

---

## 三、为什么 ll music 没这个问题

| 项 | ll music | 我们（修前） |
| --- | --- | --- |
| 歌词主链路 | `_kugou!.getLyricResult()` | 落雪脚本 lyric action |
| 落雪歌词层 | **不存在**（只有偏移校准） | 我误以为存在 |
| `lyric-utils-kg.js` | 0.7KB 占位（同样残缺） | 0.7KB 占位 + **被当成唯一路径** |

ll music 的占位文件一样残缺，但它**不用**，所以不炸。
我抄了它的 `services/lin/`，却把它的**歌词主链路**换成了这个残缺部分。

根子在于：**「复用」只对齐了文件集合，没对齐调用关系。**

---

## 四、修复内容

### 1. 移植真实的 decodeKrc（bundle + shim 两处）

`assets/lin/musicsdk.bundle.js` L2092 起，逐行移植 lx 原版：

```js
const __krcEncKey = Buffer.from([0x40,0x47,...,0x6e,0x69], 'binary')
function decodeKrc(data) {
  const buf = Buffer.from(data, 'base64').subarray(4)
  for (i...) buf[i] ^= __krcEncKey[i % 16]
  inflate(buf, (err, out) => resolve(__krcParse(out.toString())))
}
```

往返实测：

```
输入 [1000,500]<0,200,0>晴<200,150,0>天
输出 [00:01.000]晴天                    ← 时间戳转换正确
输入 [65000,400]
输出 [01:05.000]                       ← 跨分钟正确
```

### 2. bundle 导出 getLyric

```js
// entry_exports
getLyric: () => getLyric,

// 平台 getLyric 返回 Promise 或 {promise,cancelHttp} 两种形态，统一收敛
async function getLyric(platform, songInfo) {
  const s = sources2[platform]
  if (!s || typeof s.getLyric !== 'function') throw new Error('getLyric not supported: ' + platform)
  const requestObj = s.getLyric(songInfo)
  if (requestObj && typeof requestObj.then === 'function') return await requestObj
  if (requestObj && requestObj.promise) return await requestObj.promise
  return requestObj
}
```

### 3. runtime.html 桥接

```js
window.__linLyric = function (platform, songInfo, callId) { ... }
```

### 4. Dart 侧

```dart
// lin_runtime.dart
Future<Map<String, dynamic>> getLyric(String platform, Map<String, dynamic> musicInfo)
```

### 5. 歌词链路改为三级（落雪优先，符合用户要求）

```
A. 落雪内置 musicSdk（lx 原生路径）  ← 首选，直连平台歌词接口
B. 音源脚本的 lyric action          ← 次选，依赖 extraCache
C. 酷狗官方 getLyricResult          ← 兜底
```

kg 特有：传入 `kgHash`（= `song.id`）保证命中同一条音频的歌词，
这是「歌词与歌曲来源统一性」的落实。

### 6. 修 scriptId 拼错

所有位置改用 `LinResolveResult.scriptId`，`_primeForLyric` 直接返回
`(scriptId, platform, musicInfo)` 三者同源的结果，从结构上消除拼错可能。

---

## 五、实测证据

```
[XyLyric] 预热成功 builtin:fish/kg
[XyLyric] 内置 kg 请求中
[XyLyric] 内置 kg 命中 1238 字符      ← 修复前这里是「所有源均无歌词」
```

真机截图：完整歌词滚动，当前行蓝色高亮。

---

## 六、这类错误以后怎么避免

| 教训 | 具体做法 |
| --- | --- |
| 占位文件必须显式登记 | 占位实现集中列一份清单，接功能前先查 |
| 复用要对齐调用关系 | 不只比文件集合，还要比「谁调谁」 |
| 禁用注释式的架构假设 | 「只走 X」这种断言必须有运行证据支撑 |
| ID 类字段禁止字符串拼接 | 一律用上游返回的结构体字段 |
| 预编译产物要一起改 | 改 shim 必须同步改 bundle，并跑往返测试 |
