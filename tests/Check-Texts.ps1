# Checks the translations: nothing missing, placeholders intact, and labels that fit their buttons
# when measured with the game's own fonts.
param([string]$GamePath = "${env:ProgramFiles(x86)}\Steam\steamapps\common\Sid Meier's Civilization VI")
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath "$GamePath\Base\Assets\UI")) { throw "Game not found at $GamePath. Pass -GamePath." }
Add-Type -AssemblyName PresentationCore, WindowsBase
$mod = Join-Path (Split-Path $PSScriptRoot) 'CheatStudio'
$languages = 'en_US', 'de_DE', 'es_ES', 'fr_FR', 'it_IT', 'ja_JP', 'ko_KR', 'pl_PL', 'pt_BR', 'ru_RU', 'zh_Hans_CN', 'zh_Hant_HK'
$problems = [Collections.Generic.List[string]]::new()
$prefix = 'LOC_CHEATSTUDIO_'

# Our own texts
$text = @{}
foreach ($l in $languages) {
  $text[$l] = @{}
  $xml = [xml][IO.File]::ReadAllText("$mod\Text\CheatStudio_Text_$l.xml")
  foreach ($row in $xml.SelectNodes('//Row')) {
    if ($text[$l].ContainsKey($row.Tag)) { $problems.Add("${l}: $($row.Tag) is there twice") }
    if ($l -ne 'en_US' -and $row.Language -ne $l) { $problems.Add("${l}: $($row.Tag) has the wrong language") }
    $text[$l][$row.Tag] = [string]$row.Text
  }
}
foreach ($l in $languages) {
  foreach ($tag in $text.en_US.Keys) {
    $t = $text[$l][$tag]
    if (-not $t) { $problems.Add("${l}: $tag is missing"); continue }
    $want = ([regex]::Matches($text.en_US[$tag], '\{\d_\w+\}').Value | Sort-Object) -join ' '
    $have = ([regex]::Matches($t, '\{\d_\w+\}').Value | Sort-Object) -join ' '
    if ($want -ne $have) { $problems.Add("${l}: $tag has placeholders '$have' instead of '$want'") }
    if (($t -replace '\{\d_\w+\}') -match '[{}|]') { $problems.Add("${l}: $tag has a stray { } or |") }
  }
  foreach ($tag in $text[$l].Keys) { if (-not $text.en_US.ContainsKey($tag)) { $problems.Add("${l}: $tag does not exist in English") } }
}

