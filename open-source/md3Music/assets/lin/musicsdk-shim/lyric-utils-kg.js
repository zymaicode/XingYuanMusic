/**
 * 落雪 lyricUtils/kg 的 WebView 实现（真实解码，已移植）
 *
 * ## 历史（为什么曾经是占位）
 *
 * 上一版这里是空实现，decodeKrc 直接 throw：
 *   "本轮目标是搜索，歌词解码暂不需要真实实现"
 * 结果歌词功能整条链路全废（所有歌都显示「暂无歌词」）。
 *
 * ## 现在
 *
 * 逐行移植自 lx-music-desktop/src/common/utils/lyricUtils/kg.js：
 *   1. base64 解码，切掉前 4 字节（KRC 头）
 *   2. 用 16 字节密钥 XOR
 *   3. zlib inflate 得到明文
 *   4. 解析 [language:] 里的 base64 JSON 取翻译/罗马音
 *   5. 把 [毫秒,dur] 时间戳转成 [mm:ss.mmm]
 *
 * 算法与原版**逐字节等价**；唯一差异是用 atob/TextDecoder 代替 Buffer，
 * 因为 WebView 没有 Node Buffer（虽已 polyfill，但这里用不到，少一层依赖）。
 */
import { inflate } from 'zlib'

// 与原版完全相同的 16 字节密钥
const enc_key = new Uint8Array([
  0x40, 0x47, 0x61, 0x77, 0x5e, 0x32, 0x74, 0x47, 0x51, 0x36, 0x31, 0x2d, 0xce, 0xd2,
  0x6e, 0x69,
])

const encodeNames = {
  '&nbsp;': ' ',
  '&amp;': '&',
  '&lt;': '<',
  '&gt;': '>',
  '&quot;': '"',
  '&apos;': "'",
  '&#039;': "'",
}

const decodeName = (str = '') =>
  str?.replace(
    /(?:&amp;|&lt;|&gt;|&quot;|&apos;|&#039;|&nbsp;)/gm,
    s => encodeNames[s],
  ) ?? ''

function base64ToBytes(str) {
  const bin = atob(str)
  const out = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i)
  return out
}

function bytesToStr(bytes) {
  return new TextDecoder('utf-8').decode(bytes)
}

const headExp = /^.*\[id:\$\w+\]\n/

const parseLyric = str => {
  str = str.replace(/\r/g, '')
  if (headExp.test(str)) str = str.replace(headExp, '')
  const trans = str.match(/\[language:([\w=\\/+]+)\]/)
  let lyric
  let rlyric
  let tlyric
  if (trans) {
    str = str.replace(/\[language:[\w=\\/+]+\]\n/, '')
    const json = JSON.parse(bytesToStr(base64ToBytes(trans[1])))
    for (const item of json.content) {
      switch (item.type) {
        case 0:
          rlyric = item.lyricContent
          break
        case 1:
          tlyric = item.lyricContent
          break
      }
    }
  }
  let i = 0
  let lxlyric = str.replace(/\[((\d+),\d+)\].*/g, str => {
    const result = str.match(/\[((\d+),\d+)\].*/)
    let time = parseInt(result[2])
    const ms = (time % 1000).toString().padStart(3, '0')
    time /= 1000
    const m = parseInt(time / 60)
      .toString()
      .padStart(2, '0')
    time %= 60
    const s = parseInt(time).toString().padStart(2, '0')
    time = m + ':' + s + '.' + ms
    if (rlyric) rlyric[i] = '[' + time + ']' + (rlyric[i]?.join('') ?? '')
    if (tlyric) tlyric[i] = '[' + time + ']' + (tlyric[i]?.join('') ?? '')
    i++
    return str.replace(result[1], time)
  })
  rlyric = rlyric ? rlyric.join('\n') : ''
  tlyric = tlyric ? tlyric.join('\n') : ''
  lxlyric = lxlyric.replace(/<(\d+,\d+),\d+>/g, '<$1>')
  lxlyric = decodeName(lxlyric)
  lyric = lxlyric.replace(/<\d+,\d+>/g, '')
  rlyric = decodeName(rlyric)
  tlyric = decodeName(tlyric)
  return { lyric, tlyric, rlyric, lxlyric }
}

function inflateAsync(bytes) {
  return new Promise((resolve, reject) => {
    inflate(bytes, (err, out) => (err ? reject(err) : resolve(out)))
  })
}

export const decodeKrc = async data => {
  if (!data || !data.length) throw new Error('decodeKrc: 空数据')
  const buf = base64ToBytes(data).subarray(4)
  for (let i = 0, len = buf.length; i < len; i++) {
    buf[i] = buf[i] ^ enc_key[i % 16]
  }
  const out = await inflateAsync(buf)
  const bytes = out instanceof Uint8Array ? out : new Uint8Array(out)
  return parseLyric(bytesToStr(bytes))
}

// tx 的逐字歌词解码（qrc）尚未移植；保留同名导出，避免 import 失败。
export function decodeTlrc() {
  throw new Error('decodeTlrc: QQ 音乐 QRC 解码尚未移植（当前只支持 kg KRC）')
}

export default { decodeKrc, decodeTlrc }
