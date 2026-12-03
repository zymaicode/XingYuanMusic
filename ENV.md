# ENV.md — 本机构建环境实测记录

> 更新：2026-12-02 ｜ 全部为**实测结果**，非推测。

## 1. 工具链版本

| 工具 | 版本 | 路径 | 状态 |
| --- | --- | --- | --- |
| **Flutter** | **3.50.0** (stable) | `E:\dev\flutter\bin` | ✅（**不在系统 PATH**，需手动加） |
| **Dart** | 3.14.0 | 同上 | ✅ |
| **Rust** | cargo 1.100.0 | `C:\Users\ZYM\.cargo\bin` | ✅ |
| **Java** | 21.0.10 LTS | `C:\Program Files\Common Files\Oracle\Java\javapath` | ✅ |
| **adb** | 已装 | `E:\Program Files\Android\SDK\platform-tools` | ✅ |
| **设备** | Redmi M2104K10AC | `obsgwoprk7x8tcvc` | ✅ 已连接 |

### 每次构建前必须设的环境

```powershell
$env:Path = "E:\dev\flutter\bin;" + $env:Path
$env:GRADLE_USER_HOME = "D:\gradle-home"    # 已迁移，见 §4
```

## 2. Android SDK

根目录：**`E:\AndroidSDK`**

| 组件 | 已装 |
| --- | --- |
| platforms | android-34, 35, 36, **37.0** |
| build-tools | 34.0.0, 35.0.0, 36.0.0, 37.0.0 |
| **ndk** | 26.1.10909125, **28.2.13676358** ✅ |
| platform-tools | ✅ |
| cmdline-tools | latest |

## 3. md3Music 构建配置（v6.4.1+56）

| 项 | 要求 | 本机 |
| --- | --- | --- |
| Dart SDK | `^3.12.0` | 3.14.0 ✅ |
| Gradle | 9.3.1（腾讯镜像） | ✅ |
| AGP | 9.1.1 | ✅ |
| compileSdk | 36 | ✅ |
| targetSdk | 35 | ✅ |
| ndkVersion | 28.2.13676358 | ✅ |

### 三个 flavor

| flavor | 说明 |
| --- | --- |
| **lite** | 不含 stem 分离模型（**推荐用于开发**） |
| full | 需要 `stem/mss-model.tflite`（4,902,660 B，未入库） |
| tv | Android TV（applicationId 带 `.tv`） |

## 4. Gradle 缓存已迁移（重要）

| 项 | 值 |
| --- | --- |
| 原位置 | `C:\Users\ZYM\.gradle`（18.84 GB，**C 盘占满**） |
| 新位置 | **`D:\gradle-home`** |
| 环境变量 | `GRADLE_USER_HOME=D:\gradle-home`（用户级，已持久化） |

**原因**：C 盘 300 GB 已用满，构建时报「磁盘空间不足」。

## 5. 内存配置已下调（重要）

`open-source/md3Music/android/gradle.properties`：

```properties
# 上游默认（本机会 OOM）
# org.gradle.jvmargs=-Xmx8G -XX:MaxMetaspaceSize=4G -XX:ReservedCodeCacheSize=512m

# 本机实际
org.gradle.jvmargs=-Xmx3G -XX:MaxMetaspaceSize=1G -XX:ReservedCodeCacheSize=256m
```

**原因**：31.5 GB 物理内存但构建时仅剩 2.3 GB 可用，8G 堆直接 OOM 崩 daemon。

## 6. 构建命令（已验证可用）

```powershell
$env:Path = "E:\dev\flutter\bin;" + $env:Path
$env:GRADLE_USER_HOME = "D:\gradle-home"
cd "E:\vibe coding\XingYuanMusic\open-source\md3Music"

flutter pub get                      # 207 依赖
flutter build apk --debug --flavor lite   # ✅ 成功
```

### 实测结果

| 项 | 结果 |
| --- | --- |
| `flutter pub get` | ✅ 207 个依赖 |
| `flutter build apk --debug --flavor lite` | ✅ **成功，133.1 MB** |
| 产物 | `build/app/outputs/flutter-apk/app-lite-debug.apk` |
| 构建耗时 | 首次约 2 分钟（含依赖下载） |

## 7. 必须创建的文件

`open-source/md3Music/android/local.properties`：

```properties
flutter.sdk=E:\dev\flutter
sdk.dir=E:\AndroidSDK
```

> 原仓库只有 `flutter.sdk`，**缺 `sdk.dir`**。

## 8. 已知问题

