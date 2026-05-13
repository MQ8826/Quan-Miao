# gateway-watchdog-service.ps1
# Persistent watchdog - runs forever, restarts gateway if it dies
# Designed to be started via Startup folder shortcut (no terminal dependency)
# Part of: openclaw-1006-fix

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
