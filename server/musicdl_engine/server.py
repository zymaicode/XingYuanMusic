#!/usr/bin/env python3
"""musicdl 通用 HTTP 桥（B+C 方案的 C 路：服务端引擎）。

协议与 Dart 侧 RemoteMusicDlEngine 一致：
  GET  /health
  GET  /sources
  POST /search   {"keyword": "...", "sources": [...], "limit": 10}
  POST /resolve  {"track": {...}, "quality": "flac"}

所有响应都必须走 JSON；不在日志里打印搜索词、URL 或 token。
"""
from __future__ import annotations

import json
import logging
import os
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Dict, Iterable, List, Optional

# 本地调试可指向 open-source/musicdl 的父目录；部署时直接 pip install musicdl。
_repo_path = os.environ.get("MUSICDL_REPO_PATH", "").strip()
if _repo_path:
    sys.path.insert(0, _repo_path)

logging.disable(logging.CRITICAL)  # 禁止 musicdl 将搜索词/内部错误打到日志

from musicdl.musicdl import MusicClient  # type: ignore  # noqa: E402
from musicdl.modules import MusicClientBuilder  # type: ignore  # noqa: E402


TOKEN = os.environ.get("MUSICDL_TOKEN", "").strip()
DEFAULT_SOURCES = [
    s.strip()
    for s in os.environ.get(
        "MUSICDL_SOURCES", "QianqianMusicClient,MiguMusicClient"
    ).split(",")
    if s.strip()
]
DEFAULT_LIMIT = max(1, min(int(os.environ.get("MUSICDL_LIMIT", "10")), 30))
WORK_DIR = os.environ.get(
    "MUSICDL_WORK_DIR", os.path.join(tempfile.gettempdir(), "musicdl-server")
)

# musicdl 客户端内部会做多线程搜索；服务端限制每个请求的搜索并发。
_search_lock = threading.Semaphore(int(os.environ.get("MUSICDL_MAX_CONCURRENCY", "2")))


def _json_response(handler: BaseHTTPRequestHandler, status: int, payload: Dict[str, Any]) -> None:
    raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    handler.send_response(status)
    handler.send_header("Content-Type", "application/json; charset=utf-8")
    handler.send_header("Content-Length", str(len(raw)))
    handler.end_headers()
    handler.wfile.write(raw)


def _auth_ok(handler: BaseHTTPRequestHandler) -> bool:
    if not TOKEN:
        return True
    header = handler.headers.get("Authorization", "")
    if header.startswith("Bearer ") and header[7:].strip() == TOKEN:
        return True
    return handler.headers.get("X-Musicdl-Token", "").strip() == TOKEN


def _read_json(handler: BaseHTTPRequestHandler) -> Optional[Dict[str, Any]]:
    try:
        length = int(handler.headers.get("Content-Length", "0"))
    except ValueError:
        return None
    if length <= 0 or length > 64 * 1024:
        return None
    try:
        raw = handler.rfile.read(length)
        data = json.loads(raw.decode("utf-8"))
        return data if isinstance(data, dict) else None
    except Exception:
        return None


def _quality_label(song: Any) -> str:
    ext = str(getattr(song, "ext", "") or "").lower().replace(".", "")
    if ext in {"flac", "ape", "wav", "alac", "wv", "tta", "dsf", "dff"}:
        return "flac"
    bitrate = getattr(song, "bitrate", None)
    try:
        b = int(bitrate or 0)
    except Exception:
        b = 0
    if b >= 300000:
        return "320k"
    if b >= 120000:
        return "128k"
    return ext or "unknown"


def _string_map(value: Any) -> Dict[str, str]:
    if not isinstance(value, dict):
        return {}
    return {str(k): str(v) for k, v in value.items() if v is not None}


def _song_to_dict(song: Any) -> Dict[str, Any]:
    source = str(getattr(song, "source", "") or "")
    return {
        "source": source,
        "platform": _platform_from_source(source),
        "identifier": str(getattr(song, "identifier", "") or ""),
        "title": str(getattr(song, "song_name", "") or ""),
        "artist": str(getattr(song, "singers", "") or ""),
        "album": getattr(song, "album", None),
        "durationSec": int(getattr(song, "duration_s", 0) or 0),
        "coverUrl": getattr(song, "cover_url", None),
        "lyric": getattr(song, "lyric", None),
        "quality": _quality_label(song),
        "ext": getattr(song, "ext", None),
        "protocol": str(getattr(song, "protocol", "HTTP") or "HTTP"),
        "downloadUrl": getattr(song, "download_url", None)
        if isinstance(getattr(song, "download_url", None), str)
        else None,
        "headers": _string_map(getattr(song, "default_download_headers", {})),
        "cookies": _string_map(getattr(song, "default_download_cookies", {})),
        "raw": {},
    }


def _platform_from_source(source: str) -> str:
    known = {
        "QianqianMusicClient": "qianqian",
        "MiguMusicClient": "migu",
        "KugouMusicClient": "kugou",
        "QQMusicClient": "qq",
        "NeteaseMusicClient": "netease",
        "KuwoMusicClient": "kuwo",
        "SodaMusicClient": "soda",
        "FiveSingMusicClient": "fivesing",
        "StreetVoiceMusicClient": "streetvoice",
        "BilibiliMusicClient": "bilibili",
    }
    return known.get(source, source.replace("MusicClient", "").lower())


