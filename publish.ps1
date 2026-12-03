# ============================================================
#  publish.ps1  —  一键发布到 GitHub
#
#  用法:
#    $env:GH_TOKEN = "ghp_xxx"        # classic PAT，勾 repo 权限
#    powershell -ExecutionPolicy Bypass -File .\publish.ps1
#
#  或直接:
#    powershell -ExecutionPolicy Bypass -File .\publish.ps1 -Token ghp_xxx
#
#  可选参数:
#    -RepoName huorong-tools    仓库名
#    -Visibility public|private 可见性
#    -Tag v1.0.0                发布标签
#    -Asset <zip 路径>          要上传到 Release 的包
# ============================================================
param(
    [string]$Token = $env:GH_TOKEN,
    [string]$RepoName = 'huorong-tools',
    [ValidateSet('public','private')][string]$Visibility = 'public',
    [string]$Description = '火绒工具集统一启动器：5.0 火绒剑 + 6.0 安全分析工具，自动检测版本、切换驱动并启动',
    [string]$Tag = 'v1.0.0',
    [string]$Asset = 'G:\DSH-Sandbox\HuorongTools-allinone.zip',
    [string]$AssetName = 'HuorongTools-allinone.zip'
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding(936) } catch {}

$repo = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $repo

function Say($m) { Write-Host $m }
function Die($m) { Write-Host "[X] $m" -ForegroundColor Red; exit 1 }

if (-not $Token) {
    Say "缺少 Token。请二选一："
    Say '  1) $env:GH_TOKEN = "ghp_xxx"; .\publish.ps1'
    Say '  2) .\publish.ps1 -Token ghp_xxx'
    Say ""
    Say "生成 Token: https://github.com/settings/tokens/new  (勾 repo)"
    exit 2
}

$H = @{
    Authorization = "token $Token"
    Accept        = 'application/vnd.github+json'
    'User-Agent'  = 'huorong-tools-publisher'
}

# ---------- 1. 验证身份 ----------
Say ""
Say "============================================================"
Say "  发布到 GitHub"
Say "============================================================"
try {
    $me = Invoke-RestMethod -Uri 'https://api.github.com/user' -Headers $H -Method Get
} catch {
    Die "Token 无效或网络不通: $($_.Exception.Message)"
}
$owner = $me.login
Say ("账号    : {0}" -f $owner)

# ---------- 2. 创建仓库 ----------
Say ("[1/4] 创建仓库 {0}/{1} ..." -f $owner, $RepoName)
$body = @{
    name        = $RepoName
    description = $Description
    private     = ($Visibility -eq 'private')
    has_issues  = $true
    has_wiki    = $false
} | ConvertTo-Json

$created = $false
try {
    $r = Invoke-RestMethod -Uri 'https://api.github.com/user/repos' -Headers $H -Method Post -Body $body -ContentType 'application/json'
    Say ("      [OK] 已创建: {0}" -f $r.html_url)
    $created = $true
} catch {
    $code = $_.Exception.Response.StatusCode.value__
    if ($code -eq 422) {
        Say "      [i] 仓库已存在，沿用"
        $r = Invoke-RestMethod -Uri "https://api.github.com/repos/$owner/$RepoName" -Headers $H -Method Get
    } else {
        Die "创建仓库失败 (HTTP $code): $($_.Exception.Message)"
    }
}

# ---------- 3. 推送代码 ----------
Say "[2/4] 推送代码 ..."
$remoteUrlAuth = "https://$owner`:$Token@github.com/$owner/$RepoName.git"
$remoteUrlClean = "https://github.com/$owner/$RepoName.git"

if ((& git remote) -contains 'origin') { & git remote remove origin }
& git remote add origin $remoteUrlAuth
& git branch -M main

$push = & git push -u origin main --force 2>&1
$push | ForEach-Object { Say "      $_" }
if ($LASTEXITCODE -ne 0) {
    & git remote set-url origin $remoteUrlClean
    Die "git push 失败（检查 Token 权限是否含 repo / workflow）"
}
& git remote set-url origin $remoteUrlClean
Say "      [OK] 已推送，remote 已还原为无 token 地址"

# ---------- 4. 创建 Release ----------
Say ("[3/4] 创建 Release {0} ..." -f $Tag)
$relBody = @{
    tag_name         = $Tag
    target_commitish = 'main'
    name             = "$Tag - 火绒工具集统一启动器"
    body             = @"
## 火绒工具集统一启动器 $Tag

把 **5.0 火绒剑（HRSword）** 和 **6.0 安全分析工具（SecAnalysis）** 放在同一目录，
双击一次自动完成：检测系统 → 推荐版本 → 切换驱动 → 启动程序。

### 包含
- `HuorongTools.cmd` / `HuorongTools-菜单.cmd` / `HuorongTools.ps1`
- `v5\`（HRSword 5.0 + sysdiag.sys v1.0.0.0）
- `v6\`（SecAnalysis 6.0 + sysdiag.sys v6.0.0.3）
- `Prepare-Extract.ps1`（自行从本机火绒提取二进制）

### 说明
- 两个工具共用 `%SystemRoot%\System32\drivers\sysdiag.sys`，驱动版本互斥，本工具负责自动切换
- Win7/8 推荐 5.0，Win10/11 推荐 6.0
- 切换驱动时需先退出火绒本体（自保护会拦截）
- 火绒二进制版权归北京火绒所有，本 Release 仅供个人本机分析使用
"@
    draft     = $false
    prerelease= $false
} | ConvertTo-Json

try {
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$owner/$RepoName/releases" -Headers $H -Method Post -Body $relBody -ContentType 'application/json'
    Say ("      [OK] {0}" -f $rel.html_url)
} catch {
    $code = $_.Exception.Response.StatusCode.value__
    if ($code -eq 422) {
        Say "      [i] 该 tag 的 Release 已存在，跳过创建"
        $rel = (Invoke-RestMethod -Uri "https://api.github.com/repos/$owner/$RepoName/releases/tags/$Tag" -Headers $H -Method Get)
    } else {
        Die "创建 Release 失败 (HTTP $code): $($_.Exception.Message)"
    }
}

# ---------- 5. 上传附件 ----------
if (Test-Path $Asset) {
    Say ("[4/4] 上传附件 {0} ({1:N1} MB) ..." -f (Split-Path $Asset -Leaf), ((Get-Item $Asset).Length/1MB))
    $uploadUrl = ($rel.upload_url -replace '\{\?name,label\}', '') + "?name=$AssetName"
    try {
        $up = Invoke-RestMethod -Uri $uploadUrl -Headers $H -Method Post -InFile $Asset -ContentType 'application/octet-stream'
        Say ("      [OK] {0}" -f $up.browser_download_url)
    } catch {
        Say ("      [!] 上传失败: {0}" -f $_.Exception.Message)
        Say "      可手动到 Release 页面拖拽上传"
    }
} else {
    Say ("[4/4] 附件不存在，跳过: {0}" -f $Asset)
}

Say ""
Say "============================================================"
Say "  完成"
Say ("  仓库: https://github.com/{0}/{1}" -f $owner, $RepoName)
Say ("  发布: https://github.com/{0}/{1}/releases/tag/{2}" -f $owner, $RepoName, $Tag)
Say "============================================================"
