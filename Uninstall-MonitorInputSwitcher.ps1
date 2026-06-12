<#
.SYNOPSIS
Uninstall the Direct Monitor Input Switcher.

.DESCRIPTION
Removes the scheduled task, stops any running hotkey service, and deletes the installed folder.
#>

param(
    [string]$InstallPath = "C:\ProgramData\DirectMonitorInputSwitcher"
)

function Test-IsAdministrator {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-Log {
    param([string]$Message)
    $time = Get-Date -Format 'HH:mm:ss'
    Write-Host "[$time] $Message"
}

if (-not (Test-IsAdministrator)) {
    throw 'This uninstaller must be run as Administrator.'
}

$installPath = [System.IO.Path]::GetFullPath($InstallPath)
$taskName = 'DirectMonitorInputSwitcher Hotkeys'
$configPath = Join-Path $installPath 'monitor-input-switcher-config.json'

Write-Log "Removing scheduled task '$taskName'."
try {
    cmd.exe /c "schtasks /Delete /TN \"$taskName\" /F" | Out-Null
    Write-Log 'Scheduled task removed (if it existed).'
} catch {
    Write-Log 'Scheduled task could not be removed or did not exist.'
}

Write-Log 'Stopping any running hotkey service processes.'
$processes = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.CommandLine -and $_.CommandLine -match 'DirectMonitorInputSwitcher\.ps1.*-StartHotkeys'
}
foreach ($p in $processes) {
    try {
        Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop
        Write-Log "Stopped process ID $($p.ProcessId)."
    } catch {
        Write-Log "Could not stop process ID $($p.ProcessId)."
    }
}

if (Test-Path $installPath) {
    Write-Log "Deleting install folder '$installPath'."
    Remove-Item -Path $installPath -Recurse -Force -ErrorAction SilentlyContinue
    Write-Log 'Install folder removed.'
} else {
    Write-Log "Install folder not found: $installPath"
}

Write-Log 'Uninstallation complete.'
