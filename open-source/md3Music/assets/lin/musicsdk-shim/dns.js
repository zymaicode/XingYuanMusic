/**
 * 洛林运行时：dns 的 WebView 兼容层
 *
 * musicSdk 的 utils.js 用 dns.lookup 做 DNS 预解析（提速 + 选 IP）。
 * WebView 没有 DNS API，且宿主 HTTP 层（Dart HttpClient）自己会解析。
 * 因此这里**透传**：直接回调本地解析结果，让上层走正常 URL，不做 IP 直连优化。
 * 语义保持：不抛错、回调形态与原 API 一致。
 */
export function lookup(hostname, options, callback) {
  const cb = typeof options === 'function' ? options : callback;
  const opts = typeof options === 'object' && options ? options : {};
  // 无法在 WebView 内解析，返回空地址让调用方回落原 hostname
  setTimeout(() => {
    if (opts.all) cb(null, []);
    else cb(null, '');
  }, 0);
}

export function resolve(hostname, callback) {
  setTimeout(() => callback(null, []), 0);
}

export default { lookup, resolve };
