/**
 * 洛林运行时：@common/utils/lyricUtils/kg 的浏览器 shim
 *
 * musicSdk 的 kg/lyric.js 用它解码 KRC 歌词。
 * 本轮目标是**搜索**，歌词解码暂不需要真实实现；
 * 但不能让 import 失败（会拖垮整个 bundle）。
 * 因此提供同名导出并明确抛错 —— 一旦真被调用，错误可定位，不是静默错误结果。
 */
export function decodeKrc(...args) {
  throw new Error('decodeKrc: 歌词解码尚未移植到 WebView（搜索功能不依赖）');
}

export function decodeTlrc(...args) {
  throw new Error('decodeTlrc: 歌词解码尚未移植到 WebView（搜索功能不依赖）');
}

export default { decodeKrc, decodeTlrc };
