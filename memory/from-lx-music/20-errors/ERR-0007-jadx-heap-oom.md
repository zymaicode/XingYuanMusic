# ERR-0007 jadx 默认按 70% 机器内存预留堆，多任务并发直接把系统打爆

- **编号**：ERR-0007 ｜ **类型**：错误点 ｜ **日期**：2026-11-09 ｜ **关联**：TASK-0004 / T-042 / T-044
- **关键词（tags）**：oom, jadx, java, memory, parallel, MaxRAMPercentage

## 症状

同时逆向 3 个 APK 时，机器（31.5 GB RAM）内存耗尽：

| 指标 | 实测 |
| --- | --- |
| 可用内存 | 0.4–1.0 GB（占用 98.6%） |
| 提交量 | 56 / 66.6 GB |
| 页面文件 | 分配 35.1 GB，已用 9.5 GB，峰值 16.4 GB |
| Memory Compression | 4.1 GB（压力症状） |
| 罪魁进程 | java pid 46716，**Private 23.7 GB** / RSS 8.1 GB |

系统开始疯狂换页，交互卡顿，用户侧体感就是"内存爆了"。

## 根因

`jadx.bat` 的默认 JVM 参数包含 `-XX:MaxRAMPercentage=70.0`（不是固定 `-Xmx`）：

```
java -XX:MaxRAMPercentage=70.0 -XX:ParallelGCThreads=3 ... jadx.cli.JadxCLI <apk>
```

在 31.5 GB 机器上 = 允许堆长到 **~22 GB**。于是：

- 单跑一个大 APK（196 MB，70k+ 类）就能吃满；
- 三个队员并行 = 三份 22 GB 的"许可证"，Windows 只能靠页面文件硬撑；
- 一旦 OOM，表现不是进程崩，而是**整机换页**（更糟）。

酷狗那次也是同一根因（首跑 103 s 时 `mmap failed 1811939328 B`，errno 1455），二跑加 `-Xmx5g -XX:+UseSerialGC` 后 160 s 全量成功。

## 处理方法

1. **强制上限**（唯一可靠的修法）：
   ```powershell
   $env:JAVA_OPTS = '-Xmx5g -XX:+UseSerialGC'
   ```
   已写进 `reverse/00-toolbox/re-run.ps1` 的 jadx 分支（未设置时自动兜底）。
2. **降内存的开关**：`jadx --no-res`（只出 Java，不解析资源；资源交给 apktool）+ `--threads-count 2`。
3. **并行度**：同一时刻只跑一个重型 jadx；需要并行就按 dex 拆分，而不是多进程堆叠。
4. **监控**：开跑前后看 `FreePhysicalMemory` 与 `Win32_PageFileUsage`；pagefile 峰值 >10 GB 就是危险信号。

## 复发信号

- 看到 `-XX:MaxRAMPercentage=70` 出现在进程命令行里（说明没被我们的封装置换）。
- 系统变卡但 CPU 不高、磁盘狂转 → 换页，不是计算。
- `hs_err_pid*.log` 出现在仓库根目录（JVM 崩溃时默认落在 CWD）。

## 教训

**"内存泄露"的第一嫌疑不是代码，而是别人工具的默认值。** 排查顺序应该是：先看进程私有内存与命令行参数 → 再看页面文件 → 最后才怀疑自己的循环/缓存。
