# release-both.ps1 — 本地构建一次，同一个 APK 传 GitHub + Gitee
#
# ## 为什么是「同一个文件」
#
# App 下载完会按 GitHub API 的 androidApkDigest 校验 sha256 —— 两个分发点的包
# **必须字节一致**。CI 构建与本地构建即使用同样代码，文件 sha256 也不同
# （签名证书已核对一致：7a7b3350…，可互相覆盖安装，但不是同一个文件）。
#
# ## 为什么有 verify 阶段
#
# 2026-12-13 v0.1.38 发布时，gitee-release.ps1 的 create 失败被 catch 吞掉，
# 脚本「看起来成功」，但 Gitee 上根本没那一版，两处 sha256 不一致。
# 现在：每个阶段失败立即 throw；最后**下载两处文件实算哈希**做闭环验证。
#
# ## 用法
#
#   .\release-both.ps1 -Tag v0.1.39
#   .\release-both.ps1 -Tag v0.1.39 -SkipBuild     # 已构建过
#   .\release-both.ps1 -Tag v0.1.39 -OnlyGitee     # 只补传 Gitee
#   .\release-both.ps1 -Tag v0.1.39 -VerifyOnly    # 只验证不发布
param(
  [Parameter(Mandatory=$true)][string]$Tag,
  [switch]$SkipBuild,
  [switch]$OnlyGitee,
  [switch]$VerifyOnly,
  # Gitee 保留几个版本（默认 5）。0 或负数 = 不清理。
  # Gitee 免费配额 1GB，一个 APK 55.8MB → 约 18 版就满，必须自动清理。
  [int]$KeepGitee = 5
)
$ErrorActionPreference = 'Stop'
$root     = 'E:\vibe coding\XingYuanMusic'
$app      = Join-Path $root 'open-source\md3Music'
$giteeDir = 'E:\vibe coding\Server\deploy\gitee'
$dst      = Join-Path $root "dist\$Tag"
$named    = Join-Path $dst "XingYuanMusic-$Tag-lite.apk"

function Write-Step($t) { Write-Host ''; Write-Host "=== $t ===" -ForegroundColor Cyan }

function Get-ChangelogSection($t) {
  $p = Join-Path $root 'CHANGELOG.md'
  if (-not (Test-Path $p)) { return '' }
  $lines = Get-Content $p
  $s = ($lines | Select-String -Pattern "^## $t" | Select-Object -First 1).LineNumber
  if (-not $s) { return '' }
  $e = $s
  # [XY] v0.2.0：只在下一个「版本标题」（## vX.Y.Z）处结束，
  # 允许正文里使用 ## 更新摘要 / ## 详细说明 等二级标题。
  while ($e -lt $lines.Count -and -not ($lines[$e] -match '^##\s+v\d+\.\d+')) { $e++ }
  return (($lines[($s-1)..($e-1)]) -join "`n")
}

function Get-RemoteHash($url, $label) {
  $tmp = Join-Path $env:TEMP ("relcheck-" + [guid]::NewGuid().ToString('N') + '.apk')
  try {
    $code = (& curl.exe -s -L --max-time 600 -o $tmp -w '%{http_code}' $url 2>&1 | Out-String).Trim()
    if ($code -ne '200') { throw ("$label 下载失败 HTTP $code`n  $url") }
    if (-not (Test-Path $tmp)) { throw "$label 没有落盘" }
    return (Get-FileHash $tmp -Algorithm SHA256).Hash.ToLower()
  } finally {
    Remove-Item $tmp -ErrorAction SilentlyContinue
  }
}

# ---------------- 验证模式 ----------------
if ($VerifyOnly) {
  Write-Step '闭环验证：两处文件是否完全一致'
  if (-not (Test-Path $named)) { throw "本地归档不存在: $named（先跑一次完整发布）" }
  $local = (Get-FileHash $named -Algorithm SHA256).Hash.ToLower()
  Write-Host ('  本地      ' + $local)
  $ghUrl = "https://github.com/zymaicode/XingYuanMusic/releases/download/$Tag/XingYuanMusic-$Tag-lite.apk"
  $gtUrl = "https://gitee.com/zymaicode/XingYuanMusic/releases/download/$Tag/XingYuanMusic-$Tag-lite.apk"
  $gh = Get-RemoteHash $ghUrl 'GitHub'
  Write-Host ('  GitHub    ' + $gh)
  $gt = Get-RemoteHash $gtUrl 'Gitee'
  Write-Host ('  Gitee     ' + $gt)
  Write-Host ''
  $ok = ($local -eq $gh) -and ($local -eq $gt)
  if (-not $ok) {
    $bad = @()
    if ($local -ne $gh) { $bad += 'GitHub' }
    if ($local -ne $gt) { $bad += 'Gitee' }
    throw ('哈希不一致：' + ($bad -join ', ') + ' 与本地不同 —— 该渠道的文件不是这次构建的产物')
  }
  Write-Host '  一致 ✓  两处都是同一个文件，App 的 sha256 校验必然通过' -ForegroundColor Green
  return
}

