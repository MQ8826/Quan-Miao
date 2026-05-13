# ===========================
# OpenClaw Gateway 1006 Fix
# Uninstall Script
# ===========================
# Run: powershell -ExecutionPolicy Bypass -File uninstall.ps1

$ErrorActionPreference = "Stop"
$openclawDir = "$env:USERPROFILE\.openclaw"
$startupFolder = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup"

Write-Host ""
Write-Host "========================================" -ForegroundColor Yellow
Write-Host "  OpenClaw 1006 Fix Uninstaller"       -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow
Write-Host ""

# --- Stop watchdog ---

Write-Host "[1/4] Stopping watchdog processes..." -ForegroundColor Yellow
$watchdogs = Get-WmiObject Win32_Process -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like "*gateway-watchdog*" }

if ($watchdogs) {
    foreach ($w in $watchdogs) {
        Write-Host "  Stopping PID $($w.ProcessId)..." -ForegroundColor Gray
        Stop-Process -Id $w.ProcessId -Force -ErrorAction SilentlyContinue
    }
    Write-Host "  Watchdog stopped" -ForegroundColor Green
} else {
    Write-Host "  No watchdog running" -ForegroundColor Gray
}

# --- Stop gateway ---

Write-Host "[2/4] Checking gateway..." -ForegroundColor Yellow
$gatewayConn = Get-NetTCPConnection -LocalPort 18789 -State Listen -ErrorAction SilentlyContinue
if ($gatewayConn) {
    Write-Host "  Gateway is running on port 18789 (leave it running)" -ForegroundColor Gray
} else {
    Write-Host "  Gateway not running" -ForegroundColor Gray
}

# --- Remove startup shortcut ---

Write-Host "[3/4] Removing startup shortcut..." -ForegroundColor Yellow
$shortcutPath = Join-Path $startupFolder "OpenClaw Gateway.lnk"
if (Test-Path $shortcutPath) {
    Remove-Item $shortcutPath -Force
    Write-Host "  Removed: $shortcutPath" -ForegroundColor Green
} else {
    Write-Host "  Shortcut not found (already removed)" -ForegroundColor Gray
}

# --- Clean up deployed files ---

Write-Host "[4/4] Cleaning up deployed files..." -ForegroundColor Yellow
$filesToRemove = @(
    (Join-Path $openclawDir "gateway-watchdog-service.ps1"),
    (Join-Path $openclawDir "create-startup-shortcut.vbs")
)

foreach ($f in $filesToRemove) {
    if (Test-Path $f) {
        Remove-Item $f -Force
        Write-Host "  Removed: $f" -ForegroundColor Green
    } else {
        Write-Host "  Not found: $f" -ForegroundColor Gray
    }
}

# Keep watchdog.log for debugging
$logPath = Join-Path $openclawDir "watchdog.log"
if (Test-Path $logPath) {
    Write-Host "  Kept log file: $logPath (for debugging)" -ForegroundColor Gray
}

Write-Host ""
Write-Host "========================================" -ForegroundColor Yellow
Write-Host "  Uninstall Complete!"                    -ForegroundColor Yellow
Write-Host "========================================" -ForegroundColor Yellow
Write-Host ""
Write-Host "  Gateway is still running if it was active." -ForegroundColor Gray
Write-Host "  Watchdog.log preserved at: $logPath"        -ForegroundColor Gray
Write-Host ""
