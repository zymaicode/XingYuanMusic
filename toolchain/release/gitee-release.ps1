# gitee-release.ps1 — Gitee Release 命令行封装（对齐 gh release 用法）
#
# 设计原则：**绝不静默失败**。所有失败路径一律 throw。
#
# 用法：
#   .\gitee-release.ps1 latest
#   .\gitee-release.ps1 list
#   .\gitee-release.ps1 publish -Tag v0.1.43 -File dist\xxx.apk -Notes '说明'
#   .\gitee-release.ps1 verify -Tag v0.1.43
#   .\gitee-release.ps1 download -Tag v0.1.43 -OutDir dist\v0.1.43
param(
  [Parameter(Mandatory=$true, Position=0)]
  [ValidateSet('latest','list','create','upload','publish','download','verify')]
  [string]$Action,
  [string]$Tag,
  [string]$Name,
  [string]$Notes = '',
  [string]$File,
  [string]$Owner = 'zymaicode',
  [string]$Repo  = 'XingYuanMusic',
  [string]$OutDir = '.'
)

$ErrorActionPreference = 'Stop'

$Token = $env:GITEE_TOKEN
if (-not $Token) {
  $tokenFile = Join-Path (Split-Path -Parent $PSCommandPath) '.token'
  if (Test-Path $tokenFile) { $Token = (Get-Content $tokenFile -Raw).Trim() }
}
if (-not $Token) { throw '缺少令牌：写进本脚本同目录的 .token 文件，或设置 $env:GITEE_TOKEN' }

$ApiBase  = 'https://gitee.com/api/v5'
$RepoPath = "$ApiBase/repos/$Owner/$Repo"
$Hdr = @{ Authorization = "token $Token" }

function Invoke-GiteeGet($url) {
  Invoke-RestMethod -Uri $url -Headers $Hdr -Method Get -TimeoutSec 40 -ErrorAction Stop
}

function Get-ReleaseByTag($t) {
  try { return Invoke-GiteeGet "$RepoPath/releases/tags/$t" } catch { return $null }
}

function New-Release($t, $nm, $notes) {
  $body = @{
    access_token     = $Token
    tag_name         = $t
    name             = $nm
    body             = $notes
    # [XY] 2026-12-14：Gitee 镜像仓库的默认分支实测就是 **master**
    # （`GET /repos/...` 返回 `default_branch: master`，`/branches` 也只有 master），
    # 与 GitHub 侧的 main 不同 —— 这是 Gitee 镜像同步时自建的分支名。
    # 所以这里保持 master。改成 main 也能创建成功（tag_name 优先），
    # 但语义上应指向真实存在的分支。
    target_commitish = 'master'
    prerelease       = $false
  } | ConvertTo-Json -Depth 3
  try {
    $r = Invoke-RestMethod -Uri "$RepoPath/releases" -Method Post -Headers $Hdr -Body $body `
      -ContentType 'application/json; charset=utf-8' -TimeoutSec 40 -ErrorAction Stop
  } catch {
    $detail = ''
    try {
      $sr = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
      $detail = $sr.ReadToEnd()
    } catch {}
    $msg = '创建 Release 失败: ' + $_.Exception.Message.Split([char]10)[0]
    if ($detail) { $msg += "`n  服务端返回: $detail" }
    $msg += "`n  提示: 400 常见原因是仓库没有任何 commit（tag 无处可指）"
    throw $msg
  }
  if (-not $r.id) { throw '创建 Release 返回里没有 id' }
  Write-Host ('      已创建 Release id=' + $r.id + '  tag=' + $r.tag_name)
  return $r.id
}

