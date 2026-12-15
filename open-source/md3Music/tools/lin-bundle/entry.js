// musicSdk bundle 的入口。
//
// 导出面必须与 runtime.html 的调用一一对应（多一个少一个都会造成功能静默失效，
// 历史事故：缺 getLyric 导出 → 歌词全链路死掉）。
//
// 校验：node testing/rust-migration/verify-lin-bundle.mjs
import kg from './vendor/lx-kernel-desktop/utils/musicSdk/kg/index.js';
import kw from './vendor/lx-kernel-desktop/utils/musicSdk/kw/index.js';
import tx from './vendor/lx-kernel-desktop/utils/musicSdk/tx/index.js';
import wy from './vendor/lx-kernel-desktop/utils/musicSdk/wy/index.js';
import mg from './vendor/lx-kernel-desktop/utils/musicSdk/mg/index.js';

export const sources = { kg, kw, tx, wy, mg };

function platformOf(platform) {
  const s = sources[platform];
  return s || null;
}

export async function search(platform, keyword, page = 1, limit = 30) {
  const s = platformOf(platform);
  if (!s || !s.musicSearch) throw new Error('platform not supported: ' + platform);
  return await s.musicSearch.search(keyword, page, limit);
}

export async function getPlaylist(platform, id) {
  const s = platformOf(platform);
  if (!s || !s.songList || typeof s.songList.getListDetail !== 'function') {
    throw new Error('platform not supported for playlist: ' + platform);
  }
  return await s.songList.getListDetail(id);
}

export async function getPic(platform, songInfo) {
  const s = platformOf(platform);
  if (!s || typeof s.getPic !== 'function') {
    throw new Error('getPic not supported: ' + platform);
  }
  return await s.getPic(songInfo);
}

export async function searchPlaylists(platform, keyword, page = 1, limit = 20) {
  const s = platformOf(platform);
  if (!s || !s.songList || typeof s.songList.search !== 'function') {
    throw new Error('playlist search not supported: ' + platform);
  }
  return await s.songList.search(keyword, page, limit);
}

// 落雪的歌词就是 `musicSdk[platform].getLyric(songInfo)`。
// kg 内部走 lyrics.kugou.com search + download，KRC 由 lyricUtils/kg 的 decodeKrc 解码。
// 返回值有 Promise 和 { promise, cancelHttp } 两种形态，统一收敛。
export async function getLyric(platform, songInfo) {
  const s = platformOf(platform);
  if (!s || typeof s.getLyric !== 'function') {
    throw new Error('getLyric not supported: ' + platform);
  }
  const requestObj = s.getLyric(songInfo);
  if (requestObj && typeof requestObj.then === 'function') return await requestObj;
  if (requestObj && requestObj.promise) return await requestObj.promise;
  return requestObj;
}

// [XY] v0.2.2：评论读取（musicSdk[platform].comment）。
// 落雪内核已实现 kg/kw/tx/wy/mg 的评论接口，直接走各平台公开接口，
// 不依赖酷狗账号云端的 /comment/music 代理。
function unwrapWaitable(requestObj) {
  if (requestObj && typeof requestObj.then === 'function') return requestObj;
  if (requestObj && requestObj.promise) return requestObj.promise;
  return Promise.resolve(requestObj);
}

export async function getComment(platform, songInfo, page = 1, limit = 20) {
  const s = platformOf(platform);
  if (!s || !s.comment || typeof s.comment.getComment !== 'function') {
    throw new Error('getComment not supported: ' + platform);
  }
  return await unwrapWaitable(s.comment.getComment(songInfo, page, limit));
}

export async function getHotComment(platform, songInfo, page = 1, limit = 20) {
  const s = platformOf(platform);
  if (!s || !s.comment || typeof s.comment.getHotComment !== 'function') {
    throw new Error('getHotComment not supported: ' + platform);
  }
  return await unwrapWaitable(s.comment.getHotComment(songInfo, page, limit));
}

export async function getReplyComment(platform, songInfo, replyId, page = 1, limit = 100) {
  const s = platformOf(platform);
  if (!s || !s.comment || typeof s.comment.getReplyComment !== 'function') {
    throw new Error('getReplyComment not supported: ' + platform);
  }
  return await unwrapWaitable(s.comment.getReplyComment(songInfo, replyId, page, limit));
}
