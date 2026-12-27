# Runs the mod against a mocked game in the MoonSharp Lua interpreter.
param([string]$GamePath = "${env:ProgramFiles(x86)}\Steam\steamapps\common\Sid Meier's Civilization VI")
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath "$GamePath\Base\Assets\UI")) { throw "Game not found at $GamePath. Pass -GamePath." }
$mod = Join-Path (Split-Path $PSScriptRoot) 'CheatStudio'

# MoonSharp comes from NuGet and stays out of the repository
$cache = Join-Path $PSScriptRoot '.cache'
$dll = Join-Path $cache 'MoonSharp\lib\netstandard1.6\MoonSharp.Interpreter.dll'
if (-not (Test-Path -LiteralPath $dll)) {
  New-Item -ItemType Directory -Force $cache | Out-Null
  Invoke-WebRequest 'https://www.nuget.org/api/v2/package/MoonSharp/2.0.0' -OutFile "$cache\MoonSharp.zip"
  Expand-Archive "$cache\MoonSharp.zip" "$cache\MoonSharp" -Force
}
Add-Type -Path $dll

$lua = [MoonSharp.Interpreter.Script]::new()

# Method names that occur in the game's own Lua
$names = [System.Collections.Generic.HashSet[string]]::new()
Get-ChildItem "$GamePath\Base\Assets\UI", "$GamePath\DLC" -Recurse -Filter *.lua | ForEach-Object {
  foreach ($m in [regex]::Matches([IO.File]::ReadAllText($_.FullName), ':(\w+)\s*\(')) { [void]$names.Add($m.Groups[1].Value) } }

# Control IDs from our XML, instances kept separate
$xml = [xml](Get-Content "$mod\UI\CheatStudio.xml" -Raw)
$sb = [Text.StringBuilder]::new("METHODS={")
$names | Where-Object { $_ -notmatch '^\d' } | ForEach-Object { [void]$sb.Append("['$_']=true,") }
[void]$sb.Append("}`nIDS={")
$xml.SelectNodes('//*[@ID][not(ancestor::Instance)]') | ForEach-Object { [void]$sb.Append("['$($_.ID)']=$(($_.Hidden -eq '1').ToString().ToLower()),") }
[void]$sb.Append("}`nINSTANCES={")
$xml.SelectNodes('//Instance') | ForEach-Object {
  [void]$sb.Append("['$($_.Name)']={"); $_.SelectNodes('.//*[@ID]') | ForEach-Object { [void]$sb.Append("['$($_.ID)']=$(($_.Hidden -eq '1').ToString().ToLower()),") }; [void]$sb.Append('},') }
[void]$sb.Append("}`nTEXT={")
# English texts: ours, and the game's own that the mod borrows
$add = { param($tag, $value) [void]$sb.Append("['$tag']=[==[$value]==],") }
([xml][IO.File]::ReadAllText("$mod\Text\CheatStudio_Text_en_US.xml")).SelectNodes('//Row') | ForEach-Object { & $add $_.Tag $_.Text }
$code = Get-ChildItem $mod -Recurse -Filter *.lua | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }
$borrowed = [regex]::Matches($code, '"(LOC_(?!CHEATSTUDIO)\w+)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
Get-ChildItem "$GamePath\Base\Assets\Text\en_US", "$GamePath\DLC\Expansion1\Text\en_US", "$GamePath\DLC\Expansion2\Text\en_US" -Recurse -Filter *.xml | ForEach-Object {
  foreach ($m in [regex]::Matches([IO.File]::ReadAllText($_.FullName), '<(?:Row|Replace) Tag="(\w+)"\s*>\s*<Text>([^<]*)</Text>')) {
    if ($borrowed -contains $m.Groups[1].Value) { & $add $m.Groups[1].Value $m.Groups[2].Value } } }
[void]$sb.Append('}')
try {
  [void]$lua.DoString($sb.ToString())
  foreach ($f in "$PSScriptRoot\mock.lua", "$mod\Scripts\CheatStudio_Gameplay.lua", "$mod\UI\CheatStudio.lua", "$PSScriptRoot\cases.lua") {
    $r = $lua.DoString([IO.File]::ReadAllText($f), $null, (Split-Path $f -Leaf)) }
  "PASS: $($r.Number) checks"
} catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; "FAIL: $($e.DecoratedMessage) $($e.Message)"; exit 1 }
