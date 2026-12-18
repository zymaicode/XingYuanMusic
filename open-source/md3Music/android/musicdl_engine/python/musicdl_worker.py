"""Chaquopy side of the embedded musicdl engine (A route).

This file is intentionally isolated outside the normal Flutter/Dart code.
The Android bridge calls handle_json(request_json) and receives a JSON string.
"""
from __future__ import annotations

import json
import os
import sys
import tempfile
import threading
from typing import Any, Dict, List

_repo_path = os.environ.get("MUSICDL_REPO_PATH", "").strip()
if _repo_path:
    sys.path.insert(0, _repo_path)

from musicdl import MusicClient  # type: ignore  # noqa: E402
from musicdl.modules import MusicClientBuilder  # type: ignore  # noqa: E402

_WORK_DIR = os.path.join(tempfile.gettempdir(), "xy-musicdl-worker")
_LOCK = threading.Semaphore(2)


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


def _quality_label(song: Any) -> str:
    ext = str(getattr(song, "ext", "") or "").lower().replace(".", "")
    if ext in {"flac", "ape", "wav", "alac", "wv", "tta", "dsf", "dff"}:
        return "flac"
    try:
        bitrate = int(getattr(song, "bitrate", 0) or 0)
    except Exception:
        bitrate = 0
    if bitrate >= 300000:
        return "320k"
    if bitrate >= 120000:
        return "128k"
    return ext or "unknown"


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
        "headers": {},
        "cookies": {},
        "raw": {},
    }


def _search(keyword: str, sources: List[str], limit: int) -> List[Dict[str, Any]]:
    valid = [s for s in sources if s in MusicClientBuilder.REGISTERED_MODULES]
    if not valid:
        valid = ["QianqianMusicClient"]
    limit = max(1, min(limit, 20))
    cfg = {
        s: {
            "search_size_per_source": limit,
            "disable_print": True,
            "work_dir": os.path.join(_WORK_DIR, "search"),
            "max_retries": 1,
            "auto_set_proxies": False,
            "random_update_ua": False,
        }
        for s in valid
    }
    client = MusicClient(
        music_sources=valid,
        init_music_clients_cfg=cfg,
        requests_overrides={s: {"timeout": 12} for s in valid},
        clients_threadings={s: 2 for s in valid},
    )
    with _LOCK:
        found = client.search(keyword=keyword)
    out: List[Dict[str, Any]] = []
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
            out.append(item)
            if len(out) >= limit:
                return out
    return out


def _resolve(track: Dict[str, Any], quality: str) -> Dict[str, Any] | None:
    source = str(track.get("source", ""))
    identifier = str(track.get("identifier", ""))
    if not source or not identifier:
        return None
    keyword = (str(track.get("title", "")) + " " + str(track.get("artist", ""))).strip()
    for item in _search(keyword, [source], 10):
        if item.get("identifier") == identifier:
            item["quality"] = item.get("quality") or quality
            return item
    return None


def handle(request: Dict[str, Any]) -> Dict[str, Any]:
    try:
        op = request.get("op")
        if op == "sources":
            return {"ok": True, "sources": sorted(MusicClientBuilder.REGISTERED_MODULES.keys())}
        if op == "search":
            keyword = str(request.get("keyword", "")).strip()
            if not keyword:
                return {"ok": False, "error": "keyword_required"}
            sources = request.get("sources")
            if not isinstance(sources, list) or not sources:
                sources = ["QianqianMusicClient"]
            limit = int(request.get("limit", 10) or 10)
            return {"ok": True, "results": _search(keyword, [str(s) for s in sources], limit)}
        if op == "resolve":
            track = request.get("track")
            if not isinstance(track, dict):
                return {"ok": False, "error": "track_required"}
            result = _resolve(track, str(request.get("quality", "flac")))
            if result is None:
                return {"ok": False, "error": "not_found"}
            return {"ok": True, "result": result}
        return {"ok": False, "error": "unknown_op"}
    except Exception as exc:  # noqa: BLE001
        return {"ok": False, "error": type(exc).__name__}


def handle_json(payload: str) -> str:
    try:
        request = json.loads(payload)
    except Exception:
        return json.dumps({"ok": False, "error": "bad_json"})
    return json.dumps(handle(request if isinstance(request, dict) else {}), ensure_ascii=False)
