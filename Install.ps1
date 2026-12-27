# Copies the mod into the Civ VI Mods folder. Re-run after every change.
# Only changed files are copied, because a running game reloads what it sees change.
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'CheatStudio'
$mods   = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "My Games\Sid Meier's Civilization VI\Mods"
$target = Join-Path $mods 'CheatStudio'

if (-not (Test-Path -LiteralPath $mods)) { throw "Mods folder not found: $mods" }
$copied = 0
foreach ($file in Get-ChildItem -LiteralPath $source -Recurse -File) {
    $to = Join-Path $target $file.FullName.Substring($source.Length + 1)
    if ((Test-Path -LiteralPath $to) -and (Get-FileHash -LiteralPath $to).Hash -eq (Get-FileHash -LiteralPath $file.FullName).Hash) { continue }
    New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
    Copy-Item -LiteralPath $file.FullName -Destination $to -Force
    $copied++
}
# Files that are no longer part of the mod
Get-ChildItem -LiteralPath $target -Recurse -File |
    Where-Object { -not (Test-Path -LiteralPath (Join-Path $source $_.FullName.Substring($target.Length + 1))) } |
    Remove-Item
"Installed to $target ($copied files changed)"
