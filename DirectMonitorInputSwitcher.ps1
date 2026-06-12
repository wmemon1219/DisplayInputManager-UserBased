<#
.SYNOPSIS
Direct DDC/CI monitor input switching for HP OMEN using hotkeys or CLI.

.DESCRIPTION
This script sends VCP 0x60 input-source commands directly to DDC/CI monitors.
It is designed to run on RACEXX and avoid HP Display Center.

.EXAMPLE
.\DirectMonitorInputSwitcher.ps1 -ListMonitors
.\DirectMonitorInputSwitcher.ps1 -MonitorNamePattern "HP OMEN" -InputSource HDMI2
.\DirectMonitorInputSwitcher.ps1 -StartHotkeys
#>

param(
    [switch]$ListMonitors,
    [switch]$StartHotkeys,
    [string]$MonitorNamePattern = "HP OMEN",
    [ValidateSet('HDMI1','HDMI2','DP1','DP2')][string]$InputSource,
    [int]$MonitorIndex = 0,
    [string]$ConfigFile = ".\monitor-input-switcher-config.json"
)

Add-Type -AssemblyName System.Windows.Forms

$global:InputSourceCodes = @{
    HDMI1 = 0x11
    HDMI2 = 0x12
    DP1   = 0x0F
    DP2   = 0x10
}

$nativeDefinition = @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class NativeMethods {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    
    [DllImport("user32.dll", SetLastError = false)]
    public static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumDelegate lpfnEnum, IntPtr dwData);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, out uint pdwNumberOfPhysicalMonitors);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, uint dwPhysicalMonitorArraySize, [Out] PHYSICAL_MONITOR[] pPhysicalMonitorArray);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool DestroyPhysicalMonitors(uint dwPhysicalMonitorArraySize, PHYSICAL_MONITOR[] pPhysicalMonitorArray);

    [DllImport("dxva2.dll", SetLastError = true)]
    public static extern bool SetVCPFeature(IntPtr hMonitor, byte bVCPCode, uint dwNewValue);
}

public delegate bool MonitorEnumDelegate(IntPtr hMonitor, IntPtr hdcMonitor, ref Rect lprcMonitor, IntPtr dwData);

[StructLayout(LayoutKind.Sequential)]
public struct Rect { public int left, top, right, bottom; }

[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
public struct PHYSICAL_MONITOR {
    public IntPtr hPhysicalMonitor;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
    public string szPhysicalMonitorDescription;
}

public static class DdcCi {
    public static System.Collections.Generic.List<IntPtr> Monitors = new System.Collections.Generic.List<IntPtr>();

    public static bool CaptureMonitor(IntPtr hMonitor, IntPtr hdcMonitor, ref Rect lprcMonitor, IntPtr dwData) {
        Monitors.Add(hMonitor);
        return true;
    }

    public static IntPtr[] EnumerateMonitors() {
        Monitors.Clear();
        NativeMethods.EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, CaptureMonitor, IntPtr.Zero);
        return Monitors.ToArray();
    }
}

public class HotkeyWindow : NativeWindow {
    private const int WM_HOTKEY = 0x0312;
    private System.Action<int> onHotkey;

    public HotkeyWindow(System.Action<int> hotkeyCallback) {
        onHotkey = hotkeyCallback;
        CreateHandle(new CreateParams());
    }

    protected override void WndProc(ref Message m) {
        if (m.Msg == WM_HOTKEY) {
            int hotkeyId = m.WParam.ToInt32();
            onHotkey(hotkeyId);
        }
        base.WndProc(ref m);
    }

    public void RegisterHotkey(int id, uint modifiers, uint virtualKey) {
        if (!NativeMethods.RegisterHotKey(Handle, id, modifiers, virtualKey)) {
            throw new Exception("Failed to register hotkey ID " + id);
        }
    }

    public void UnregisterHotkey(int id) {
        NativeMethods.UnregisterHotKey(Handle, id);
    }
}
'@

Add-Type -TypeDefinition $nativeDefinition -ReferencedAssemblies System.Windows.Forms -Language CSharp

function Get-WmiMonitorInfo {
    $items = @()
    try {
        $wmiEntries = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop
        foreach ($entry in $wmiEntries) {
            $manufacturer = ($entry.ManufacturerName | ForEach-Object {[char]$_} | Where-Object { $_ -ne "`0" }) -join ""
            $product = ($entry.ProductCodeID | ForEach-Object {[char]$_} | Where-Object { $_ -ne "`0" }) -join ""
            $serial = ($entry.SerialNumberID | ForEach-Object {[char]$_} | Where-Object { $_ -ne "`0" }) -join ""
            $userName = ($entry.UserFriendlyName | ForEach-Object {[char]$_} | Where-Object { $_ -ne "`0" }) -join ""
            $items += [pscustomobject]@{
                InstanceName     = $entry.InstanceName
                Manufacturer     = $manufacturer.Trim()
                ProductCodeID    = $product.Trim()
                SerialNumber     = $serial.Trim()
                UserFriendlyName = $userName.Trim()
            }
        }
    } catch {
        # ignore WMI lookup failures
    }
    return $items
}

