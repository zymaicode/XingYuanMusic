# release-both.ps1 — 本地构建一次，同一个 APK 传 GitHub + Gitee
#
# ## 为什么这样设计（v0.1.38 起的发布流程）
#
# App 下载完会按 GitHub API 的 `androidApkDigest` 校验 sha256 —— 两个分发点的包
# **必须字节一致**。而 CI 构建与本地构建即使代码相同，文件 sha256 也不同
# （签名证书已核对一致：7a7b3350…，可互相覆盖安装，但不是同一个文件）。
#
# 所以：本地构建一次 → 同一个文件传两处。
#
# ## 用法
#
#   .\release-both.ps1 -Tag v0.1.38
#   .\release-both.ps1 -Tag v0.1.38 -SkipBuild      # 已构建过，直接发布
#   .\release-both.ps1 -Tag v0.1.38 -OnlyGitee      # 只补传 Gitee
param(
  [Parameter(Mandatory=$true)][string]$Tag,
  [switch]$SkipBuild,
  [switch]$OnlyGitee
)
$ErrorActionPreference = 'Stop'
$root = 'E:\vibe coding\XingYuanMusic'
$app  = Join-Path $root 'open-source\md3Music'
$giteeDir = 'E:\vibe coding\Server\deploy\gitee'

# ---------- 1. 构建 ----------
$apk = Join-Path $app 'build\app\outputs\flutter-apk\app-lite-release.apk'
if (-not $SkipBuild) {
  Write-Host '[1/4] 构建 APK ...'
  Push-Location $app
  try {
    $env:Path = 'E:\dev\flutter\bin;' + $env:Path
    $env:GRADLE_USER_HOME = 'D:\gradle-home'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    flutter build apk --release --flavor lite `
      --android-project-arg=md3ApplicationId=com.zymaicode.xingyuan `
      --android-project-arg=xyAppName=星缘音乐
    $sw.Stop()
    Write-Host ('      构建完成 ' + [math]::Round($sw.Elapsed.TotalSeconds,1) + 's')
  } finally { Pop-Location }
}
if (-not (Test-Path $apk)) { throw "找不到 APK: $apk" }

# ---------- 2. 归档到 dist ----------
$dst = Join-Path $root "dist\$Tag"
New-Item -ItemType Directory -Force -Path $dst | Out-Null
$named = Join-Path $dst ("XingYuanMusic-$Tag-lite.apk")
Copy-Item $apk $named -Force
$hash = (Get-FileHash $named -Algorithm SHA256).Hash.ToLower()
Set-Content -Path "$named.sha256" -Value $hash -NoNewline
Write-Host ('[2/4] 归档 ' + (Split-Path $named -Leaf) + '  ' + [math]::Round((Get-Item $named).Length/1MB,1) + 'MB')
Write-Host ('      sha256=' + $hash)

# ---------- 3. 发 GitHub ----------
if (-not $OnlyGitee) {
  Write-Host '[3/4] 发布到 GitHub ...'
  Push-Location $root
  try {
    $notes = ''
    $changelog = Join-Path $root 'CHANGELOG.md'
    if (Test-Path $changelog) {
      $lines = Get-Content $changelog
      $hit = $lines | Select-String -Pattern "^## $Tag" | Select-Object -First 1
      if ($hit) {
        $s = $hit.LineNumber - 1
        $e = $s + 1
        while ($e -lt $lines.Count -and -not ($lines[$e] -match '^## ')) { $e++ }
        $notes = ($lines[$s..($e-1)] -join "`n")
      }
    }
    $tmp = Join-Path $env:TEMP "rel-notes-$Tag.md"
    Set-Content -Path $tmp -Value $notes -Encoding UTF8
    $existing = gh release view $Tag --json tagName 2>$null
    if ($existing) {
      gh release upload $Tag $named "$named.sha256" --clobber 2>&1 | Select-Object -Last 1
      Write-Host '      已存在 Release，覆盖上传资产'
    } else {
      gh release create $Tag $named "$named.sha256" --title $Tag --notes-file $tmp 2>&1 | Select-Object -Last 1
      Write-Host '      已创建 Release'
    }
  } finally { Pop-Location }
}

# ---------- 4. 发 Gitee ----------
Write-Host '[4/4] 发布到 Gitee ...'
Push-Location $giteeDir
try {
  $notes = ''
  $changelog = Join-Path $root 'CHANGELOG.md'
  if (Test-Path $changelog) {
    $lines = Get-Content $changelog
    $hit = $lines | Select-String -Pattern "^## $Tag" | Select-Object -First 1
    if ($hit) {
      $s = $hit.LineNumber - 1
      $e = $s + 1
      while ($e -lt $lines.Count -and -not ($lines[$e] -match '^## ')) { $e++ }
      $notes = ($lines[$s..($e-1)] -join "`n")
    }
  }
  .\gitee-release.ps1 publish -Tag $Tag -Name $Tag -File $named -Notes $notes
} finally { Pop-Location }

Write-Host ''
Write-Host '=== 完成 ==='
Write-Host ('  sha256: ' + $hash)
Write-Host ('  GitHub: https://github.com/zymaicode/XingYuanMusic/releases/tag/' + $Tag)
Write-Host ('  Gitee : https://gitee.com/zymaicode/XingYuanMusic/releases/tag/' + $Tag)
Write-Host ''
Write-Host '提示：两处是同一个文件，App 的 sha256 校验必然通过。'