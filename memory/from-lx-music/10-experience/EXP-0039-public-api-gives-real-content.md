# EXP-0039 —— 公开接口能给真实内容，签名算法不必碰

- 日期：2026-11-14 ｜ 关键词：公开接口, 无需登录, 签名边界, 真实数据

## 背景

首页从「全占位」到「全真实」的关键一步：确认**哪些接口不需要签名**。

## 先找证据，再试接口

| 步骤 | 结果 |
| --- | --- |
| 搜 `y.qq.com` 域名 | 多是第三方 SDK |
| 搜 `musics.fcg` / `musicu.fcg` | 命中 `com/tme/cyclone/builder/b.java:137` |
| 读该文件 | `new l("u.y.qq.com/cgi-bin/musicu.fcg", "u6.y.qq.com/cgi-bin/musicu.fcg")`，且 `comm = { ct: 24, cv: 0 }` |
| 实测 | **5 个模块返回 code 0，无 cookie、无 token、无 sign** |

## 实测可用（无需登录）

| 模块 / 方法 | 返回 |
| --- | --- |
| `music.musicToplist.Toplist` / `GetAll` | **30 个榜单 + 真实封面 URL** |
| `music.musicToplist.Toplist` / `GetDetail` | 榜单详情 + 歌曲（歌名/歌手） |
| `music.srfDissInfo.DissInfo` / `CgiGetDiss` | 歌单详情 + 封面 + 歌曲列表 |
| `music.recommend.RecommendClassifyConfigSrv` / `GetClassifyConfig` | 11 个分类 tab |
| `music.pf_song_detail_svr` / `get_song_detail` | 单曲详情 |

实测样例：

```
榜单「热歌榜」前 3 首：我不难过 - 孙燕姿 / 天龙八部之宿敌 - 许嵩 / ...
歌单「电子 · 房间里的单人舞池」76 首，封面 qpic.y.qq.com/...
```

## 实测不可用

| 模块 / 方法 | 返回 |
| --- | --- |
| `music.recommend.RecommendFeedSrv` / `GetRecommendFeed` | 500003 |
| `music.playlist.PlayListInfoServer` / `GetDissList` | 500003 |
| `music.search.SearchCgiService` | code 0 但内容为空 |

## 签名算法在哪，为什么不去碰

```
apktool/lib/arm64-v8a/libtmesec.so      520.9KB
apktool/lib/arm64-v8a/libTMEMars.so     344.1KB
```

签名在 **native 层**。还原它需要：反 ARM64 → 定位算法 → 复现 → 处理反调试。

**本项目的取舍**：公开接口已经能覆盖首页要展示的全部内容（榜单、歌单、歌曲、分类），
`RecommendFeedSrv` 这类拿不到的，明确标注 `500003` 不可得，不假装能做到。

## 两个数据结构的坑

| 坑 | 表现 | 修法 |
| --- | --- | --- |
| `GetDetail` 的封面字段全空 | `frontPicUrl`/`headPicUrl` 都是空串 | 封面从 `GetAll` 取（同一个榜单两种接口字段填充不一致） |
| 封面 URL 是 `http://` | 虚拟 https 源下被当混合内容拦掉（EXP-0037 坑 1） | 统一 `replace(/^http:/, "https:")` |

## 规则

### 1. 「要登录」常常是先验判断，不是事实

看到 `500003` 先别断言「需要登录」。
真实顺序是：

```
先找接口证据（逆向）→ 用最小 comm 试 → 看 code → 只有明确是鉴权码才归因为登录
```

本例中 5 个模块里有 5 个直接可用，如果一开始就假设「必须登录」会整块放弃。

### 2. 签名能力要给出**明确边界**，不是「暂时没做」

```
能做：榜单 / 歌单 / 歌曲 / 分类（公开接口）
不能做：个性化推荐（500003，需签名或登录）
不做：逆向 libtmesec.so
```

三条都写进模块文件头，后来者能立刻判断「这是能力边界还是 bug」。

### 3. 同一个榜单的两个接口，字段填充可能不一致

`GetAll` 的 `frontPicUrl` 有值，`GetDetail` 的同名字段是空串。
**不要假设同名字段在两个接口里等价。**

## 落地

| 项 | 值 |
| --- | --- |
| 渠道模块 | `toolchain/scripts/lib/channel-qq.mjs`（5 个导出函数） |
| 用例 | `tests/00-unit/channel-qq.test.mjs` 6 例（静态不变量，不依赖网络） |
| desc | 73 节点，三个分区全部真实数据（歌名/歌手/封面） |
| 真机 | 推荐歌单（霓虹电子风封面）、猜你喜欢（孙燕姿/许嵩）、排行榜（3 个真实榜单） |
| 全量 | 1890 → **1896** |
