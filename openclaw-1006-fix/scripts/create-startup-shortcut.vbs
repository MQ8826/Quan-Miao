' create-startup-shortcut.vbs
' Creates a startup shortcut for the OpenClaw Gateway watchdog
' Part of: openclaw-1006-fix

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
