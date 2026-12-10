#!/usr/bin/env node
/**
 * 构建 assets/lin/musicsdk.bundle.js
 *
 * ## 为什么必须有这个脚本
 *
 * bundle 是 esbuild 预编译产物，把内核 musicSdk 与 shim 内联进去。
 * 历史上没有留下构建脚本，导致：
 *   shim/lyric-utils-kg.js 升级成真实 decodeKrc，bundle 里仍是 throw 占位
 *   → 歌词全链路死掉，而且没人发现。
 *
 * 现在把构建过程固化到本脚本：改完 shim 跑一次 `npm run build` 即可。
 *
 * ## 用法
 *
 *   cd open-source/md3Music/tools/lin-bundle
 *   npm install        # 首次
 *   npm run build
 *   node ../../../testing/rust-migration/verify-lin-bundle.mjs   # 校验导出与解码
 */
import * as esbuild from 'esbuild';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { statSync } from 'node:fs';

const here = dirname(fileURLToPath(import.meta.url));
const assetsLin = join(here, '../../assets/lin');
const shimDir = join(assetsLin, 'musicsdk-shim');
const outfile = join(assetsLin, 'musicsdk.bundle.js');

const shim = name => join(shimDir, name);

await esbuild.build({
  entryPoints: [join(here, 'entry.js')],
  bundle: true,
  format: 'iife',
  globalName: '__linMusicSdk',
  platform: 'browser',
  target: ['es2020'],
  outfile,
  charset: 'utf8',
  minify: false,
  logLevel: 'info',
  // 内核是 Node 代码，把这些模块换成 WebView shim，源码一字不改（铁律：不改 vendor）
  alias: {
    'node:zlib': shim('zlib.js'),
    zlib: shim('zlib.js'),
    'node:crypto': shim('crypto.js'),
    crypto: shim('crypto.js'),
    'crypto-js': shim('crypto.js'),
    'node:dns': shim('dns.js'),
    dns: shim('dns.js'),
    '@common/utils/lyricUtils/kg': shim('lyric-utils-kg.js'),
    // 内核里还有三个 @renderer/* 导入（Electron 侧联调用的），WebView 下必须给出占位，
    // 否则 esbuild 直接报 Could not resolve。
    '@renderer/store': join(here, 'shims/renderer-store.js'),
    '@renderer/utils': join(here, 'shims/renderer-utils.js'),
    '@renderer/utils/musicSdk/kg/vendors/infSign.min': join(
      here,
      'vendor/lx-kernel-desktop/utils/musicSdk/kg/vendors/infSign.min.js',
    ),
  },
  inject: [join(here, 'shims/process-shim.js')],
  define: {
    'process.env.NODE_ENV': '"production"',
  },
});

const kb = (statSync(outfile).size / 1024).toFixed(1);
console.log('');
console.log('  ✅ 已生成 ' + outfile);
console.log('     大小 ' + kb + 'KB');
console.log('');
console.log('  下一步：node testing/rust-migration/verify-lin-bundle.mjs');
