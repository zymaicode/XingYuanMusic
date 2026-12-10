# XY Music（星缘音乐）

> 以**落雪音源**为内核、**md3Music** 为外壳的 Android 音乐播放器。
> 自研**音源治理层**（Dart + Rust 双跑），让多源聚合对用户无感 ——
> 用起来跟原来的播放器一样，但**曲库更广、播放更快、成功率更高**。
>
> **当前版本 v0.1.0**（2026-12-10 发布）｜ [下载](https://github.com/zymaicode/XingYuanMusic/releases/latest)

---

## 定位

### 能力分层（核心认知）

落雪提供的是**音源能力**，不是**平台业务数据**。这条边界决定哪些能换。

| 层 | 内容 | 来源 |
| --- | --- | --- |
| **音源能力** | 搜索、取播放地址、歌词、封面 | **落雪** |
| **平台业务数据** | 发现页、榜单、热搜、歌手/专辑详情、歌单、评论、账号 | **酷狗** |

### 架构

```
外壳层    md3Music Flutter UI（零改动）
  ↓
桥接层    XySearchBridge / XyPlaybackBridge / XyLyricBridge
  ↓
治理层    健康度矩阵 / 候选池 / 调度器（Dart）
  ↓ dart:ffi
          libxy_governance.so（Rust，7 单元，47 测试）
  ↓
内核层    落雪 musicSdk + user_api 沙箱（WebView，零改动）
  ↓
业务层    KugouProvider + kugou_api（保留）
```

---

## 已实现能力

| 能力 | 状态 | 实测 |
| --- | --- | --- |
| 搜索 | ✅ | 5 源 × 5 平台，19 组 → 32 条去重 |
| 播放取址 | ✅ | 并发抢答，59~95ms 命中 |
| 歌词 | ✅ | 4 处调用点，69 行 10343 字符 |
| 音质降级 | ✅ | flac24bit → flac → 320k → 128k |
| 健康度持久化 | ✅ | 重启后 ok:8 → 20 累积 |
| 冷却熔断 | ✅ | 3 次超时 / 10 分钟 + 自愈 |
| Rust 治理层 | ✅ | 4 ABI，设备确认加载 v0.1.0 |

## 明确不接入（落雪无此能力）

| 功能 | 原因 |
| --- | --- |
| 榜单 | bundle 未暴露 `getLeaderboard` |
| 歌单解析 | ID 体系不兼容（酷狗 listid vs 落雪平台 ID） |
| 发现页/推荐/热搜 | 平台运营数据，落雪无统一接口 |
| 伴奏（KTV） | 酷狗独占资源 |

---

## 文档

| 文档 | 内容 |
| --- | --- |
| [CLAUDE.md](CLAUDE.md) | 项目总纲：定位、分区、铁律 |
| [AGENT.md](AGENT.md) | 协作规范 |
| [PRD.md](PRD.md) | 产品需求 v0.3.0（对齐已发布 v0.1.0） |
| [TRD.md](TRD.md) | 技术需求 v0.3.0（对齐已发布 v0.1.0） |
| [ARD.md](ARD.md) | 进度：里程碑 M0~M39、任务板 T-001~T-101 |
| [ENV.md](ENV.md) | 环境与构建 |

### 验证报告

| 报告 | 内容 |
| --- | --- |
| [SYSTEM-VERIFICATION-REPORT.md](testing/rust-migration/SYSTEM-VERIFICATION-REPORT.md) | 系统化验证，发现 2 个真实 bug |
| [VERIFICATION-COMPLETION.md](testing/rust-migration/VERIFICATION-COMPLETION.md) | 补完验证（歌单/车机） |
| [ANDROID-FFI-REPORT.md](testing/rust-migration/ANDROID-FFI-REPORT.md) | 交叉编译 + strip 陷阱 |
| [DECISIONS.md](testing/rust-migration/DECISIONS.md) | Rust 迁移 ADR-001~007 |

---

## 快速开始

```powershell
# 环境（Windows）
$env:Path = "<FLUTTER_HOME>in;" + $env:Path
$env:GRADLE_USER_HOME = "D:\gradle-home"

# 构建
cd open-source/md3Music
flutter build apk --debug --flavor lite `
  --android-project-arg=md3ApplicationId=com.zymaicode.xingyuan `
  --android-project-arg=xyAppName=星缘音乐
```

### Rust 治理层（可选）

```powershell
cd testing/rust-migration/rust
$env:ANDROID_NDK_HOME = "E:\AndroidSDK\ndk\28.2.13676358"
cargo ndk -t arm64-v8a build --release
# 必须用 --strip-debug，不能用 --strip-unneeded（会剥离导出符号）
llvm-strip --strip-debug target/aarch64-linux-android/release/libxy_governance.so
```

**kill switch**：Rust 采用**运行时加载**——删掉 `jniLibs/<abi>/libxy_governance.so` 后重建即回落 Dart 实现（`load()` 返回 null）。早期文档写的 `--dart-define=XY_RUST_GOV` 在代码中并不存在。

---

## 目录

| 目录 | 内容 |
| --- | --- |
| `open-source/md3Music/` | Android 外壳（含我们的接入） |
| `open-source/lx-music-mobile/` | 落雪内核参考 |
| `testing/rust-migration/` | Rust 治理层 + ADR + 验证报告 |
| `memory/` | 踩坑记录 |
