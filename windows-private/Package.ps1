param(
    [Parameter(Mandatory)][string]$OfficialDir,
    [Parameter(Mandatory)][string]$Core,
    [Parameter(Mandatory)][string]$Overlay,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$OutputDir,
    [ValidateRange(1,65535)][int]$Revision = 1,
    [hashtable[]]$Upgrades = @()
)
$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw 'Bad version' }
$exe = Join-Path $OfficialDir 'RustDesk.exe'
$product = (Get-Item $exe).VersionInfo.ProductVersion
if ($product -notmatch ('^' + [regex]::Escape($Version) + '(\+\d+)?$')) { throw "Wrong UI: $product" }
function Read-Exports($Path) {
    $lines = & dumpbin.exe /exports $Path
    if ($LASTEXITCODE) { throw "Invalid DLL $Path" }
    $lines | ForEach-Object { if ($_ -match '^\s*\d+\s+[0-9A-F]+\s+[0-9A-F]+\s+(\w+)') { $Matches[1] } }
}
& "$PSScriptRoot/Test-BuildPaths.ps1" -Files @($Core,$Overlay)
$old = @(Read-Exports (Join-Path $OfficialDir 'librustdesk.dll'))
$new = @(Read-Exports $Core)
if ($old.Count -lt 317 -or ($old | Where-Object {$_ -notin $new})) { throw 'Missing RustDesk exports' }
$pkg = Join-Path $OutputDir 'package'
New-Item -Type Directory -Path $pkg | Out-Null
Copy-Item $Core "$pkg/librustdesk.dll"
Copy-Item $Overlay "$pkg/WindowInjection.dll"
Copy-Item "$PSScriptRoot/LICENSE-mode1.txt","$PSScriptRoot/../LICENCE" $pkg
$script = Get-Content "$PSScriptRoot/Check-PrivateUpdate.ps1" -Raw
$pattern = "(?m)^\x60?\x24current = \[version\]'[0-9.]+'"
if ($script -notmatch $pattern) { throw 'Missing notifier version' }
$script.Replace($Matches[0], ('$current = [version]'''+$Version+'.'+$Revision+'''')) |
    Set-Content "$pkg/Check-PrivateUpdate.ps1" -Encoding utf8BOM
$base = @{}
$patch = @{}
foreach ($name in 'librustdesk.dll','WindowInjection.dll','Check-PrivateUpdate.ps1') {
    $patch[$name] = (Get-FileHash "$pkg/$name").Hash
    if ($name -ne 'Check-PrivateUpdate.ps1') {
        $base[$name] = (Get-FileHash "$OfficialDir/$name").Hash
    }
}
$patch | ConvertTo-Json | Set-Content "$pkg/SHA256.json"
@{version=$product; release="v$Version-win.$Revision"; hashes=$base; upgrades=$Upgrades} | ConvertTo-Json -Depth 4 | Set-Content "$pkg/Base.json"
Copy-Item "$PSScriptRoot/Install.ps1" "$pkg/Install.ps1"
$stage = Join-Path $OutputDir 'smoke'
Copy-Item $OfficialDir $stage -Recurse
Copy-Item "$pkg/librustdesk.dll","$pkg/WindowInjection.dll" $stage -Force
$p = Start-Process "$stage/RustDesk.exe" -WorkingDirectory $stage -WindowStyle Hidden -PassThru -ArgumentList '--version' -RedirectStandardOutput "$OutputDir/version.txt"
if (!$p.WaitForExit(30000) -or $p.ExitCode -ne 0 -or (Get-Content "$OutputDir/version.txt" -Raw).Trim() -ne $Version) {
    throw 'Version smoke test failed'
}
$archive = "$OutputDir/rustdesk-$Version-win.$Revision.zip"
Compress-Archive "$pkg/*" $archive
(Get-FileHash $archive).Hash + '  ' + (Split-Path $archive -Leaf) | Set-Content "$archive.sha256" -Encoding ascii