# ---------------- 1. 构建 ----------------
$built = Join-Path $app 'build\app\outputs\flutter-apk\app-lite-release.apk'
if (-not $SkipBuild) {
  Write-Step '1/5 构建 APK'
  Push-Location $app
  try {
    $env:Path = 'E:\dev\flutter\bin;' + $env:Path
    $env:GRADLE_USER_HOME = 'D:\gradle-home'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & flutter build apk --release --flavor lite `
      --android-project-arg=md3ApplicationId=com.zymaicode.xingyuan `
      --android-project-arg=xyAppName=星缘音乐 2>&1 | Select-Object -Last 3
    $sw.Stop()
    if ($LASTEXITCODE -ne 0) { throw "flutter build 失败，退出码 $LASTEXITCODE" }
    Write-Host ('      构建完成 ' + [math]::Round($sw.Elapsed.TotalSeconds,1) + 's')
  } finally { Pop-Location }
}
if (-not (Test-Path $built)) { throw "找不到构建产物: $built" }

# ---------------- 2. 归档 ----------------
Write-Step '2/5 归档 + 计算 sha256'
New-Item -ItemType Directory -Force -Path $dst | Out-Null
Copy-Item $built $named -Force
$hash = (Get-FileHash $named -Algorithm SHA256).Hash.ToLower()
Set-Content -Path "$named.sha256" -Value $hash -NoNewline
Write-Host ('      ' + (Split-Path $named -Leaf) + '  ' + [math]::Round((Get-Item $named).Length/1MB,1) + 'MB')
Write-Host ('      sha256=' + $hash)

# ---------------- 3. GitHub ----------------
if (-not $OnlyGitee) {
  Write-Step '3/5 发布到 GitHub'
  Push-Location $root
  try {
    $notes = Get-ChangelogSection $Tag
    $tmpNotes = Join-Path $env:TEMP "relnotes-$Tag.md"
    Set-Content -Path $tmpNotes -Value $notes -Encoding UTF8
    # 注意：gh 失败时**不会抛 PowerShell 异常**，只设 $LASTEXITCODE。
    # 2026-12-13 v0.1.39 踩坑：原来用 try/catch 判断 release 是否存在，
    # gh release view 失败（release 不存在）后 $exists 仍被置为 true，
    # 于是走了 upload 分支 → release not found → 什么都没发。
    $exists = $false
    gh release view $Tag --json tagName 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { $exists = $true }
    Write-Host ('      Release 已存在: ' + $exists)
    if ($exists) {
      gh release upload $Tag $named "$named.sha256" --clobber 2>&1 | Select-Object -Last 2
      if ($LASTEXITCODE -ne 0) { throw "gh release upload 失败，退出码 $LASTEXITCODE" }
      Write-Host '      已覆盖上传'
    } else {
      gh release create $Tag $named "$named.sha256" --title $Tag --notes-file $tmpNotes 2>&1 | Select-Object -Last 2
      if ($LASTEXITCODE -ne 0) { throw "gh release create 失败，退出码 $LASTEXITCODE" }
      Write-Host '      已创建 Release'
    }
  } finally { Pop-Location }
}

# ---------------- 4. Gitee ----------------
Write-Step '4/5 发布到 Gitee'
Push-Location $giteeDir
try {
  $notes = Get-ChangelogSection $Tag
  & .\gitee-release.ps1 publish -Tag $Tag -Name $Tag -File $named -Notes $notes
  if ($LASTEXITCODE -ne 0) { throw "Gitee 发布失败，退出码 $LASTEXITCODE" }
} finally { Pop-Location }

