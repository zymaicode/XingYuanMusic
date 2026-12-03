/**
 * 洛林运行时：最小 Buffer 实现（供 musicSdk 使用）
 *
 * musicSdk 多处用 Buffer.from(x).toString('base64'|'hex'|'utf8')。
 * WebView 无 Buffer，这里提供**够用的子集**，不改 musicSdk 源码。
 * 支持：from(string|Uint8Array|Array|Buffer)、toString(enc)、concat、alloc。
 */

const B64C = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

class LinBuffer extends Uint8Array {
  static from(v, enc) {
    // 诊断：记录最近一次入参特征（供 __linBufDiag 读取，不影响行为）
    try {
      globalThis.__linBufLastArg = {
        type: typeof v,
        isNull: v === null,
        cn: v && v.constructor ? (v.constructor.name || '?') : '-',
        bl: v && typeof v.byteLength === 'number' ? v.byteLength : -1,
        hasBuffer: !!(v && v.buffer),
        isU8: !!(v && v instanceof Uint8Array),
        hit: -1,
      };
    } catch (e) {}
    if (typeof v === 'string') {
      if (enc === 'base64') return new LinBuffer(b64d(v));
      if (enc === 'hex') return new LinBuffer(hexd(v));
      return new LinBuffer(new TextEncoder().encode(v));
    }
    // 纯 ArrayBuffer（musicSdk 的 Buffer.from(await res.arrayBuffer())）
    // 注意两条：
    //  1) ArrayBuffer 没有 .buffer 属性，必须单独判断，否则会落到最后的空分支
    //  2) **不能用 instanceof**：跨 realm（vm 沙箱 / WebView）时 ArrayBuffer 构造器不同，
    //     instanceof 会失效，导致静默返回空 Buffer。改用结构化判断。
    if (isArrayBuffer(v)) {
      try { if (globalThis.__linBufLastArg) globalThis.__linBufLastArg.hit = 1; } catch (e) {}
      return new LinBuffer(new Uint8Array(v));
    }
    if (v instanceof Uint8Array) return new LinBuffer(v);
    if (Array.isArray(v)) return new LinBuffer(Uint8Array.from(v));
    if (v && v.buffer) return new LinBuffer(new Uint8Array(v.buffer, v.byteOffset, v.byteLength));
    return new LinBuffer(0);
  }
  static alloc(n, fill) {
    const b = new LinBuffer(n);
    if (fill !== undefined) b.fill(fill);
    return b;
  }
  static concat(list, total) {
    let n = total;
    if (n === undefined) { n = 0; for (const a of list) n += a.length; }
    const out = new LinBuffer(n);
    let off = 0;
    for (const a of list) { out.set(a, off); off += a.length; }
    return out;
  }
  static isBuffer(x) { return x instanceof LinBuffer; }
  toString(enc) {
    if (enc === 'base64') return b64e(this);
    if (enc === 'hex') {
      let s = '';
      for (let i = 0; i < this.length; i++) s += this[i].toString(16).padStart(2, '0');
      return s;
    }
    if (enc === 'binary' || enc === 'latin1') {
      let s = '';
      for (let i = 0; i < this.length; i++) s += String.fromCharCode(this[i]);
      return s;
    }
    return new TextDecoder().decode(this);
  }
  toJSON() { return { type: 'Buffer', data: Array.from(this) }; }
}

/**
 * 跨 realm 安全的 ArrayBuffer 判定。
 *
 * 为什么不能用 instanceof：vm 沙箱 / WebView 与 bundle 可能处在不同 realm，
 * 各自的 ArrayBuffer 构造器不同，instanceof 恒为 false，导致静默返回空 Buffer
 * （表现为"HTTP 200 但 body 为空、搜索无限重试"）。
 *
 * 结构化特征（三选一即可）：
 *   1) instanceof 命中（同 realm）
 *   2) 有 byteLength 数值 + slice()（ArrayBuffer 的典型 API）
 *   3) constructor.name === 'ArrayBuffer'（跨 realm 时仍可靠）
 */
