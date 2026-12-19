#!/usr/bin/env python3
"""musicdl 通用 HTTP 桥（B+C 方案的 C 路：服务端引擎）。

协议与 Dart 侧 RemoteMusicDlEngine 一致：
  GET  /health
  GET  /sources
  POST /search   {"keyword": "...", "sources": [...], "limit": 10}
  POST /resolve  {"track": {...}, "quality": "flac"}

默认源可由 MUSICDL_SOURCES 指定（线上为 KuwoDirect，另支持 SodaDirect、NeteaseDirect 直连适配与 musicdl 源）。
所有响应都必须走 JSON；不在日志里打印搜索词、URL 或 token。
"""
from __future__ import annotations

import copy
import json
import logging
import os
import re
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from concurrent.futures import ThreadPoolExecutor
from typing import Any, Dict, Iterable, List, Optional

import requests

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
        "MUSICDL_SOURCES", "KuwoDirect"
    ).split(",")
    if s.strip()
]
DEFAULT_LIMIT = max(1, min(int(os.environ.get("MUSICDL_LIMIT", "10")), 30))
WORK_DIR = os.environ.get(
    "MUSICDL_WORK_DIR", os.path.join(tempfile.gettempdir(), "musicdl-server")
)

# musicdl 客户端内部会做多线程搜索；服务端限制每个请求的搜索并发。
_search_lock = threading.Semaphore(int(os.environ.get("MUSICDL_MAX_CONCURRENCY", "2")))
_CACHE_TTL = max(0, int(os.environ.get("MUSICDL_CACHE_TTL", "300")))
_CACHE_MAX = max(1, int(os.environ.get("MUSICDL_CACHE_MAX", "128")))
_KUWO_PRE_RESOLVE = max(0, int(os.environ.get("MUSICDL_KUWO_PRE_RESOLVE", "0")))
_search_cache: Dict[Any, Any] = {}
_cache_lock = threading.Lock()


def _make_http_session() -> requests.Session:
    session = requests.Session()
    adapter = requests.adapters.HTTPAdapter(pool_connections=16, pool_maxsize=32)
    session.mount("http://", adapter)
    session.mount("https://", adapter)
    return session


_KUWO_SESSION = _make_http_session()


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


KUWO_DIRECT = "KuwoDirect"
_KUWO_HEADERS = {
    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36",
}
_KUWO_SEARCH_PARAMS = {
    "vipver": "1",
    "client": "kt",
    "ft": "music",
    "cluster": "0",
    "strategy": "2012",
    "encoding": "utf8",
    "rformat": "json",
    "mobi": "1",
    "issubtitle": "1",
    "show_copyright_off": "1",
    "pn": "0",
}


def _search_kuwo_direct(keyword: str, limit: int) -> List[Dict[str, Any]]:
    params = dict(_KUWO_SEARCH_PARAMS)
    params["all"] = keyword
    params["rn"] = str(max(1, min(limit, 10)))
    try:
        resp = _KUWO_SESSION.get(
            "http://www.kuwo.cn/search/searchMusicBykeyWord",
            params=params,
            headers=_KUWO_HEADERS,
            timeout=10,
        )
        if resp.status_code != 200:
            return []
        data = resp.json()
    except Exception:
        return []
    rows = data.get("abslist") if isinstance(data, dict) else None
    if not isinstance(rows, list):
        return []
    out: List[Dict[str, Any]] = []
    for raw in rows:
        if not isinstance(raw, dict):
            continue
        rid = str(raw.get("MUSICRID") or "").strip().removeprefix("MUSIC_")
        title = str(raw.get("SONGNAME") or raw.get("FSONGNAME") or "").strip()
        if not rid or not title:
            continue
        try:
            duration = int(float(raw.get("DURATION") or 0))
        except Exception:
            duration = 0
        cover = _https_url(raw.get("hts_MVPIC") or raw.get("albumpic") or "")
        out.append(
            {
                "source": KUWO_DIRECT,
                "platform": "kuwo",
                "identifier": rid,
                "title": title,
                "artist": str(raw.get("ARTIST") or raw.get("FARTIST") or "").strip(),
                "album": str(raw.get("ALBUM") or "").strip() or None,
                "durationSec": duration,
                "coverUrl": cover or None,
                "lyric": None,
                "quality": None,
                "ext": None,
                "protocol": "HTTP",
                "downloadUrl": None,
                "headers": {},
                "cookies": {},
                "raw": {},
            }
        )
        if len(out) >= limit:
            break
    pre = min(_KUWO_PRE_RESOLVE, len(out))
    if pre > 0:
        def _augment(row: Dict[str, Any]) -> Dict[str, Any]:
            resolved = _resolve_kuwo_direct(row, "auto")
            return resolved if resolved else row

        with ThreadPoolExecutor(max_workers=min(5, pre)) as pool:
            out[:pre] = list(pool.map(_augment, out[:pre]))
    return out


