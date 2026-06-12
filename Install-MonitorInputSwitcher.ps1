<#
.SYNOPSIS
Install the Direct Monitor Input Switcher and start the hotkey service immediately.

.DESCRIPTION
Copies the DirectMonitorInputSwitcher files to a persistent install location
and registers a scheduled task that starts the hotkey server at user logon.
It also starts the hotkey service immediately so no reboot is required.

.EXAMPLE
.
\Install-MonitorInputSwitcher.ps1
#>

param(
    [string]$InstallPath = "C:\ProgramData\DirectMonitorInputSwitcher",
    [switch]$Force,
    [switch]$StartNow = $true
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
    throw 'This installer must be run as Administrator.'
}

$sourcePath = Split-Path -Parent $MyInvocation.MyCommand.Definition
$installPath = [System.IO.Path]::GetFullPath($InstallPath)

Write-Log "Installing Direct Monitor Input Switcher to '$installPath'."

if (Test-Path $installPath) {
    if ($Force) {
        Write-Log "Removing existing install path because -Force was specified."
        Remove-Item -Path $installPath -Recurse -Force
    } else {
        Write-Log "Install path already exists. Use -Force to overwrite."
    }
}

New-Item -ItemType Directory -Path $installPath -Force | Out-Null
Copy-Item -Path (Join-Path $sourcePath '*') -Destination $installPath -Recurse -Force

$taskName = 'DirectMonitorInputSwitcher Hotkeys'
$configPath = Join-Path $installPath 'monitor-input-switcher-config.json'
$taskAction = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$installPath\DirectMonitorInputSwitcher.ps1`" -StartHotkeys -ConfigFile `"$configPath`""
$taskCommand = @(
    'schtasks',
    '/Create',
    '/TN', $taskName,
    '/TR', $taskAction,
    '/SC', 'ONLOGON',
    '/RL', 'HIGHEST',
    '/F'
) -join ' '

Write-Log "Creating scheduled task '$taskName' for current user logon."
$taskResult = cmd.exe /c $taskCommand
Write-Host $taskResult

if ($StartNow) {
    Write-Log 'Starting the hotkey service immediately.'
    Start-Process -FilePath powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$installPath\DirectMonitorInputSwitcher.ps1`" -StartHotkeys -ConfigFile `"$configPath`"" -WindowStyle Minimized
}

Write-Log 'Installation complete.'
Write-Log "Files copied to: $installPath"
Write-Log "Config file at: $configPath"
Write-Log "Scheduled task created: $taskName"
Write-Log 'The hotkey service is registered to start at next logon. No reboot is required.'
if ($StartNow) {
    Write-Log 'The hotkey service has also been started immediately in a background PowerShell window.'
}
Write-Log 'If you need system-mode switching only, use the System folder scripts directly.'
