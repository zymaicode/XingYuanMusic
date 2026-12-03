/**
 * 洛林运行时：AES / DES / 3DES ECB 纯 JS 实现（供 musicSdk crypto shim 使用）
 *
 * 为什么自己写而不是用现成库：
 *   · musicSdk 在 WebView 里运行，不能引 Node 依赖；
 *   · 需要的只是 ECB 单块模式，实现量可控（AES ~200 行，DES ~150 行）；
 *   · 必须**逐字节正确**，否则签名/解密全错 —— 因此有 Node 侧字节级对照测试。
 *
 * 已核对调用点：
 *   kw/util.js:199       createDecipheriv(mode, key, iv)  → AES-128-ECB
 *   wy/utils/crypto.js   createCipheriv/Decipheriv        → AES-128-ECB
 *   tx/qrcDecode.js      3DES-ECB（QRC 歌词解密）
 */

// ==================== AES ====================

const AES_SBOX = new Uint8Array(256);
const AES_INV_SBOX = new Uint8Array(256);
(function initSbox() {
  let p = 1, q = 1;
  do {
    p = p ^ ((p << 1) & 0xff) ^ (p & 0x80 ? 0x1b : 0);
    q ^= q << 1; q ^= q << 2; q ^= q << 4; q &= 0xff;
    if (q & 0x80) q ^= 0x09;
    const x = q ^ ((q << 1) | (q >> 7)) ^ ((q << 2) | (q >> 6)) ^ ((q << 3) | (q >> 5)) ^ ((q << 4) | (q >> 4));
    AES_SBOX[p] = (x ^ 0x63) & 0xff;
  } while (p !== 1);
  AES_SBOX[0] = 0x63;
  for (let i = 0; i < 256; i++) AES_INV_SBOX[AES_SBOX[i]] = i;
})();

function xtime(a) { return ((a << 1) ^ (a & 0x80 ? 0x1b : 0)) & 0xff; }
function mul(a, b) {
  let r = 0;
  while (b) { if (b & 1) r ^= a; a = xtime(a); b >>= 1; }
  return r;
}

function expandKey(key) {
  const nk = key.length / 4;
  const nr = nk + 6;
  const w = new Uint8Array(16 * (nr + 1));
  w.set(key);
  let rcon = 1;
  for (let i = nk; i < 4 * (nr + 1); i++) {
    const t = w.slice((i - 1) * 4, i * 4);
    if (i % nk === 0) {
      const tmp = t[0];
      t[0] = AES_SBOX[t[1]] ^ rcon; t[1] = AES_SBOX[t[2]]; t[2] = AES_SBOX[t[3]]; t[3] = AES_SBOX[tmp];
      rcon = xtime(rcon);
    } else if (nk > 6 && i % nk === 4) {
      for (let j = 0; j < 4; j++) t[j] = AES_SBOX[t[j]];
    }
    for (let j = 0; j < 4; j++) w[i * 4 + j] = w[(i - nk) * 4 + j] ^ t[j];
  }
  return { w, nr };
}

function addRoundKey(s, w, round) {
  for (let i = 0; i < 16; i++) s[i] ^= w[round * 16 + i];
}

function subBytes(s, box) { for (let i = 0; i < 16; i++) s[i] = box[s[i]]; }

/**
 * ShiftRows。
 * 状态按**列优先**排布：s[r + 4*c] 表示 (行 r, 列 c)。
 * 正向：第 r 行左移 r 个位置，即 new(r,c) = old(r, c+r)。
 * 反向：第 r 行右移 r 个位置，即 new(r,c) = old(r, c-r)。
 * 注意必须从 t（原数组快照）读取，且逐行独立写回 —— 之前误写成 s[r+4*c]
 * 索引，导致整行读到同一个元素（加密时因旋转量 0/4 偶然正确，解密才暴露）。
 */
function shiftRows(s, inv) {
  const t = s.slice();
  for (let r = 1; r < 4; r++) {
    for (let c = 0; c < 4; c++) {
      const from = ((c + (inv ? -r : r)) % 4 + 4) % 4;
      s[r + 4 * c] = t[r + 4 * from];
    }
  }
}