def _resolve_kuwo_direct(track: Dict[str, Any], quality: str) -> Optional[Dict[str, Any]]:
    rid = str(track.get("identifier") or "").strip().removeprefix("MUSIC_")
    if not rid:
        return None
    q = (quality or "").lower()
    formats = ["flac", "mp3"] if (q == "" or any(x in q for x in ("auto", "flac", "high", "viper"))) else ["mp3"]
    try:
        from musicdl.modules.utils.kuwoutils import KuwoMusicClientUtils  # type: ignore
    except Exception:
        return None
    for fmt in formats:
        try:
            query = (
                "user=0&corp=kuwo&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk"
                "&p2p=1&type=convert_url2&sig=0&format=" + fmt + "&rid=" + rid
            )
            enc = KuwoMusicClientUtils.encryptquery(query)
            resp = _KUWO_SESSION.get(
                "http://mobi.kuwo.cn/mobi.s?f=kuwo&q=" + enc,
                headers={"user-agent": "okhttp/3.10.0"},
                timeout=8,
            )
            if resp.status_code != 200:
                continue
            match = re.search(r'http[^\s$"]+', resp.text)
            url = _https_url(match.group(0)) if match else ""
            if not url:
                continue
            matched = dict(track)
            matched.update(
                {
                    "downloadUrl": url,
                    "url": url,
                    "quality": "flac" if fmt == "flac" else "mp3",
                    "ext": fmt,
                    "headers": {"user-agent": _KUWO_HEADERS["User-Agent"]},
                    "cookies": {},
                    "raw": {},
                }
            )
            return matched
        except Exception:
            continue
    return None


NETEASE_DIRECT = "NeteaseDirect"
_NETEASE_HEADERS = {
    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36",
    "Referer": "https://music.163.com/",
    "Cookie": "os=pc; appver=2.9.7",
}


def _https_url(value: Any) -> str:
    url = str(value or "").strip()
    if url.startswith("http://"):
        return "https://" + url[7:]
    return url


def _netease_get(path: str, params: Dict[str, Any], timeout: int = 8) -> Optional[Dict[str, Any]]:
    try:
        resp = requests.get(
            "https://music.163.com" + path,
            params=params,
            headers=_NETEASE_HEADERS,
            timeout=timeout,
        )
        if resp.status_code != 200:
            return None
        data = resp.json()
        return data if isinstance(data, dict) else None
    except Exception:
        return None


def _netease_quality(item: Dict[str, Any]) -> str:
    type_name = str(item.get("type") or "").lower()
    if any(x in type_name for x in ("flac", "alac", "ape")):
        return "flac"
    try:
        br = int(item.get("br") or 0)
    except Exception:
        br = 0
    if br >= 900000:
        return "flac"
    if br >= 300000:
        return "320k"
    if br >= 120000:
        return "128k"
    return "unknown"


