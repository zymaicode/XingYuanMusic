# TASK-0004 五个真实样本的并行逆向（APK ×3 + PC ×2）

- **编号**：TASK-0004 ｜ **类型**：任务点 ｜ **日期**：2026-11-09 ｜ **状态**：DOING
- **关键词（tags）**：samples, apk, nsis, jadx, 7zip, parallel
- **关联**：ARD T-042…T-046 / DEC-0009 / FIND-SAMPLES

## 样本与识别结果

| 子区 | 原始文件 | 识别 | 体积 | SHA256（前 16） |
| --- | --- | --- | --- | --- |
| 71-android-qqmusic | base(1).apk | QQ音乐 20.9.8.8 / com.tencent.qqmusic | 196.1 MB | C18A9515A429EAA5 |
| 72-android-netease | base(2).apk | 网易云 9.6.22 / com.netease.cloudmusic | 169.5 MB | 4904F487F925D61A |
| 73-android-kugou | base(3).apk | 酷狗概念版 2.5.5 / com.kugou.android.lite | 58.1 MB | 2869CCD54E95C61B |
| 74-windows-netease | NeteaseCloudMusic…64.exe | 网易云 PC 3.1.43 / NSIS | 159.3 MB | F8CE38219E97BAB9 |
| 75-windows-qqmusic | QQMusic_Setup_2281.exe | QQ音乐 PC build 2281 / 自解压 | 106.8 MB | 0CAE5B8AEEEB60BB |

## 做法

1. 样本改名去括号（避免命令行转义坑），复制进 `90-quarantine/samples/<子区>/`，回读 SHA256 校验一致，登记 `SAMPLES.json`。
2. 一样本一子区（`reverse/71…75`），各自 README / cards / evidence。
3. 队员并行：71/72/73（APK，apktool + jadx）、74（CEF + ntpk）；75 由 Lead 亲自做（队伍 8 人上限）。
4. 所有重活用后台 job，产物只落隔离区。

## 遇到的坑

1. **没有 7z**：NSIS 安装包解不开。`winget install 7zip.7zip` 第一次报"需要 --source"，加 `--source winget` 后成功（26.06）。装完登记进工具台账，`re-doctor` 增加检查项。
2. **`7z l` 把安装包识别成 PE**（只列出 PE 节），但 `7z x` 仍能解出全部 payload —— 只信 `l` 会误判"解不了"。
3. **`.ntpk` 不是私有格式**：头部 100 字节自定义，之后就是标准 ZIP；7-Zip 自动识别 `Type=zip, Offset=100`。
4. 队伍成员上限 8（Lead + 7），5 个样本 + 4 个旧队员时只能派 4 个新队员 → 第 5 个样本由 Lead 兜底。

## 内存事故（2026-11-09 22:43）

并行反编译把机器打爆：可用内存 0.4 GB，pagefile 峰值 16.4 GB。罪魁是 **71 的 jadx 进程（默认 `-XX:MaxRAMPercentage=70`，Private 23.7 GB）**。处置：Stop-Process 杀掉该进程与包装进程 → 可用内存 1.0 → 11.4 GB，pagefile 9.5 → 5.2 GB；72 的 jadx 已带 `-Xmx5g` 继续跑。修法见 `memory/20-errors/ERR-0007`，并已写进 `re-run.ps1` 的 jadx 分支。

## 结论

- "源码"要分档说：C++ 只能伪代码、Java 可反编译、Electron/CEF 的 JS 可拿到压缩产物。见 `FIND-SAMPLES`。
- 样本管理三件套（改名、SHA256、隔离目录）必须一次做对，否则结论不可复现。
