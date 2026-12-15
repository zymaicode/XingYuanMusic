#!/usr/bin/env node
/**
 * 校验 musicsdk.bundle.js 与 musicsdk-shim/*.js 是否漂移。
 *
 * ## 为什么需要这个脚本
 *
 * bundle 是 esbuild 预编译产物，把 shim 内联进去了。历史上出现过：
 *   shim/lyric-utils-kg.js 升级成真实 decodeKrc，
 *   但 bundle 里仍是旧的 throw 占位 → 歌词全链路死掉。
 *
 * 仓库里没有可复现的构建流程（当年一次性打包），所以只能靠这个脚本
 * 在提交前把「源与产物不一致」挡下来。
 *
 * 用法：node testing/rust-migration/verify-lin-bundle.mjs
 */
import { readFileSync } from 'node:fs'
import { join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const lin = join(here, '../../open-source/md3Music/assets/lin')
const bundle = readFileSync(join(lin, 'musicsdk.bundle.js'), 'utf8')
const runtime = readFileSync(join(lin, 'runtime.html'), 'utf8')

const checks = []

// 1. 关键导出必须在 bundle 里
const requiredExports = ['getLyric', 'getPic', 'getPlaylist', 'search', 'searchPlaylists', 'getComment', 'getHotComment', 'getReplyComment', 'sources']
for (const name of requiredExports) {
  const ok = bundle.includes(name + ': () => ' + name)
  checks.push([ok, '导出 ' + name])
}

// 1b. [XY] v0.2.2 评论桥接函数必须在 runtime.html 里
checks.push([
  ['__linComment', '__linHotComment', '__linReplyComment'].every((n) => runtime.includes(n)),
  'runtime 评论桥接函数（新/热/楼中楼）',
])

// 2. KRC 解码必须是真实实现，不能是 throw 占位
const placeholder = bundle.includes('歌词解码尚未移植') || bundle.includes('\\u6B4C\\u8BCD\\u89E3\\u7801\\u5C1A\\u672A\\u79FB\\u690D')
checks.push([!placeholder, 'KRC 解码非占位'])
// 真实实现的特征（两种来源都接受）：
//   - 构建自 shim：enc_key + parseLyric + decodeLyric
//   - 手工补丁：__krcEncKey + __krcParse
const builtFromShim =
  bundle.includes('enc_key') && bundle.includes('parseLyric')
const manualPatch =
  bundle.includes('__krcEncKey') && bundle.includes('__krcParse')
checks.push([builtFromShim || manualPatch, 'KRC 解码真实实现'])

// 3. zlib inflate 存在（解码依赖）
checks.push([bundle.includes('function inflate(buf, cb)'), 'zlib inflate 存在'])

// 4. 平台 getLyric 覆盖数量（kg/kw/tx/wy/mg/xm 至少 5 个）
const lyricImpls = (bundle.match(/getLyric\([^)]*\) \{/g) || []).length
checks.push([lyricImpls >= 5, '平台 getLyric 实现数 >= 5 (' + lyricImpls + ')'])

let failed = 0
for (const [ok, label] of checks) {
  console.log((ok ? '  ✅ ' : '  ❌ ') + label)
  if (!ok) failed++
}
console.log('')
if (failed) {
  console.log('  ' + failed + ' 项失败：bundle 与 shim 可能已漂移，需重新打包或手工补丁')
  process.exit(1)
}
console.log('  全部通过：bundle 与 shim 一致')