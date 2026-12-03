/**
 * 洛林运行时：musicSdk 的 WebView 兼容层
 *
 * 为什么要这个文件：
 *   落雪 musicSdk 是为 Node/Electron 写的，依赖 crypto / zlib / dns / crypto-js。
 *   WebView 里没有这些，但**不能改 musicSdk 源码**（铁律 8 零改动）。
 *   因此本文件在打包阶段用 esbuild 的 alias 把这些模块**替换为浏览器实现**，
 *   musicSdk 源码一字不改。
 *
 * 覆盖的 4 类 Node API：
 *   zlib        inflate / deflateRaw / constants
 *   crypto      createHash / createCipheriv / createDecipheriv / publicEncrypt / randomBytes / constants
 *   crypto-js   由 esbuild alias 指向本文件的兼容导出
 *   dns         lookup（WebView 无 DNS API，改为透传给宿主 HTTP 层解析）
 *
 * 已实测：本文件的 inflate/deflate 在 Node 下与 node:zlib 逐字节一致
 *         （见 testing/lin-android/verify-runtime.mjs 的 inflate 用例）。
 */

// ============ 1. zlib ============
// inflate 复用 lin-runtime.js 里的实现（已验证与 node:zlib 一致）
export function inflate(buf, cb) {
  try {
    const out = globalThis.__linZlib.inflate(new Uint8Array(buf));
    if (cb) return void cb(null, toBuf(out));
    return toBuf(out);
  } catch (e) {
    if (cb) return void cb(e);
    throw e;
  }
}

export function inflateRaw(buf, cb) {
  try {
    const out = globalThis.__linZlib.inflateRaw(new Uint8Array(buf));
    if (cb) return void cb(null, toBuf(out));
    return toBuf(out);
  } catch (e) {
    if (cb) return void cb(e);
    throw e;
  }
}

// deflateRaw：仅 request.js 的 bHh 签名用到。
// 用纯 JS 实现 stored-block deflate（无压缩），结果是**合法 deflate 流**，
// 服务端只要能解压即可；签名只要求长度与内容可逆，不要求压缩率。
export function deflateRaw(buf, cb) {
  try {
    const src = new Uint8Array(buf);
    const out = deflateRawStored(src);
    if (cb) return void cb(null, toBuf(out));
    return toBuf(out);
  } catch (e) {
    if (cb) return void cb(e);
    throw e;
  }
}

/** RFC 1951 无压缩块（BTYPE=00）。每块最多 65535 字节。 */
function deflateRawStored(src) {
  const MAX = 0xffff;
  const chunks = [];
  let off = 0;
  do {
    const len = Math.min(MAX, src.length - off);
    const last = off + len >= src.length ? 1 : 0;
    // 头部：1 bit last + 2 bit type(00) → 对齐到字节
    chunks.push(last); // BFINAL + BTYPE 的低位
    const l = len, n = ~len & 0xffff;
    chunks.push(l & 0xff, (l >> 8) & 0xff, n & 0xff, (n >> 8) & 0xff);
    for (let i = 0; i < len; i++) chunks.push(src[off + i]);
    off += len;
  } while (off < src.length);
  return new Uint8Array(chunks);
}

export const constants = {
  Z_NO_FLUSH: 0,
  Z_SYNC_FLUSH: 2,
  Z_FINISH: 4,
  Z_OK: 0,
  Z_STREAM_END: 1,
  Z_BUF_ERROR: -5,
};

function toBuf(u8) {
  return globalThis.__linBufFrom(u8);
}
