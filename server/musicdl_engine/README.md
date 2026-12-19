# musicdl server engine

B+C 方案中的 C 路：服务端运行完整 musicdl，App 通过 HTTP 通用桥调用。

生产默认源为 `KuwoMusicClient`：VPS 实测可搜索并返回直链，设备 remote 模式已验证匹配、取链、播放器 ready 与播放；单次搜索约 15–20 秒且并发时可能更慢，因此 remote 客户端搜索超时为 90 秒。`FiveSingMusicClient` 可作为轻量源，`NeteaseDirect` 是服务端直连网易云的可选适配（VPS 上部分曲目取链不可用）。B 路咪咕由 App 内 Dart 原生源承担。

## Run

```bash
python -m venv .venv
.venv/Scripts/activate   # Windows
pip install -r requirements.txt
# 本地仓库调试也可以：
# $env:MUSICDL_REPO_PATH = 'E:\vibe coding\XingYuanMusic\open-source\musicdl'
$env:MUSICDL_SOURCES = 'KuwoMusicClient'   # 可按部署环境替换；默认推荐 KuwoMusicClient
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
- 可选直连源 `NeteaseDirect`：不经过 musicdl 搜索器，直接调用网易云公开搜索与 enhance player url；默认不启用，可通过 `MUSICDL_SOURCES` 选择

服务端只做 search + resolve，不下载音频文件，不记录搜索词和 URL。

默认支持 `MUSICDL_SOURCES=KuwoMusicClient`（慢但匹配主流曲目）；并发由 `MUSICDL_MAX_CONCURRENCY` 控制（线上当前为 4）。

注意：musicdl 自身会用 INFO 日志打印搜索词，server.py 已在导入后禁用其 logging；不要删除该设置。
