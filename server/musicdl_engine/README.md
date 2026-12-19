# musicdl server engine

B+C 方案中的 C 路：服务端运行完整 musicdl，App 通过 HTTP 通用桥调用。

当前 VPS 上咪咕上游返回空结构，生产默认源先用可用的 `FiveSingMusicClient`；B 路咪咕由 App 内 Dart 原生源承担。

## Run

```bash
python -m venv .venv
.venv/Scripts/activate   # Windows
pip install -r requirements.txt
# 本地仓库调试也可以：
# $env:MUSICDL_REPO_PATH = 'E:\vibe coding\XingYuanMusic\open-source\musicdl'
$env:MUSICDL_SOURCES = 'FiveSingMusicClient'   # 可按部署环境替换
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
- `POST /resolve`：`{"track":{"source":"...","identifier":"...","title":"...","artist":"..."}, "quality":"flac"}`

服务端只做 search + resolve，不下载音频文件，不记录搜索词和 URL。

注意：musicdl 自身会用 INFO 日志打印搜索词，server.py 已在导入后禁用其 logging；不要删除该设置。
