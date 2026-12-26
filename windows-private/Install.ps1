#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
$target = 'C:\Program Files\RustDesk'
$names = @('librustdesk.dll','WindowInjection.dll','Check-PrivateUpdate.ps1')
$base = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'Base.json') | ConvertFrom-Json
$original = @{}
foreach ($name in 'librustdesk.dll','WindowInjection.dll') { $original[$name] = $base.hashes.$name }
# Some releases also accept a known earlier pair of custom DLLs.
foreach ($pair in $base.upgrades) {
    if ((Get-FileHash (Join-Path $target 'librustdesk.dll')).Hash -eq $pair.'librustdesk.dll') {
        foreach ($name in 'librustdesk.dll','WindowInjection.dll') { $original[$name] = $pair.$name }
        break
    }
}
$exe = Join-Path $target 'RustDesk.exe'
if ((Get-Item -LiteralPath $exe).VersionInfo.ProductVersion -ne $base.version) { throw "Install the matching official RustDesk $($base.version) first" }
$notifier = Join-Path $target 'Check-PrivateUpdate.ps1'
if (Test-Path -LiteralPath $notifier) { $original['Check-PrivateUpdate.ps1'] = (Get-FileHash $notifier).Hash }
$manifest = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'SHA256.json') | ConvertFrom-Json
function Assert-FileHash($File,$Expected) {
    if (!$Expected -or (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ne $Expected) { throw "Hash mismatch: $File" }
}
function Stop-RustDeskForUpdate {
    Stop-Service -Name RustDesk
    (Get-Service RustDesk).WaitForStatus('Stopped',[TimeSpan]::FromSeconds(30))
    Get-CimInstance Win32_Process -Filter "Name='rustdesk.exe' OR Name='RuntimeBroker_rustdesk.exe'" | Where-Object {
        $_.ExecutablePath -and (Split-Path $_.ExecutablePath) -eq $target
    } | ForEach-Object {
        $process = Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue
        if ($process -and !$process.HasExited) {
            Stop-Process -InputObject $process -Force
            if (!$process.WaitForExit(15000)) { throw 'RustDesk still running' }
        }
    }
}
function Start-RustDeskAfterUpdate {
    Start-Service -Name RustDesk
    (Get-Service RustDesk).WaitForStatus('Running',[TimeSpan]::FromSeconds(30))
    Start-Sleep -Seconds 3
    if ((Get-Service RustDesk).Status -ne 'Running') { throw 'Service exited' }
}
foreach ($name in $names) {
    Assert-FileHash (Join-Path $PSScriptRoot $name) $manifest.$name
    if ($original.ContainsKey($name)) { Assert-FileHash (Join-Path $target $name) $original[$name] }
    elseif (Test-Path -LiteralPath (Join-Path $target $name)) { throw "Already installed: $name" }
}
$backup = Join-Path $target ('backup-private-' + (Get-Date -Format yyyyMMdd-HHmmss))
New-Item -ItemType Directory -Path $backup | Out-Null
foreach ($name in $original.Keys) {
    Copy-Item -LiteralPath (Join-Path $target $name) -Destination $backup
    Assert-FileHash (Join-Path $backup $name) $original[$name]
}
$running = (Get-Service RustDesk).Status -eq 'Running'
try {
    Stop-RustDeskForUpdate
    foreach ($name in $names) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $target -Force
        Assert-FileHash (Join-Path $target $name) $manifest.$name
    }
    if ($running) { Start-RustDeskAfterUpdate }
    "Installed $($base.release). Backup $backup"
} catch {
    $failure = $_
    Stop-RustDeskForUpdate
    foreach ($name in $original.Keys) {
        Copy-Item -LiteralPath (Join-Path $backup $name) -Destination $target -Force
        Assert-FileHash (Join-Path $target $name) $original[$name]
    }
    if ($running) { Start-RustDeskAfterUpdate }
    if (!$original.ContainsKey('Check-PrivateUpdate.ps1') -and (Test-Path -LiteralPath $notifier)) {
        Assert-FileHash $notifier $manifest.'Check-PrivateUpdate.ps1'
        Remove-Item -LiteralPath $notifier
    }
    throw $failure
}
