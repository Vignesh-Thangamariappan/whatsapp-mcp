# Sets up the whatsapp-mcp bridge on Windows x64 without any compiler or Go toolchain.
#
# Expected layout (same as the repo):
#   <root>\whatsapp-bridge\whatsapp-bridge.exe   (built with windows/build.sh elsewhere)
#   <root>\whatsapp-mcp-server\                  (main.py, whatsapp.py, pyproject.toml, ...)
#   <root>\windows\install.ps1                   (this script)
#
# Run 1 (setup):          powershell -ExecutionPolicy Bypass -File windows\install.ps1
# Then pair once, in a visible terminal, from <root>\whatsapp-bridge:
#                         .\whatsapp-bridge.exe        (scan the QR within 3 minutes)
# Run 2 (autostart):      powershell -ExecutionPolicy Bypass -File windows\install.ps1 -RegisterTask
#
# Needs on PATH: uv, claude. Safe to run again.
param(
    [switch]$RegisterTask
)

$ErrorActionPreference = 'Stop'

$Root      = Split-Path -Parent $PSScriptRoot
$BridgeDir = Join-Path $Root 'whatsapp-bridge'
$ServerDir = Join-Path $Root 'whatsapp-mcp-server'
$Exe       = Join-Path $BridgeDir 'whatsapp-bridge.exe'
$TaskName  = 'WhatsAppBridge'

if (-not (Test-Path $Exe)) {
    throw "Missing $Exe. Build it with windows/build.sh on a machine with Go and copy it here."
}

if ($RegisterTask) {
    if (-not (Test-Path (Join-Path $BridgeDir 'store\whatsapp.db'))) {
        throw 'Not paired yet. Run whatsapp-bridge.exe in a terminal first and scan the QR code.'
    }

    # Earlier versions capped the Go heap for the whole user account. Undo that.
    if ([Environment]::GetEnvironmentVariable('GOMEMLIMIT', 'User') -eq '64MiB') {
        [Environment]::SetEnvironmentVariable('GOMEMLIMIT', $null, 'User')
    }

    # Run hidden with output to the log, and restart the bridge whenever it exits,
    # waiting longer (up to 15 minutes) while it keeps exiting quickly.
    # The log is rotated (one old copy kept) before each start. The heap cap keeps
    # the bridge small (it idles around 12 MB).
    $dir = $BridgeDir -replace "'", "''"
    $bin = $Exe -replace "'", "''"
    $cmd = "Set-Location '$dir'; `$env:GOMEMLIMIT = '64MiB'; `$wait = 60; while (`$true) { " +
           "if ((Test-Path store\bridge.log) -and (Get-Item store\bridge.log).Length -gt 1MB) { Move-Item -Force store\bridge.log store\bridge.old.log }; " +
           "`$start = Get-Date; & '$bin' *>> store\bridge.log; " +
           "if (((Get-Date) - `$start).TotalMinutes -lt 10) { Start-Sleep `$wait; `$wait = [Math]::Min(`$wait * 2, 900) } " +
           "else { `$wait = 60; Start-Sleep `$wait } }"
    $action  = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -WindowStyle Hidden -Command `"$cmd`"" -WorkingDirectory $BridgeDir
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero)

    # Stopping a task does not stop the bridge it started, so stop that too. Two
    # bridges would fight over one WhatsApp session.
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Get-Process whatsapp-bridge -ErrorAction SilentlyContinue | Where-Object Path -eq $Exe | Stop-Process -Force

    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $TaskName
    Write-Host "Registered and started scheduled task '$TaskName' (runs hidden at logon)."
    Write-Host "Check it with: netstat -ano | findstr 127.0.0.1:8080   (must show 127.0.0.1, not 0.0.0.0)"
    return
}

Write-Host '==> Checking prerequisites'
$missing = @('uv', 'claude') | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) }
if ($missing) { throw "Missing on PATH: $($missing -join ', ')" }

Write-Host '==> Setting up the Python MCP server (uv fetches Python if needed)'
uv --directory $ServerDir sync
if ($LASTEXITCODE -ne 0) { throw 'uv sync failed' }

Write-Host '==> Registering the MCP server with Claude Code (user scope)'
# Windows PowerShell turns any stderr line from a native command into a terminating
# error under 'Stop', so relax it for this one call.
$ErrorActionPreference = 'Continue'
$existing = claude mcp list 2>$null | Select-String -Pattern '^whatsapp:' -Quiet
$ErrorActionPreference = 'Stop'
if ($existing) {
    Write-Host "Already registered, skipping."
} else {
    claude mcp add -s user whatsapp '--' uv --directory $ServerDir run main.py
    if ($LASTEXITCODE -ne 0) { throw 'claude mcp add failed' }
}

Write-Host ''
Write-Host 'Next: pair once, in a visible terminal (scan the QR within 3 minutes):'
Write-Host "  cd '$BridgeDir'"
Write-Host '  .\whatsapp-bridge.exe'
Write-Host 'On the phone: Settings > Linked Devices > Link a Device. Then Ctrl+C and run:'
Write-Host '  powershell -ExecutionPolicy Bypass -File windows\install.ps1 -RegisterTask'
