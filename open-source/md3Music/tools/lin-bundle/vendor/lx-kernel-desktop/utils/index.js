// lx-adapter shim: utils/index.js
//
// 作用：替代上游同名文件。上游 index.ts 依赖 @common/utils/* 与 window（DOMParser / i18n / lx），
//       此处只实现 musicSdk 实际用到的导出，语义对齐 src/common/utils/common.ts。
// 契约来源（已 read）：
//   src/common/utils/common.ts:12(sizeFormate) / 48(dateFormat) / 62(formatPlayTime)
//   src/common/utils/nodejs.ts:117(toMD5)
//   musicSdk 内在用：formatPlayTime / sizeFormate / decodeName / dateFormat / dateFormat2 / formatPlayCount / toMD5

import crypto from 'node:crypto'

const numFix = (n) => (n < 10 ? '0' + n : String(n))

export const sizeFormate = (size) => {
  if (!size) return '0 B'
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB']
  const number = Math.floor(Math.log(size) / Math.log(1024))
  return (size / Math.pow(1024, Math.floor(number))).toFixed(2) + ' ' + units[number]
}

export const toDateObj = (date) => {
  if (!date) return ''
  switch (typeof date) {
    case 'string':
      if (!date.includes('T')) date = date.split('.')[0].replace(/-/g, '/')
    // falls through
    case 'number':
      date = new Date(date)
    // falls through
    case 'object':
      break
    default:
      return ''
  }
  return date
}

export const dateFormat = (_date, format = 'Y-M-D h:m:s') => {
  const date = toDateObj(_date)
  if (!date) return ''
  return format
    .replace('Y', String(date.getFullYear()))
    .replace('M', numFix(date.getMonth() + 1))
    .replace('D', numFix(date.getDate()))
    .replace('h', numFix(date.getHours()))
    .replace('m', numFix(date.getMinutes()))
    .replace('s', numFix(date.getSeconds()))
}

export const formatPlayTime = (time) => {
  const m = Math.trunc(time / 60)
  const s = Math.trunc(time % 60)
  return m === 0 && s === 0 ? '--/--' : numFix(m) + ':' + numFix(s)
}

export const formatPlayTime2 = (time) => {
  const m = Math.trunc(time / 60)
  const s = Math.trunc(time % 60)
  return numFix(m) + ':' + numFix(s)
}

export const formatPlayCount = (num) => {
  if (num > 100000000) return String(Math.trunc(num / 10000000) / 10) + '亿'
  if (num > 10000) return String(Math.trunc(num / 1000) / 10) + '万'
  return String(num)
}

export const toMD5 = (str) => crypto.createHash('md5').update(str).digest('hex')

// 上游用 DOMParser 解 HTML 实体；此处用最小实体表，覆盖音乐元数据常见情形
const ENTITIES = {
  '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'", '&apos;': "'", '&nbsp;': ' ',
}
export const decodeName = (str = '') => {
  if (!str) return ''
  return String(str).replace(/&[#a-zA-Z0-9]+;/g, (m) => {
    if (ENTITIES[m]) return ENTITIES[m]
    const dec = /^&#(\d+);$/.exec(m)
    if (dec) return String.fromCodePoint(Number(dec[1]))
    const hex = /^&#x([0-9a-fA-F]+);$/.exec(m)
    if (hex) return String.fromCodePoint(parseInt(hex[1], 16))
    return m
  })
}

// 上游依赖 window.i18n；此处退化为固定格式，仅用于展示，不参与业务判断
export const dateFormat2 = (time) => {
  const differ = Math.trunc((Date.now() - time) / 1000)
  if (differ < 60) return differ + '秒前'
  if (differ < 3600) return Math.trunc(differ / 60) + '分钟前'
  if (differ < 86400) return Math.trunc(differ / 3600) + '小时前'
  return dateFormat(time)
}

export const deduplicationList = (list) => {
  const ids = new Set()
  return list.filter((s) => (ids.has(s.id) ? false : (ids.add(s.id), true)))
}
