# 真实音源接入验证报告

> 日期：2026-12-03 ｜ 设备：Redmi M2104K10AC (Android 13, arm64-v8a)

---

## 结论：完整链路打通

```
自更新(7源) → 加载真实脚本 → init五平台 → 搜索 → 取址 → 拿到播放URL
```

**每一步都实机验证通过。**

---

## 一、自更新（7/7 成功）

上游仓库：`ghproxy.net/raw.githubusercontent.com/pdone/lx-music-source/main`

| 源 | 结果 | 大小 |
| --- | --- | --- |
| sixyin（六音） | ✅ | 325 KB |
| huibq | ✅ | 2.7 KB |
| flower（野花） | ✅ | 9.8 KB |
| fish（大鱼） | ✅ | 624 KB |
| changqing（长青） | ✅ | 27 KB |
| huanyin（幻音） | ✅ | 7 KB |
| xinghai（星海） | ✅ | 24 KB |
| ~~lx（洛雪）~~ | ❌ | **上游 404，无此源** |

实测日志：

```
[12:56:03] huibq 更新成功（2689 字符）
[12:56:15] flower 更新成功（10051 字符）
[12:56:28] fish 更新成功（639507 字符）
[12:56:36] changqing 更新成功（27553 字符）
[12:56:45] huanyin 更新成功（6992 字符）
[12:56:56] xinghai 更新成功（23202 字符）
[12:56:56] 本轮更新 7/7，失败 0
[12:56:56] 本地缓存: changqing, fish, flower, huanyin, huibq, sixyin, xinghai
```

---

## 二、真实源加载（星海）

```
[13:03:40] xinghai 脚本长度: 23202
[13:03:41] loadScript: {"ok":true,"id":"xinghai"}
[13:03:41] init: {"ok":true,"sources":{
  "kw":{"actions":["musicUrl"],"qualitys":["128k","320k","flac"]},
  "kg":{"actions":["musicUrl"],"qualitys":["128k","320k","flac"]},
  "tx":{"actions":["musicUrl"],"qualitys":["128k","320k","flac"]},
  "wy":{"actions":["musicUrl"],"qualitys":["128k","320k","flac"]},
  "mg":{"actions":["musicUrl"],"qualitys":["128k","320k","flac"]}}}
[13:03:41] ✅ 6. 真实源 完成
```

**五个平台全部注册，且各自声明支持 128k/320k/flac 三档。**

---

## 三、取址（关键验证）

```
[13:03:52] === 8. 取址 ===
[13:03:52] 候选: 晴天 - 周杰伦
[13:03:53] 取址结果: {"ok":true,"result":{
  "source":"kg",
  "action":"musicUrl",
  "data":{
    "type":"320k",
    "url":"http://fsandroid.tx.kugou.com/202612031300/08e0129513cb86d609bd5dbe5b1f043c/v3/1b56126a8a03924f1dd066259c095cbc/yp/full/ap1005_us1806684881_mimusicapi_pi2_mx32100650_qu320_ct500000_s821296388.mp3"
  }}}
[13:03:53] ✅ 8. 取址 完成
```

**拿到真实可用的 320k 播放地址。**

---

## 四、自更新机制设计

### 为什么宿主侧要自己做

落雪原生有脚本自检 `checkUpdate` → `showUpdateAlert`。但：

| 问题 | 说明 |
| --- | --- |
| WebView 里自检常失败 | 网络/跨域限制 |
| **脚本挂了连自检都跑不起来** | 最坏情况：脚本失效后无法自救 |

所以我们**宿主主动拉取**，与脚本自检互补：

- 脚本自检：有更新时提醒用户
- 宿主拉取：保证脚本挂了也能救回来

### 实现要点

| 项 | 值 |
| --- | --- |
| 文件 | `lib/services/xy_source/xy_source_updater.dart`（178 行） |
| 刷新间隔 | **2 天**（与落雪思路一致） |
| 优先级 | **磁盘缓存 → asset 兜底** |
| 内容校验 | 必须含 `@name` / `lx.` / `globalThis.lx`，防拉到错误页 |
| 失败处理 | **静默**，保留旧缓存/asset |
| 可逆性 | 删文件 + 移除调用点即回到纯 asset |

### 加载链

```
XySourceManager.load(name)
  ↓ 1. 内存缓存
  ↓ 2. 磁盘缓存（自更新拉的最新版）
  ↓ 3. 内置 asset（兜底）
  → 脚本内容
```

---

## 五、关键发现：dispatch 消息格式

取址一开始报「参数不完整」，原因是我猜的格式不对。

**落雪的正确格式**（`core/init/userApi/index.ts:94-103`）：

```ts
data: {
  source,                    // 'kg' / 'kw' / ...
  action: 'musicUrl',
  info: {
    type,                    // '320k' / 'flac' / ...
    musicInfo: songInfo,     // 完整歌曲实体
  },
}
```

**注意 `info` 里嵌套 `{type, musicInfo}`，不是平铺。**

---

## 六、产出的文件

| 文件 | 行数 | 职责 |
| --- | --- | --- |
| `lib/services/xy_source/xy_source_updater.dart` | 178 | 自更新服务 |
| `lib/services/xy_source/xy_source_manager.dart` | 83 | 加载链（缓存→asset） |
| `lib/modules/xy_selfcheck/xy_selfcheck_page.dart` | 160 | 8 步验证页 |
| `assets/lin/sources/*.js` | 7 个 | 真实源兜底 |

---

## 七、下一步

| # | 项 | 说明 |
| --- | --- | --- |
| 1 | 接入 md3Music 搜索 UI | 把 Provider 换成 XY 源 |
| 2 | 治理层（健康度+候选池） | 多源择优 |
| 3 | 播放器对接 | 把 URL 喂给 just_audio |
