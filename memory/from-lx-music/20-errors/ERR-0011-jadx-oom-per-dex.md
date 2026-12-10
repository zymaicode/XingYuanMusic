# ERR-0011 —— 21 dex 的 APK 一次性 jadx 全量跑必 OOM（7g 堆在 75% 处崩）

- 编号：ERR-0011 ｜ 日期：2026-11-11 ｜ 关联：T-067
- 关键词：jadx, OutOfMemoryError, per-dex, netease

## 症状

`jadx --no-res --threads-count 2 -Xmx7g` 跑网易云 9.6.22（20 dex / 17.8 万方法）：
- 进度到 **38,425/50,568（75%）** 时抛 `java.lang.OutOfMemoryError: Java heap space`；
- 已落盘 54,111 java（270.6 MB），但 save 阶段异常退出（exit 1）。

## 根因

jadx 的类缓存与反编译结果常驻堆；单次全量跑 20 个 dex 的规模超过 7g。加到 10g 也未必稳（用户机 31.5 GB，不能无上限）。

## 处理（已验证）

**按 dex 拆分**（71 的既有经验）：

```powershell
7z e <apk> "classes*.dex" -o<dir>
foreach ($d in dex) { jadx --no-res --threads-count 2 -Xmx3g -d out/$($d.BaseName) $d }
```

结果：20 个 dex 全部成功，**70,026 java / 498.6 MB**（比旧树 65,833 多 6.4%），
单 dex 15–22 秒，总计约 **5 分钟**，堆峰值 3g，全程无换页。

## 教训

多 dex APK 不要赌“一次全量”：**per-dex 更快、更稳、可断点续跑**（已有输出目录会 skip）。