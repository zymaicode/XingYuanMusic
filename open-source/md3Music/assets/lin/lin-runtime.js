/**
 * 洛林 Android 运行时：纯 JS 版 lx.* 注入面（不依赖 Node）
 *
 * 契约来源（与 sidecar 版一致，已核）：lx-music-desktop/src/main/modules/userApi/renderer/preload.js
 *   :194 request(url, opts, cb)  :243 send(eventName, data)  :263 on(eventName, handler)
 *   :273 utils.crypto{aesEncrypt,rsaEncrypt,randomBytes,md5}
 *   :290 utils.buffer{from,bufToString}  :298 utils.zlib{inflate,deflate}
 *   :325 version '2.0.0'  :326 env 'desktop'
 *
 * 与 Node 版的差异（必须在 Android 上如此）：
 *   1) 出网不能直连：WebView 受 CORS 限制，一律经 Dart 桥（window.__linBridge.http）
 *   2) 无 Buffer：用 Uint8Array + 自实现 base64
 *   3) 无 zlib：用纯 JS inflate（源脚本主要用 inflate/ZLIB）
 *
 * 该文件同时可在 Node 中加载（注入 __linBridge 即可），便于无设备验证。
 */
(function (global) {
  'use strict';

  // ---- 老版 WebView 兼容垫片 ----
  // AbortSignal.any 需要 Chrome 116+；真机 WebView 104 没有。
  // musicSdk 的 request.js 用它合并多个取消信号，缺失会导致取链/搜索直接抛错。
  if (typeof AbortSignal !== 'undefined' && typeof AbortSignal.any !== 'function') {
    AbortSignal.any = function (signals) {
      const ctrl = new AbortController();
      const list = Array.prototype.slice.call(signals || []);
      for (const s of list) {
        if (!s) continue;
        if (s.aborted) { ctrl.abort(s.reason); return ctrl.signal; }
        s.addEventListener('abort', function () { ctrl.abort(s.reason); }, { once: true });
      }
      return ctrl.signal;
    };
  }
  // AbortSignal.timeout 需要 Chrome 103+；一并兜底
  if (typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout !== 'function') {
    AbortSignal.timeout = function (ms) {
      const ctrl = new AbortController();
      setTimeout(function () {
        try { ctrl.abort(new DOMException('TimeoutError', 'TimeoutError')); } catch (e) { ctrl.abort(); }
      }, ms);
      return ctrl.signal;
    };
  }

  var EVENT_NAMES = { request: 'request', inited: 'inited', updateAlert: 'updateAlert' };
  var ALL_SOURCES = ['kw', 'kg', 'tx', 'wy', 'mg', 'local'];
  var SUPPORT_QUALITYS = {
    kw: ['128k', '320k', 'flac', 'flac24bit'], kg: ['128k', '320k', 'flac', 'flac24bit'],
    tx: ['128k', '320k', 'flac', 'flac24bit'], wy: ['128k', '320k', 'flac', 'flac24bit'],
    mg: ['128k', '320k', 'flac', 'flac24bit'], local: []
  };
  var SUPPORT_ACTIONS = {
    kw: ['musicUrl'], kg: ['musicUrl'], tx: ['musicUrl'], wy: ['musicUrl'], mg: ['musicUrl'],
    local: ['musicUrl', 'lyric', 'pic']
  };

  // ---------- 字节工具 ----------
  var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  function b64encode(bytes) {
    var out = '', i;
    for (i = 0; i + 2 < bytes.length; i += 3) {
      var n = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
      out += B64[(n >> 18) & 63] + B64[(n >> 12) & 63] + B64[(n >> 6) & 63] + B64[n & 63];
    }
    var rem = bytes.length - i;
    if (rem === 1) {
      var a = bytes[i] << 16;
      out += B64[(a >> 18) & 63] + B64[(a >> 12) & 63] + '==';
    } else if (rem === 2) {
      var b = (bytes[i] << 16) | (bytes[i + 1] << 8);
      out += B64[(b >> 18) & 63] + B64[(b >> 12) & 63] + B64[(b >> 6) & 63] + '=';
    }
    return out;
  }
  function b64decode(str) {
    var clean = String(str).replace(/[^A-Za-z0-9+/=]/g, '');
    var pad = 0;
    if (clean.endsWith('==')) pad = 2; else if (clean.endsWith('=')) pad = 1;
    var len = (clean.length / 4) * 3 - pad;
    var bytes = new Uint8Array(len);
    var p = 0;
    for (var i = 0; i < clean.length; i += 4) {
      var n = (B64.indexOf(clean[i]) << 18) | (B64.indexOf(clean[i + 1]) << 12) |
              ((B64.indexOf(clean[i + 2]) & 63) << 6) | (B64.indexOf(clean[i + 3]) & 63);
      if (p < len) bytes[p++] = (n >> 16) & 255;
      if (p < len) bytes[p++] = (n >> 8) & 255;
      if (p < len) bytes[p++] = n & 255;
    }
    return bytes;
  }
  function utf8Encode(str) {
    if (typeof TextEncoder !== 'undefined') return new TextEncoder().encode(str);
    var s = unescape(encodeURIComponent(str)), a = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) a[i] = s.charCodeAt(i);
    return a;
  }
  function utf8Decode(bytes) {
    if (typeof TextDecoder !== 'undefined') return new TextDecoder('utf-8').decode(bytes);
    var s = '';
    for (var i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
    try { return decodeURIComponent(escape(s)); } catch (e) { return s; }
  }

  // ---------- 纯 JS inflate（zlib + raw） ----------
  // 说明：只覆盖源脚本常见用法（inflate 压缩的 JSON / 歌词）。deflate 仅占位。
  function inflateRaw(data) {
    var pos = 0, out = [], outLen = 0, bitBuf = 0, bitCnt = 0;
    function need(n) {
      while (bitCnt < n) {
        if (pos >= data.length) throw new Error('inflate: unexpected end');
        bitBuf |= data[pos++] << bitCnt;
        bitCnt += 8;
      }
    }
    function bits(n) { need(n); var v = bitBuf & ((1 << n) - 1); bitBuf >>>= n; bitCnt -= n; return v; }
    var LEN_BASE = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258];
    var LEN_EXTRA = [0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0];
    var DIST_BASE = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577];
    var DIST_EXTRA = [0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13];

    function buildTree(lengths) {
      var maxBits = 0, i;
      for (i = 0; i < lengths.length; i++) if (lengths[i] > maxBits) maxBits = lengths[i];
      var blCount = new Array(maxBits + 1).fill(0);
      for (i = 0; i < lengths.length; i++) if (lengths[i]) blCount[lengths[i]]++;
      var nextCode = new Array(maxBits + 1).fill(0), code = 0;
      for (i = 1; i <= maxBits; i++) { code = (code + (blCount[i - 1] || 0)) << 1; nextCode[i] = code; }
      var map = {};
      for (i = 0; i < lengths.length; i++) {
        if (!lengths[i]) continue;
        map[nextCode[lengths[i]] + ',' + lengths[i]] = i;
        nextCode[lengths[i]]++;
      }
      return { map: map, maxBits: maxBits };
    }
    function decodeSym(tree) {
      var code = 0;
      for (var len = 1; len <= tree.maxBits; len++) {
        code = (code << 1) | bits(1);
        var s = tree.map[code + ',' + len];
        if (s !== undefined) return s;
      }
      throw new Error('inflate: bad code');
    }
    function push(b) { out[outLen++] = b; }

    var fixedLit = null, fixedDist = null, last = 0;
    while (!last) {
      last = bits(1);
      var type = bits(2);
      if (type === 0) {
        bitBuf = 0; bitCnt = 0;
        var len = data[pos] | (data[pos + 1] << 8); pos += 4;
        for (var i = 0; i < len; i++) push(data[pos++]);
        continue;
      }
      var lit, dist;
      if (type === 1) {
        if (!fixedLit) {
          var fl = new Array(288), fd = new Array(30), k;
          for (k = 0; k < 144; k++) fl[k] = 8;
          for (; k < 256; k++) fl[k] = 9;
          for (; k < 280; k++) fl[k] = 7;
          for (; k < 288; k++) fl[k] = 8;
          for (k = 0; k < 30; k++) fd[k] = 5;
          fixedLit = buildTree(fl); fixedDist = buildTree(fd);
        }
        lit = fixedLit; dist = fixedDist;
      } else if (type === 2) {
        var hlit = bits(5) + 257, hdist = bits(5) + 1, hclen = bits(4) + 4;
        var order = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15];
        var clen = new Array(19).fill(0);
        for (var j = 0; j < hclen; j++) clen[order[j]] = bits(3);
        var clTree = buildTree(clen);
        var lens = new Array(hlit + hdist).fill(0), n = 0;
        while (n < hlit + hdist) {
          var sym = decodeSym(clTree);
          if (sym < 16) { lens[n++] = sym; }
          else if (sym === 16) { var r = bits(2) + 3, prev = lens[n - 1]; while (r--) lens[n++] = prev; }
          else if (sym === 17) { var r2 = bits(3) + 3; while (r2--) lens[n++] = 0; }
          else { var r3 = bits(7) + 11; while (r3--) lens[n++] = 0; }
        }
        lit = buildTree(lens.slice(0, hlit));
        dist = buildTree(lens.slice(hlit));
      } else throw new Error('inflate: bad block type');

      for (;;) {
        var s = decodeSym(lit);
        if (s === 256) break;
        if (s < 256) { push(s); continue; }
        var li = s - 257;
        var length = LEN_BASE[li] + bits(LEN_EXTRA[li]);
        var ds = decodeSym(dist);
        var distance = DIST_BASE[ds] + bits(DIST_EXTRA[ds]);
        for (var c = 0; c < length; c++) push(out[outLen - distance]);
      }
    }
    return new Uint8Array(out);
  }

  function inflate(data) {
    // zlib 头：0x78 开头，跳过 2 字节
    if (data.length > 2 && (data[0] & 0x0f) === 8 && ((data[0] << 8) | data[1]) % 31 === 0) {
      return inflateRaw(data.subarray(2));
    }
    return inflateRaw(data);
  }

  // ---------- 运行时主体 ----------
  function createLx(options) {
    options = options || {};
    var bridge = options.bridge || global.__linBridge || null;
    var scriptInfo = options.scriptInfo || {};
    var state = {
      inited: false, apiInfo: null, requestHandler: null, updateAlert: null,
      resolveInited: null, rejectInited: null, initedPromise: null
    };
    state.initedPromise = new Promise(function (res, rej) { state.resolveInited = res; state.rejectInited = rej; });

    function request(url, opts, callback) {
      opts = opts || {};
      callback = callback || function () {};
      var payload = {
        url: String(url),
        method: String(opts.method || 'get').toUpperCase(),
        headers: opts.headers || {},
        body: opts.body != null ? opts.body : (opts.form || opts.formData || null),
        timeout: typeof opts.timeout === 'number' && opts.timeout > 0 ? Math.min(opts.timeout, 60000) : 60000
      };
      var cancelled = false;
      if (!bridge || typeof bridge.http !== 'function') {
        // 无桥（例如 Node 侧的兼容路径）：退回 fetch
        if (typeof fetch === 'function') {
          fetch(payload.url, { method: payload.method, headers: payload.headers, body: payload.body }).then(function (res) {
            return res.text().then(function (text) {
              var body = text;
              try { body = JSON.parse(text); } catch (e) {}
              callback.call(null, null, { statusCode: res.status, statusMessage: res.statusText, headers: {}, body: body }, body);
            });
          }).catch(function (err) { callback.call(null, err, null, null); });
          return function () {};
        }
        callback.call(null, new Error('no transport available'), null, null);
        return function () {};
      }
      bridge.http(JSON.stringify(payload)).then(function (resText) {
        if (cancelled) return;
        var res;
        try { res = JSON.parse(resText); } catch (e) {
          return callback.call(null, new Error('bridge invalid response: ' + String(resText).slice(0, 120)), null, null);
        }
        if (res && res.error) return callback.call(null, new Error(res.error), null, null);
        var body = res.body;
        if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) {} }
        callback.call(null, null, {
          statusCode: res.statusCode, statusMessage: res.statusMessage || '',
          headers: res.headers || {}, bytes: res.bytes || 0, body: body
        }, body);
      }).catch(function (err) { if (!cancelled) callback.call(null, err, null, null); });
      return function () { cancelled = true; if (bridge.cancel && bridge.lastRequestId) bridge.cancel(bridge.lastRequestId); };
    }

    function send(eventName, data) {
      return new Promise(function (resolve, reject) {
        if (eventName === EVENT_NAMES.inited) {
          if (state.inited) return reject(new Error('Script is inited'));
          state.inited = true;
          try {
            var info = { sources: {} };
            for (var i = 0; i < ALL_SOURCES.length; i++) {
              var src = ALL_SOURCES[i];
              var us = data && data.sources ? data.sources[src] : null;
              if (!us || us.type !== 'music') continue;
              info.sources[src] = {
                type: 'music',
                actions: (SUPPORT_ACTIONS[src] || []).filter(function (a) { return (us.actions || []).indexOf(a) >= 0; }),
                qualitys: (SUPPORT_QUALITYS[src] || []).filter(function (q) { return (us.qualitys || []).indexOf(q) >= 0; })
              };
            }
            state.apiInfo = info;
            state.resolveInited(info);
            return resolve();
          } catch (e) { state.rejectInited(e); return reject(e); }
        }
        if (eventName === EVENT_NAMES.updateAlert) {
          if (state.updateAlert) return reject(new Error('The update alert can only be called once.'));
          if (!data || typeof data.log !== 'string') return reject(new Error('log is required.'));
          state.updateAlert = { log: String(data.log).slice(0, 1024), updateUrl: data.updateUrl };
          return resolve();
        }
        return reject(new Error('The event is not supported: ' + eventName));
      });
    }

    function on(eventName, handler) {
      if (eventName !== EVENT_NAMES.request) {
        return Promise.reject(new Error('The event is not supported: ' + eventName));
      }
      state.requestHandler = handler;
      return Promise.resolve();
    }

    function Bufferish() {}
    var utils = {
      crypto: {
        aesEncrypt: function (buf, mode, key, iv) {
          if (!bridge || !bridge.aesEncrypt) throw new Error('aesEncrypt not available');
          return bridge.aesEncrypt({ data: b64encode(buf), key: b64encode(key), iv: b64encode(iv) })
            .then(function (b64) { return b64decode(b64); });
        },
        aesDecrypt: function (buf, mode, key, iv) {
          if (!bridge || !bridge.aesDecrypt) throw new Error('aesDecrypt not available');
          return bridge.aesDecrypt({ data: b64encode(buf), key: b64encode(key), iv: b64encode(iv) })
            .then(function (b64) { return b64decode(b64); });
        },
        rsaEncrypt: function (buf, key) {
          if (!bridge || !bridge.rsaEncrypt) throw new Error('rsaEncrypt not available');
          return bridge.rsaEncrypt({ data: b64encode(buf), key: String(key) })
            .then(function (b64) { return b64decode(b64); });
        },
        randomBytes: function (size) {
          var a = new Uint8Array(size);
          if (global.crypto && global.crypto.getRandomValues) global.crypto.getRandomValues(a);
          else for (var i = 0; i < size; i++) a[i] = Math.floor(Math.random() * 256);
          return a;
        },
        // md5 用本地纯 JS 实现：**同步**，与上游语义完全一致。
        // （跨进程调用只能异步，而源脚本普遍同步使用 md5 做签名。）
        md5: function (str) {
          if (global.__linMd5 && typeof global.__linMd5.md5 === 'function') {
            return global.__linMd5.md5(String(str));
          }
          if (bridge && bridge.md5) return bridge.md5(String(str));
          throw new Error('md5 not available');
        }
      },
      buffer: {
        from: function (v) {
          if (v instanceof Uint8Array) return v;
          if (typeof v === 'string') return utf8Encode(v);
          if (Array.isArray(v)) return new Uint8Array(v);
          return new Uint8Array(0);
        },
        bufToString: function (buf, format) {
          if (format === 'base64') return b64encode(buf);
          if (format === 'hex') {
            var s = '';
            for (var i = 0; i < buf.length; i++) s += (buf[i] < 16 ? '0' : '') + buf[i].toString(16);
            return s;
          }
          return utf8Decode(buf);
        }
      },
      zlib: {
        inflate: function (buf) { return Promise.resolve(inflate(buf)); },
        inflateRaw: function (buf) { return Promise.resolve(inflateRaw(buf)); },
        deflate: function () { return Promise.reject(new Error('deflate not implemented on Android runtime')); },
        deflateRaw: function () { return Promise.reject(new Error('deflateRaw not implemented on Android runtime')); }
      }
    };

    var lx = {
      EVENT_NAMES: EVENT_NAMES, request: request, send: send, on: on, utils: utils,
      currentScriptInfo: scriptInfo,
      version: '2.0.0',
      env: 'desktop'
    };

    function dispatch(msg) {
      if (!state.requestHandler) throw new Error('Request event is not defined');
      return Promise.resolve(state.requestHandler.call(null, msg)).then(function (response) {
        if (msg.action === 'musicUrl') {
          if (typeof response !== 'string' || response.length > 2048 || !/^https?:/.test(response)) throw new Error('failed');
          return { source: msg.source, action: msg.action, data: { type: msg.info && msg.info.type, url: response } };
        }
        if (msg.action === 'lyric') {
          if (typeof response !== 'object' || typeof response.lyric !== 'string') throw new Error('failed');
          if (response.lyric.length > 51200) throw new Error('failed');
          return { source: msg.source, action: msg.action, data: {
            lyric: response.lyric,
            tlyric: typeof response.tlyric === 'string' && response.tlyric.length < 5120 ? response.tlyric : null,
            rlyric: typeof response.rlyric === 'string' && response.rlyric.length < 5120 ? response.rlyric : null,
            lxlyric: typeof response.lxlyric === 'string' && response.lxlyric.length < 8192 ? response.lxlyric : null
          } };
        }
        if (msg.action === 'pic') {
          if (typeof response !== 'string' || response.length > 2048 || !/^https?:/.test(response)) throw new Error('failed');
          return { source: msg.source, action: msg.action, data: response };
        }
        throw new Error('unknown action: ' + msg.action);
      });
    }

    return { lx: lx, state: state, dispatch: dispatch, waitInited: function () { return state.initedPromise; } };
  }

  var exported = { createLx: createLx, inflate: inflate, inflateRaw: inflateRaw, b64encode: b64encode, b64decode: b64decode, EVENT_NAMES: EVENT_NAMES };
  if (typeof module !== 'undefined' && module.exports) module.exports = exported;
  global.__linRuntime = exported;
  global.__linZlib = exported; // bundle 里的 zlib shim 用 __linZlib
})(typeof globalThis !== 'undefined' ? globalThis : this);