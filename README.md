# Direct Monitor Input Switcher

A simple PowerShell-based DDC/CI monitor input switcher for HP OMEN monitors.
This solution is designed to run from the main workstation (`RACEXX`) and reduce or eliminate the need to use HP Display Center on the secondary mini PC (`GP2`).

## Why this works

- HP Display Center is typically a DDC/CI front-end for the monitor.
- The existing GUI script already uses the same low-level VCP command: `0x60` for input source.
- That means switching can often be done directly from any PC connected to the monitor that has an active DDC/CI path.
- The new implementation is intentionally minimal: direct monitor enumeration + direct VCP write.

## Recommended architecture

1. Run the switcher on `RACEXX`.
2. Keep DDC/CI enabled on the HP OMEN monitor.
3. Use hotkeys on `RACEXX` to change the secondary monitor input.
4. If needed, use monitor index from `-ListMonitors` to target the correct device.

## Folder structure

- `DirectMonitorInputSwitcher.ps1` — main implementation
- `monitor-input-switcher-config.json` — hotkey configuration
- `README.md` — installation and usage
- `System\DirectMonitorInputSwitcherSystem.ps1` — system-deployable non-interactive implementation
- `System\README.md` — system deployment guidance

## Installation

1. Copy the entire `DirectMonitorInputSwitcher` folder to `RACEXX`.
2. Open PowerShell as Administrator.
3. Run the installer once:
   ```powershell
   .\Install-MonitorInputSwitcher.ps1
   ```
4. The installer starts the hotkey service immediately and creates a scheduled task for future logons.
5. No reboot is required.
6. If required, edit the installed config at:
   ```powershell
   C:\ProgramData\DirectMonitorInputSwitcher\monitor-input-switcher-config.json
   ```

### System-level deployment

If you want endpoint management or system-level deployment to create the hotkey task, use the system installer in the `System` folder:

```powershell
\path\to\DirectMonitorInputSwitcher\System\Install-MonitorInputSwitcherSystem.ps1
```

This installer also copies the hotkey files to `C:\ProgramData\DirectMonitorInputSwitcher` and creates an interactive scheduled task that starts the hotkey service on user logon.


If you need to overwrite an existing install, run:
```powershell
.\Install-MonitorInputSwitcher.ps1 -Force
```

If you do not want the hotkey service to start immediately, run:
```powershell
.\Install-MonitorInputSwitcher.ps1 -StartNow:$false
```

## Uninstallation

1. Open PowerShell as Administrator.
2. Run:
   ```powershell
   .\Uninstall-MonitorInputSwitcher.ps1
   ```
3. This removes the scheduled task, stops any running hotkey process, and deletes the installed folder.

If the hotkey process is still active, close the running PowerShell window or reboot after uninstall.

## Usage

### One-shot manual switching

```powershell
.\DirectMonitorInputSwitcher.ps1 -MonitorNamePattern "HP OMEN" -InputSource HDMI2
```

If two monitors share the same description, use `-ListMonitors` and then update `MonitorIndex` inside `monitor-input-switcher-config.json`.

### Hotkey mode

```powershell
.\DirectMonitorInputSwitcher.ps1 -StartHotkeys
```

This keeps a background PowerShell session running and registers the hotkeys defined in `monitor-input-switcher-config.json`.

Default mappings:

- `Ctrl+Alt+1` → `HDMI1`
- `Ctrl+Alt+2` → `HDMI2`
- `Ctrl+Alt+3` → `DP1`
- `Ctrl+Alt+4` → `DP2`

## Configuration

`monitor-input-switcher-config.json` contains the hotkey list.
Update `MonitorSearch` and `MonitorIndex` after running `-ListMonitors`.

Example:

```json
{
  "Hotkeys": [
    {
      "Id": 2,
      "Hotkey": "Ctrl+Alt+2",
      "MonitorSearch": "HP OMEN",
      "MonitorIndex": 2,
      "InputSource": "HDMI2"
    }
  ]
}
```

## Logging and error handling

- The script prints time-stamped status messages to the console.
- It verifies monitor discovery and shows friendly errors when DDC/CI fails.
- If hotkey registration fails, the script exits with an explanatory error.

## Testing plan

1. Run `-ListMonitors` and confirm both HP OMEN displays appear.
2. Verify the correct monitor index for the secondary HP OMEN.
3. Use `-MonitorNamePattern` and `-InputSource` manually to switch inputs.
4. Launch `-StartHotkeys` and press configured hotkeys.
5. Confirm switching works from the main workstation without opening HP Display Center.

## Known limitations

- The script requires DDC/CI enabled on the monitor.
- Global hotkeys require a running PowerShell session.
- Windows lock screen may prevent hotkeys from hitting the running session in some environments.
- If the monitor does not expose VCP `0x60` on the currently active source, the command may fail.

## Performance comparison

- HP Display Center is a full UI app and can be slow to launch and navigate.
- This implementation sends a single DDC/CI command and can complete in under one second.
- No window focus change is required.
- No display topology change is performed.

## Notes

If DDC/CI is not available or the monitor refuses input switching from `RACEXX`, the fallback is to run on `GP2`.
However, this implementation gives the simplest direct path first and eliminates HP Display Center if the monitor supports it.