def _search(keyword: str, sources: Iterable[str], limit: int) -> List[Dict[str, Any]]:
    valid = [s for s in sources if s in MusicClientBuilder.REGISTERED_MODULES]
    if not valid:
        valid = [s for s in DEFAULT_SOURCES if s in MusicClientBuilder.REGISTERED_MODULES]
    if not valid:
        return []
    limit = max(1, min(limit, 30))
    cfg = {
        s: {
            "search_size_per_source": limit,
            "disable_print": True,
            "work_dir": os.path.join(WORK_DIR, "search"),
            "max_retries": 1,
            "auto_set_proxies": False,
            "random_update_ua": False,
        }
        for s in valid
    }
    overrides = {s: {"timeout": 12} for s in valid}
    client = MusicClient(
        music_sources=valid,
        init_music_clients_cfg=cfg,
        requests_overrides=overrides,
        clients_threadings={s: 2 for s in valid},
    )
    with _search_lock:
        found = client.search(keyword=keyword)
    results: List[Dict[str, Any]] = []
    seen = set()
    for source in valid:
        for song in found.get(source, []) or []:
            if not getattr(song, "with_valid_download_url", False):
                continue
            item = _song_to_dict(song)
            key = (item["source"], item["identifier"])
            if not item["identifier"] or key in seen:
                continue
            seen.add(key)
            results.append(item)
            if len(results) >= limit:
                return results
    return results


class Handler(BaseHTTPRequestHandler):
    server_version = "XYMusicDl/1"

    def log_message(self, fmt: str, *args: Any) -> None:
        # 只保留请求行/状态；不输出请求体。
        sys.stderr.write("[xy-musicdl] " + (fmt % args) + "\n")

    def do_GET(self) -> None:  # noqa: N802
        if not _auth_ok(self):
            _json_response(self, 401, {"ok": False, "error": "unauthorized"})
            return
        path = self.path.split("?", 1)[0]
        if path == "/health":
            _json_response(self, 200, {"ok": True, "service": "musicdl", "sources": DEFAULT_SOURCES})
            return
        if path == "/sources":
            names = sorted(
                n for n, cls in MusicClientBuilder.REGISTERED_MODULES.items()
            )
            _json_response(self, 200, {"ok": True, "sources": names})
            return
        _json_response(self, 404, {"ok": False, "error": "not_found"})

    def do_POST(self) -> None:  # noqa: N802
        if not _auth_ok(self):
            _json_response(self, 401, {"ok": False, "error": "unauthorized"})
            return
        path = self.path.split("?", 1)[0]
        body = _read_json(self)
        if body is None:
            _json_response(self, 400, {"ok": False, "error": "bad_json"})
            return
        try:
            if path == "/search":
                keyword = str(body.get("keyword", "")).strip()
                if not keyword:
                    _json_response(self, 400, {"ok": False, "error": "keyword_required"})
                    return
                sources = body.get("sources")
                if not isinstance(sources, list):
                    sources = DEFAULT_SOURCES
                limit = int(body.get("limit", DEFAULT_LIMIT) or DEFAULT_LIMIT)
                results = _search(keyword, [str(s) for s in sources], limit)
                _json_response(self, 200, {"ok": True, "results": results})
                return
            if path == "/resolve":
                track = body.get("track")
                if not isinstance(track, dict):
                    _json_response(self, 400, {"ok": False, "error": "track_required"})
                    return
                source = str(track.get("source", ""))
                identifier = str(track.get("identifier", ""))
                title = str(track.get("title", ""))
                artist = str(track.get("artist", ""))
                if not source or not identifier:
                    _json_response(self, 400, {"ok": False, "error": "track_incomplete"})
                    return
                quality = str(body.get("quality", "flac"))
                keyword = (title + " " + artist).strip()
                results = _search(keyword, [source], 10)
                matched = next((r for r in results if r.get("identifier") == identifier), None)
                if matched is None:
                    _json_response(self, 404, {"ok": False, "error": "not_found"})
                    return
                matched["quality"] = matched.get("quality") or quality
                _json_response(self, 200, {"ok": True, "result": matched})
                return
            _json_response(self, 404, {"ok": False, "error": "not_found"})
        except Exception as exc:  # 不把异常细节和搜索词写入响应
            sys.stderr.write("[xy-musicdl] request error: " + type(exc).__name__ + "\n")
            _json_response(self, 500, {"ok": False, "error": "internal_error"})


def main() -> None:
    host = os.environ.get("MUSICDL_HOST", "0.0.0.0")
    port = int(os.environ.get("MUSICDL_PORT", "8787"))
    os.makedirs(WORK_DIR, exist_ok=True)
    server = ThreadingHTTPServer((host, port), Handler)
    sys.stderr.write(
        "[xy-musicdl] listening %s:%d sources=%s\n" % (host, port, ",".join(DEFAULT_SOURCES))
    )
    server.serve_forever()


if __name__ == "__main__":
    main()
