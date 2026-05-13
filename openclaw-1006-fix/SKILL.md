---
name: openclaw-1006-fix
version: 1.0.0
description: OpenClaw Gateway disconnected (1006) 断连彻底解决方案。包含问题诊断、watchdog 守护进程、开机自启部署、验证测试的完整工作流。
tags: [openclaw, gateway, websocket, watchdog, windows]
agent_created: true
created: 2026-05-13
---

# OpenClaw Gateway 1006 断连彻底解决方案

## 适用场景

当 OpenClaw Gateway 频繁出现 `disconnected (1006): no reason` WebSocket 断连时使用。

## 问题根因

OpenClaw 内置配置热重载机制：检测到 `openclaw.json` 变更时会触发 `shutdown: gateway restarting`，但重启经常失败，进程直接退出且不再恢复。这是 1006 断连的根本原因。

## 解决方案概述

三件套防护：
1. **Watchdog 守护脚本** — 每 30 秒检测端口 18789，gateway 挂了自动拉起
2. **开机自启快捷方式** — 通过 Windows 启动文件夹，无需管理员权限
3. **日志记录** — 所有启动/恢复事件写入 `~/.openclaw/watchdog.log`

---

## 完整操作步骤

### 第一步：诊断问题

检查 gateway 是否真的挂了，以及查看断连原因：

```powershell
# 检查端口 18789 是否有进程在监听
Get-NetTCPConnection -LocalPort 18789 -State Listen -ErrorAction SilentlyContinue

# 如果没有输出，说明 gateway 已挂
# 查看是否有残留 node 进程
Get-Process -Name "node" -ErrorAction SilentlyContinue | Select-Object Id, StartTime
```

### 第二步：部署 Watchdog 守护脚本

将以下内容保存到 `~/.openclaw/gateway-watchdog-service.ps1`：

```powershell
# gateway-watchdog-service.ps1
# Persistent watchdog - runs forever, restarts gateway if it dies
# Designed to be started via Startup folder shortcut (no terminal dependency)

$port = 18789
$nodeExe = "C:\Program Files\nodejs\node.exe"
$entryJs  = "$env:APPDATA\npm\node_modules\openclaw\dist\entry.js"
$workDir  = "$env:USERPROFILE\.openclaw"
$checkInterval = 30  # Check every 30 seconds

function Start-Gateway {
    $env:TMPDIR = $env:TEMP
    try {
        $pInfo = New-Object System.Diagnostics.ProcessStartInfo
        $pInfo.FileName = $nodeExe
        $pInfo.Arguments = "`"$entryJs`" gateway --force"
        $pInfo.UseShellExecute = $false
        $pInfo.WorkingDirectory = $workDir
        $pInfo.CreateNoWindow = $true
        $p = [System.Diagnostics.Process]::Start($pInfo)
        $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        "[$ts] Gateway started PID=$($p.Id)" | Out-File "$workDir\watchdog.log" -Append -Encoding UTF8
    } catch {
        $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        "[$ts] Failed to start gateway: $_" | Out-File "$workDir\watchdog.log" -Append -Encoding UTF8
    }
}

# Initial check + start if needed
$existing = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
if (-not $existing) {
    Start-Gateway
    Start-Sleep -Seconds 15
}

# Main watchdog loop
while ($true) {
    Start-Sleep -Seconds $checkInterval
    $existing = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
    if (-not $existing) {
        $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        "[$ts] Gateway DOWN - restarting..." | Out-File "$workDir\watchdog.log" -Append -Encoding UTF8
        Start-Gateway
    }
}
```

**关键设计点：**
- 使用 `System.Diagnostics.ProcessStartInfo` + `CreateNoWindow=true` + `UseShellExecute=false` 创建完全脱离终端的进程
- **必须硬编码** `C:\Program Files\nodejs\node.exe`，不要用 `$env:ProgramFiles`（在 `-WindowStyle Hidden` 模式下该变量为空）
- 设置 `$env:TMPDIR = $env:TEMP`，因为某些 Node.js 依赖需要 TMPDIR 环境变量

### 第三步：部署开机自启快捷方式

将以下内容保存到 `~/.openclaw/create-startup-shortcut.vbs` 并执行：

```vbs
Set WshShell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

startupFolder = WshShell.SpecialFolders("Startup")
openclawDir = fso.BuildPath(WshShell.ExpandEnvironmentStrings("%USERPROFILE%"), ".openclaw")
watchdogScript = fso.BuildPath(openclawDir, "gateway-watchdog-service.ps1")
shortcutPath = fso.BuildPath(startupFolder, "OpenClaw Gateway.lnk")

