# 更新通道 · 上线记录（v0.1.0）

> 日期：2026-12-10
> 状态：**已打通，端到端验证完毕**

---

## 一、最终状态

| 项 | 状态 |
| --- | --- |
| 仓库可见性 | ✅ **PUBLIC** |
| 正式签名 | ✅ 已配置（GitHub Secrets） |
| 版本基线 | ✅ **v0.1.0**（pubspec `0.1.0+1`） |
| 发布流水线 | ✅ 跑通，10m0s |
| Release 资产 | ✅ `XingYuanMusic-v0.1.0-lite.apk` 55.1MB + `.sha256` |
| 应用内更新检查 | ✅ 匿名可读（API 200，tag=v0.1.0） |

---

## 二、端到端验证证据

### 1. 匿名访问（未登录用户视角）

```
github.com/zymaicode/XingYuanMusic                       → 200
api.github.com/repos/zymaicode/XingYuanMusic             → 200
github.com/zymaicode/XingYuanMusic/releases              → 200
api.github.com/.../releases/latest                       → 200  tag=v0.1.0 assets=2
```

### 2. 匿名下载真实 APK

```
https://github.com/zymaicode/XingYuanMusic/releases/download/v0.1.0/XingYuanMusic-v0.1.0-lite.apk
→ 下载成功 55.1 MB
```

### 3. 下载到的包签名校验

```
V2 Signer: DN: CN=XingYuan Music, OU=Release, O=XingYuan, L=Unknown, ST=Unknown, C=CN
SHA-256: 7a7b3350c82c94ca7f1b5f4792b9aeaa324f78115faf926fc1493679c946e247
```

与 `release.jks` 指纹一致 —— **正式密钥，不是 debug**。

### 4. 装到真机

| 项 | 值 |
| --- | --- |
| 安装 | 成功 |
| versionName / versionCode | `0.1.0` / `1` |
| 冷启动 | 1051ms |
| 用户协议 | 显示修正后的「星缘音乐 + 落雪 LX Music」文案 |

---

## 三、签名密钥（重要）

### 位置（**不入库**，已 gitignore）

```
backup/private-sensitive/release.jks          ← 私钥本体
backup/private-sensitive/keystore.properties  ← 密码与别名
open-source/md3Music/android/release.jks      ← 本机构建用副本
open-source/md3Music/android/keystore.properties
```

### 证书指纹

```
DN      : CN=XingYuan Music, OU=Release, O=XingYuan, L=Unknown, ST=Unknown, C=CN
SHA-256 : 7A:7B:33:50:C8:2C:94:CA:7F:1B:5F:47:92:B9:AE:AA:32:4F:78:11:5F:AF:92:6F:C1:49:36:79:C9:46:E2:47
SHA-1   : 86:99:1A:9B:68:8C:41:51:F4:29:9F:1A:26:06:EC:41:D2:62:21:D5
别名    : xingyuan
有效期  : 10000 天
```

### ⚠️ 必须做的事

**把 `release.jks` 与密码备份到仓库之外**（离线 U 盘 / 密码管理器）。

丢失后果：已安装的用户**永远无法升级**——Android 只允许同签名覆盖安装，
换签名就必须卸载重装，用户数据全丢。这是不可逆的。

### GitHub Secrets

| Secret | 内容 |
| --- | --- |
| `KEYSTORE_BASE64` | `release.jks` 的 base64 |
| `KEYSTORE_PROPERTIES` | `keystore.properties` 全文 |

CI 里缺失时会自动回退 debug 签名并在 Release 正文标「⚠️ debug 密钥」，不会静默出错。

---

## 四、修的一个隐藏坑

签名配置读 `storeFile=release.jks`，但 Gradle 在 `app/build.gradle.kts` 的
`android {}` 块里，`file()` 相对 **`android/app/`** 解析，于是报：

```
Keystore file '.../android/app/release.jks' not found for signing config 'release'.
```

改为 `rootProject.file(...)`，使其相对 `android/` 解析，与 CI 写入路径一致。

---

## 五、仓库公开前做的安全处理

| 检查 | 结果 |
| --- | --- |
| 私钥块 | 命中仅在 `open-source/lx-music-mobile/…/RSA.java` 等**上游自带测试密钥**，非本项目凭据 |
| 字面密码 | 无（只有 `getProperty` 引用） |
| 本机绝对路径 | `ENV.md` / `VERIFICATION.md` / `README.md` 已脱敏为 `<WORKSPACE>` 等占位符 |
| keystore / local.properties | 确认从未入库 |

---

## 六、发版流程

```bash
# 1. 改版本（+build 是 Android versionCode，必须递增）
#    open-source/md3Music/pubspec.yaml → version: 0.2.0+2

git commit -am "release: v0.2.0"
git tag v0.2.0
git push && git push origin v0.2.0
```

CI 会校验 `tag 去掉 v` == pubspec 主版本，不等直接失败（防打错 tag）。

约 10 分钟后 Release 生成。应用内「设置 → 关于 → 更新最新版本」可打开。

---

## 七、耗时

| 场景 | 耗时 |
| --- | --- |
| 首次（无缓存） | 20m58s |
| 有 Gradle 缓存 | **10m0s** |
| 本机 release 构建 | 约 2 分钟 |
