# ============================================================
#  Prepare-Extract.ps1
#  从本机已安装的火绒中提取「火绒剑 / 安全分析工具」到 v5\ 或 v6\
#
#  用法: powershell -ExecutionPolicy Bypass -File .\Prepare-Extract.ps1
#        powershell -ExecutionPolicy Bypass -File .\Prepare-Extract.ps1 -Force
# ============================================================
param(
    [switch]$Force,          # 覆盖已有 v5\ / v6\
    [string]$InstallDir = '' # 手动指定火绒安装目录
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding(936) } catch {}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$DRV_SYS = "$env:SystemRoot\System32\drivers\sysdiag.sys"

function Say($m) { Write-Host $m }

function Find-Huorong {
    if ($InstallDir -and (Test-Path $InstallDir)) { return $InstallDir }

    $cands = @()
    foreach ($k in 'HKLM:\SOFTWARE\Huorong\Sysdiag','HKLM:\SOFTWARE\WOW6432Node\Huorong\Sysdiag') {
        $v = (Get-ItemProperty $k -ErrorAction SilentlyContinue).InstallPath
        if ($v) { $cands += $v }
    }
    $cands += @(
        'C:\Program Files\Huorong\Sysdiag',
        'C:\Program Files (x86)\Huorong\Sysdiag',
        'D:\Program Files\Huorong\Sysdiag',
        'E:\Program Files\Huorong\Sysdiag',
        'F:\Program Files\Huorong\Sysdiag',
        'F:\Program Files (x86)\Huorong\Sysdiag'
    )
    foreach ($c in $cands) {
        if ($c -and (Test-Path (Join-Path $c 'bin'))) { return $c }
    }
    return $null
}

Say ""
Say "============================================================"
Say "  火绒工具集 - 从本机提取二进制"
Say "============================================================"

$hr = Find-Huorong
if (-not $hr) {
    Say "[!] 没有找到火绒安装目录。"
    Say "    请确认已安装火绒，或用 -InstallDir 手动指定，例如："
    Say '    .\Prepare-Extract.ps1 -InstallDir "F:\Program Files (x86)\Huorong\Sysdiag"'
    Read-Host "按回车退出" | Out-Null
    exit 1
}
Say "安装目录: $hr"

$ver = ''
$vf = Join-Path $hr 'VERSION'
if (Test-Path $vf) { $ver = (Get-Content $vf -Raw).Trim() }
Say "版本文件: $ver"

$binSrc = Join-Path $hr 'bin'
$hasV5 = Test-Path (Join-Path $binSrc 'HRSword.exe')
$hasV6 = Test-Path (Join-Path $binSrc 'SecAnalysis.exe')

Say ""
Say ("检测到: 5.0 火绒剑 HRSword.exe    : {0}" -f $(if ($hasV5) { '有' } else { '无' }))
Say ("        6.0 安全分析工具 SecAnalysis.exe: {0}" -f $(if ($hasV6) { '有' } else { '无' }))

if (-not $hasV5 -and -not $hasV6) {
    Say "[!] bin 目录里既没有 HRSword.exe 也没有 SecAnalysis.exe，无法提取。"
    Read-Host "按回车退出" | Out-Null
    exit 1
}

# 驱动
$drvSrc = $null
if (Test-Path $DRV_SYS) { $drvSrc = $DRV_SYS }
else {
    foreach ($n in 'sysdiag.sys','sysdiag_win10.sys') {
        $p = Join-Path $hr "drivers\$n"
        if (Test-Path $p) { $drvSrc = $p; break }
        $p2 = Join-Path $hr $n
        if (Test-Path $p2) { $drvSrc = $p2; break }
    }
}
if ($drvSrc) {
    $di = Get-Item $drvSrc
    Say ("驱动源  : {0}  ({1} B, v{2})" -f $drvSrc, $di.Length, $di.VersionInfo.FileVersion)
} else {
    Say "[!] 没找到 sysdiag.sys（System32\drivers 和安装目录都没有）"
}

function Prepare-Target {
    param([string]$Gen, [string]$ExeName)

    $dir = Join-Path $root $Gen
    $binDir = Join-Path $dir 'bin'
    $drvDir = Join-Path $dir 'drivers'

    if ((Test-Path $binDir) -and -not $Force) {
        $n = (Get-ChildItem $binDir -File | Measure-Object).Count
        if ($n -gt 0) {
            Say ""
            Say "[i] $Gen\bin 已存在（$n 个文件），跳过。要重提取请加 -Force"
            return
        }
    }

    Say ""
    Say "[.] 提取 $Gen ..."
    New-Item -ItemType Directory -Force -Path $binDir, $drvDir | Out-Null

    if ($Force) {
        Get-ChildItem $binDir -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    }

    Copy-Item (Join-Path $binSrc '*') $binDir -Recurse -Force
    $cnt = (Get-ChildItem $binDir -File | Measure-Object).Count
    $size = (Get-ChildItem $binDir -File | Measure-Object Length -Sum).Sum / 1MB
    Say ("      bin: {0} 个文件, {1:N1} MB" -f $cnt, $size)

    if ($drvSrc) {
        Copy-Item $drvSrc (Join-Path $drvDir 'sysdiag.sys') -Force
        $d = Get-Item (Join-Path $drvDir 'sysdiag.sys')
        Say ("      驱动: sysdiag.sys {0} B  v{1}" -f $d.Length, $d.VersionInfo.FileVersion)
    }

    $exe = Join-Path $binDir $ExeName
    if (Test-Path $exe) {
        Say ("      [OK] {0}" -f $exe)
    } else {
        Say ("      [!] 缺少 {0}" -f $ExeName)
    }
}

if ($hasV5) {
    Prepare-Target -Gen 'v5' -ExeName 'HRSword.exe'
}
if ($hasV6) {
    Prepare-Target -Gen 'v6' -ExeName 'SecAnalysis.exe'
}

Say ""
Say "============================================================"
Say "  提取完成。现在可以运行："
Say "    HuorongTools.cmd       （自动模式）"
Say "    HuorongTools-菜单.cmd  （手动选择）"
Say "============================================================"
Say ""
Say "提示：5.0 和 6.0 各自需要对应版本的火绒才能提取。"
Say "      若只装了一个版本，另一个目录需要装另一个版本后再跑一次本脚本。"
Say ""
Read-Host "按回车退出" | Out-Null
