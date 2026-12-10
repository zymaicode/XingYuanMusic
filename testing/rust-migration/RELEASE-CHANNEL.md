# 更新通道（GitHub 分发）

> 日期：2026-12-10
> 状态：**代码与 CI 已就绪，卡在仓库可见性**

---

## 一、链路是怎么走的

```
App 启动 8 秒后
  → UpdateCheckService.scheduleStartupCheck()
      → GithubReleaseClient.fetchLatest()
          ① GET api.github.com/repos/zymaicode/XingYuanMusic/releases/latest
          ② 失败则读 github.com/.../releases/latest 的 302 Location（不吃 API 配额）
      → 比对 pubspec 版本与本机 PackageInfo.version
      → 有新版：toast 提示一次（12 小时内不重复）

用户点「设置 → 关于 → 更新最新版本」
  → 打开 https://github.com/zymaicode/XingYuanMusic/releases
  → 下载 XingYuanMusic-vX.Y.Z-lite.apk 安装
```

---

## 二、本轮改动

### 1. 更新目标从上游改到本仓库

| 项 | 原值 | 现值 |
| --- | --- | --- |
| owner | `zzyoxml` | **`zymaicode`** |
| repo | `md3Music` | **`XingYuanMusic`** |
| 设置页「更新最新版本」 | 硬编码 `github.com/zzyoxml/md3Music/releases` | `GithubReleaseClient.releasesPageUrl` |
| 设置页「官网」 | `https://md3music.ccwu.cc/`（**上游站点**） | 本仓库 latest release 页 |

改前的问题很直接：更新检查查上游、跳转链接去上游站点，用户永远收不到**我们**的更新。

### 2. URL 单一来源

`github_release_client.dart` 里集中定义：

```dart
static const String owner = 'zymaicode';
static const String repo  = 'XingYuanMusic';

static const String releasesPageUrl = ...;        // 全部发布
static const String latestReleasePageUrl = ...;   // 最新（302 跳转）
```

**改仓库只需改这两行**，UI 与检查逻辑都从这里取。

### 3. GitHub Actions 发布流水线

新增 `.github/workflows/release.yml`。

**触发**：

```bash
# 方式一：打 tag 自动发布
git tag v6.4.1 && git push origin v6.4.1

# 方式二：Actions 页手动 Run workflow 并填 tag
```

**流水线做的事**：

| 步骤 | 说明 |
| --- | --- |
| 版本一致性校验 | tag `v6.4.1` 必须等于 pubspec 的 `6.4.1`，否则**直接失败** |
| 恢复签名 | 从 `KEYSTORE_PROPERTIES` + `KEYSTORE_BASE64` 还原，缺失则回退 debug 签名并打警告 |
| 构建 | `flutter build apk --release --flavor lite` |
| 归档 | 重命名 `XingYuanMusic-<tag>-lite.apk` + 生成 `.sha256` |
| 发布 | 创建 GitHub Release，正文自动带版本/大小/签名状态 |

### 4. 需要的 Secrets

| Secret | 内容 |
| --- | --- |
| `KEYSTORE_BASE64` | `.jks` 文件 base64（`base64 -w0 release.jks`） |
| `KEYSTORE_PROPERTIES` | `keystore.properties` 全文，其中 `storeFile=release.jks` |

`keystore.properties` 样例：

```properties
storePassword=<你的密码>
keyPassword=<你的密码>
keyAlias=<别名>
storeFile=release.jks
```

---

## 三、硬阻塞：仓库是 PRIVATE

实测：

```
gh repo view zymaicode/XingYuanMusic --json visibility
→ { "isPrivate": true, "visibility": "PRIVATE" }
```

后果（三条，都是致命的）：

| 通道 | private 仓库表现 |
| --- | --- |
| `api.github.com/.../releases/latest` | **404**（未鉴权读不到） |
| `github.com/.../releases` 网页 | **404**（未登录用户看不到） |
| Release 资产直链 | **401/404**（下载不了 APK） |

也就是说：**现在这套更新通道能发，但用户收不到。**

### 三种解法（需要你选一个）

| 方案 | 做法 | 代价 |
| --- | --- | --- |
| **A. 仓库转 public**（推荐） | GitHub → Settings → Danger Zone → Change visibility | 源码公开；但本项目基于开源 md3Music 与落雪，公开本身合规 |
| **B. 另建 public 发布仓** | 如 `zymaicode/XingYuanMusic-releases`，只放 APK，代码仍私有 | 要改 `owner/repo` 两行；CI 推到另一个仓库 |
| **C. 自带鉴权分发** | App 内置只读 token 拉私有 release | **不要这么做**：token 会被反编译提取，等于仓库公开 |

