# OpenClaw Gateway 1006 Fix

[![Windows](https://img.shields.io/badge/Platform-Windows-blue)](https://www.microsoft.com/windows)
[![PowerShell](https://img.shields.io/badge/Shell-PowerShell-5391FE)](https://learn.microsoft.com/en-us/powershell/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

> OpenClaw Gateway 频繁断连 `disconnected (1006): no reason` 的彻底解决方案。
> 无需管理员权限，30 秒自动恢复，开机自启。

## The Problem

OpenClaw 内置配置热重载机制：当检测到 `openclaw.json` 变更时，会触发 `shutdown: gateway restarting`。**但重启经常失败**，进程直接退出且不再恢复，导致 WebSocket 客户端收到 1006 断连。

```
[ERROR] disconnected (1006): no reason
[INFO]  shutdown started: gateway restarting
...  (进程消失，不再恢复)
```

## The Solution

三件套防护，零管理员权限：

```
┌─────────────┐     每30秒检测      ┌──────────────┐
│   Watchdog   │ ◄────────────────── │  Port 18789  │
│  (PowerShell)│ ── 挂了就拉起 ──►  │   Gateway     │
└──────┬───────┘                    └──────────────┘
       │ 开机自启 (Startup Folder)
       ▼
┌──────────────┐
│  Windows     │
│  Startup     │
└──────────────┘
```

| 组件 | 作用 | 权限要求 |
|------|------|----------|
| `gateway-watchdog-service.ps1` | 守护进程，30秒检测+自动拉起 | 无 |
| `create-startup-shortcut.vbs` | 创建开机自启快捷方式 | 无 |
| `install.ps1` | 一键部署脚本 | 无 |

## Quick Start

**一键部署**（推荐）：

```powershell
irm https://raw.githubusercontent.com/<your-username>/openclaw-1006-fix/main/scripts/install.ps1 | iex
```

或者手动操作：

```powershell
# 1. 下载或复制 scripts/ 目录到 ~/.openclaw/
git clone https://github.com/<your-username>/openclaw-1006-fix.git
Copy-Item -Recurse openclaw-1006-fix/scripts/* "$env:USERPROFILE\.openclaw\"

# 2. 运行安装脚本
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.openclaw\install.ps1"

# 3. 验证
Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\OpenClaw Gateway.lnk"
```

## How It Works

### 架构

```mermaid
flowchart TD
    A[Windows 开机] --> B[Startup 文件夹]
    B --> C[启动 Watchdog PowerShell]
    C --> D{端口 18789 在监听?}
    D -->|是| E[等待 30 秒]
    D -->|否| F[启动 Gateway 进程]
    F --> E
    E --> D

    G[OpenClaw 热重载] --> H[Gateway 进程退出]
    H --> I[Watchdog 检测到端口关闭]
    I --> F

    style A fill:#2563eb,color:#fff
    style F fill:#16a34a,color:#fff
    style H fill:#dc2626,color:#fff
```

### 关键设计决策

1. **`System.Diagnostics.ProcessStartInfo` + `CreateNoWindow=true`**
   - 不依赖终端存活，进程独立运行
   - `start /b`、`nohup` 等方案在 Windows 下都会随终端关闭而死

2. **硬编码 `C:\Program Files\nodejs\node.exe`**
   - `$env:ProgramFiles` 在 `-WindowStyle Hidden` 模式下为空
   - 这是 Windows 的已知行为，必须硬编码

3. **启动文件夹而非计划任务/服务**
   - `schtasks` 和 Windows 服务注册均需管理员权限
   - 启动文件夹对普通用户完全可用

4. **VBS 而非 PowerShell 创建快捷方式**
   - PowerShell `COMObject WScript.Shell` 创建的 `.lnk` 有时在启动文件夹中不生效
   - VBS 的 `CreateShortcut` 更可靠

## Project Structure

```
openclaw-1006-fix/
├── README.md                           # 本文件
├── LICENSE                             # MIT 许可证
├── SKILL.md                            # WorkBuddy Agent Skill 版本
├── scripts/
│   ├── install.ps1                     # 一键部署脚本
│   ├── uninstall.ps1                   # 一键卸载脚本
│   ├── gateway-watchdog-service.ps1    # Watchdog 守护脚本
│   └── create-startup-shortcut.vbs     # 开机自启快捷方式生成
```

## Scripts

### install.ps1

一键部署：复制脚本到 `~/.openclaw/`，创建启动快捷方式，启动 watchdog。

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1
```

### uninstall.ps1

一键卸载：停止 watchdog、删除启动快捷方式、清理部署文件。

```powershell
powershell -ExecutionPolicy Bypass -File uninstall.ps1
```

## Verification

部署后运行破坏性测试确认可靠性：

```powershell
# 确认 gateway 正在运行
Get-NetTCPConnection -LocalPort 18789 -State Listen

# 杀掉所有 node 进程
Stop-Process -Name "node" -Force

# 等 45 秒（watchdog 间隔 30 秒 + 启动时间）
Start-Sleep -Seconds 45

# 确认 gateway 已自动恢复
Get-NetTCPConnection -LocalPort 18789 -State Listen

# 查看日志
Get-Content "$env:USERPROFILE\.openclaw\watchdog.log" -Tail 10
```

## Troubleshooting

| 现象 | 排查 | 解决 |
|------|------|------|
| Watchdog 未启动 | 检查启动文件夹快捷方式是否存在 | 重新运行 `install.ps1` |
| Gateway 启动失败 | 查看 `watchdog.log` 中的错误 | 检查 node.exe 路径和 openclaw 安装 |
| 端口被其他程序占用 | `Get-NetTCPConnection -LocalPort 18789` | 修改 `gateway-watchdog-service.ps1` 中的 `$port` |
| 权限被拒绝 | `Get-ExecutionPolicy` | 脚本已使用 `-ExecutionPolicy Bypass` |
| 快捷方式不生效 | 用 VBS 脚本而非 PowerShell COM | 使用仓库中的 `create-startup-shortcut.vbs` |

## Known Limitations

- **仅支持 Windows**（watchdog 和 VBS 均为 Windows 专属）
- **默认 Node.js 安装路径**为 `C:\Program Files\nodejs\`，自定义安装需修改脚本
- **OpenClaw 默认端口**为 18789，如已修改需同步更新脚本中的 `$port` 变量
- **Watchdog 间隔 30 秒**，断连到恢复最多需要约 45 秒（30s 检测 + 15s 启动）

## Contributing

欢迎提交 Issue 和 PR：

1. Fork 本仓库
2. 创建特性分支：`git checkout -b feature/improvement`
3. 提交更改：`git commit -m 'Add some improvement'`
4. 推送分支：`git push origin feature/improvement`
5. 提交 Pull Request

## License

[MIT](LICENSE) - 自由使用、修改、分发。

---

**Note**: 本仓库与 OpenClaw 官方无关，是社区驱动的断连修复方案。