function Send-Attach($relId, $path) {
  if (-not (Test-Path $path)) { throw "文件不存在: $path" }
  $size = (Get-Item $path).Length
  Write-Host ('      上传 ' + (Split-Path $path -Leaf) + '  ' + [math]::Round($size/1MB,1) + 'MB')
  $out = & curl.exe -s -w '|||CODE=%{http_code}' -X POST "$RepoPath/releases/$relId/attach_files" `
    -H "Authorization: token $Token" -F "file=@$path" 2>&1
  $raw = ($out | Out-String)
  if ($raw -notmatch '\|\|\|CODE=(\d+)') { throw ('上传返回无法解析: ' + $raw.Substring(0,[Math]::Min(200,$raw.Length))) }
  $code = [int]$Matches[1]
  $json = $raw.Substring(0, $raw.IndexOf('|||CODE=')).Trim()
  # 只取第一个 { 到最后一个 } —— curl 输出可能夹带额外字符
  $li = $json.IndexOf('{')
  $ri = $json.LastIndexOf('}')
  if ($li -lt 0 -or $ri -le $li) { throw ("上传返回不是 JSON（HTTP $code）: " + $json.Substring(0,[Math]::Min(200,$json.Length))) }
  $json = $json.Substring($li, $ri - $li + 1)
  if ($code -ne 201 -and $code -ne 200) {
    throw ("上传附件失败 HTTP $code`n  服务端返回: " + $json.Substring(0,[Math]::Min(300,$json.Length)))
  }
  $j = $json | ConvertFrom-Json
  Write-Host ('      上传成功: ' + $j.name + '  ' + [math]::Round($j.size/1MB,1) + 'MB')
  return $j
}

switch ($Action) {
  'latest' {
    $r = Invoke-GiteeGet "$RepoPath/releases/latest"
    Write-Host ("tag=" + $r.tag_name + "  name=" + $r.name)
    foreach ($a in $r.assets) { Write-Host ('  ' + $a.name + '  ' + [math]::Round($a.size/1MB,1) + 'MB') }
  }

  'list' {
    $r = Invoke-GiteeGet "$RepoPath/releases?per_page=30"
    foreach ($x in $r) {
      $total = 0
      foreach ($a in $x.assets) { $total += $a.size }
      Write-Host ("{0,-10} {1,6} 个附件 {2,8:N1}MB  id={3}" -f $x.tag_name, $x.assets.Count, ($total/1MB), $x.id)
    }
  }

  'create' {
    if (-not $Tag) { throw '缺少 -Tag' }
    if (-not $Name) { $Name = $Tag }
    $null = New-Release $Tag $Name $Notes
  }

  'upload' {
    if (-not $Tag) { throw '缺少 -Tag' }
    if (-not $File) { throw '缺少 -File' }
    $rel = Get-ReleaseByTag $Tag
    if (-not $rel) { throw "找不到 Release: $Tag（先跑 create 或 publish）" }
    $null = Send-Attach $rel.id $File
  }

  'publish' {
    if (-not $Tag) { throw '缺少 -Tag' }
    if (-not $Name) { $Name = $Tag }
    if (-not $File) { throw '缺少 -File' }
    $rel = Get-ReleaseByTag $Tag
    if ($rel) {
      Write-Host ('      Release 已存在 id=' + $rel.id)
      $relId = $rel.id
    } else {
      $relId = New-Release $Tag $Name $Notes
    }
    $att = Send-Attach $relId $File
    $check = Invoke-GiteeGet "$RepoPath/releases/$relId"
    $found = $null
    foreach ($a in $check.assets) { if ($a.name -eq $att.name) { $found = $a } }
    if (-not $found) { throw '上传返回成功，但 Release 资产列表里找不到该文件（服务端未落盘）' }
    Write-Host ('      自检通过: ' + $found.name)
    Write-Host ('      下载地址: ' + $found.browser_download_url)
  }

  'verify' {
    if (-not $Tag) { throw '缺少 -Tag' }
    $rel = Get-ReleaseByTag $Tag
    if (-not $rel) { throw "Gitee 上没有 $Tag 这一版" }
    $apk = $null
    foreach ($a in $rel.assets) { if ($a.name -like '*.apk') { $apk = $a } }
    if (-not $apk) { throw "$Tag 下没有 .apk 资产" }
    Write-Host ('  tag=' + $rel.tag_name + '  apk=' + $apk.name + '  ' + [math]::Round(($apk.size/1MB),1) + 'MB')
    Write-Host ('  url=' + $apk.browser_download_url)
  }

  'download' {
    if (-not $Tag) { throw '缺少 -Tag' }
    $rel = Get-ReleaseByTag $Tag
    if (-not $rel) { throw "Gitee 上没有 $Tag 这一版" }
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    foreach ($a in $rel.assets) {
      if ($a.name -notlike '*.apk') { continue }
      $out = Join-Path $OutDir $a.name
      Write-Host ('  下载 ' + $a.name)
      Invoke-WebRequest -Uri $a.browser_download_url -OutFile $out -TimeoutSec 600 -UseBasicParsing
      Write-Host ('  sha256=' + (Get-FileHash $out -Algorithm SHA256).Hash.ToLower())
    }
  }
}