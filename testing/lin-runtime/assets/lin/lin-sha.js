/**
 * 洛林运行时：纯 JS SHA-1 / SHA-256
 *
 * 用途：musicSdk 的 tx/utils/crypto.js 需要 createHash('sha1')；
 *       wy 的签名链路也依赖 sha/md5。WebView 无 node:crypto，故自行实现。
 *
 * 验证：与 node:crypto 逐字节对照（含标准测试向量）。
 */

// ============ SHA-1 ============ 
function utf8Bytes(s) { return new TextEncoder().encode(s); }

function sha1(input) {
  const msg = typeof input === 'string' ? utf8Bytes(input) : new Uint8Array(input);
  const bitLen = msg.length * 8;
  const padLen = (msg.length % 64 < 56) ? (56 - msg.length % 64) : (120 - msg.length % 64);
  const total = msg.length + padLen + 8;
  const buf = new Uint8Array(total);
  buf.set(msg);
  buf[msg.length] = 0x80;
  // SHA-1 用大端 64 位长度
  const hi = Math.floor(bitLen / 4294967296) >>> 0;
  const lo = bitLen >>> 0;
  const q = total - 8;
  buf[q]   = (hi >>> 24) & 255; buf[q+1] = (hi >>> 16) & 255; buf[q+2] = (hi >>> 8) & 255; buf[q+3] = hi & 255;
  buf[q+4] = (lo >>> 24) & 255; buf[q+5] = (lo >>> 16) & 255; buf[q+6] = (lo >>> 8) & 255; buf[q+7] = lo & 255;

  let h0 = 0x67452301, h1 = 0xEFCDAB89, h2 = 0x98BADCFE, h3 = 0x10325476, h4 = 0xC3D2E1F0;
  const rr = (x, n) => ((x << n) | (x >>> (32 - n))) >>> 0;
  const w = new Uint32Array(80);

  for (let off = 0; off < total; off += 64) {
    for (let i = 0; i < 16; i++) {
      const j = off + i * 4;
      w[i] = ((buf[j] << 24) | (buf[j+1] << 16) | (buf[j+2] << 8) | buf[j+3]) >>> 0;
    }
    for (let i = 16; i < 80; i++) w[i] = rr(w[i-3] ^ w[i-8] ^ w[i-14] ^ w[i-16], 1);

    let a = h0, b = h1, c = h2, d = h3, e = h4;
    for (let i = 0; i < 80; i++) {
      let f, k;
      if (i < 20)      { f = (b & c) | (~b & d);           k = 0x5A827999; }
      else if (i < 40) { f = b ^ c ^ d;                    k = 0x6ED9EBA1; }
      else if (i < 60) { f = (b & c) | (b & d) | (c & d);  k = 0x8F1BBCDC; }
      else             { f = b ^ c ^ d;                    k = 0xCA62C1D6; }
      const t = (rr(a, 5) + (f >>> 0) + e + k + w[i]) >>> 0;
      e = d; d = c; c = rr(b, 30); b = a; a = t;
    }
    h0 = (h0 + a) >>> 0; h1 = (h1 + b) >>> 0; h2 = (h2 + c) >>> 0;
    h3 = (h3 + d) >>> 0; h4 = (h4 + e) >>> 0;
  }
  return [h0, h1, h2, h3, h4].map(x => x.toString(16).padStart(8, '0')).join('');
}

// ============ SHA-256 ============
const K256 = new Uint32Array([
  0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
  0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
  0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
  0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
  0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
  0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
  0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
  0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2,
]);

function sha256(input) {
  const msg = typeof input === 'string' ? utf8Bytes(input) : new Uint8Array(input);
  const bitLen = msg.length * 8;
  const padLen = (msg.length % 64 < 56) ? (56 - msg.length % 64) : (120 - msg.length % 64);
  const total = msg.length + padLen + 8;
  const buf = new Uint8Array(total);
  buf.set(msg);
  buf[msg.length] = 0x80;
  const hi = Math.floor(bitLen / 4294967296) >>> 0;
  const lo = bitLen >>> 0;
  const q = total - 8;
  buf[q]   = (hi >>> 24) & 255; buf[q+1] = (hi >>> 16) & 255; buf[q+2] = (hi >>> 8) & 255; buf[q+3] = hi & 255;
  buf[q+4] = (lo >>> 24) & 255; buf[q+5] = (lo >>> 16) & 255; buf[q+6] = (lo >>> 8) & 255; buf[q+7] = lo & 255;

  let H = new Uint32Array([
    0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19,
  ]);
  const rr = (x, n) => ((x >>> n) | (x << (32 - n))) >>> 0;
  const w = new Uint32Array(64);

  for (let off = 0; off < total; off += 64) {
    for (let i = 0; i < 16; i++) {
      const j = off + i * 4;
      w[i] = ((buf[j] << 24) | (buf[j+1] << 16) | (buf[j+2] << 8) | buf[j+3]) >>> 0;
    }
    for (let i = 16; i < 64; i++) {
      const s0 = (rr(w[i-15], 7) ^ rr(w[i-15], 18) ^ (w[i-15] >>> 3)) >>> 0;
      const s1 = (rr(w[i-2], 17) ^ rr(w[i-2], 19) ^ (w[i-2] >>> 10)) >>> 0;
      w[i] = (w[i-16] + s0 + w[i-7] + s1) >>> 0;
    }
    let [a, b, c, d, e, f, g, h] = H;
    for (let i = 0; i < 64; i++) {
      const S1 = (rr(e, 6) ^ rr(e, 11) ^ rr(e, 25)) >>> 0;
      const ch = ((e & f) ^ (~e & g)) >>> 0;
      const t1 = (h + S1 + ch + K256[i] + w[i]) >>> 0;
      const S0 = (rr(a, 2) ^ rr(a, 13) ^ rr(a, 22)) >>> 0;
      const mj = ((a & b) ^ (a & c) ^ (b & c)) >>> 0;
      const t2 = (S0 + mj) >>> 0;
      h = g; g = f; f = e; e = (d + t1) >>> 0;
      d = c; c = b; b = a; a = (t1 + t2) >>> 0;
    }
    H[0] = (H[0] + a) >>> 0; H[1] = (H[1] + b) >>> 0; H[2] = (H[2] + c) >>> 0; H[3] = (H[3] + d) >>> 0;
    H[4] = (H[4] + e) >>> 0; H[5] = (H[5] + f) >>> 0; H[6] = (H[6] + g) >>> 0; H[7] = (H[7] + h) >>> 0;
  }
  return Array.from(H).map(x => x.toString(16).padStart(8, '0')).join('');
}


// ---- 浏览器 <script> 兼容：把能力挂到 window（ES module 的 export 在普通 script 里不可用）----
if (typeof window !== 'undefined') {
  window.linSha = { sha1: sha1, sha256: sha256 };
  // bundle 里的 crypto shim 用 __linSha（加载期即需可用）
  window.__linSha = window.linSha;
}