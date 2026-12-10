# ERR-0009 —— android-30 x86 镜像：`adb root`/`remount`+`reboot` 后设备永久 offline

- **编号**：ERR-0009 ｜ **类型**：错误点 ｜ **日期**：2026-11-10 ｜ **关联**：FIND-DYN-06
- **关键词**：emulator, adb, offline, writable-system, overlayfs, remount

## 症状

1. `emulator -avd x86_emu -writable-system` 正常启动，`sys.boot_completed=1`；
2. 执行 `adb root` → `adbd is already running as root`；
3. `adb remount` → 提示 `Now reboot your device for settings to take effect`；
4. `adb reboot` 之后设备**永久 offline**，`adb kill-server` / warm restart / `-wipe-data` 均无效，只能杀 qemu 重启。

## 根因（推断，证据充分）

该镜像的 `/system` 走 **overlayfs**，`adb remount` 只是登记了待生效的 overlay 配置并要求重启；重启时 overlay 初始化失败 → `adbd` 无法起来 → 宿主侧看到 offline。同一流程在 API 34 的 `anban_emu` 上是正常的，属镜像相关缺陷。

## 处理方法（实测可用）

**不要重启**，用 bind mount 注入证书：

```bash
adb root
adb push c8750f0d.0 /data/local/tmp/
adb shell "mkdir -p /data/local/cacerts
           cp /system/etc/security/cacerts/* /data/local/cacerts/
           cp /data/local/tmp/c8750f0d.0 /data/local/cacerts/
           chmod 644 /data/local/cacerts/*
           mount --bind /data/local/cacerts /system/etc/security/cacerts"
adb shell ls /system/etc/security/cacerts/c8750f0d.0   # 存在即生效
```

验证：`/system/etc/security/cacerts/` 下条目数 139，含 `c8750f0d.0`。

## 附带风险

`adb root` 后 adbd 也可能在数分钟内自毙（本次实测：root → push → bind mount 成功，约 5 分钟后 offline）。因此**所有需要 root 的动作必须在同一次 `adb shell` 会话里一次做完**，不要分步。
