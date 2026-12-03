# ============================================================
#  火绒工具集 - 统一启动器
#  火绒剑 5.0 (HRSword)  /  安全分析工具 6.0 (SecAnalysis)
#
#  两者共用 C:\Windows\System32\drivers\sysdiag.sys（服务名 sysdiag），
#  驱动版本互斥：5.0=v1.0.0.0(405,648B)  6.0=v6.0.0.3(561,840B)
#  本脚本负责：检测 -> 推荐 -> 换驱动 -> 启动
# ============================================================
param(
    [switch]$DryRun,        # 只分析不执行
    [switch]$Auto,          # 按推荐自动执行
    [ValidateSet('v5','v6','')][string]$Choose = '',
    [switch]$NoStart        # 只切驱动，不启动程序
)

$ErrorActionPreference = 'SilentlyContinue'
# 保证中文输出与 936 控制台匹配
try { [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding(936) } catch {}
try { $OutputEncoding = [System.Text.Encoding]::GetEncoding(936) } catch {}
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

$DRV_TARGET = "$env:SystemRoot\System32\drivers\sysdiag.sys"
$V5_EXE = Join-Path $root 'v5\bin\HRSword.exe'
$V6_EXE = Join-Path $root 'v6\bin\SecAnalysis.exe'
$V5_DRV = Join-Path $root 'v5\drivers\sysdiag.sys'
$V6_DRV = Join-Path $root 'v6\drivers\sysdiag.sys'

$log = Join-Path $root 'HuorongTools.log'
function W($msg) { $msg; Add-Content -Path $log -Value $msg -Encoding UTF8 }

# ---------------- 基础检测 ----------------
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-TargetDriver {
    if (-not (Test-Path $DRV_TARGET)) {
        return [pscustomobject]@{ Exists = $false; Version = ''; Size = 0; Gen = 'none' }
    }
    $f = Get-Item $DRV_TARGET
    $ver = $f.VersionInfo.FileVersion
    $gen = 'unknown'
    if ($f.Length -eq 405648 -or $ver -like '1.*') { $gen = 'v5' }
    elseif ($f.Length -eq 561840 -or $ver -like '6.*') { $gen = 'v6' }
    return [pscustomobject]@{ Exists = $true; Version = $ver; Size = $f.Length; Gen = $gen }
}

function Get-DrvSvc {
    $svc = Get-Service -Name sysdiag -ErrorAction SilentlyContinue
    return $svc
}

function Get-HuorongState {
    $procs = @()
    foreach ($n in 'HipsDaemon','HipsTray','HipsMain','wsctrlsvc','usysdiag') {
        $p = Get-Process -Name $n -ErrorAction SilentlyContinue
        if ($p) { $procs += $n }
    }
    $svc = Get-Service -Name HipsDaemon -ErrorAction SilentlyContinue
    return [pscustomobject]@{
        Procs = $procs
        DaemonSvc = $svc
        Running = ($procs.Count -gt 0) -or ($svc -and $svc.Status -eq 'Running')
    }
}

# ---------------- 驱动操作 ----------------
function Stop-Driver {
    $svc = Get-DrvSvc
    if (-not $svc) { W "  [i] sysdiag 服务不存在，无需停止"; return $true }

    W "  [.] 停止 sysdiag 服务..."
    $out = & sc.exe stop sysdiag 2>&1
    $out | ForEach-Object { W "      $_" }
    Start-Sleep -Seconds 2

    $svc.Refresh()
    if ($svc.Status -eq 'Stopped') { W "  [OK] 已停止"; return $true }

    # 再试一次（等驱动释放）
    & sc.exe stop sysdiag 2>&1 | ForEach-Object { W "      $_" }
    Start-Sleep -Seconds 3
    $svc = Get-DrvSvc
    if ($svc -and $svc.Status -eq 'Stopped') { W "  [OK] 已停止"; return $true }

    W "  [!] 无法停止 sysdiag（错误 1052 = 服务不接受停止控制，多为火绒自保护）"
    return $false
}

function Remove-DriverSvc {
    $svc = Get-DrvSvc
    if (-not $svc) { W "  [i] 服务不存在"; return $true }
    W "  [.] 删除 sysdiag 服务..."
    & sc.exe delete sysdiag 2>&1 | ForEach-Object { W "      $_" }
    Start-Sleep -Seconds 1
    if (Get-DrvSvc) { W "  [!] 删除失败（可能被占用）"; return $false }
    W "  [OK] 已删除"
    return $true
}

function Install-Driver {
    param([string]$Gen)

    $srcDrv = if ($Gen -eq 'v5') { $V5_DRV } else { $V6_DRV }
    $label  = if ($Gen -eq 'v5') { '5.0 (v1.0.0.0)' } else { '6.0 (v6.0.0.3)' }

    if (-not (Test-Path $srcDrv)) { W "  [!] 缺少驱动文件: $srcDrv"; return $false }

    W "  [.] 安装 $label 驱动..."

    # 备份现有驱动
    if (Test-Path $DRV_TARGET) {
        $old = Get-TargetDriver
        $bak = "$DRV_TARGET.bak-$($old.Gen)"
        if (-not (Test-Path $bak)) {
            Copy-Item $DRV_TARGET $bak -Force
            W "      已备份原驱动 -> $(Split-Path $bak -Leaf)"
        }
    }

    Copy-Item $srcDrv $DRV_TARGET -Force
    if (-not (Test-Path $DRV_TARGET)) { W "  [!] 复制驱动失败"; return $false }

    $n = Get-TargetDriver
    W "      已放入: $($n.Version) / $($n.Size) B"

    # 重建服务（统一用 demand，避免开机残留影响另一版本）
    & sc.exe create sysdiag type= kernel start= demand error= normal binPath= "system32\DRIVERS\sysdiag.sys" DisplayName= "Huorong SysDiag Core" 2>&1 |
        ForEach-Object { W "      $_" }
    Start-Sleep -Milliseconds 500

    W "  [.] 启动驱动..."
    & sc.exe start sysdiag 2>&1 | ForEach-Object { W "      $_" }
    Start-Sleep -Seconds 2

    $svc = Get-DrvSvc
    if ($svc -and $svc.Status -eq 'Running') {
        W "  [OK] 驱动已运行"
        return $true
    }

    W "  [!] 驱动启动失败。常见原因："
    W "      - 错误 577 / 0x8007041D：驱动签名不受信任（Win7 x64 需 KB3033929）"
    W "      - 错误 1275：驱动被策略阻止（安全启动 / HVCI / 驱动阻止列表）"
    W "      - 错误 5：权限不足"
    W "      - 错误 1058：服务被禁用"
    return $false
}

# ---------------- 推荐逻辑 ----------------
function Get-Recommendation {
    param($drv, $hz, $osBuild, $is64)

    # Win7/8/8.1 只有 5.0 能跑（6.0 需要 Win10+）
    if ($osBuild -lt 10240) { return 'v5' }

    # 装了 6.0 火绒本体 -> 6.0 驱动就是它的，优先 6.0
    if ($hz.Running) {
        $daemon = Get-Process -Name HipsDaemon -ErrorAction SilentlyContinue
        if ($daemon) { return 'v6' }
    }

    # 当前驱动已是某版本 -> 直接用它，免切换
    if ($drv.Gen -eq 'v5' -or $drv.Gen -eq 'v6') { return $drv.Gen }

    # 默认 6.0（功能更新、界面更完整）
    return 'v6'
}

function Start-Tool {
    param([string]$Gen)
    if ($Gen -eq 'v5') {
        if (-not (Test-Path $V5_EXE)) { W "  [!] 缺少 $V5_EXE"; return }
        W "  [.] 启动 火绒剑 5.0 ..."
        Start-Process -FilePath $V5_EXE
    } else {
        if (-not (Test-Path $V6_EXE)) { W "  [!] 缺少 $V6_EXE"; return }
        W "  [.] 启动 安全分析工具 6.0 ..."
        Start-Process -FilePath $V6_EXE
    }
    Start-Sleep -Seconds 5
    $procs = if ($Gen -eq 'v5') { Get-Process -Name HRSword -ErrorAction SilentlyContinue }
             else { Get-Process -Name SecAnalysis -ErrorAction SilentlyContinue }
    if ($procs) {
        foreach ($p in $procs) {
            W ("  [OK] 进程 PID {0}，窗口标题: [{1}]" -f $p.Id, $p.MainWindowTitle)
        }
        if ($procs[0].MainWindowTitle -match '初始化错误|错误') {
            W "  [!] 出现初始化错误 —— 驱动版本与程序不匹配，或 bin 文件不全"
        }
    } else {
        W "  [!] 进程未存活：可能单实例冲突、驱动不匹配或文件缺失"
    }
}

# ---------------- 主流程 ----------------
W ""
W "============================================================"
W "  火绒工具集 - 统一启动器"
W "============================================================"

$isAdmin = Test-Admin
$os = Get-WmiObject Win32_OperatingSystem
$osBuild = [int]$os.BuildNumber
$drv = Get-TargetDriver
$hz  = Get-HuorongState
$svc = Get-DrvSvc
$rec = Get-Recommendation -drv $drv -hz $hz -osBuild $osBuild -is64 $true

$v5ok = Test-Path $V5_EXE
$v6ok = Test-Path $V6_EXE

$drvText = if ($drv.Exists) { "$($drv.Version) / $($drv.Size) B  [$($drv.Gen) 版]" } else { "未找到" }
$svcText = if ($svc) { $svc.Status }
           elseif ($drv.Exists -and $hz.Running) { "无 SCM 服务（由火绒直接加载）" }
           elseif ($drv.Exists) { "无 SCM 服务（驱动文件在，未加载）" }
           else { "服务不存在" }

W ""
W ("系统      : {0} (Build {1})" -f $os.Caption, $osBuild)
W ("管理员    : {0}" -f $isAdmin)
W ("当前驱动  : {0}" -f $drvText)
W ("驱动服务  : {0}" -f $svcText)
W ("火绒进程  : {0}" -f (($hz.Procs -join ', ') -replace '^$','无'))
W ""
W ("5.0 火绒剑 (HRSword)          : {0}" -f $(if ($v5ok) { "存在" } else { "缺失" }))
W ("6.0 安全分析工具 (SecAnalysis) : {0}" -f $(if ($v6ok) { "存在" } else { "缺失" }))
W ""
W ("推荐      : {0}" -f $(if ($rec -eq 'v5') { "5.0 火绒剑（Win7/8 或当前驱动为 5.0）" } else { "6.0 安全分析工具（Win10+ 或当前驱动为 6.0）" }))
W ""

if (-not $isAdmin) {
    W "[!] 当前不是管理员，切换驱动/启动程序需要提权。"
    if (-not $DryRun) {
        W "[.] 正在请求提权..."
        try {
            $argList = @('-NoProfile','-ExecutionPolicy','Bypass','-File', $MyInvocation.MyCommand.Path)
            if ($Choose) { $argList += @('-Choose', $Choose) }
            if ($Auto)   { $argList += '-Auto' }
            if ($NoStart){ $argList += '-NoStart' }
            Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs -ErrorAction Stop
            W "[OK] 已在新窗口继续。"
        } catch {
            W "[!] 提权失败: $($_.Exception.Message)"
            W "    请右键 HuorongTools.cmd -> 以管理员身份运行"
        }
        W ""
        if (-not $Auto) { Read-Host "按回车退出" | Out-Null }
        return
    }
}

# 选择
$choice = $Choose
if ($DryRun -and -not $choice) { $choice = $rec }
if (-not $choice) {
    if ($Auto) {
        $choice = $rec
        W "[A] 自动模式：使用推荐 $choice"
    } else {
        W "请选择要运行的工具："
        W "  [1] 5.0 火绒剑 (HRSword)"
        W "  [2] 6.0 安全分析工具 (SecAnalysis)"
        W "  [3] 只切换驱动，不启动程序"
        W "  [4] 仅诊断（不改变任何东西）"
        W ("  [A] 自动（推荐 {0}）" -f $rec)
        W "  [Q] 退出"
        $ans = Read-Host "输入"
        switch ($ans.Trim().ToUpper()) {
            '1' { $choice = 'v5' }
            '2' { $choice = 'v6' }
            '3' { $choice = 'switch' }
            '4' { $choice = 'diag' }
            'A' { $choice = $rec }
            default { W "已退出"; return }
        }
    }
}

if ($choice -eq 'diag') { W ""; W "仅诊断模式，结束。"; if (-not $Auto) { Read-Host "按回车退出" | Out-Null }; return }

$needSwitch = $true
if ($choice -eq 'switch') {
    $target = if ($drv.Gen -eq 'v5') { 'v6' } else { 'v5' }
    W ""
    W ("[.] 仅切换驱动：当前 {0} -> 目标 {1}" -f $drv.Gen, $target)
} else {
    $target = $choice
    $needSwitch = ($drv.Gen -ne $target)
    W ""
    if ($needSwitch) { W ("[.] 需要切换驱动：{0} -> {1}" -f $drv.Gen, $target) }
    else { W ("[.] 驱动已匹配（{0}），无需切换" -f $target) }
}

if ($DryRun) {
    W ""
    W "[DryRun] 计划："
    W ("  驱动切换: {0}" -f $needSwitch)
    W ("  目标版本: {0}" -f $target)
    W ("  目标程序: {0}" -f $(if ($target -eq 'v5') { $V5_EXE } else { $V6_EXE }))
    W "[DryRun] 不执行任何更改。"
    return
}

if ($needSwitch) {
    if ($hz.Running) {
        W ""
        W "[!] 检测到火绒本体正在运行："
        W ("    {0}" -f ($hz.Procs -join ', '))
        W "    火绒自保护会拦截驱动停止/替换，请先从托盘右键退出火绒，再重试。"
        W "    （或者：只在装了对应版本火绒的机器上用对应工具）"
        if (-not $Auto) { Read-Host "按回车退出" | Out-Null }
        return
    }

    W ""
    W "[1/3] 停止并卸载旧驱动"
    if (-not (Stop-Driver)) {
        W "[!] 停止驱动失败，中止。"
        if (-not $Auto) { Read-Host "按回车退出" | Out-Null }
        return
    }
    if (-not (Remove-DriverSvc)) {
        W "[!] 删除服务失败，中止（重启后再试）。"
        if (-not $Auto) { Read-Host "按回车退出" | Out-Null }
        return
    }

    W ""
    W "[2/3] 安装目标驱动"
    if (-not (Install-Driver -Gen $target)) {
        W "[!] 驱动安装失败，中止。"
        if (-not $Auto) { Read-Host "按回车退出" | Out-Null }
        return
    }
} else {
    W ""
    W "[1/3] 驱动已匹配，跳过切换"
    W "[2/3] 跳过安装"
}

W ""
W "[3/3] 启动程序"
if ($NoStart) {
    W "  （-NoStart：已跳过启动）"
} elseif ($choice -eq 'switch') {
    W ("  只切驱动，未启动程序。现在可以手动运行：{0}" -f $(if ($target -eq 'v5') { $V5_EXE } else { $V6_EXE }))
} else {
    Start-Tool -Gen $target
}

W ""
W "完成。日志: $log"
if (-not $Auto) { Read-Host "按回车退出" | Out-Null }
