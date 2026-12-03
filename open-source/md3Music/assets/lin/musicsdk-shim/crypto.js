/**
 * 洛林运行时：crypto 的 WebView 兼容层（供 musicSdk 用）
 *
 * 覆盖 musicSdk 实际用到的 API（已逐一核对调用点）：
 *   utils.js:5        createHash('md5')
 *   tx/utils/crypto   createHash('sha1')
 *   wy/utils/crypto   createCipheriv/createDecipheriv/publicEncrypt/randomBytes/createHash/constants
 *   kw/util.js        createCipheriv/createDecipheriv
 *
 * 实现策略：
 *   · hash（md5/sha1/sha256）走 __linMd5 与纯 JS 实现
 *   · 对称/非对称加密走宿主 Rust 服务（/lin/crypto，已实现且真机验证过）
 *     —— 但 musicSdk 是**同步**调用，因此这里只做「同步可用的部分」，
 *        需要异步的走 __linCryptoAsync 并在打包层改写成 await（见 README）
 *   · randomBytes 用 Web Crypto（同步集合 getRandomValues）
 */

// ============ hash ============

export function createHash(algo) {
  const chunks = [];
  const h = {
    update(data) {
      chunks.push(typeof data === 'string' ? data : decodeUtf8(data));
      return h;
    },
    digest(enc) {
      const text = chunks.join('');
      const a = String(algo).toLowerCase();
      let hex;
      const sha = globalThis.__linSha;
      if (a === 'md5') {
        hex = globalThis.__linMd5.md5(text);
      } else if (a === 'sha1') {
        if (!sha) throw new Error('createHash(sha1): __linSha 未注入');
        hex = sha.sha1(text);
      } else if (a === 'sha256') {
        if (!sha) throw new Error('createHash(sha256): __linSha 未注入');
        hex = sha.sha256(text);
      } else {
        throw new Error('createHash: unsupported algo ' + algo);
      }
      return enc === 'hex' ? hex : hexToBytes(hex);
    },
  };
  return h;
}

// ============ randomBytes ============

export function randomBytes(size, cb) {
  const a = new Uint8Array(size);
  globalThis.crypto.getRandomValues(a);
  const out = globalThis.__linBufFrom(a);
  if (cb) return void cb(null, out);
  return out;
}

// ============ 对称加密（AES / DES / 3DES） ============
// musicSdk 只用到 ECB 模式（kw/util.js、wy/utils/crypto.js、tx/qrcDecode.js）。
// 同步实现 AES-ECB 与 DES/3DES-ECB：纯 JS，不依赖宿主（避免异步断裂）。

export function createDecipheriv(algorithm, key, iv) {
  return makeCipher(algorithm, key, iv, false);
}

export function createCipheriv(algorithm, key, iv) {
  return makeCipher(algorithm, key, iv, true);
}

function makeCipher(algorithm, key, iv, encrypt) {
  const algo = String(algorithm).toLowerCase();
  const bufs = [];
  // 关键：Node 的 createCipheriv 默认 autoPadding=true（PKCS#7 填充）。
  // musicSdk 的 eapi 明文长度通常不是 16 的倍数，依赖该默认填充；
  // 若忽略填充会产出错误密文，表现为上游返回 code!=200、脚本无限重试。
  let autoPadding = true;
  const c = {
    setAutoPadding(v) { autoPadding = v; return c; },
    update(data) { bufs.push(toU8(data)); return globalThis.__linBufFrom(new Uint8Array(0)); },
    final() {
      let src = concatU8(bufs);
      const k = toU8(key);
      const v = iv ? toU8(iv) : new Uint8Array(0);
      const BLK = 16;
      if (encrypt) {
        if (autoPadding) src = pkcs7Pad(src, BLK);
      } else {
        // 解密不做填充校验（与原实现一致：容错）
      }
      let out;
      const isCbc = algo.includes('cbc');
      if (algo.includes('aes')) {
        out = isCbc
          ? (encrypt ? aesCbcEncrypt(src, k, v) : aesCbcDecrypt(src, k, v))
          : (encrypt ? aesEcbEncrypt(src, k) : aesEcbDecrypt(src, k));
      } else if (algo.includes('des3') || algo.includes('des-ede3')) {
        out = encrypt ? des3EcbEncrypt(src, k) : des3EcbDecrypt(src, k);
      } else if (algo.includes('des')) {
        out = encrypt ? desEcbEncrypt(src, k) : desEcbDecrypt(src, k);
      } else {
        throw new Error('unsupported cipher: ' + algorithm);
      }
      let result = out;
      if (!encrypt && autoPadding) result = pkcs7Unpad(result, BLK);
      return globalThis.__linBufFrom(result);
    },
  };
  return c;
}

/** PKCS#7 填充到 blockSize 的整数倍（blockSize=16 for AES）。 */
function pkcs7Pad(u8, blockSize) {
  const pad = blockSize - (u8.length % blockSize);
  const out = new Uint8Array(u8.length + pad);
  out.set(u8);
  for (let i = 0; i < pad; i++) out[u8.length + i] = pad;
  return out;
}

/** PKCS#7 去填充（非法时原样返回，不抛错）。 */
function pkcs7Unpad(u8, blockSize) {
  if (u8.length === 0 || u8.length % blockSize !== 0) return u8;
  const pad = u8[u8.length - 1];
  if (pad < 1 || pad > blockSize) return u8;
  for (let i = u8.length - pad; i < u8.length; i++) {
    if (u8[i] !== pad) return u8;
  }
  return u8.slice(0, u8.length - pad);
}

// ============ 非对称加密 ============

export function publicEncrypt(key, data) {
  // RSA 在纯 JS 里实现代价过大；宿主 Rust 已实现并经真机验证。
  // 这里同步抛错，由打包层的 __linCryptoAsync 兜底（见 README 的调用点清单）。
  throw new Error('publicEncrypt: 请在打包层改用 __linCryptoAsync.rsaEncrypt');
}

export const constants = { RSA_PKCS1_PADDING: 1, RSA_NO_PADDING: 3, RSA_PKCS1_OAEP_PADDING: 4 };

// musicSdk 里既有 `import crypto from 'crypto'`（默认导入）也有具名导入，
// 两种形态都要满足。
export default {
  createHash,
  createCipheriv,
  createDecipheriv,
  publicEncrypt,
  randomBytes,
  constants,
};

// ============ 工具 ============

function toU8(d) {
  if (d instanceof Uint8Array) return d;
  if (typeof d === 'string') return new TextEncoder().encode(d);
  if (d && d.buffer) return new Uint8Array(d.buffer, d.byteOffset, d.byteLength);
  return new Uint8Array(d);
}

function concatU8(list) {
  let n = 0;
  for (const a of list) n += a.length;
  const out = new Uint8Array(n);
  let off = 0;
  for (const a of list) { out.set(a, off); off += a.length; }
  return out;
}

function hexToBytes(hex) {
  const out = new Uint8Array(hex.length >> 1);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.substr(i * 2, 2), 16);
  return globalThis.__linBufFrom(out);
}

function decodeUtf8(u8) {
  return new TextDecoder().decode(toU8(u8));
}

// AES/3DES/DES 实现从独立文件挂到全局（这些是几千行的标准实现，单独维护）
const { aesEcbEncrypt, aesEcbDecrypt, aesCbcEncrypt, aesCbcDecrypt,
        desEcbEncrypt, desEcbDecrypt, des3EcbEncrypt, des3EcbDecrypt } =
  globalThis.__linBlockCiphers;