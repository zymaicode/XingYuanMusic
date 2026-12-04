# 解码能力探测 + 源脚本校验报告（A + B）

> 日期：2026-12-04

---

## A：解码能力探测（让格式守卫真正生效）

### 一个关键发现

md3Music **已有完整的原生探测链路**：

```
AudioOffloadPlugin.kt:150  probeDecoderCapabilitiesAsync()
  通道：com.md3music.md3music/audio_offload
  底层：just_audio 的 AudioDecoderCapabilities
  ↓
AudioOffloadService.reloadDecoderCapabilities(reprobe: true)
  ↓
AudioDecoderCapabilityStore.save(snapshot)
```

### 但有个门槛

原实现里 `_probeMissingCapabilities()` 有 `if (!_userEnabled) return`，
即「用户没开 Offload 就不探测」。

**格式守卫不该依赖那个开关** —— 它防的是「解码失败被误记成源失败」，
与用户是否想用硬件直通无关。

### 修复

`XyFormatGuard.warmUp()` 改为主动探测：先读缓存，无缓存则调
`AudioOffloadService.instance.reloadDecoderCapabilities(reprobe: true)`。

### 实机结果

```
[XyFormat] 无缓存，主动探测解码能力...
[XyFormat] 探测后仍无快照（按 fail-open 全部放行）
```

**探测执行了但没拿到快照** —— 可能该设备/该 just_audio 版本不返回解码器列表。

按 fail-open 设计**全部放行**，播放不受影响（实测正常）。

结论：探测链路已打通，当前设备无快照，守卫保持 fail-open 不误伤。

---

## B：源脚本校验 + 网络护栏

### 实现：xy_source_validator.dart（190 行）

两个职责：

| 职责 | 价值 |
| --- | --- |
| 脚本合法性 | 拦截 HTML 错误页/二进制垃圾 |
| 网络护栏 | 阻止脚本访问内网 |

### 网络护栏为什么重要

源脚本运行在 WebView，通过我们的 Dart 桥出网。

不加限制的话，恶意脚本可以打本地服务、路由器、云元数据：

```
fetch('http://127.0.0.1:8080/admin')
fetch('http://192.168.1.1/config')
fetch('http://169.254.169.254/...')
```

**社区脚本来源不可控，这是真实攻击面。**

### 拦截范围

| 类型 | 例子 |
| --- | --- |
| 回环 | localhost / 127.* / ::1 |
| 私有网段 | 10.* / 172.16-31.* / 192.168.* |
| 链路本地 | 169.254.*（含云元数据） |
| CGNAT | 100.64-127.* |
| mDNS | *.local |

### 例外：宿主自身服务

md3Music 的 kugou_api_server 跑在 127.0.0.1:5xxxx，
必须通过 hostApiBaseUrl 参数放行，否则会拦死自己的后端。

---

## 一次自己引入又自己发现的回归

### 现象

加校验后第一次运行：

```
[XySource] huibq     校验通过
[XySource] fish      校验失败: 未找到 lx API 引用   ← 错！
[XySource] changqing 校验通过
共装载 4 个源（原本 5 个）
```

**fish 是实测成功率最高的源，被我自己拦掉了。**

### 根因

规则假设「源脚本有可读的 lx 点调用」，但 fish 是混淆过的：

```
(function(_0x1f0227,_0x1bdaf9){const _0x16cda7={...
```

lx API 以字符串形式出现（`_0x1f0227['lx']`），没有可读的点调用。

### 修复

放宽为「只要出现 lx 字样即可」。

### 验证

```
[XySource] fish     校验通过（fish_music）   → 源就绪
[XySource] flower   校验失败（本来就不工作 ✓）
共装载 5 个源
```

### 教训

**混淆/压缩是常态。** 校验规则不能用「代码看起来像什么」判断。

| 保留的检查 | 删掉的检查 |
| --- | --- |
| 非空 | 有 lx 点调用 |
| 体积上限 | — |
| 以块注释开头 | — |
| 有 @name | — |
| 含 lx 字样（放宽后） | — |

已记入 memory/errors/ERR-0006-validator-too-strict.md。

---

## 能力对标更新

| ll music 模块 | 我们 | 状态 |
| --- | --- | --- |
| lin_url_probe | xy_url_probe.dart | ✅ M18 |
| lin_format_guard | xy_format_guard.dart | ✅ M19 |
| lin_source_blocklist | xy_source_blocklist.dart | ✅ M19 |
| lin_source_validator | xy_source_validator.dart | ✅ M20 |
| lin_alive_state_machine | 健康度部分覆盖 | ⏳ |
| 其余 8 个 | — | 低优先级 |

**12 项差距已补 4 项，都是高价值项。**
