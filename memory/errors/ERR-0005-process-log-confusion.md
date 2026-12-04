# ERR-0005 — 新旧进程日志混淆导致误判「代码有残留」

- **发现时间**：2026-12-04（M11 排查 LinBoot）
- **影响**：浪费时间排查不存在的代码
- **严重度**：低（但很典型）

---

## 现象

日志里持续出现 `[LinBoot] 探活 builtin:fish/kg => OK`。

看起来像 ll music 残留逻辑在拖慢启动。于是开始排查：

1. 搜 `lib/**/*.dart` 里的 `LinBoot` → **0 处**
2. 搜整个项目（排除 build） → **0 处**
3. 但还是有日志！

---

## 根因

`adb install -r` 后，**旧进程没有立即退出**，继续往 logcat 写日志。

```
旧进程 4026  →  LinBoot 日志（旧代码）
新进程 4299  →  无 LinBoot       （新代码）
```

`adb logcat` 不加 `--pid` 过滤时，两个进程的日志混在一起。

---

## 诊断方法

```powershell
# 1. 先确认有几个进程
adb shell pidof com.example.app
adb shell \"ps -A | grep <pkg>\"

# 2. 按 PID 过滤日志
adb logcat -d --pid=<PID>

# 3. 彻底清理
adb shell am force-stop <pkg>
adb shell pkill -f <pkg>
```

---

## 验证

彻底清理后重启，PID 6148：

```
[XyBridge] 共装载 5 个源
[XyGov] Rust 治理层已加载 v0.1.0
候选 19 个，按健康度排序:
```

**无任何 LinBoot 输出。**

---

## 同类问题

### 问题 2：构建产物混入旧代码

M0 阶段曾出现「build 里有 [LinBoot]，源码没有」。

原因：`build/` + `.dart_tool/` 缓存未清。

```powershell
flutter clean
flutter pub get
```

### 问题 3：误认为是别的应用

界面出现「洛林音乐」，以为构建混入了 ll music 代码。

真相：**adb 点击误触桌面，跳到了 `com.luolinmusic`**。

```powershell
adb shell dumpsys activity activities | Select-String topResumedActivity
```

---

## 通用教训

**排查「代码有残留」之前，先排除环境因素。**

| 优先级 | 检查项 |
| --- | --- |
| 1 | 前台是哪个包？（`topResumedActivity`） |
| 2 | 有几个进程？（`pidof` / `ps`） |
| 3 | 日志是哪个 PID 发的？（`--pid=`） |
| 4 | 构建缓存清理了吗？（`flutter clean`） |
| 5 | 源码里真的有这段代码吗？（`grep`） |

**顺序很重要** —— 先环境后代码，能省掉大量无用排查。
