# EXP-0004 判断桌面客户端形态：先看 CEF/NTPK，不要默认 Electron

- **编号**：EXP-0004 ｜ **类型**：经验 ｜ **日期**：2026-11-09 ｜ **关联**：RV-74
- **关键词（tags）**：cek, cef, ntpk, asar, weapi, eapi, desktop

## 结论

看到"音乐客户端 + 有 JS"就套 Electron/asar 流程，会白跑半天。**先做形态判定，再选工具链**：

| 观察 | 结论 | 下一步 |
| --- | --- | --- |
| 有 `resources/app.asar` + `electron*.dll` | Electron | `npx @electron/asar extract`，找 `.js.map` |
| 有 `libcef.dll`（100MB+） + `cronet*.dll` + 私有 `*.ntpk/*.pak` | CEF 自研外壳 | 找容器包，按 ZIP 偏移解包；JS 只能拿到压缩 bundle |
| 无 JS、184 个 DLL、Qt/ANGLE | 原生 C++/Qt | 只能伪代码 + 字符串线索 |

网易云 PC 3.1.43 属于第二类：**不是 Electron**，没有 asar，Web UI 装在 `orpheus.ntpk` 里。

## NTPK 容器格式（实测）

```
[36 字节 ASCII hex 头] [64 字节随机块] [标准 ZIP ...]
                                    ^ ZIP 起始偏移 = 100
```

- 文件**未加密**时可直解：`7z x orpheus.ntpk` → 1,345 文件 / 67.8 MB（247 JS / 127 CSS / 5 HTML）
- 皮肤类（`common.skin`/`dark.skin`/`native.ntpk`）= 16 B 头 + 256 B 校验 + ZIP（偏移 272），但 **ZipCrypto 加密**，密码不在包内 → 静态打不开
- 判别方法：先 `7z l` 看 `Type=` 与 `Offset=`；被识别成 `PE` 不代表解不开（安装包也这样，`x` 仍可解）

## weapi/eapi 常量的可复现做法

在 bundle 里搜 **emoji 字符串**（`流泪`/`强`/`爱心`/`女孩`/`惊恐`/`大笑`）——网易云把密钥表用 emoji 当字典键。找到后：AES-128-CBC（IV 硬编码 `0102030405060708`）+ 二次 AES(rand16) + RSA 裸模幂（`RSA_NO_PADDING`，e=0x10001，模数由前 52 项拼接）。

**必须自测**：加密→解密逐字节比对通过，才能写进 FIND（74 号已完成 `roundTripOk=true`）。

## 复发信号

- 上来就 `npx asar extract` 却找不到 asar → 说明形态判错了。
- 只凭 `7z l` 报 PE 就判定"解不开"。
- 把压缩 bundle 当"源码"交付，却不说明"没有 sourcemap、拿不到原始 TS/Vue"。
