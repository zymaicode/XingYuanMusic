# DEC-0013 —— 设置持久化与壳级 token 应用

- 日期：2026-11-12 ｜ 来源：T-179 ｜ 状态：已采纳 ｜ 关键词：设置, 持久化, mergeTokens, 原子写

## 决策

### 1. 落盘格式：`{ version, values }` 单文件，固定路径

```
%APPDATA%/luolin/settings.json
{ "version": "1.0.0", "values": { "appearance.theme": "light", ... } }
```

**为什么文件里要存 `version`**：迁移需要知道「旧值是按哪一版 schema 写的」。
只存 values 无法区分「用户故意选默认值」与「该键当时还不存在」。
版本号让 `migrateSettings(schema, values, fromVersion)` 的第三参有真实来源。

**为什么是单文件而不是分文件/数据库**：设置项总量在两位数、结构扁平、读写频率低。
单文件 + 原子替换已足够，且出问题时用户能直接打开看、手工改。

### 2. 写入必须原子：`.tmp` + rename

```
mkdir(rootDir)  →  write(settings.json.tmp)  →  rename(.tmp → settings.json)
```

直接覆写原文件的风险：写到一半崩溃/断电 → 留下半截 JSON → 下次启动整份设置丢失。
rename 在同一分区上是原子操作，最坏情况只留下一个 `.tmp`（可被识别并忽略）。

**副作用（已接受）**：`.tmp` 残留不会被自动清理。理由：清理逻辑本身也可能崩，
而残留文件对功能零影响（读路径只认 `settings.json`）。

### 3. 读失败不覆盖磁盘

三种失败（文件损坏 / 结构非法 / 值校验失败）的处理：

| 情况 | 内存结果 | 磁盘动作 |
| --- | --- | --- |
| 文件不存在 | 默认值 | **不写**（首次启动不产生垃圾） |
| JSON 解析失败 | 默认值 | **不覆盖**（用户可手工抢救原文件） |
| 值校验失败 | 迁移回落默认 | 版本变了才写；版本没变不写 |
| 版本升高 | 迁移结果 | **写**（否则每次启动都要重迁） |

**「不覆盖坏文件」是刻意的**：自动修复会毁掉唯一的现场证据，
而用户手工改一个字符就能救回来。工具不该替用户做这个决定。

### 4. 壳级应用走 mergeTokens，不允许新增键

`applyShellSettings(settings, tokens) → { cssVars, bodyAttrs }`

- `appearance.theme` → `body[data-theme]` + `resolveTokens(theme)`
- `appearance.fontScale` → `--font-scale`（壳级派生变量，不占 token 命名空间）
- `appearance.reduceMotion` → `body[data-reduce-motion]` **且** `motion.* = 0` 经 mergeTokens

**关键点：reduceMotion 必须落在 token 层，不能只加 body 属性。**
子组件里直接读 `var(--motion-switch)` 的过渡不会因为 body 上多了个属性就停下。
只有把 token 本身归零，所有消费方才会一致地停下。

**为什么必须走 mergeTokens 而不是拼一个覆盖表**：mergeTokens 对未知键抛
`E_UNKNOWN_TOKEN`。这条防线保证「包/壳不能凭空造 token 键」。
如果这里手拼 `{ motion: { switch: 0, brandNew: 0 } }` 就能绕过防线——
所以覆盖表只允许写 L1 里已有的键（`switch`/`fade`/`instant` 都在）。

### 5. 部分写入语义：只覆盖显式键

`write(values)` 只合并**调用方真正传入的键**，未传入的保持当前值。

**这条是踩坑后补的**（见下方「反例」），写进 DEC 是因为它属于**契约语义**，
不是实现细节：调用方需要知道「我传一个键会不会把别的键打回默认」。

## 反例（真实踩到的）

第一版写：

```js
const merged = Object.assign({}, current, validateSettings(schema, values).normalized)
```

`validateSettings` 对**缺省项一律补默认**，于是 `normalized` 里带着全部键的默认值。
结果是：用户改了 `reduceMotion`，之前存的 `theme: 'light'` 被打回 `dark`。

现象很隐蔽：**单个设置改动能成功，连续改两次就丢前一次**。
在真机「重启验证」里表现为——写入 `theme=light` → 重启读到 `light` ✓ →
交互改 `reduceMotion` → 再读，`theme` 变回 `dark`。

修法：先按显式键合并到 current，再对合并结果整体校验。
用例 `TC-INT-SETSTORE-08b` 钉住这条。

## 后果

- 设置项只能引用 L1 已有 token 键；新增视觉参数需先改 `main/contracts/tokens.json`；
- 落盘路径固定为 `%APPDATA%/luolin/settings.json`，不接受外部传入文件名
  （路径安全第一道防线：文件名是常量，rootDir 拒绝 `..` 段）；
- 迁移是「读时惰性」的，不在启动阶段批量扫；文件损坏时用户需手工处理。