def _netease_br(quality: str) -> int:
    q = (quality or "").lower()
    if q == "" or any(x in q for x in ("auto", "flac", "high", "viper")):
        return 999000
    if "320" in q:
        return 320000
    if "128" in q:
        return 128000
    if "64" in q:
        return 64000
    return 999000


def _search_netease_direct(keyword: str, limit: int) -> List[Dict[str, Any]]:
    data = _netease_get(
        "/api/search/get",
        {"s": keyword, "type": 1, "limit": max(1, min(limit, 30)), "offset": 0},
    )
    result = (data or {}).get("result") or {}
    songs = result.get("songs") if isinstance(result, dict) else None
    if not isinstance(songs, list):
        return []
    out: List[Dict[str, Any]] = []
    for raw in songs:
        if not isinstance(raw, dict):
            continue
        sid = str(raw.get("id") or "").strip()
        name = str(raw.get("name") or "").strip()
        if not sid or not name:
            continue
        artists: List[str] = []
        for a in raw.get("artists") or []:
            if isinstance(a, dict) and a.get("name"):
                artists.append(str(a.get("name")))
        album = raw.get("album") if isinstance(raw.get("album"), dict) else {}
        cover = _https_url(album.get("picUrl") or "")
        try:
            duration_ms = int(raw.get("duration") or 0)
        except Exception:
            duration_ms = 0
        out.append(
            {
                "source": NETEASE_DIRECT,
                "platform": "netease",
                "identifier": sid,
                "title": name,
                "artist": ", ".join(artists),
                "album": str(album.get("name")) if album.get("name") else None,
                "durationSec": int(duration_ms / 1000),
                "coverUrl": cover or None,
                "lyric": None,
                "quality": None,
                "ext": None,
                "protocol": "HTTP",
                "downloadUrl": None,
                "headers": {
                    "user-agent": _NETEASE_HEADERS["User-Agent"],
                    "referer": "https://music.163.com/",
                },
                "cookies": {},
                "raw": {},
            }
        )
        if len(out) >= limit:
            break
    return out


def _resolve_netease_direct(track: Dict[str, Any], quality: str) -> Optional[Dict[str, Any]]:
    sid = str(track.get("identifier") or "").strip()
    if not sid:
        return None
    data = _netease_get(
        "/api/song/enhance/player/url",
        {"ids": "[" + sid + "]", "br": _netease_br(quality)},
    )
    rows = (data or {}).get("data") if isinstance(data, dict) else None
    if not isinstance(rows, list) or not rows:
        return None
    item = rows[0] if isinstance(rows[0], dict) else {}
    url = _https_url(item.get("url") or "")
    if not url:
        return None
    matched = dict(track)
    matched.update(
        {
            "downloadUrl": url,
            "url": url,
            "quality": _netease_quality(item),
            "ext": str(item.get("type") or "mp3"),
            "headers": {
                "user-agent": _NETEASE_HEADERS["User-Agent"],
                "referer": "https://music.163.com/",
            },
            "cookies": {},
            "raw": {},
        }
    )
    return matched


SODA_DIRECT = "SodaDirect"
_SODA_PC_UA = "LunaPC/3.7.0(official)"
_SODA_WEB_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"
)
_SODA_SEARCH_PARAMS = {
    "aid": "386088",
    "app_name": "luna_pc",
    "region": "cn",
    "geo_region": "cn",
    "os_region": "cn",
    "device_platform": "windows",
    "device_type": "Windows",
    "version_name": "3.7.0",
    "version_code": "3.7.0",
    "channel": "official",
    "sug_scene": "search_sug",
    "sug_search_id": "",
}
_SODA_PC_HEADERS = {
    "User-Agent": _SODA_PC_UA,
    "Accept": "application/json",
    "X-Luna-Is-Local-User": "0",
}
_SODA_WEB_HEADERS = {
    "User-Agent": _SODA_WEB_UA,
    "Accept": "application/json",
    "Referer": "https://music.douyin.com/",
}
_SODA_SESSION = _make_http_session()
_soda_detail_cache: Dict[str, Any] = {}