function isArrayBuffer(v) {
  if (!v || typeof v !== 'object') return false;
  try { if (v instanceof ArrayBuffer) return true; } catch (e) {}
  if (typeof v.byteLength === 'number' && typeof v.slice === 'function') return true;
  try {
    const ctor = v.constructor && v.constructor.name;
    if (ctor === 'ArrayBuffer') return true;
  } catch (e) {}
  // 最后一道：能被 Uint8Array 视图化且长度 > 0
  try {
    if (typeof v.byteLength === 'number' && v.byteLength > 0) {
      const probe = new Uint8Array(v);
      if (probe.length === v.byteLength) return true;
    }
  } catch (e) {}
  return false;
}

function b64e(u8) {
  let out = '', i;
  for (i = 0; i + 2 < u8.length; i += 3) {
    const n = (u8[i] << 16) | (u8[i+1] << 8) | u8[i+2];
    out += B64C[(n>>18)&63] + B64C[(n>>12)&63] + B64C[(n>>6)&63] + B64C[n&63];
  }
  const rem = u8.length - i;
  if (rem === 1) { const n = u8[i] << 16; out += B64C[(n>>18)&63] + B64C[(n>>12)&63] + '=='; }
  else if (rem === 2) { const n = (u8[i] << 16) | (u8[i+1] << 8); out += B64C[(n>>18)&63] + B64C[(n>>12)&63] + B64C[(n>>6)&63] + '='; }
  return out;
}

function b64d(str) {
  const clean = String(str).replace(/[^A-Za-z0-9+/=]/g, '');
  let pad = 0;
  if (clean.endsWith('==')) pad = 2; else if (clean.endsWith('=')) pad = 1;
  const len = (clean.length / 4) * 3 - pad;
  const out = new Uint8Array(len);
  let p2 = 0;
  for (let i = 0; i < clean.length; i += 4) {
    const n = (B64C.indexOf(clean[i]) << 18) | (B64C.indexOf(clean[i+1]) << 12) |
              ((B64C.indexOf(clean[i+2]) & 63) << 6) | (B64C.indexOf(clean[i+3]) & 63);
    if (p2 < len) out[p2++] = (n >> 16) & 255;
    if (p2 < len) out[p2++] = (n >> 8) & 255;
    if (p2 < len) out[p2++] = n & 255;
  }
  return out;
}

function hexd(h) {
  const out = new Uint8Array(h.length >> 1);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(h.substr(i*2, 2), 16);
  return out;
}

function installBuffer(opts) {
  const force = opts && opts.force;
  // 注意：Node 里 globalThis.Buffer 已存在（原生 Buffer），
  // 若用 `if (!globalThis.Buffer)` 守卫，__linBufFrom 就不会注入，
  // 导致 shim 运行时崩溃。这里**无条件**注入 __linBufFrom；
  // Buffer 本体默认不覆盖（只有 force 时才换成我们的实现）。
  globalThis.__linBufFrom = (u8) => (force ? LinBuffer.from(u8) : Buffer.from(u8));
  if (force || !globalThis.Buffer) globalThis.Buffer = LinBuffer;
  return globalThis.Buffer;
}



// ---- 浏览器 <script> 兼容：把能力挂到 window（ES module 的 export 在普通 script 里不可用）----
if (typeof window !== 'undefined') {
  // 只挂类与安装器，**不要**覆盖 __linBufFrom（installBuffer 已注入）
  window.LinBuffer = { installBuffer: installBuffer, LinBuffer: LinBuffer };
}
// 立即安装：bundle 是外部 <script>，会先于内联脚本执行，
// 因此不能等 runtime.html 里的内联初始化后再装 Buffer。
if (typeof window !== 'undefined') {
  try { installBuffer({ force: true }); } catch (e) { /* 交给 checkDeps 报出 */ }
}
// 诊断：返回最近一次 Buffer.from 的入参特征
if (typeof window !== 'undefined') {
  window.__linBufDiag = function () {
    try { return JSON.stringify(window.__linBufLastArg || { none: true }); }
    catch (e) { return JSON.stringify({ err: String(e) }); }
  };
}