' Delete old shortcut if exists
If fso.FileExists(shortcutPath) Then
    fso.DeleteFile shortcutPath
End If

Set shortcut = WshShell.CreateShortcut(shortcutPath)
shortcut.TargetPath = "powershell.exe"
shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & watchdogScript & """"
shortcut.WorkingDirectory = openclawDir
shortcut.WindowStyle = 7
shortcut.Description = "OpenClaw Gateway Watchdog (auto-restart)"
shortcut.Save

WScript.Echo "Done"
```

执行命令：
```powershell
cscript.exe "$env:USERPROFILE\.openclaw\create-startup-shortcut.vbs"
```

**为什么用 VBS 而不是 PowerShell 创建快捷方式？** PowerShell 的 `New-Object -ComObject WScript.Shell` 创建的 `.lnk` 文件有时在启动文件夹中不生效，VBS 更可靠。

**为什么用启动文件夹而不是计划任务/Windows 服务？** 计划任务 (`schtasks`) 和 Windows 服务注册都需要管理员权限，启动文件夹不需要。

### 第四步：验证部署

```powershell
# 1. 确认快捷方式已创建
Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\OpenClaw Gateway.lnk"

# 2. 手动启动 watchdog 测试
Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$env:USERPROFILE\.openclaw\gateway-watchdog-service.ps1`""

# 3. 等待 15 秒后检查 gateway 是否启动
Start-Sleep -Seconds 15
Get-NetTCPConnection -LocalPort 18789 -State Listen -ErrorAction SilentlyContinue

# 4. 破坏性测试：杀掉 node 进程，验证 watchdog 能在 30 秒内恢复
Stop-Process -Name "node" -Force -ErrorAction SilentlyContinue
# 等待 30-45 秒后再次检查
Start-Sleep -Seconds 45
Get-NetTCPConnection -LocalPort 18789 -State Listen -ErrorAction SilentlyContinue

# 5. 查看日志确认恢复过程
Get-Content "$env:USERPROFILE\.openclaw\watchdog.log" -Tail 10
```

---

## 日常维护

### 查看 watchdog 日志
```powershell
Get-Content "$env:USERPROFILE\.openclaw\watchdog.log" -Tail 20
```

### 手动重启整个链路
```powershell
# 杀掉 watchdog 和 gateway
Stop-Process -Name "powershell" -Force -ErrorAction SilentlyContinue  # 注意：这会杀掉所有 powershell
Stop-Process -Name "node" -Force -ErrorAction SilentlyContinue

# 更安全的方式：只杀 watchdog（通过 ID）
# 先找到 watchdog 的 PID，然后单独杀掉
Get-WmiObject Win32_Process | Where-Object { $_.CommandLine -like "*gateway-watchdog*" } | Select-Object ProcessId, CommandLine

# 重新启动
Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$env:USERPROFILE\.openclaw\gateway-watchdog-service.ps1`""
```

### 停止 watchdog（如需卸载）
```powershell
# 找到并杀掉 watchdog 进程
Get-WmiObject Win32_Process | Where-Object { $_.CommandLine -like "*gateway-watchdog*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# 删除启动快捷方式
Remove-Item "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\OpenClaw Gateway.lnk" -Force
```

---

## 已知限制与踩坑记录

| 问题 | 解决方案 |
|------|----------|
| `$env:ProgramFiles` 在 Hidden 模式下为空 | 硬编码 `C:\Program Files\nodejs\node.exe` |
| `start /b`、`nohup`、bash 后台进程随终端退出而死 | 必须用 `System.Diagnostics.ProcessStartInfo` + `CreateNoWindow=true` |
| `schtasks` 注册计划任务被拒绝访问 | 改用 Windows 启动文件夹，无需管理员权限 |
| `node-windows` 注册服务需管理员权限 | 放弃 Windows 服务方案，用 watchdog 替代 |
| PowerShell 的 COM 对象创建快捷方式有时不生效 | 改用 VBS 脚本创建 `.lnk` 文件 |
| OpenClaw 热重载 `shutdown: gateway restarting` 后进程不恢复 | watchdog 30 秒检测间隔自动拉起 |

---

## 文件清单

部署后 `~/.openclaw/` 目录应包含：
- `gateway-watchdog-service.ps1` — watchdog 守护脚本
- `create-startup-shortcut.vbs` — 快捷方式创建脚本
- `watchdog.log` — 运行日志（自动生成）

启动文件夹：
- `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\OpenClaw Gateway.lnk`