def _int_value(value: Any) -> int:
    try:
        return int(float(value or 0))
    except Exception:
        return 0


def _soda_url(value: Any) -> str:
    if isinstance(value, list):
        for item in value:
            candidate = _https_url(item)
            if candidate.startswith(("http://", "https://")):
                return candidate
        return ""
    candidate = _https_url(value)
    return candidate if candidate.startswith(("http://", "https://")) else ""


def _soda_quality_label(bitrate: int, url: str) -> str:
    bps = bitrate * 1000 if 0 < bitrate < 1000 else bitrate
    if ".flac" in url.lower() or bps >= 900000:
        return "flac"
    if bps >= 300000:
        return "320k"
    if bps >= 120000:
        return "128k"
    if bps >= 60000:
        return "64k"
    return "unknown"


def _get_soda_detail(track_id: str) -> Optional[Dict[str, Any]]:
    if _CACHE_TTL > 0:
        with _cache_lock:
            hit = _soda_detail_cache.get(track_id)
            if hit is not None and time.time() - hit[0] <= _CACHE_TTL:
                return copy.deepcopy(hit[1])
    try:
        resp = _SODA_SESSION.get(
            "https://api.qishui.com/luna/h5/track_v2",
            params={"track_id": track_id, "device_platform": "web"},
            headers=_SODA_WEB_HEADERS,
            timeout=10,
        )
        if resp.status_code != 200:
            return None
        root = resp.json()
    except Exception:
        return None
    if not isinstance(root, dict):
        return None
    track = root.get("track") if isinstance(root.get("track"), dict) else {}
    title = str(track.get("name") or "").strip()
    if not title:
        return None
    identifier = str(track.get("id") or track_id).strip()
    artists: List[str] = []
    for raw_artist in track.get("artists") or []:
        if isinstance(raw_artist, dict) and raw_artist.get("name"):
            artists.append(str(raw_artist.get("name")))
    album = track.get("album") if isinstance(track.get("album"), dict) else {}
    cover = ""
    cover_info = album.get("url_cover") if isinstance(album.get("url_cover"), dict) else {}
    cover_urls = cover_info.get("urls") if isinstance(cover_info.get("urls"), list) else []
    cover_base = str(cover_urls[0]).strip() if cover_urls else ""
    cover_uri = str(cover_info.get("uri") or "").strip()
    if cover_base and cover_uri:
        cover = cover_base.rstrip("/") + "/" + cover_uri.lstrip("/")
    if not cover:
        cover = _https_url(album.get("cover_url") or album.get("coverUrl") or "")

    duration_ms = _int_value(track.get("duration"))
    player = root.get("track_player") if isinstance(root.get("track_player"), dict) else {}
    video_model = player.get("video_model")
    if isinstance(video_model, str):
        try:
            video_model = json.loads(video_model)
        except Exception:
            video_model = {}
    if not isinstance(video_model, dict):
        video_model = {}
    try:
        video_duration = float(video_model.get("video_duration") or 0)
    except Exception:
        video_duration = 0.0
    full_length = (
        duration_ms > 0
        and video_duration > 0
        and video_duration * 1000 >= duration_ms - 1500
    )

    tiers: List[Dict[str, Any]] = []
    for raw in video_model.get("video_list") or []:
        if not isinstance(raw, dict):
            continue
        url = _soda_url(raw.get("main_url")) or _soda_url(raw.get("backup_url"))
        if not url:
            continue
        meta = raw.get("video_meta") if isinstance(raw.get("video_meta"), dict) else {}
        bitrate_value = meta.get("bitrate")
        if bitrate_value is None:
            bitrate_value = meta.get("real_bitrate")
        tiers.append(
            {
                "url": url,
                "bitrate": _int_value(bitrate_value),
                "quality": str(meta.get("quality") or ""),
            }
        )
    tiers.sort(key=lambda item: int(item.get("bitrate") or 0), reverse=True)
    top_quality = (
        _soda_quality_label(int(tiers[0].get("bitrate") or 0), str(tiers[0].get("url") or ""))
        if tiers
        else None
    )
    expire_at = _int_value(root.get("expire_at"))
    detail: Dict[str, Any] = {
        "identifier": identifier,
        "title": title,
        "artist": " / ".join(artists),
        "album": str(album.get("name") or "").strip() or None,
        "durationSec": int(duration_ms / 1000) if duration_ms > 0 else 0,
        "coverUrl": cover or None,
        "topQuality": top_quality,
        "tiers": tiers,
        "fullLength": full_length,
        "expiresAtMs": expire_at * 1000 if expire_at > 0 else None,
    }
    if _CACHE_TTL > 0:
        with _cache_lock:
            if len(_soda_detail_cache) >= max(256, _CACHE_MAX * 2):
                _soda_detail_cache.clear()
            _soda_detail_cache[track_id] = (time.time(), copy.deepcopy(detail))
    return detail


