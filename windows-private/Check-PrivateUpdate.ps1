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
# Read GitHub's stable release redirect without consuming REST API quota.
$prefix = "https://github.com/$repo/releases/tag/"
$request = [Net.WebRequest]::Create("https://github.com/$repo/releases/latest")
$request.Method = 'HEAD'
$request.UserAgent = 'RustDesk-Windows-Update'
$request.AllowAutoRedirect = $false
$request.Timeout = 15000
$response = $request.GetResponse()
try {
    $location = [string]$response.Headers['Location']
    if ([int]$response.StatusCode -ne 302 -or !$location.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Unexpected release redirect.'
    }
    $release = $location.Substring($prefix.Length)
} finally {
    $response.Dispose()
}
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
