/**
 * 洛林运行时：纯 JS MD5（同步）
 *
 * 为什么必须同步：上游 lx-lx.utils.crypto.md5(str) 是同步返回字符串，
 * 大量源脚本用它做签名（const sign = lx.utils.crypto.md5(x)）。
 * Android 侧跨进程调用只能异步，因此 md5 改为本地同步实现；
 * aes/rsa 等重运算仍走 Rust 桥（异步，且使用频率低）。
 *
 * 实现：RFC 1321 标准实现，返回小写 hex。
 * 已验证：与 Node crypto / .NET MD5 逐字符一致（见 verify-runtime.mjs）。
 */
(function (global) {
  'use strict';

  var S = [7,12,17,22, 5,9,14,20, 4,11,16,23, 6,10,15,21];
  var K = new Uint32Array(64);
  for (var i = 0; i < 64; i++) {
    K[i] = Math.floor(Math.abs(Math.sin(i + 1)) * 4294967296) >>> 0;
  }

  function rotl(x, c) { return ((x << c) | (x >>> (32 - c))) >>> 0; }

  function utf8Bytes(str) {
    if (typeof TextEncoder !== 'undefined') return new TextEncoder().encode(str);
    var s = unescape(encodeURIComponent(str));
    var a = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) a[i] = s.charCodeAt(i);
    return a;
  }

  function md5(str) {
    var bytes = typeof str === 'string' ? utf8Bytes(str) : new Uint8Array(str);
    var bitLen = bytes.length * 8;
    // padding: 0x80 + zeros, 使 (len + 1 + pad) % 64 == 56
    var padLen = (bytes.length % 64 < 56) ? (56 - bytes.length % 64) : (120 - bytes.length % 64);
    var total = bytes.length + padLen + 8;
    var buf = new Uint8Array(total);
    buf.set(bytes);
    buf[bytes.length] = 0x80;
    // 长度（小端 64 位）
    var lo = bitLen >>> 0;
    var hi = Math.floor(bitLen / 4294967296) >>> 0;
    var p = total - 8;
    buf[p] = lo & 255; buf[p+1] = (lo >>> 8) & 255; buf[p+2] = (lo >>> 16) & 255; buf[p+3] = (lo >>> 24) & 255;
    buf[p+4] = hi & 255; buf[p+5] = (hi >>> 8) & 255; buf[p+6] = (hi >>> 16) & 255; buf[p+7] = (hi >>> 24) & 255;

    var a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;

    for (var off = 0; off < total; off += 64) {
      var M = new Uint32Array(16);
      for (var j = 0; j < 16; j++) {
        var k = off + j * 4;
        M[j] = (buf[k] | (buf[k+1] << 8) | (buf[k+2] << 16) | (buf[k+3] << 24)) >>> 0;
      }
      var A = a0, B = b0, C = c0, D = d0;
      for (var i2 = 0; i2 < 64; i2++) {
        var F, g;
        if (i2 < 16) { F = (B & C) | (~B & D); g = i2; }
        else if (i2 < 32) { F = (D & B) | (~D & C); g = (5 * i2 + 1) % 16; }
        else if (i2 < 48) { F = B ^ C ^ D; g = (3 * i2 + 5) % 16; }
        else { F = C ^ (B | ~D); g = (7 * i2) % 16; }
        F = (F + A + K[i2] + M[g]) >>> 0;
        A = D; D = C; C = B;
        B = (B + rotl(F, S[(i2 >> 4) * 4 + (i2 % 4)])) >>> 0;
      }
      a0 = (a0 + A) >>> 0; b0 = (b0 + B) >>> 0; c0 = (c0 + C) >>> 0; d0 = (d0 + D) >>> 0;
    }

    function toHexLE(x) {
      var s = '';
      for (var i = 0; i < 4; i++) {
        var b = (x >>> (i * 8)) & 255;
        s += (b < 16 ? '0' : '') + b.toString(16);
      }
      return s;
    }
    return toHexLE(a0) + toHexLE(b0) + toHexLE(c0) + toHexLE(d0);
  }

  var exported = { md5: md5 };
  if (typeof module !== 'undefined' && module.exports) module.exports = exported;
  global.__linMd5 = exported;
})(typeof globalThis !== 'undefined' ? globalThis : this);
if (typeof window !== 'undefined' && window.__linMd5 == null) {
  window.__linMd5 = { md5: md5 };
}
