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

# The game refuses a file with too many top-level locals (about 200 registers), MoonSharp does not mind.
# A local inside a "do -- Name" block must not be used outside of it: it would silently be nil there.
foreach ($file in Get-ChildItem $mod -Recurse -Filter *.lua) {
  $active = 0; $most = 0; $block = $null; $before = 0; $blocks = @{}; $lines = [IO.File]::ReadAllLines($file.FullName)
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match "^do -- (.+)$") { $block = @{ Name = $Matches[1]; From = $i; Locals = @() }; $before = $active }
    elseif ($lines[$i] -match "^end -- ") { $block.To = $i; $blocks[$block.Name] = $block; $active = $before; $block = $null }
    elseif ($lines[$i] -match "^local function (\w+)" -or $lines[$i] -match "^local ([\w, \t]+?)\s*(=|;|$)") {
      $found = $Matches[1] -split "," | ForEach-Object { $_.Trim() }
      $active += @($found).Count; $most = [Math]::Max($most, $active)
      if ($block) { $block.Locals += $found } } }
  foreach ($b in $blocks.Values) { for ($i = 0; $i -lt $lines.Count; $i++) { if ($i -lt $b.From -or $i -gt $b.To) {
    $line = $lines[$i] -replace "--.*$" -replace "`"[^`"]*`""
    foreach ($n in $b.Locals) { if ($line -cmatch "(?<![\w.:])$n\b" -and -not ($blocks.Values | Where-Object { $i -ge $_.From -and $i -le $_.To -and $_.Locals -ccontains $n })) { "FAIL: $($file.Name):$($i + 1) uses $n, which exists only in the block $($b.Name)"; exit 1 } } } } }
  if ($most -gt 175) { "FAIL: $($file.Name) has $most locals at its top level, the game may refuse it (limit 175)"; exit 1 }
  "$($file.Name): at most $most top-level locals"
}

# Units answer to GetUnitType in the interface but only to GetType in gameplay scripts; the mock knows both
$wrong = Select-String "$mod\Scripts\*.lua" -Pattern "GetUnitType|\bUI\.|\bControls\."
if ($wrong) { "FAIL: only exists in the interface: $($wrong[0].Filename):$($wrong[0].LineNumber) $($wrong[0].Line.Trim())"; exit 1 }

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
$auto = [xml](Get-Content "$mod\UI\CheatStudio_Auto.xml" -Raw)
@($xml.SelectNodes('//*[@ID][not(ancestor::Instance)]')) + @($auto.SelectNodes('//*[@ID]')) | ForEach-Object { [void]$sb.Append("['$($_.ID)']=$(($_.Hidden -eq '1').ToString().ToLower()),") }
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
  foreach ($f in "$PSScriptRoot\mock.lua", "$mod\Scripts\CheatStudio_Gameplay.lua", "$PSScriptRoot\mock-auto.lua", "$mod\UI\CheatStudio_Allowed.lua", "$mod\UI\CheatStudio_Auto.lua", "$mod\UI\CheatStudio_Movies.lua", "$mod\UI\CheatStudio_WorldCongressPopup.lua", "$mod\UI\CheatStudio_DiplomacyActionView.lua", "$mod\UI\CheatStudio_ActionPanel.lua", "$mod\UI\CheatStudio.lua", "$PSScriptRoot\cases.lua", "$PSScriptRoot\cases-auto.lua") {
    $r = $lua.DoString([IO.File]::ReadAllText($f), $null, (Split-Path $f -Leaf)) }
  "PASS: $($r.Number) checks"
} catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; "FAIL: $($e.DecoratedMessage) $($e.Message)"; exit 1 }
