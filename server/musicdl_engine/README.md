# musicdl server engine

B+C 方案中的 C 路：服务端运行完整 musicdl，App 通过 HTTP 通用桥调用。

生产默认源为 `KuwoDirect,SodaDirect`：两个直连源并行搜索、结果按源轮询合并，带 keep-alive Session 与 300 秒搜索缓存；`/resolve_song` 在服务端按候选直连源顺序单次完成搜索、匹配、解析并在首个成功时返回，减少设备到服务端的第二次往返。KuwoDirect 热路径真机约 2.5–3.5 秒（此前实测）；SodaDirect 在 VPS 实测搜索 3 行约 0.9 秒、整曲解析约 0.5 秒（含本地网络）。旧 `KuwoMusicClient` musicdl 慢路径保留为可选源（约 15–60 秒）；`FiveSingMusicClient` 与 `NeteaseDirect` 也可选。B 路咪咕/汽水等由 App 内 Dart 原生源承担。

## Run

```bash
python -m venv .venv
.venv/Scripts/activate   # Windows
pip install -r requirements.txt
# 本地仓库调试也可以：
# $env:MUSICDL_REPO_PATH = 'E:\vibe coding\XingYuanMusic\open-source\musicdl'
$env:MUSICDL_SOURCES = 'KuwoDirect,SodaDirect'   # 可按部署环境替换；线上默认 KuwoDirect,SodaDirect
$env:MUSICDL_TOKEN = 'change-me'
python server.py
```

默认监听 `0.0.0.0:8787`。生产环境请放在反向代理 / TLS 后面，并设置
`MUSICDL_TOKEN`；客户端构建使用：

```bash
--dart-define=MUSICDL_ENGINE=remote
--dart-define=MUSICDL_REMOTE_URL=https://your-host/musicdl
--dart-define=MUSICDL_REMOTE_TOKEN=change-me
```

## API

- `GET /health`
- `GET /sources`
- `POST /search`：`{"keyword":"...", "sources":["QianqianMusicClient"], "limit":10}`
- `POST /resolve`：`{"track":{"source":"...","identifier":"...","title":"...","artist":"..."}, "quality":"flac"}`；track 带 `downloadUrl` 时直接复用，避免重复搜索
- `POST /resolve_song`：`{"name":"...","artist":"...","durationSec":269,"quality":"auto"}`；支持可选 `source`/`sources` 指定直连源，默认按 `DEFAULT_SOURCES` 顺序逐个搜索-匹配-解析并在首个成功时返回，供远端客户端减少 RTT
- 默认直连源 `KuwoDirect`：不经过 musicdl 搜索器，直接调用酷我搜索列表并用 musicdl 的 `KuwoMusicClientUtils` 生成 mobi 取链请求
- 可选直连源 `NeteaseDirect`：不经过 musicdl 搜索器，直接调用网易云公开搜索与 enhance player url；在 VPS 上部分曲目取链不可用，默认不启用
- 直连源 `SodaDirect`：匿名 `/luna/sug` 搜索 + `/luna/h5/track_v2?device_platform=web` 详情/取链；H5 详情缓存复用搜索缓存 TTL、上限 256 条；试听片段（`video_duration` 明显小于 `track.duration`）直接拒绝，不冒充整曲

服务端只做 search + resolve，不下载音频文件，不记录搜索词和 URL。

默认支持 `MUSICDL_SOURCES=KuwoDirect,SodaDirect`（直连源搜索并行，多源结果轮询合并）；并发由 `MUSICDL_MAX_CONCURRENCY` 控制（线上当前为 4）。`KuwoDirect` 搜索时可选用 `MUSICDL_KUWO_PRE_RESOLVE`（默认 0，避免抬高搜索耗时），搜索缓存由 `MUSICDL_CACHE_TTL`（默认 300 秒）和 `MUSICDL_CACHE_MAX`（默认 128 条）控制，Soda 详情缓存上限 256 条。`KuwoMusicClient` 仅作为可选慢路径。

注意：musicdl 自身会用 INFO 日志打印搜索词，server.py 已在导入后禁用其 logging；不要删除该设置。
