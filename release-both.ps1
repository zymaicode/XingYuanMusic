# release-both.ps1 — 一次发版，同时铺到 GitHub 与 Gitee
#
# 用途：v0.1.37 起 APK 要在两个地方都有，否则 Gitee 线路 404、兜底检查也拿不到。
#
# 用法：
#   .\release-both.ps1 -Tag v0.1.37
#   .\release-both.ps1 -Tag v0.1.37 -SkipGithub      # GitHub 已由 CI 建好时
#
# 流程：
#   1. 等 GitHub CI 完成（gh run watch 等价）
#   2. 从 GitHub Release 下载 APK 到 dist\<tag>\
#   3. 调 gitee-release.ps1 publish 上传同名文件
param(
  [Parameter(Mandatory=$true)][string]$Tag,
  [string]$Repo = 'E:\vibe coding\XingYuanMusic',
  [switch]$SkipGithub
)
$ErrorActionPreference = 'Stop'
$giteeDir = 'E:\vibe coding\Server\deploy\gitee'

if (-not $SkipGithub) {
  Write-Host '[1/3] 等 GitHub CI ...'
  Push-Location $Repo
  try {
    gh run watch --exit-status (gh run list --limit 1 --json databaseId --jq '.[0].databaseId') 2>&1 | Select-Object -Last 3
    Write-Host '[2/3] 下载 GitHub Release 产物 ...'
    $dst = Join-Path $Repo "dist\$Tag"
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    gh release download $Tag --dir $dst --clobber 2>&1 | Select-Object -Last 1
  } finally { Pop-Location }
}

$apk = Get-ChildItem (Join-Path $Repo "dist\$Tag") -Filter '*.apk' | Select-Object -First 1
if (-not $apk) { throw "找不到 APK: dist\$Tag\*.apk" }
Write-Host ("[3/3] 上传到 Gitee: " + $apk.Name + '  ' + [math]::Round($apk.Length/1MB,1) + 'MB')

Push-Location $giteeDir
try {
  $notes = ''
  $changelog = Join-Path $Repo 'CHANGELOG.md'
  if (Test-Path $changelog) {
    $lines = Get-Content $changelog
    $start = ($lines | Select-String -Pattern "^## $Tag" | Select-Object -First 1).LineNumber
    if ($start) {
      $notes = ($lines[($start)..([Math]::Min($start + 40, $lines.Count - 1))] -join "`n")
    }
  }
  .\gitee-release.ps1 publish -Tag $Tag -Name $Tag -File $apk.FullName -Notes $notes
} finally { Pop-Location }

Write-Host ''
Write-Host '完成。两个分发点：'
Write-Host ('  GitHub: https://github.com/zymaicode/XingYuanMusic/releases/tag/' + $Tag)
Write-Host ('  Gitee : https://gitee.com/zymaicode/XingYuanMusic/releases/tag/' + $Tag)