function Get-PhysicalMonitors {
    $handles = [DdcCi]::EnumerateMonitors()
    $monitors = @()
    $wmiInfo = Get-WmiMonitorInfo
    foreach ($hMonitor in $handles) {
        $count = 0
        if (-not [NativeMethods]::GetNumberOfPhysicalMonitorsFromHMONITOR($hMonitor, [ref]$count)) { continue }
        if ($count -le 0) { continue }
        $array = New-Object PHYSICAL_MONITOR[] $count
        if (-not [NativeMethods]::GetPhysicalMonitorsFromHMONITOR($hMonitor, [uint32]$count, $array)) { continue }
        for ($i = 0; $i -lt $count; $i++) {
            $description = $array[$i].szPhysicalMonitorDescription.Trim()
            if ([string]::IsNullOrWhiteSpace($description)) { $description = "Monitor $($monitors.Count + 1)" }
            $wmi = if ($monitors.Count -lt $wmiInfo.Count) { $wmiInfo[$monitors.Count] } else { $null }
            if ($wmi -and $wmi.UserFriendlyName) { $description = "$($wmi.UserFriendlyName) ($description)" }
            elseif ($wmi -and $wmi.Manufacturer) { $description = "$($wmi.Manufacturer) $($wmi.ProductCodeID) ($description)" }
            $monitors += [pscustomobject]@{
                MonitorIndex    = $monitors.Count + 1
                MonitorHandle   = $hMonitor
                PhysicalHandle  = $array[$i].hPhysicalMonitor
                Description     = $description
                WmiInfo         = $wmi
                PhysicalArray   = $array
            }
        }
    }
    return $monitors
}

function Close-PhysicalMonitors {
    param([object[]]$Monitors)
    $arrays = $Monitors | Select-Object -ExpandProperty PhysicalArray -Unique
    foreach ($arr in $arrays) {
        if ($arr -is [System.Array]) {
            [NativeMethods]::DestroyPhysicalMonitors([uint32]$arr.Length, $arr) | Out-Null
        }
    }
}

function Write-Log {
    param([string]$Message)
    $time = Get-Date -Format 'HH:mm:ss'
    Write-Host "[$time] $Message"
}

function Get-TargetMonitor {
    param(
        [Parameter(Mandatory=$true)][string]$NamePattern,
        [int]$MonitorIndex
    )
    $monitors = Get-PhysicalMonitors
    if (-not $monitors -or $monitors.Count -eq 0) {
        throw 'No DDC/CI-capable monitors were found. Ensure DDC/CI is enabled in the monitor OSD and that the current user has permissions.'
    }
    $selected = $null
    if ($MonitorIndex -gt 0) {
        $selected = $monitors | Where-Object { $_.MonitorIndex -eq $MonitorIndex }
    } else {
        $selected = $monitors | Where-Object { $_.Description -like "*${NamePattern}*" }
    }
    if (-not $selected) {
        Close-PhysicalMonitors -Monitors $monitors
        throw "No monitor matched pattern '$NamePattern' or index '$MonitorIndex'. Use -ListMonitors to inspect available monitors."
    }
    if ($selected.Count -gt 1) {
        Write-Log "Multiple monitors match '$NamePattern'. Using the first match. Use -ListMonitors to verify exact index."
    }
    return $selected[0]
}

function Set-MonitorInput {
    param(
        $Monitor,
        [uint32]$InputCode
    )
    $success = [NativeMethods]::SetVCPFeature($Monitor.PhysicalHandle, 0x60, $InputCode)
    if (-not $success) {
        $errorCode = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "Failed to switch input (DDC/CI set failed, error 0x$([Convert]::ToString($errorCode,16))). Verify that DDC/CI is enabled in the monitor OSD."
    }
    Start-Sleep -Milliseconds 300
}

function List-Monitors {
    $monitors = Get-PhysicalMonitors
    if (-not $monitors -or $monitors.Count -eq 0) {
        Write-Host 'No DDC/CI-capable monitors were found. Verify DDC/CI is enabled and try again.'
        return
    }
    Write-Host 'Discovered monitors:'
    foreach ($monitor in $monitors) {
        Write-Host "[$($monitor.MonitorIndex)] $($monitor.Description)"
    }
    Close-PhysicalMonitors -Monitors $monitors
}

function Switch-MonitorInput {
    param(
        [string]$MonitorPattern,
        [string]$InputSource,
        [int]$MonitorIndex = 0
    )
    if (-not $global:InputSourceCodes.ContainsKey($InputSource)) {
        throw "Input source '$InputSource' is not supported. Use HDMI1, HDMI2, DP1, or DP2."
    }
    $monitor = Get-TargetMonitor -NamePattern $MonitorPattern -MonitorIndex $MonitorIndex
    try {
        Set-MonitorInput -Monitor $monitor -InputCode $global:InputSourceCodes[$InputSource]
        Write-Log "Switched '$($monitor.Description)' to $InputSource."
    } finally {
        Close-PhysicalMonitors -Monitors @($monitor)
    }
}