# ---------------- 4.5 Gitee 配额清理 ----------------
# [XY] 2026-12-14：Gitee 免费仓库附件配额 1GB。一个 APK 55.8MB，约 18 版就满。
#
# ## 为什么必须自动清理
#
# v0.1.55 发布时踩到了：`上传附件失败 HTTP 400 验证失败：文件大小已超出仓库附件配额`。
# 当时手动删了 7 个旧版才传上去 —— 这种事不该靠记性。
#
# ## 保留策略
#
# 只保留最近 `-KeepGitee` 个（默认 5），更早的整条 release 删掉（含附件）。
#
# **为什么 5 个够**：用户永远只需要最新版；Gitee 的定位是「国内加速镜像」，
# 不是归档。GitHub 不限量，历史版本在那里有完整备份。
# 5 × 55.8MB ≈ 280MB，给未来增长留 700MB 余量。
#
# ## 安全边界
#
# · **绝不删当前 Tag**（哪怕它排在最后）
# · 只删 tag 形如 `v0.1.x` 的（不动非版本 tag）
# · 按版本号排序（不是创建时间）—— 补发旧版时不会误删新版
Write-Step '4.5/5 Gitee 配额清理'
$keep = $KeepGitee
if ($keep -le 0) {
  Write-Host '      跳过（KeepGitee<=0）'
} else {
  Push-Location $giteeDir
  try {
    $token = (Get-Content '.token' -Raw).Trim()
    $api = 'https://gitee.com/api/v5/repos/zymaicode/XingYuanMusic/releases'
    $raw = curl.exe -s ($api + '?access_token=' + $token + '&per_page=100')
    $rels = $raw | ConvertFrom-Json
    # 只考虑版本 tag，按版本号排（大的在前）
    $vers = @()
    foreach ($r in $rels) {
      $t = [string]$r.tag_name
      if ($t -match '^v(\d+)\.(\d+)\.(\d+)$') {
        $vers += [PSCustomObject]@{
          tag = $t
          id  = [string]$r.id
          major = [int]$matches[1]; minor = [int]$matches[2]; patch = [int]$matches[3]
        }
      }
    }
    $sorted = $vers | Sort-Object -Property @{Expression='major';Descending=$true},@{Expression='minor';Descending=$true},@{Expression='patch';Descending=$true}
    $toDrop = @($sorted | Select-Object -Skip $keep)
    # 永不删当前 Tag
    $toDrop = @($toDrop | Where-Object { $_.tag -ne $Tag })
    if ($toDrop.Count -eq 0) {
      Write-Host ('      共 ' + $sorted.Count + ' 个版本，保留 ' + $keep + '，无需清理')
    } else {
      Write-Host ('      共 ' + $sorted.Count + ' 个版本，清理 ' + $toDrop.Count + ' 个: ' + (($toDrop | ForEach-Object { $_.tag }) -join ', '))
      foreach ($d in $toDrop) {
        $resp = curl.exe -s -X DELETE ($api + '/' + $d.id + '?access_token=' + $token)
        if ($resp -match 'error|message') {
          Write-Host ('      ⚠ ' + $d.tag + ' 删除返回: ' + $resp.Substring(0, [Math]::Min(120, $resp.Length))) -ForegroundColor Yellow
        } else {
          Write-Host ('      ✓ 已删除 ' + $d.tag)
        }
      }
    }
  } catch {
    # 清理失败不阻断发布：主流程已经成功，配额问题下次再说
    Write-Host ('      ⚠ 清理失败（不影响发布）: ' + $_.Exception.Message) -ForegroundColor Yellow
  } finally { Pop-Location }
}

# ---------------- 5. 闭环验证 ----------------
Write-Step '5/5 闭环验证：下载两处文件实算哈希'
$ghUrl = "https://github.com/zymaicode/XingYuanMusic/releases/download/$Tag/XingYuanMusic-$Tag-lite.apk"
$gtUrl = "https://gitee.com/zymaicode/XingYuanMusic/releases/download/$Tag/XingYuanMusic-$Tag-lite.apk"
$gh = Get-RemoteHash $ghUrl 'GitHub'
Write-Host ('      GitHub ' + $gh)
$gt = Get-RemoteHash $gtUrl 'Gitee'
Write-Host ('      Gitee  ' + $gt)
if (-not ($gh -eq $gt -and $hash -eq $gh)) {
  throw "哈希不一致！本地=$hash GitHub=$gh Gitee=$gt —— 发布没有真正闭环"
}

Write-Host ''
Write-Host '=== 完成 ===' -ForegroundColor Green
Write-Host ('  sha256 ' + $hash + '（三处一致）')
Write-Host ('  GitHub https://github.com/zymaicode/XingYuanMusic/releases/tag/' + $Tag)
Write-Host ('  Gitee  https://gitee.com/zymaicode/XingYuanMusic/releases/tag/' + $Tag)