def _soda_row_from_detail(detail: Dict[str, Any]) -> Dict[str, Any]:
    return {
        "source": SODA_DIRECT,
        "platform": "soda",
        "identifier": str(detail.get("identifier") or "").strip(),
        "title": str(detail.get("title") or "").strip(),
        "artist": str(detail.get("artist") or "").strip(),
        "album": detail.get("album"),
        "durationSec": int(detail.get("durationSec") or 0),
        "coverUrl": detail.get("coverUrl"),
        "lyric": None,
        "quality": detail.get("topQuality"),
        "ext": None,
        "protocol": "HTTP",
        "downloadUrl": None,
        "headers": dict(_SODA_WEB_HEADERS),
        "cookies": {},
        "raw": {},
    }


def _search_soda_direct(keyword: str, limit: int) -> List[Dict[str, Any]]:
    params = dict(_SODA_SEARCH_PARAMS)
    params["q"] = keyword
    try:
        resp = _SODA_SESSION.get(
            "https://api.qishui.com/luna/sug",
            params=params,
            headers=_SODA_PC_HEADERS,
            timeout=8,
        )
        if resp.status_code != 200:
            return []
        root = resp.json()
    except Exception:
        return []
    sugs = root.get("sugs") if isinstance(root, dict) else None
    if not isinstance(sugs, list):
        return []
    ids: List[str] = []
    seen = set()
    for raw in sugs:
        if not isinstance(raw, dict) or str(raw.get("content_type") or "") != "track":
            continue
        entity = raw.get("entity") if isinstance(raw.get("entity"), dict) else {}
        track = entity.get("track") if isinstance(entity.get("track"), dict) else {}
        track_id = str(track.get("id") or "").strip()
        if not track_id or track_id in seen:
            continue
        seen.add(track_id)
        ids.append(track_id)
        if len(ids) >= 10:
            break
    if not ids:
        return []
    with ThreadPoolExecutor(max_workers=min(5, len(ids))) as pool:
        details = list(pool.map(_get_soda_detail, ids))
    out: List[Dict[str, Any]] = []
    for detail in details:
        if not isinstance(detail, dict) or not detail.get("fullLength"):
            continue
        row = _soda_row_from_detail(detail)
        if not row["identifier"] or not row["title"]:
            continue
        out.append(row)
        if len(out) >= limit:
            break
    return out


def _pick_soda_tier(tiers: List[Dict[str, Any]], quality: str) -> Optional[Dict[str, Any]]:
    if not tiers:
        return None
    q = (quality or "").lower()
    if not q or any(x in q for x in ("auto", "flac", "lossless", "high", "viper")):
        return tiers[0]
    target = 0
    if "320" in q:
        target = 320000
    elif "128" in q:
        target = 128000
    elif "64" in q:
        target = 64000
    if target <= 0:
        return tiers[0]
    return min(
        tiers,
        key=lambda item: (
            abs(int(item.get("bitrate") or 0) - target),
            -int(item.get("bitrate") or 0),
        ),
    )


