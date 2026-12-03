# 火绒工具集统一启动器（HRSword 5.0 + SecAnalysis 6.0）

一个 Windows 启动器：把火绒 **5.0 火绒剑** 和 **6.0 安全分析工具** 放在同一目录，
双击一次自动完成 **检测系统 → 推荐版本 → 切换驱动 → 启动程序**。

> 本项目**只包含启动器脚本**，不含任何火绒二进制文件。
> 二进制请用仓库里的 `Prepare-Extract.ps1` 从你自己机器上已安装的火绒中提取，
> 或从 [Releases](../../releases) 下载打包好的版本（如提供）。

---

## 为什么需要这个启动器

两个工具不是同一程序，却共用同一份内核驱动，**互斥**：

| | 5.0 火绒剑 | 6.0 安全分析工具 |
|---|---|---|
| 程序 | `bin\HRSword.exe`（x86） | `bin\SecAnalysis.exe`（x64） |
| 页签 | 系统 / 进程 / 启动项 / 内核 / 钩子扫描 / 服务 / 驱动 / 网络 / 文件 / 注册表 | 监控 / 启动项 / 网络 / 系统诊断 / 日志 |
| 驱动 | `%SystemRoot%\System32\drivers\sysdiag.sys` **v1.0.0.0**（405,648 B） | 同一路径 **v6.0.0.3**（561,840 B） |
| 服务名 / 设备 | `sysdiag` / `\Device\SysDiag::IOKit` | 相同 |

驱动只能存在一份。**跑 5.0 就要 5.0 驱动，跑 6.0 就要 6.0 驱动**，版本不对时程序会弹
「初始化错误 / 错误号：-1」或干脆不出窗口 —— 这就是"先跑 5.0 正常、再跑 6.0 打不开"的原因。

本启动器就是来消除这个手工切换的。

---

## 目录结构

```
HuorongTools\
├─ HuorongTools.cmd          ← 双击：自动模式（推荐版本直接跑）
├─ HuorongTools-菜单.cmd     ← 手动选择版本
├─ HuorongTools.ps1          主逻辑
├─ Prepare-Extract.ps1       从本机已装火绒中提取二进制（生成 v5/ v6/）
├─ HuorongTools.log          运行日志（自动生成）
├─ v5\                       运行 Prepare-Extract.ps1 后生成
│  ├─ bin\                   HRSword.exe + 组件
│  └─ drivers\sysdiag.sys    v1.0.0.0
└─ v6\
   ├─ bin\                   SecAnalysis.exe + 组件
   └─ drivers\sysdiag.sys    v6.0.0.3
```

---

## 用法

### 1. 先准备二进制

```powershell
# 以管理员身份运行 PowerShell
powershell -ExecutionPolicy Bypass -File .\Prepare-Extract.ps1
```

脚本会读注册表定位火绒安装目录，按版本把所需文件复制到 `v5\` / `v6\`：

| 来源版本 | 复制内容 |
|---|---|
| 5.x（含 `bin\HRSword.exe`） | `HRSword.exe` + `uactmon/libxsse/daemon/usysdiag/selfprot.dll` + 全量 `bin` + `sysdiag.sys` |
| 6.x（含 `bin\SecAnalysis.exe`） | `SecAnalysis.exe` + 依赖 DLL + `secanalysisui.ui` + `sysdiag.sys` |

两个版本都装上火绒的机器很少见，通常跑两次（先装 5.0 提取，再装 6.0 提取），
或者从 [Releases](../../releases) 下载已打包好的 `v5\` `v6\`。

### 2. 启动

```cmd
:: 自动：检测 → 推荐 → 换驱动 → 启动
HuorongTools.cmd

:: 手动选版本
HuorongTools-菜单.cmd
```

### 3. 命令行

```cmd
powershell -File HuorongTools.ps1 -Auto              :: 按推荐自动执行
powershell -File HuorongTools.ps1 -Choose v5         :: 强制 5.0 火绒剑
powershell -File HuorongTools.ps1 -Choose v6 -NoStart:: 只换驱动不启动
powershell -File HuorongTools.ps1 -DryRun            :: 只看诊断结果，不改系统
```

---

## 推荐逻辑

| 检测项 | 判断 |
|---|---|
| 系统 Build | `< 10240`（Win7/8/8.1）→ 推荐 **5.0**；Win10+ → 推荐 **6.0** |
| 当前 `sysdiag.sys` | 405,648 B = v5；561,840 B = v6；**已是哪个版本就优先用哪个**（免切换） |
| `sysdiag` 服务 | 存在则 stop → delete → 重建；不存在直接装 |
| 火绒本体（HipsDaemon/HipsTray） | 在运行 → **中止并提示**（自保护会拦截驱动操作） |

切换流程：`sc stop` → `sc delete` → 备份旧驱动为 `sysdiag.sys.bak-*` → 写入目标驱动 →
`sc create ... start= demand` → `sc start` → 启动程序。

---

## 已知限制

| 情况 | 说明 |
|---|---|
| 火绒本体在运行 | 自保护拦截 `sc stop`（错误 1052）/`sc delete`（错误 5），脚本会中止并提示先退出火绒 |
| 装了 6.0 火绒 | 其 `HipsDaemon` 直接用 `NtLoadDriver` 加载驱动，`Get-Service sysdiag` 甚至显示"不存在"；此环境切 5.0 不可行 |
| Win7 x64 | 驱动为 SHA256 签名，需 **KB3033929**，否则 `sc start` 报 577；可 `bcdedit /set testsigning on` 后重启 |
| 驱动被策略阻止 | 错误 1275，检查安全启动 / 内存完整性(HVCI) |
| 单实例 | 每个工具同时只能开一个，二次启动静默退出 |
| 驱动残留 | 切换过驱动后 `System32\drivers` 下会留 `sysdiag.sys.bak-*`，可手动清理 |

---

## 免责声明

- 本仓库只提供**启动器脚本**，不含、不分发任何火绒二进制文件。
- 火绒剑 / 安全分析工具 / `sysdiag.sys` 的版权归 **北京火绒网络科技有限公司** 所有。
- 二进制由使用者从自己合法安装的软件中提取，仅供**本机分析、故障排查**等个人用途；
  请勿用于商业分发，也不要上传到公开仓库（容易被 DMCA 下架）。
- 修改驱动/服务属于系统级操作，请先在虚拟机验证。

## License

脚本部分：MIT（见 [LICENSE](LICENSE)）。火绒二进制不在此授权范围内。