**最省事的是 A**：代码不用再动，公开后通道立刻通。

选 B 的话，只需要把 `github_release_client.dart` 的两行常量改成发布仓，其余不用动。

---

## 四、验证方式（发布后自查）

```bash
# 1. 仓库可见性
gh repo view zymaicode/XingYuanMusic --json visibility

# 2. release 是否存在且资产可匿名下载
curl -sI https://api.github.com/repos/zymaicode/XingYuanMusic/releases/latest | head -1
curl -sIL https://github.com/zymaicode/XingYuanMusic/releases/latest | grep -i '^location'

# 3. 资产直链（换掉 tag 与文件名）
curl -sIL https://github.com/zymaicode/XingYuanMusic/releases/download/v6.4.1/XingYuanMusic-v6.4.1-lite.apk | head -3
```

三条都返回 200/302 才算通。

---

## 五、发布流程（推荐顺序）

```
1. 改 open-source/md3Music/pubspec.yaml 的 version（如 6.5.0+57）
2. 提交：git commit -am 'release: v6.5.0'
3. 打 tag：git tag v6.5.0
4. 推送：git push && git push origin v6.5.0
5. 等 Actions 跑完（约 5–8 分钟）
6. 按第四节自查三条 URL
7. 确认 App 内「设置 → 关于 → 更新最新版本」能打开新 release
```

版本号规则：`tag = v<pubspec 主版本>`，`+build` 只影响 Android versionCode。

---

## 六、流水线实测（2026-12-10）

用真实 tag 跑通了一次（`v6.4.1`）：

| 项 | 结果 |
| --- | --- |
| 触发 | `git tag v6.4.1 && git push origin v6.4.1` |
| 总耗时 | **20m53s**（首次，无缓存） |
| 版本一致性校验 | ✅ 通过 |
| 签名恢复 | ⚠️ 未配置 secrets，回退 debug 并打出警告 |
| 构建 | ✅ 成功 |
| 归档 | ✅ `XingYuanMusic-v6.4.1-lite.apk` 57.7MB + `.sha256` |
| Release | ✅ 已创建，正文自动填好版本/渠道/大小/签名状态 |

### 匿名访问实测（用户视角，**三条全 404**）

```
api.github.com/repos/zymaicode/XingYuanMusic/releases/latest   → 404
github.com/zymaicode/XingYuanMusic/releases/latest             → 404
github.com/.../releases/download/v6.4.1/XingYuanMusic-...apk    → 404
```

原因就一个：仓库 `visibility: PRIVATE`。

### 流水线优化（已提交）

| 项 | 改动 |
| --- | --- |
| `actions/checkout` | v4 → **v5**（消除 Node 20 弃用警告） |
| `actions/setup-java` | v4 → **v5** |
| Gradle 缓存 | 开启 `cache: gradle`（首次 20m53s，之后应明显缩短） |
| flutter-action 缓存 | 关闭（首次跑报过 tar 失败，收益有限） |

> 这两处 actions 升级在**下一次真实发布**时验证；如果失败，回退到 v4 即可。

---

## 七、当前状态

| 项 | 状态 |
| --- | --- |
| 更新目标指向本仓库 | ✅ |
| URL 单一来源 | ✅ |
| 设置页跳转去上游 | ✅ 已修 |
| GitHub Actions 流水线 | ✅ **实测跑通**（20m53s，产物已上 Release） |
| 正式签名 | ❌ 缺 keystore（CI 已回退 debug 并警告） |
| 仓库公开 | ❌ **阻塞中，三条匿名 URL 全 404** |

### 两件需要你决定的事

**① 仓库可见性**（阻塞分发）

- 选 A（转 public）：改完立刻可分发，代码不用动
- 选 B（另建 public 发布仓）：改 `owner`/`repo` 两行 + CI 推送目标

**② 正式签名**

配 `KEYSTORE_PROPERTIES` + `KEYSTORE_BASE64` 两个 secret；不配就一直出 debug 包。

### 公开前要清理的

当前 `v6.4.1` 是用 **debug 密钥**签的测试 release。仓库一旦转 public，
它就会对所有人可见。**公开前请先删掉它：**

```bash
gh release delete v6.4.1 --yes
git push --delete origin v6.4.1
git tag -d v6.4.1
```
或保留但把 release 标为 prerelease/draft。
