# ERR-0001 — Gradle daemon OOM：默认 -Xmx8G 在 31GB 机器上崩

- 日期：2026-12-02 ｜ 关键词：gradle, OOM, JVM crash, 内存配置, Flutter 构建

## 现象

`flutter build apk --debug` 失败：

```
Gradle build daemon disappeared unexpectedly (it may have been killed or may have crashed)
JVM crash log found: android/hs_err_pid38344.log
```

## 根因

JVM crash 日志第一行就说清了：

```
There is insufficient memory for the Java Runtime Environment to continue.
Native memory allocation (mmap) failed to map 549453824 bytes for G1 virtual space
Out of Memory Error (os_windows.cpp:3604)
```

对照环境：

| 项 | 值 |
| --- | --- |
| 本机物理内存 | 31.5 GB |
| 构建时**可用**内存 | **2.3 GB** |
| md3Music 默认 `org.gradle.jvmargs` | **`-Xmx8G -XX:MaxMetaspaceSize=4G`** |

**要 8G 堆，只剩 2.3G 可用 → 直接崩。**

## 关键认知：默认值不等于适用于你的机器

md3Music 上游配 `-Xmx8G` 是因为它有 CI 或大内存机器。
我照搬了，结果崩。**这不是项目缺陷，是我没核对环境。**

## 解法

`android/gradle.properties`：

```properties
# 原（上游默认）
org.gradle.jvmargs=-Xmx8G -XX:MaxMetaspaceSize=4G -XX:ReservedCodeCacheSize=512m

# 改
org.gradle.jvmargs=-Xmx3G -XX:MaxMetaspaceSize=1G -XX:ReservedCodeCacheSize=256m
```

配套动作：

```powershell
# 1. 停旧 daemon（否则新配置不生效）
cd android
.\gradlew.bat --stop

# 2. 杀掉残留 java 进程（实测有一个占 1465 MB 的）
Get-Process java | Where-Object { $_.WorkingSet64 -gt 500MB } | ForEach-Object { $_.Kill() }

# 3. 确认可用内存
(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
```

改完可用内存从 **2.3 GB → 5.9 GB**。

## 教训

### 1. 构建前先看可用内存
不是看总内存。31 GB 的总量，可用可能只有 2 GB。

### 2. 照搬别人的构建配置前，先核对本机
`-Xmx8G` 这种值是从别人机器上来的。

### 3. Gradle daemon 会跨次存活
改了配置不 stop daemon，新配置不生效。

### 4. 报错信息在当地日志里
Gradle 只说 "daemon disappeared"，真正原因在 `hs_err_pid*.log` 第一行。

## 落地

| 项 | 值 |
| --- | --- |
| 修改文件 | `open-source/md3Music/android/gradle.properties` |
| 新配置 | `-Xmx3G -XX:MaxMetaspaceSize=1G` |
| 记录位置 | `ENV.md` §6 已知问题 |
