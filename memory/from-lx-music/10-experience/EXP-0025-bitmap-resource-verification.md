# EXP-0025 —— 位图资源要先看清楚再接入：两个险些选错的坑

- 日期：2026-11-13 ｜ 关键词：webp, 图标提取, 目视确认, 资源误选

## 背景

QQ 音乐包的 tab 栏此前用纯色方块占位。本轮接入真实图标，
过程中遇到两个「看起来对、实际不对」的资源，都靠**目视确认**才发现。

## 坑 1：VP8X 不等于 VP8L

`tab_home_selected.webp` 只有 362 字节，文件头：

```
52 49 46 46 | 62 01 00 00 | 57 45 42 50 | 56 50 38 58
R  I  F  F |   size      | W  E  B  P | V  P  8  X   ← 注意是 VP8X（扩展格式）
```

**VP8X** 是 WebP 的扩展容器（可容纳 alpha、动画、ICC），不是简单的有损 VP8 或有损 **VP8L**。
很多「轻量 webp 解码器」只处理 VP8/VP8L，遇到 VP8X 直接失败。

实测：Node 端无内置解码；本机无 magick / ffmpeg / dwebp；
**Pillow 12.3.0 的 webp 支持可用**（`features.check('webp') == True`）。

## 坑 2：`skin_tab_1..5_normal` 看起来像答案

搜「tab 图标」时这批文件很诱人：

```
skin_tab_1_normal.webp  90x90
skin_tab_2_normal.webp  90x90
skin_tab_3_normal.webp  90x90
skin_tab_4_normal.webp  90x90
skin_tab_5_normal.webp  90x90
```

**5 个文件、都是 90×90、名字带 tab** —— 太像「5 个 tab 的图标」了。

我把它们和真正的 `tab_*` 拼成对照图，铺到白底上目视：

| 组 | 形状 |
| --- | --- |
| `skin_tab_1..5` | 音符 / 电台 / 播放方块 / 气泡 / 人形 |
| `tab_home` / `tab_live` / `tab_new_radar_search` / `tab_mine` | 房子 / 播放方块 / 放大镜 / 人形 |

**两套的语义不同**：`skin_tab_*` 是另一种皮肤风格的整套图标，与当前 5 个 tab
不是一一对应（第 2 个是「电台」，而 tab 2 是「视频」）。

**若按名字数量对上就接入，会得到 5 个错图标，而且「看起来是图标」所以不会有人质疑。**

## 坑 3：「发现」tab 确实没有图标

`discovery_bubble_tab_icon.webp` 名字最像，但尺寸 **170×72**——
它不是 tab 图标（tab 图标统一 90×90），而是某个横幅类图形。

**处置：不猜、不留白块。** 在 desc 里把它标为 `demo` 档（证据 = `**未取得**`），
css 用虚线框占位，并在用例里**显式登记「未覆盖的只能是 discovery」**：

```js
assert.deepEqual(uncovered, ['discovery'],
  '未提供图标的 tab 必须恰好是已知的 discovery')
```

这样一旦将来发现图标被接入、或别的 tab 掉了图标，用例立刻报错。

## 规则

### 1. 位图资源必须目视确认，不能靠文件名推断

文件名是**意图**，像素才是**事实**。二者不一致时以像素为准。

### 2. 尺寸是第一道筛子

tab 图标统一 90×90（= 29dp × 3 @xxhdpi）。170×72 的东西在这个语境下必然不是 tab 图标。
**先按尺寸过滤，再看内容**，比逐个看名字快得多。

### 3. 未取得的资源要显式登记为缺口，不要用占位图冒充

占位图 + 明确标注（demo 档、虚线框、用例登记）= 诚实。
占位图 + 不说明 = 后来者会以为已经做完了。

### 4. 接入资源后立刻做破坏测试

本轮对图标用例注入两个错：

```
破坏 1：挪走 home-selected.png
  → FAIL: 这些图标文件不存在（css 引用落空）：icons/home-selected.png

破坏 2：把 home-normal.png 改成 58×40
  → FAIL: home-normal.png 必须是正方形（w=58 h=40）
```

## 与既有经验的关联

| 条目 | 关系 |
| --- | --- |
| EXP-0021 | 文案反查要靠运行期取值 + 兜底两层 —— 同族：**表面证据 ≠ 事实** |
| ERR-0016 | 子串匹配假通过 —— 同族：**看起来对 ≠ 对** |
| EXP-0024 | 色值三方比对 —— 同族：**肉眼看不出 ≠ 没错** |
| PROTO-001 | 无参照验证 —— 图标这一层有参照（原图），可严格比对 |

## 落地

| 交付物 | 路径 |
| --- | --- |
| 图标（4 tab × 2 态） | `main/pkgs/qqmusic/icons/*.png`（8 个，58px，1~2KB/张） |
| 上游原图 | `reverse/90-quarantine/71-android-qqmusic/apktool/res/drawable-xxhdpi/tab_*.webp` |
| 用例 | `tests/50-e2e/qqmusic-package.e2e.test.mjs` 0010-0012 |
| 证据档位 | 「发现」图标标 `demo`，其余 `source`；整体 demo 占比 4% |
