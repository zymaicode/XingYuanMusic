# ERR-0008 安卓动态分析的三个硬墙：ABI、加固、翻译层

- **编号**：ERR-0008 ｜ **类型**：错误点 ｜ **日期**：2026-11-09 ｜ **关联**：FIND-DYN-01 / T-042/T-043
- **关键词（tags）**：android, emulator, abi, packer, ndk-translation, frida

## 症状与根因

| 现象 | 根因 |
| --- | --- |
| 酷狗 APK 装不上：`INSTALL_FAILED_NO_MATCHING_ABIS ... res=-113` | 该包只有 `armeabi`(32 位 ARM) 与 `x86`(32 位) 库；`android-34 google_apis x86_64` 镜像的 `abilist = x86_64, arm64-v8a`，**没有 32 位 ABI** |
| 网易云 APK 装上但秒崩：`java.lang.UnsatisfiedLinkError: No implementation found for boolean com.netease.nis.wrapper.MyJni.load` | 易盾壳的原生 so 在 **arm 翻译层**（`ndk_translation`）下加载失败；`attachBaseContext` 直接死 |
| `adb remount` 报 `Device must be bootloader unlocked` / `/system` 只读 | 镜像启用 verified boot；必须 `-writable-system` 启动 + `disable-verity` + reboot |

## 处理方法

1. **ABI 先对齐再装包**：`adb shell getprop ro.product.cpu.abilist` 与 APK 的 `lib/<abi>/` 做交集；没有交集就换镜像（32 位 x86 镜像）或换真机。
2. **加固包不要指望翻译层**：易盾/腾讯乐固的 so 依赖真实 arm64 执行环境；要么 arm64 全模拟（极慢），要么真机。
3. **系统证书注入流程**（实测可用）：
   `-writable-system` → `adb root` → `adb disable-verity` → `adb reboot` → `adb remount` → push `<subject_hash_old>.0` 到 `/system/etc/security/cacerts/` → chmod 644 → 再 reboot。
4. **验收抓包链路**：先抓系统 GMS 的 HTTP 流量，能抓到再谈 app；

## 复发信号

- 装包报 `res=-113`：先看 ABI，不要怀疑签名。
- 启动即 `UnsatisfiedLinkError` 且栈顶是 `wrapper`/`StubApp`：加固壳，不是缺 dex。
- `remount` 提示 "overlayfs enabled / reboot to take effect"：少了一次 reboot。