def _resolve_soda_direct(track: Dict[str, Any], quality: str) -> Optional[Dict[str, Any]]:
    identifier = str(track.get("identifier") or "").strip()
    if not identifier:
        return None
    detail = _get_soda_detail(identifier)
    if not isinstance(detail, dict) or not detail.get("fullLength"):
        return None
    tier = _pick_soda_tier(detail.get("tiers") or [], quality)
    if not isinstance(tier, dict):
        return None
    url = _soda_url(tier.get("url"))
    if not url:
        return None
    matched = dict(track)
    matched.update(
        {
            "downloadUrl": url,
            "url": url,
            "quality": _soda_quality_label(int(tier.get("bitrate") or 0), url),
            "ext": "m4a",
            "headers": dict(_SODA_WEB_HEADERS),
            "cookies": {},
            "expiresAtMs": detail.get("expiresAtMs"),
            "raw": {},
        }
    )
    return matched


DIRECT_SOURCES = (KUWO_DIRECT, NETEASE_DIRECT, SODA_DIRECT)


def _resolve_direct_track(
    source: str, track: Dict[str, Any], quality: str
) -> Optional[Dict[str, Any]]:
    if source == NETEASE_DIRECT:
        return _resolve_netease_direct(track, quality)
    if source == SODA_DIRECT:
        return _resolve_soda_direct(track, quality)
    if source == KUWO_DIRECT:
        return _resolve_kuwo_direct(track, quality)
    return None


def _norm_match(value: Any) -> str:
    return re.sub(r"[\s\-_()（）\[\]【】&、,，/+]", "", str(value or "").lower())


def _match_direct_track(rows: List[Dict[str, Any]], name: str, artist: str, duration: Any) -> Optional[Dict[str, Any]]:
    target_name = _norm_match(name)
    target_artist = _norm_match(artist)
    try:
        target_duration = int(duration or 0)
    except Exception:
        target_duration = 0
    scored: List[Any] = []
    for row in rows:
        title = _norm_match(row.get("title"))
        if not title or not (title == target_name or title in target_name or target_name in title):
            continue
        row_artist = _norm_match(row.get("artist"))
        if target_artist and row_artist and not (row_artist in target_artist or target_artist in row_artist):
            continue
        score = 0
        if title == target_name:
            score += 10
        if target_artist and row_artist:
            score += 5
        row_duration = int(row.get("durationSec") or 0)
        if target_duration > 0 and row_duration > 0 and abs(row_duration - target_duration) <= 2:
            score += 3
        scored.append((score, row))
    if not scored:
        return None
    scored.sort(key=lambda pair: pair[0], reverse=True)
    return scored[0][1]


