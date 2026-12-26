param([Parameter(Mandatory)][string[]]$Files)
$ErrorActionPreference = 'Stop'
$patterns = @(
    '(?i)[a-z]:[\\/]+(?:users|documents and settings)[\\/]'
    '(?i)/(?:home|Users)/[^/\\\x00]+/'
    '(?i)[a-z]:[\\/][^\x00\r\n]{0,1024}\.pdb\x00'
)
foreach ($dir in (Split-Path $PSScriptRoot),$env:USERPROFILE,$env:GITHUB_WORKSPACE,$env:RUNNER_TEMP,$env:CARGO_HOME,$env:RUSTUP_HOME) {
    if ($dir -and $dir -ne 'C:\rd-cargo') { $patterns += [regex]::Escape($dir.Replace('\','/')) }
}
foreach ($file in $Files) {
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $file).Path)
    foreach ($encoding in [Text.Encoding]::ASCII,[Text.Encoding]::Unicode) {
        $text = $encoding.GetString($bytes).Replace('\','/')
        foreach ($pattern in $patterns) {
            if ($text -match $pattern) { throw "Build path found in $(Split-Path $file -Leaf)" }
        }
    }
}
