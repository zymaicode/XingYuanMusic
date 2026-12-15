// lx-adapter shim: utils/request.js
//
// 作用：替代上游 lx-music-desktop 的同名文件（我们不复制上游实现），
//       保持其导出契约不变，从而让 vendor 的 musicSdk 源码零改动运行。
// 契约来源（已 read）：open-source/lx-music-desktop/src/renderer/utils/request.js:108/133/149/177/207/238/311
// 差异说明：上游基于 needle；此实现基于 Node 原生 fetch（undici）。
//           代理能力暂未实现（留 hook）；bHh 签名需要的 process.versions.app 走 fallback。

import { deflateRaw } from 'node:zlib'
import { requestMsg } from './message.js'
import { bHh } from './musicSdk/options.js'

const defaultHeaders = {
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36',
}

// Electron 才有 process.versions.app；Node 下走 fallback（不得因此崩溃）
const APP_VERSION = (process.versions && process.versions.app) || '2.12.6'

const handleDeflateRaw = (data) =>
  new Promise((resolve, reject) => {
    deflateRaw(data, (err, buf) => (err ? reject(err) : resolve(buf)))
  })

const regx = /(?:\d\w)+/g

async function buildHeaders(url, headers) {
  const out = Object.assign({}, headers)
  if (out[bHh]) {
    const path = url.replace(/^https?:\/\/[\w.:]+\//, '/')
    let s = Buffer.from(bHh, 'hex').toString()
    s = s.replace(s.substr(-1), '')
    s = Buffer.from(s, 'base64').toString()
    const v = APP_VERSION.split('-')[0].split('.').map((n) => (n.length < 3 ? n.padStart(3, '0') : n)).join('')
    const v2 = APP_VERSION.split('-')[1] || ''
    const payload = Buffer.from(
      JSON.stringify(String(path + v).match(regx), null, 1).concat(v)
    ).toString('base64')
    const sig = await handleDeflateRaw(Buffer.from(payload))
    out[s] = sig.toString('hex') + '&' + parseInt(v, 10) + v2
    delete out[bHh]
  }
  return Object.assign({}, defaultHeaders, out)
}

function normalizeError(err) {
  if (!err) return new Error('unknown error')
  if (err.name === 'AbortError') {
    const e = new Error(requestMsg.cancelRequest)
    e.code = 'ECANCELED'
    return e
  }
  if (err.name === 'TimeoutError' || (err.cause && err.cause.code === 'UND_ERR_CONNECT_TIMEOUT')) {
    const e = new Error(requestMsg.timeout)
    e.code = 'ETIMEDOUT'
    return e
  }
  const code = (err.cause && err.cause.code) || err.code
  if (code === 'ENOTFOUND' || code === 'EAI_AGAIN') {
    const e = new Error(requestMsg.notConnectNetwork)
    e.code = 'ENOTFOUND'
    return e
  }
  if (code) err.code = code
  return err
}

async function fetchData(url, method, opts, callback) {
  const { headers = {}, format = 'json', timeout = 15000, signal, body, form, qs, ...rest } = opts
  const h = await buildHeaders(url, headers)
  let reqUrl = url
  if (qs && typeof qs === 'object') {
    const sp = new URLSearchParams()
    Object.keys(qs).forEach((k) => { if (qs[k] != null) sp.append(k, String(qs[k])) })
    const s = sp.toString()
    if (s) reqUrl += (reqUrl.includes('?') ? '&' : '?') + s
  }
  const init = { method: String(method || 'get').toUpperCase(), headers: h, redirect: 'follow' }
  // [XY] v0.2.2：上游 needle 的 options.form 会以 x-www-form-urlencoded 发送；
  // 本 shim 之前只处理 body，导致 tx 评论等 POST 表单接口必然失败。
  if (form != null) {
    let formBody = ''
    if (typeof form === 'string') {
      formBody = form
    } else if (form instanceof URLSearchParams) {
      formBody = form.toString()
    } else if (typeof form === 'object') {
      const sp = new URLSearchParams()
      Object.keys(form).forEach((k) => { if (form[k] != null) sp.append(k, String(form[k])) })
      formBody = sp.toString()
    }
    init.body = formBody
    if (!Object.keys(h).some((k) => k.toLowerCase() === 'content-type')) {
      h['content-type'] = 'application/x-www-form-urlencoded'
    }
  } else if (body != null) {
    init.body = typeof body === 'string' ? body : JSON.stringify(body)
  }
  // 超时与外部取消合并
  const signals = []
  if (signal) signals.push(signal)
  if (timeout > 0) signals.push(AbortSignal.timeout(timeout))
  if (signals.length) init.signal = signals.length === 1 ? signals[0] : AbortSignal.any(signals)
  try {
    const res = await fetch(reqUrl, init)
    const raw = Buffer.from(await res.arrayBuffer())
    const text = raw.toString('utf8')
    let parsed = text
    if (format === 'json') {
      try { parsed = JSON.parse(text) } catch (_) { /* 保持原文 */ }
    }
    const resp = {
      statusCode: res.status,
      headers: Object.fromEntries(res.headers.entries()),
      body: parsed,
      raw,
    }
    callback(null, resp, parsed)
  } catch (err) {
    callback(normalizeError(err), null, null)
  }
}

export const httpFetch = (url, options = { method: 'get' }) => {
  const controller = new AbortController()
  const obj = {
    isCancelled: false,
    requestObj: null,
    cancelFn: null,
    promise: null,
    cancelHttp: () => {
      if (obj.isCancelled) return
      obj.isCancelled = true
      controller.abort()
      if (obj.cancelFn) {
        obj.cancelFn(new Error(requestMsg.cancelRequest))
        obj.cancelFn = null
      }
    },
  }
  obj.promise = new Promise((resolve, reject) => {
    obj.cancelFn = reject
    fetchData(url, options.method || 'get', Object.assign({}, options, { signal: controller.signal }), (err, resp) => {
      obj.cancelFn = null
      if (err) return reject(err)
      resolve(resp)
    })
  }).catch((err) => {
    if (err && err.message === 'socket hang up') throw new Error(requestMsg.unachievable)
    throw err
  })
  return obj
}

export const cancelHttp = (requestObj) => {
  if (!requestObj) return
  if (!requestObj.abort) return
  requestObj.abort()
}

export const http = (url, options, cb) => {
  if (typeof options === 'function') { cb = options; options = {} }
  if (options.method == null) options.method = 'get'
  fetchData(url, options.method, options, cb)
  return { abort: () => {} }
}

export const httpGet = (url, options, callback) => {
  if (typeof options === 'function') { callback = options; options = {} }
  fetchData(url, 'get', options, callback)
  return { abort: () => {} }
}

export const httpPost = (url, data, options, callback) => {
  if (typeof options === 'function') { callback = options; options = {} }
  const opts = Object.assign({}, options, { body: data })
  fetchData(url, 'post', opts, callback)
  return { abort: () => {} }
}

export const http_jsonp = (url, options, callback) => {
  if (typeof options === 'function') { callback = options; options = {} }
  const jsonpCallback = 'jsonpCallback'
  let u = url.indexOf('?') < 0 ? url + '?' : url
  u += '&' + String(options.jsonpCallback) + '=' + jsonpCallback
  fetchData(u, 'get', options, (err, resp, body) => {
    if (!err) {
      try {
        body = JSON.parse(String(body).replace(new RegExp('^' + jsonpCallback + '\\(({.*})\\)$'), '$1'))
      } catch (_) { /* 保持原文 */ }
    }
    callback(err, resp, body)
  })
  return { abort: () => {} }
}

export const checkUrl = (url, options = {}) =>
  new Promise((resolve, reject) => {
    fetchData(url, 'head', options, (err, resp) => {
      if (err) return reject(err)
      if (resp.statusCode === 200) return resolve()
      reject(new Error(resp.statusCode))
    })
  })