def _search(keyword: str, sources: Iterable[str], limit: int) -> List[Dict[str, Any]]:
    requested = [str(s).strip() for s in sources if str(s).strip()]
    if not requested:
        requested = [str(s).strip() for s in DEFAULT_SOURCES if str(s).strip()]
    direct_requested = [s for s in requested if s in DIRECT_SOURCES]
    valid = [s for s in requested if s in MusicClientBuilder.REGISTERED_MODULES]
    if not valid and not direct_requested:
        requested = [str(s).strip() for s in DEFAULT_SOURCES if str(s).strip()]
        direct_requested = [s for s in requested if s in DIRECT_SOURCES]
        valid = [s for s in requested if s in MusicClientBuilder.REGISTERED_MODULES]
    limit = max(1, min(limit, 30))
    cache_key = (keyword, tuple(requested), limit)
    if _CACHE_TTL > 0:
        now = time.time()
        with _cache_lock:
            hit = _search_cache.get(cache_key)
            if hit is not None and now - hit[0] <= _CACHE_TTL:
                return copy.deepcopy(hit[1])
    result_lists: List[List[Dict[str, Any]]] = []
    if direct_requested:
        def _search_direct(source: str) -> List[Dict[str, Any]]:
            if source == NETEASE_DIRECT:
                return _search_netease_direct(keyword, limit)
            if source == SODA_DIRECT:
                return _search_soda_direct(keyword, limit)
            return _search_kuwo_direct(keyword, limit)

        if len(direct_requested) == 1:
            result_lists.append(_search_direct(direct_requested[0]))
        else:
            with ThreadPoolExecutor(max_workers=min(4, len(direct_requested))) as pool:
                result_lists.extend(list(pool.map(_search_direct, direct_requested)))
    if valid:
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
        for source in valid:
            items: List[Dict[str, Any]] = []
            for song in found.get(source, []) or []:
                if not getattr(song, "with_valid_download_url", False):
                    continue
                item = _song_to_dict(song)
                if not item["identifier"]:
                    continue
                items.append(item)
                if len(items) >= limit:
                    break
            result_lists.append(items)
    if not result_lists:
        return []
    seen = set()
    results: List[Dict[str, Any]] = []
    max_len = max((len(items) for items in result_lists), default=0)
    for i in range(max_len):
        for items in result_lists:
            if i >= len(items):
                continue
            item = items[i]
            key = (item.get("source"), item.get("identifier"))
            if key in seen:
                continue
            seen.add(key)
            results.append(item)
            if len(results) >= limit:
                break
        if len(results) >= limit:
            break
    if _CACHE_TTL > 0:
        with _cache_lock:
            if len(_search_cache) >= _CACHE_MAX:
                _search_cache.clear()
            _search_cache[cache_key] = (time.time(), copy.deepcopy(results))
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
            names = [NETEASE_DIRECT, KUWO_DIRECT, SODA_DIRECT] + sorted(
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
            if path == "/resolve_song":
                name = str(body.get("name", "")).strip()
                artist = str(body.get("artist", "")).strip()
                if not name:
                    _json_response(self, 400, {"ok": False, "error": "name_required"})
                    return
                raw_source = str(body.get("source", "")).strip()
                raw_sources = body.get("sources")
                if isinstance(raw_sources, list) and raw_sources:
                    candidates = [str(s).strip() for s in raw_sources if str(s).strip()]
                elif raw_source:
                    candidates = [raw_source]
                else:
                    candidates = [str(s).strip() for s in DEFAULT_SOURCES if str(s).strip()]
                candidates = [s for s in candidates if s in DIRECT_SOURCES]
                if not candidates:
                    _json_response(self, 400, {"ok": False, "error": "direct_source_required"})
                    return
                quality = str(body.get("quality", "auto"))
                keyword = (name + " " + artist).strip()
                for source in candidates:
                    rows = _search(keyword, [source], 5)
                    matched = _match_direct_track(rows, name, artist, body.get("durationSec"))
                    if matched is None:
                        continue
                    direct = _resolve_direct_track(source, matched, quality)
                    if direct is not None:
                        _json_response(self, 200, {"ok": True, "result": direct})
                        return
                _json_response(self, 404, {"ok": False, "error": "not_found"})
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
                if source in DIRECT_SOURCES:
                    direct = _resolve_direct_track(source, track, quality)
                    if direct is None:
                        _json_response(self, 404, {"ok": False, "error": "not_found"})
                        return
                    _json_response(self, 200, {"ok": True, "result": direct})
                    return
                # 客户端已从 /search 拿到 downloadUrl 时直接回传，避免重复搜索造成十几秒延迟。
                direct_url = track.get("downloadUrl") or track.get("download_url")
                if isinstance(direct_url, str) and direct_url.startswith(("http://", "https://")):
                    matched = dict(track)
                    matched["quality"] = matched.get("quality") or quality
                    _json_response(self, 200, {"ok": True, "result": matched})
                    return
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