# Every text the code asks for has to exist, and every text should be used
$code = (Get-ChildItem $mod -Recurse -Include *.lua, CheatStudio.xml, CheatStudio_Input.xml | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
$used = [Collections.Generic.HashSet[string]]::new()
foreach ($m in [regex]::Matches($code, "$prefix([A-Z0-9_]+)")) { [void]$used.Add($m.Groups[1].Value) }
foreach ($m in [regex]::Matches($code, '\bT\(([^\n]*)')) { foreach ($s in [regex]::Matches($m.Groups[1].Value, '"([A-Z][A-Z0-9_]+)"')) { [void]$used.Add($s.Groups[1].Value) } }
foreach ($k in $used) { if ($k -and $k -notmatch '^(ICON|RESOURCECLASS)' -and -not $k.StartsWith('LOC_') -and -not $text.en_US.ContainsKey($prefix + $k)) { $problems.Add("The code uses $k, which has no text") } }
foreach ($tag in $text.en_US.Keys) { if (-not $used.Contains($tag.Substring($prefix.Length))) { $problems.Add("$tag is never used") } }

# The game's own texts that the mod borrows
$borrowed = [regex]::Matches($code, '"(LOC_(?!CHEATSTUDIO)[A-Z0-9_]+)"').Groups | Where-Object Name -eq '1' | ForEach-Object Value | Sort-Object -Unique
$files = @(Get-ChildItem "$GamePath\Base\Assets\Text", "$GamePath\DLC\Expansion1\Text", "$GamePath\DLC\Expansion2\Text" -Recurse -Filter *.xml)
foreach ($f in $files) {
  $raw = [IO.File]::ReadAllText($f.FullName)
  foreach ($tag in $borrowed) {
    foreach ($m in [regex]::Matches($raw, "<(?:Row|Replace) Tag=`"$tag`"(?: Language=`"(\w+)`")?\s*>\s*<Text>([^<]*)</Text>")) {
      $l = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { 'en_US' }
      if ($text.ContainsKey($l)) { $text[$l][$tag] = $m.Groups[2].Value.Split('|')[0] }
    }
  }
}
foreach ($l in $languages) { foreach ($tag in $borrowed) { if ($tag -notlike 'LOC_OPTIONS_KEY*' -and -not $text[$l][$tag]) { $problems.Add("${l}: the game has no $tag") } } }

# Widths
$fonts = "$GamePath\Base\Assets\UI\Fonts"
$cjk = @{ ja_JP = 'jp'; ko_KR = 'kr'; zh_Hans_CN = 'sc'; zh_Hant_HK = 'tc' }
$faces = @{}
function Get-Face($l, $isFlair) {
  $file = if ($cjk[$l]) { "NotoSans\NotoSansCJK$($cjk[$l])-$(if ($isFlair) { 'Regular' } else { 'Medium' }).otf" } elseif ($isFlair) { 'MinionPro\MinionPro-Medium.otf' } else { 'MyriadPro\MyriadPro-Semibold-MOD.otf' }
  if (-not $faces[$file]) { $faces[$file] = [Windows.Media.GlyphTypeface]::new([Uri]"$fonts\$file") }
  $faces[$file]
}
function Get-Width($l, $s, $size, $isFlair) {
  $face = Get-Face $l $isFlair; $w = 0.0
  foreach ($c in $s.ToCharArray()) { $g = [uint16]0; if ($face.CharacterToGlyphMap.TryGetValue([int]$c, [ref]$g)) { $w += $face.AdvanceWidths[$g] } else { $problems.Add("${l}: no letter '$c' in the game's font"); $w += 0.6 } }
  $w * $size
}
# Fits when shrunk by up to 4 points, as SetFitted in CheatStudio.lua does
function Test-Fit($l, $key, $width, $size, $isFlair = $false, $smallest = $size - 4) {
  $tag = if ($key.StartsWith('LOC_')) { $key } else { $prefix + $key }
  $s = $text[$l][$tag] -replace '\{1_Amount\}', '+5'
  $w = Get-Width $l $s $smallest $isFlair
  if ($w -gt $width) { $problems.Add("${l}: '$s' is $([int]$w) wide, room for $width ($key)") }
}
$tabs = 'LOC_PEDIA_UNITS_TITLE', 'LOC_PEDIA_RESOURCES_TITLE', 'RESEARCH', 'CITY', 'MAP', 'LOC_HUD_EMPIRE_LENS', 'LOC_UI_RELIGION_TITLE', 'LOC_HUD_REPORTS_TRADE_DIPLOMACY'
$slip = 'PLACE_ON_MAP', 'SPAWN_CAPITAL', 'ADD_STOCKPILE', 'ADD_STRATEGIC', 'ADD_LUXURY', 'COMPLETE', 'REMOVE', 'FINISH_TECH', 'FINISH_CIVIC', 'ALL_TECHS', 'ALL_CIVICS',
  'LOYALTY_BY', 'LOYALTY_ALL', 'SPY_DO', 'E_SPY_OWN', 'FREE_CITY', 'FREE_CITY_ASK', 'RAZE', 'RAZE_ASK', 'ADD_BUILDING', 'REMOVE_BUILDING', 'REMOVE_DISTRICT', 'USE_ON_MAP', 'MY_VIEW', 'WHOLE_MAP', 'ADD', 'TAKE', 'HEAL_ALL',
  'MOVES_ALL', 'REPAIR_ALL', 'CLAIM', 'CLAIM_ALL', 'TURN_ON', 'TURN_OFF', 'PLAY_TURNS', 'FAV_ADD', 'FAV_REMOVE', 'REVEAL', 'CHAIN_ONE', 'CHAIN_ALL', 'NO_CITY', 'MEET', 'MEET_ALL', 'ALLY', 'LOC_DIPLOACTION_MAKE_PEACE_NAME', 'LOC_DIPLOACTION_DECLARE_FORMAL_WAR_NAME',
  'SET_FOLLOWERS', 'CONVERT', 'CONVERT_ALL', 'FAITH_REMOVE', 'FAITH_REMOVE_ALL', 'FAITH_ONLY', 'FAITH_ONLY_ALL', 'CONVERT_STATES', 'REMOVE_STATES', 'ONLY_STATES', 'ADD_BELIEF', 'LOC_UNITOPERATION_FOUND_RELIGION_DESCRIPTION', 'LOC_DIPLO_RENEW_ALLIANCE_BUTTON_REJECT', 'LOC_DIPLOACTION_DIPLOMATIC_DELEGATION_NAME'
$slip += 'GOAL_NONE', 'GOAL_LEADER', 'GOAL_WAR', 'SPOTS_SHOW', 'SPOTS_HIDE', 'PRESET_LITTLE', 'PRESET_ROUTINE', 'PRESET_MOST', 'PRESET_OFF', 'UNLOCK', 'UNLOCK_ALL', 'SET_GOVERNMENT', 'BOOST', 'BOOST_ALL', 'AMENITIES_BY', 'GIVE_CITY', 'PROMOTE', 'RENAME', 'RECRUIT', 'DISCOVER', 'LOC_DIPLOACTION_DECLARE_FRIENDSHIP_NAME'
$quick = 'PROMOTIONS', 'CHARGES', 'TELEPORT', 'RENAME', 'HEAL', 'MOVES', 'MOVES5', 'LEVELUP', 'CORPS', 'ARMY', 'DUPLICATE', 'DELETE', 'DELETE_ASK', 'REPAIR', 'BUILD', 'LOYALTY', 'POPULATION', 'LOC_PEDIA_BUILDINGS_TITLE', 'LOC_PEDIA_DISTRICTS_TITLE'
$filters = @(
  @('ALL', 'LAND', 'NAVAL', 'AIR', 'CIVILIAN', 'RELIGIOUS', 'SELECTED'),
  @('ALL', 'LOC_RESOURCECLASS_STRATEGIC_NAME', 'LOC_RESOURCECLASS_LUXURY_NAME', 'LOC_RESOURCECLASS_BONUS_NAME'),
  @('TECHS', 'CIVICS', 'LOC_PEDIA_GOVERNMENTS_PAGEGROUP_GOVERNMENTS_NAME', 'POLICIES'), @('LOC_PEDIA_BUILDINGS_TITLE', 'LOC_PEDIA_DISTRICTS_TITLE', 'LOC_HUD_CITY_WONDERS', 'MANAGE', 'LOC_UNIT_SPY_NAME'),
  @('LOC_WORLDBUILDER_PLACEMENT_MODE_FEATURES', 'LOC_TECH_FILTER_IMPROVEMENTS', 'LOC_PEDIA_CONCEPTS_PAGE_MOVEMENT_2_CHAPTER_CONTENT_TITLE', 'LOC_OPTIONS_TERRAIN', 'ERASE', 'DISASTERS'),
  @('ALL', 'TREASURY', 'LOC_PEDIA_GREATPEOPLE_TITLE', 'PERSONS', 'HEROES', 'AUTOMATIC'),
  @('LOC_PEDIA_RELIGIONS_TITLE', 'NOT_FOUNDED', 'BELIEFS'),
  @('ALL', 'LOC_DIPLO_STATE_WAR_NAME', 'LOC_DIPLOPANEL_AT_PEACE', 'LOC_DIPLO_STATE_ALLIED_NAME', 'NOT_MET'))
foreach ($l in $languages) {
  foreach ($k in $tabs) { Test-Fit $l $k 79 18 $true }
  foreach ($k in $slip) { Test-Fit $l $k 188 14 }
  foreach ($k in $quick) { Test-Fit $l $k 102 14 }
  foreach ($k in $text.en_US.Keys | Where-Object { $_ -match '_(SEARCH_\w+|SEARCH)$' -and $_ -like "$prefix*" }) { Test-Fit $l $k 175 14 }
  Test-Fit $l 'DOCK_TOGGLE' 216 14; Test-Fit $l 'OPEN' 60 14; Test-Fit $l 'DONE' 76 14; Test-Fit $l 'STOP' 76 14
  Test-Fit $l 'NOW' 54 14 $false 14; Test-Fit $l 'LOC_SLOTLABEL_PLAYER' 80 14 $false 14; Test-Fit $l 'TYPE_AMOUNT' 184 14 $false 14
  foreach ($k in 'E_PROMOTION', 'PLACE_ONE', 'PLACE_MANY', 'PLACE_MARKED') { Test-Fit $l $k 510 14 $false 14 }
  foreach ($k in 'ERASE_FEATURE', 'ERASE_IMPROVEMENT', 'ERASE_ROUTE', 'ERASE_RESOURCE', 'ERASE_UNITS', 'ERASE_FALLOUT', 'GIVE_CITY', 'FOUND_CITY', 'LIGHT_YEARS', 'RENAME', 'REPAIR', 'AUTO_HEAL', 'AUTO_BUILD', 'AUTO_GOLD', 'AUTO_MOVES', 'AUTO_SAVE', 'AUTO_FAITH', 'AUTO_LOYALTY', 'AUTO_RESEARCH', 'AUTO_DISTRICTS', 'AUTO_TRADE', 'AUTO_POLICIES', 'AUTO_GOVERNORS', 'AUTO_PEOPLE', 'AUTO_BELIEFS', 'AUTO_MISSIONARIES', 'AUTO_TOURISM', 'AUTO_SPIES', 'AUTO_MOVIES', 'AUTO_GREATWORKS', 'AUTO_CONGRESS', 'AUTO_DEALS', 'AUTO_BUY', 'AUTO_ASK', 'GOAL', 'LEAVE_OUT', 'AUTO_PRODUCTION', 'AUTO_WONDERS', 'AUTO_IMPROVE', 'AUTO_UPGRADE', 'AUTO_PROMOTE', 'AUTO_ENVOYS', 'AUTO_QUIET', 'PRESETS', 'RECENT', 'AUTO_PLAY', 'LOC_DIPLOMATIC_FAVOR_NAME', 'LOC_ACTION_PANEL_GOVERNOR_OPPORTUNITY') {
    $tag = if ($k.StartsWith('LOC_')) { $k } else { $prefix + $k }
    foreach ($word in $text[$l][$tag] -split ' ') { $w = Get-Width $l $word 12 $false; if ($w -gt 92) { $problems.Add("${l}: '$word' is $([int]$w) wide on a tile, room for 92") } }
  }
  # Three lines under the picked tile
  foreach ($k in $text.en_US.Keys | Where-Object { $_ -match 'NOTE$|ERASE_\w+_TIP$|REPAIR_TIP$' }) { $w = Get-Width $l $text[$l][$k] 14 $false; if ($w -gt 560) { $problems.Add("${l}: $k needs more than three lines") } elseif ($k -match '(STRATEGIC|LUXURY|BONUS|IMPROVEMENT)_NOTE$' -and $w -gt 370) { $problems.Add("${l}: $k needs more than two lines below its era") } }
  foreach ($set in $filters) {
    $total = $bare = 4 * ($set.Count - 1)
    foreach ($k in $set) {
      $tag = if ($k.StartsWith('LOC_')) { $k } else { $prefix + $k }
      $w = Get-Width $l $text[$l][$tag] 12 $false
      $total += $w + 25; $bare += $w + 10
    }
    if ($total -gt 456 -and $bare -gt 456) { $problems.Add("${l}: filters $($set -join ', ') need $([int]$total), room for 456") }
  }
}
if ($problems.Count) { $problems | Sort-Object -Unique; exit 1 }
"PASS: $($text.en_US.Keys.Where({ $_ -like "$prefix*" }).Count) texts in $($languages.Count) languages"