function Parse-HotkeyText {
    param([string]$HotkeyText)
    $parts = $HotkeyText.Split('+') | ForEach-Object { $_.Trim() }
    $modifiers = 0
    $key = $null
    foreach ($part in $parts) {
        switch ($part.ToUpperInvariant()) {
            'CTRL'  { $modifiers += 0x0002 }
            'ALT'   { $modifiers += 0x0001 }
            'SHIFT' { $modifiers += 0x0004 }
            'WIN'   { $modifiers += 0x0008 }
            default {
                switch ($part.ToUpperInvariant()) {
                    '1' { $key = [System.Windows.Forms.Keys]::D1 }
                    '2' { $key = [System.Windows.Forms.Keys]::D2 }
                    '3' { $key = [System.Windows.Forms.Keys]::D3 }
                    '4' { $key = [System.Windows.Forms.Keys]::D4 }
                    default { $key = [System.Windows.Forms.Keys]::$part }
                }
            }
        }
    }
    if (-not $key) { throw "Unsupported hotkey key part '$HotkeyText'." }
    return @{ Modifiers = [uint32]$modifiers; VirtualKey = [uint32]$key }
}

function Load-Config {
    param([string]$Path)
    if (-not (Test-Path $Path)) {
        throw "Config file '$Path' not found. Copy and edit monitor-input-switcher-config.json to configure hotkeys."
    }
    try {
        $raw = Get-Content -Path $Path -Raw
        return $raw | ConvertFrom-Json
    } catch {
        throw "Failed to read config file '$Path': $($_.Exception.Message)"
    }
}

function Start-HotkeyServer {
    param([string]$ConfigPath)
    $config = Load-Config -Path $ConfigPath
    if (-not $config.Hotkeys) { throw 'No hotkeys found in configuration.' }

    $registered = @()
    $hotkeyMap = @{}

    # Create callback script block
    $callback = {
        param($hotkeyId)
        if ($hotkeyMap.ContainsKey($hotkeyId)) {
            $entry = $hotkeyMap[$hotkeyId]
            try {
                $inputSourceName = if ($entry.InputSource) { $entry.InputSource } else { $entry.Input }
                Switch-MonitorInput -MonitorPattern $entry.MonitorSearch -InputSource $inputSourceName -MonitorIndex $entry.MonitorIndex
            } catch {
                Write-Log "ERROR: $($_.Exception.Message)"
            }
        }
    }

    try {
        # Create the hotkey window
        $window = New-Object HotkeyWindow -ArgumentList @($callback)

        # Register all hotkeys
        foreach ($hotkeyEntry in $config.Hotkeys) {
            $parsed = Parse-HotkeyText -HotkeyText $hotkeyEntry.Hotkey
            $hotkeyId = [int]$hotkeyEntry.Id
            
            $window.RegisterHotkey($hotkeyId, $parsed.Modifiers, $parsed.VirtualKey)
            
            $hotkeyMap[$hotkeyId] = $hotkeyEntry
            $inputSourceName = if ($hotkeyEntry.InputSource) { $hotkeyEntry.InputSource } else { $hotkeyEntry.Input }
            Write-Log "Registered hotkey $($hotkeyEntry.Hotkey) -> $inputSourceName on '$($hotkeyEntry.MonitorSearch)'"
            $registered += $hotkeyId
        }

        Write-Log 'Hotkey server started. Press Ctrl+C to exit.'
        [System.Windows.Forms.Application]::Run()
    } finally {
        foreach ($id in $registered) {
            try { $window.UnregisterHotkey($id) } catch { }
        }
        try { $window.DestroyHandle() } catch { }
        Write-Log 'Hotkey server stopped.'
    }
}

function Show-Usage {
    Write-Host 'Usage:'
    Write-Host '  ./DirectMonitorInputSwitcher.ps1 -ListMonitors'
    Write-Host '  ./DirectMonitorInputSwitcher.ps1 -MonitorNamePattern "HP OMEN" -MonitorIndex 2 -InputSource HDMI2'
    Write-Host '  ./DirectMonitorInputSwitcher.ps1 -StartHotkeys'
    Write-Host ''
    Write-Host 'If you use -StartHotkeys, edit monitor-input-switcher-config.json first and run the script in a persistent PowerShell session.'
}

try {
    if ($ListMonitors) {
        List-Monitors
        return
    }
    if ($StartHotkeys) {
        Start-HotkeyServer -ConfigPath $ConfigFile
        return
    }
    if ($InputSource) {
        Switch-MonitorInput -MonitorPattern $MonitorNamePattern -InputSource $InputSource -MonitorIndex $MonitorIndex
        return
    }
    Show-Usage
} catch {
    Write-Error $_.Exception.Message
    exit 1
}