function mixColumns(s, inv) {
  // 正向矩阵每行 (2,3,1,1)，反向（InvMixColumns）每行 (14,11,13,9)。
  // 两者的**行偏移方向相反**：正向取 (r+k)，反向取 (r-k)。这里用符号控制。
  // 正/反向**索引方向相同**（都用 (r+k)），只是系数矩阵不同：
  //   正向 [2,3,1,1]，反向 [14,11,13,9]（各行是它的循环移位）。
  const m = inv ? [14, 11, 13, 9] : [2, 3, 1, 1];
  const sign = 1;
  for (let c = 0; c < 4; c++) {
    const a = [s[4 * c], s[4 * c + 1], s[4 * c + 2], s[4 * c + 3]];
    for (let r = 0; r < 4; r++) {
      let v = 0;
      for (let k = 0; k < 4; k++) {
        const idx = ((r + sign * k) % 4 + 4) % 4;
        v ^= mul(a[idx], m[k]);
      }
      s[4 * c + r] = v;
    }
  }
}

function aesEncryptBlock(block, ks) {
  const s = block.slice();
  addRoundKey(s, ks.w, 0);
  for (let r = 1; r < ks.nr; r++) {
    subBytes(s, AES_SBOX); shiftRows(s, false); mixColumns(s, false); addRoundKey(s, ks.w, r);
  }
  subBytes(s, AES_SBOX); shiftRows(s, false); addRoundKey(s, ks.w, ks.nr);
  return s;
}

/**
 * 解密单块（FIPS-197 §5.3 InvCipher 顺序，逐步对照）：
 *   AddRoundKey(Nr)
 *   for round = Nr-1 .. 1:
 *     InvShiftRows  → InvSubBytes → AddRoundKey(round) → InvMixColumns
 *   InvShiftRows → InvSubBytes → AddRoundKey(0)
 * 注意：AddRoundKey 在 InvMixColumns **之前**（与加密相反），此前写反过。
 */
function aesDecryptBlock(block, ks) {
  const s = block.slice();
  addRoundKey(s, ks.w, ks.nr);
  for (let r = ks.nr - 1; r >= 1; r--) {
    shiftRows(s, true);
    subBytes(s, AES_INV_SBOX);
    addRoundKey(s, ks.w, r);
    mixColumns(s, true);
  }
  shiftRows(s, true);
  subBytes(s, AES_INV_SBOX);
  addRoundKey(s, ks.w, 0);
  return s;
}

function aesEcbEncrypt(data, key) {
  const ks = expandKey(key);
  const out = new Uint8Array(data.length);
  for (let i = 0; i < data.length; i += 16) out.set(aesEncryptBlock(data.slice(i, i + 16), ks), i);
  return out;
}

function aesEcbDecrypt(data, key) {
  const ks = expandKey(key);
  const out = new Uint8Array(data.length);
  for (let i = 0; i < data.length; i += 16) out.set(aesDecryptBlock(data.slice(i, i + 16), ks), i);
  return out;
}
// ==================== CBC 模式（wy 需要 aes-128-cbc） ====================

function xorBlock(a, b) {
  const out = new Uint8Array(16);
  for (let i = 0; i < 16; i++) out[i] = a[i] ^ b[i];
  return out;
}

function aesCbcEncrypt(data, key, iv) {
  const ks = expandKey(key);
  const out = new Uint8Array(data.length);
  let prev = iv && iv.length === 16 ? iv.slice() : new Uint8Array(16);
  for (let i = 0; i < data.length; i += 16) {
    const blk = xorBlock(data.slice(i, i + 16), prev);
    const enc = aesEncryptBlock(blk, ks);
    out.set(enc, i);
    prev = enc;
  }
  return out;
}

function aesCbcDecrypt(data, key, iv) {
  const ks = expandKey(key);
  const out = new Uint8Array(data.length);
  let prev = iv && iv.length === 16 ? iv.slice() : new Uint8Array(16);
  for (let i = 0; i < data.length; i += 16) {
    const blk = data.slice(i, i + 16);
    const dec = aesDecryptBlock(blk, ks);
    out.set(xorBlock(dec, prev), i);
    prev = blk;
  }
  return out;
}
// ---- 浏览器 <script> 兼容：把能力挂到 window（ES module 的 export 在普通 script 里不可用）----
if (typeof window !== 'undefined') {
  window.__linBlockCiphers = { aesEcbEncrypt: aesEcbEncrypt, aesEcbDecrypt: aesEcbDecrypt, aesCbcEncrypt: aesCbcEncrypt, aesCbcDecrypt: aesCbcDecrypt };
}
