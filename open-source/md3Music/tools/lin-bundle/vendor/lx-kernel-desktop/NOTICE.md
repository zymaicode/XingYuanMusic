# NOTICE — vendor/lx-kernel-desktop

## 来源
- 项目：lx-music-desktop（落雪音乐桌面版）
- 仓库：https://github.com/lyswhut/lx-music-desktop
- 版本：**v2.12.7**（2026-11-28）
  - 上一版基线：v2.12.6，commit `323e4ba`
  - 本次更新（2026-12-14）只替换了上游 §2.12.7 有改动的 4 个文件：
    `kg/musicSearch.js`、`kg/songList.js`、`wy/songList.js`、`wy/utils/index.js`
- 许可证：Apache-2.0（见同目录 LICENSE）
- 复制路径：`src/renderer/utils/musicSdk/`（88 个文件，**原样复制，未修改任何一行**）

## 适配层做了什么
上游 `musicSdk` 通过相对路径导入宿主环境模块。本项目**不复制、不修改**这些宿主文件，
而是在相同的解析路径上提供满足其导出契约的实现：

| 上游期望 | 本项目提供 | 说明 |
|---|---|---|
| `utils/request.js` | 同名文件（本项目实现） | 基于 Node 原生 fetch，替代上游的 needle 实现；契约一致 |
| `utils/index.ts` | `utils/index.js`（本项目实现） | 只实现 musicSdk 实际用到的导出，语义对齐 `src/common/utils/*` |
| `utils/message.ts` | `utils/message.js`（本项目实现） | 纯字符串常量，内容与上游一致 |
| 裸导入 `@renderer/utils` | `node_modules/@renderer/utils`（存根） | 转出本项目的 index 实现 |
| 裸导入 `@renderer/store` | `node_modules/@renderer/store`（存根） | 提供 apiSource / userApi / proxy 占位 |
| 省略扩展名的相对导入 | `loader.mjs`（Node resolve hook） | 上游由打包器补全；Node ESM 需钩子兜底 |

## 更新方式

上游更新时：直接覆盖 `musicSdk/` 目录即可。

### 实操：按版本增量替换（推荐）

整目录覆盖会带来大量无改动文件的时间戳变动，diff 噪音大。更省事的做法是只取
上游两个 tag 之间有改动的文件：

```powershell
# 1) 查 vX..vY 改了哪些 musicSdk 文件
$cmp = Invoke-RestMethod 'https://api.github.com/repos/lyswhut/lx-music-desktop/compare/v2.12.6...v2.12.7'
$cmp.files | Where-Object { $_.filename -match 'musicSdk/' } | Select-Object filename, additions, deletions

# 2) 逐个下载覆盖到 vendor/lx-kernel-desktop/utils/musicSdk/ 对应路径
# 3) 重新打包（必须）
cd tools/lin-bundle && npm run build
# 4) 校验导出面（必须，历史事故：缺 getLyric 导出 → 歌词全链路死掉）
node testing/rust-migration/verify-lin-bundle.mjs
```
**不存在 patch 清单**——如果上游改动了上述宿主契约，本项目会在**加载期显式报错**，而不是静默降级。

## 已知未实现
- 代理（proxy）：上游经 `tunnel` 实现，当前 shim 留 hook 未接线。
- `bHh` 签名所需的 `process.versions.app`（Electron 专有）在 Node 下走 fallback 版本号。
