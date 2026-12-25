[CmdletBinding()]
param([switch]$Force, [switch]$CheckOnly)

$ErrorActionPreference = 'Stop'
$repo = 'Shihuang259127/rustdesk-windows'
$current = [version]'1.5.5.2'
$gh = 'C:\Program Files\GitHub CLI\gh.exe'
$cache = Join-Path $env:LOCALAPPDATA 'RustDesk\private-update.json'
$env:GH_PROMPT_DISABLED = '1'
$env:GH_NO_UPDATE_NOTIFIER = '1'

function Get-PrivateVersion([string]$Tag) {
    if ($Tag -cnotmatch '^v([0-9]+\.[0-9]+\.[0-9]+)-win\.([0-9]+)$') {
        throw 'Unexpected private release tag.'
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
$release = & $gh api --hostname github.com "repos/$repo/releases/latest" --jq '.tag_name'
if ($LASTEXITCODE -ne 0 -or !$release) { throw 'Private release unavailable. Check GitHub CLI login.' }
$latest = Get-PrivateVersion $release
$newer = $latest -gt $current
if (!$CheckOnly) {
    if ($newer) {
        Add-Type -AssemblyName System.Windows.Forms
        $answer = [Windows.Forms.MessageBox]::Show(
            "发现 RustDesk 隐私屏定制版 $release，当前为 $current。是否打开私有发布页？",
            'RustDesk 定制版更新', 'YesNo', 'Information')
        if ($answer -eq 'Yes') { Start-Process "https://github.com/$repo/releases/tag/$release" }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $cache) | Out-Null
    @{ installed=$current.ToString(); day=(Get-Date -Format yyyyMMdd); latest=$release } |
        ConvertTo-Json | Set-Content -LiteralPath $cache -Encoding UTF8
}
[pscustomobject]@{ Installed=$current.ToString(); Latest=$release; UpdateAvailable=$newer }