| # | 问题 | 状态 |
| --- | --- | --- |
| 1 | Flutter 不在 PATH | 每次手动设 |
| 2 | `sdk.dir` 缺失 | 已补 |
| 3 | Gradle 默认 `-Xmx8G` 会 OOM | 已改 `-Xmx3G` |
| 4 | C 盘曾满（0 GB） | 已清 34 GB 可用 |
| 5 | full flavor 缺 stem 模型 | 用 lite 规避 |
| 6 | 1 个 pub 包 discontinued | 不影响 |
| 7 | KGP 插件警告 | 未来版本问题，当前可用 |
| 8 | shader 多 return 警告 | Windows 编译警告，当前可用 |

## 9. 包名规范（重要：与 ll music 共存）

设备上已有 ll music 的 6 个测试包，**必须用独立包名**避免冲突。

### 已确认的占用包名

| 包名 | 来源 | 版本 |
| --- | --- | --- |
| `com.md3music.md3music` | ll music 原版 | 6.3.0 |
| `com.md3music.rusta` | ll music Rust 测试 | 6.3.0 |
| `com.md3music.janka` | ll music jank 测试 A | 6.3.0 |
| `com.md3music.jankb` | ll music jank 测试 B | 6.3.0 |
| `com.md3music.jankc` | ll music jank 测试 C | 6.3.0 |
| `com.luolinmusic.core.poc` | ll music Rust POC | 0.1.0 |

### XY Music 的包名

**`com.zymaicode.xingyuan`**

### 如何指定（不改代码）

md3Music 的 `applicationId` 支持 Gradle 属性覆盖（`build.gradle.kts:116`）：

```kotlin
applicationId = providers.gradleProperty("md3ApplicationId")
    .getOrElse("com.md3music.md3music")
```

**通过 Flutter 传参**：

```powershell
flutter build apk --debug --flavor lite --android-project-arg=md3ApplicationId=com.zymaicode.xingyuan
```

> ⚠️ **不能用** `-Pmd3ApplicationId=xxx`（Flutter 会误解析为 target 文件）
> ⚠️ `namespace` 和 Kotlin 包路径保持不变，只换 applicationId —— 这是官方设计

### 验证

```powershell
# 确认 APK 的包名
aapt2 dump packagename app-lite-debug.apk
# → com.zymaicode.xingyuan

# 确认设备共存
adb shell pm list packages | Select-String "xingyuan|md3music"
```

## 10. 实机验证结果（2026-12-02 23:16）

| 项 | 结果 |
| --- | --- |
| 安装 | ✅ Success |
| 包名 | `com.zymaicode.xingyuan` |
| ABI | arm64-v8a |
| 版本 | 6.4.1 |
| 启动 | ✅ 正常（无崩溃） |
| 前台 Activity | `com.zymaicode.xingyuan/com.md3music.md3music.MainActivity` |
| 与 ll music 共存 | ✅ **7 个包同时存在** |
| 截图 | 显示 md3Music 原始用户协议页（UI 原样） |

## 11. 应用名覆盖（与 ll music 桌面区分）

### 为什么需要

设备上 ll music 有 6 个包，桌面上图标名字都差不多，**容易点错**。

### 实现方式（改 2 处，最小侵入）

**① `android/app/build.gradle.kts` 的 `defaultConfig`**：

```kotlin
versionName = flutter.versionName
// [XY] 应用名可覆盖（与 ll music 共存时便于桌面辨认）
// 用法: --android-project-arg=xyAppName=星缘音乐
resValue("string", "app_name",
    providers.gradleProperty("xyAppName").getOrElse("MD3Music"))
```

**② `buildFeatures` 开启 resValues**（AGP 默认关闭，不开会报错）：

```kotlin
buildFeatures {
    buildConfig = true
    // [XY] 允许 defaultConfig 用 resValue 覆盖资源（改应用名用）
    resValues = true
}
```

### 构建命令

```powershell
flutter build apk --debug --flavor lite `
  --android-project-arg=md3ApplicationId=com.zymaicode.xingyuan `
  --android-project-arg=xyAppName=星缘音乐
```

### 验证

```powershell
aapt2 dump badging app-lite-debug.apk | Select-String "application-label"
# → application-label:'星缘音乐'
```

### 踩的坑

| 坑 | 现象 | 解法 |
| --- | --- | --- |
| AGP 禁用 resValue | `defaultConfig contains custom resource values, but the feature is disabled` | 开启 `buildFeatures.resValues = true` |
| 锚点匹配失败 | 注释里是全角括号 `（` 不是 `(` | 用 `versionName = flutter.versionName` 做锚点 |

### 不改的东西

| 项 | 状态 |
| --- | --- |
| `strings.xml` 里的 `app_name` | **不动**（保持上游原样） |
| UI 内部文案 | **不动** |
| 图标 | **不动** |

> 只覆盖打包时的资源值，源码目录零改动。
