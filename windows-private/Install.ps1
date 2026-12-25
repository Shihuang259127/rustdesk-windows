#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
$target = 'C:\Program Files\RustDesk'
$names = @('librustdesk.dll','WindowInjection.dll','Check-PrivateUpdate.ps1')
$original = @{
    'librustdesk.dll'='0CD52912D9A428044627A2F74CFB8FE7E7D0BA05D48F1296428442F2F4DCF05E'
    'WindowInjection.dll'='F6E467677AA14A3D71EADDAE37335B037E98C93192354507A51621EB1AD7F76E'
}
$exe = Join-Path $target 'RustDesk.exe'
if ((Get-Item -LiteralPath $exe).VersionInfo.ProductVersion -ne '1.5.5+73') { throw 'Expected RustDesk 1.5.5+73' }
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
$backup = Join-Path $target ('backup-1.5.5-' + (Get-Date -Format yyyyMMdd-HHmmss))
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
    "Installed v1.5.5-win.1. Backup $backup"
} catch {
    $failure = $_
    Stop-RustDeskForUpdate
    foreach ($name in $original.Keys) {
        Copy-Item -LiteralPath (Join-Path $backup $name) -Destination $target -Force
        Assert-FileHash (Join-Path $target $name) $original[$name]
    }
    if (Test-Path -LiteralPath 'C:\Program Files\RustDesk\Check-PrivateUpdate.ps1') {
        Remove-Item -LiteralPath 'C:\Program Files\RustDesk\Check-PrivateUpdate.ps1'
    }
    if ($running) { Start-RustDeskAfterUpdate }
    throw $failure
}
