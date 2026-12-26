[CmdletBinding()]
param([switch]$Force, [switch]$CheckOnly)

$ErrorActionPreference = 'Stop'
$repo = 'Shihuang259127/rustdesk-windows'
$current = [version]'1.5.5.2'
$cache = Join-Path $env:LOCALAPPDATA 'RustDesk\private-update.json'

function Get-ReleaseVersion([string]$Tag) {
    if ($Tag -cnotmatch '^v([0-9]+\.[0-9]+\.[0-9]+)-win\.([0-9]+)$') {
        throw 'Unexpected release tag.'
    }
    return [version]($Matches[1] + '.' + $Matches[2])
}

if (!$Force -and (Test-Path -LiteralPath $cache)) {
    try {
        $last = Get-Content -LiteralPath $cache -Raw | ConvertFrom-Json
        if ($last.installed -eq $current.ToString() -and $last.day -eq (Get-Date -Format yyyyMMdd)) {
            return 'Already checked today'
        }
    } catch { Write-Verbose 'Ignoring invalid check cache.' }
}
$headers = @{ 'User-Agent'='RustDesk-Windows-Update'; Accept='application/vnd.github+json' }
$info = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -Headers $headers -TimeoutSec 15 -MaximumRedirection 0
if ($info.draft -or $info.prerelease) { throw 'Stable release required.' }
$release = $info.tag_name
$latest = Get-ReleaseVersion $release
$newer = $latest -gt $current
if (!$CheckOnly) {
    if ($newer) {
        Add-Type -AssemblyName System.Windows.Forms
        $answer = [Windows.Forms.MessageBox]::Show(
            "发现 RustDesk 隐私屏定制版 $release，当前为 $current。是否打开定制版发布页？",
            'RustDesk 定制版更新', 'YesNo', 'Information')
        if ($answer -eq 'Yes') { Start-Process "https://github.com/$repo/releases/tag/$release" }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $cache) | Out-Null
    @{ installed=$current.ToString(); day=(Get-Date -Format yyyyMMdd); latest=$release } |
        ConvertTo-Json | Set-Content -LiteralPath $cache -Encoding UTF8
}
[pscustomobject]@{ Installed=$current.ToString(); Latest=$release; UpdateAvailable=$newer }
