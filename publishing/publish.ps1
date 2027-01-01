# Updates the Steam Workshop item through the Steam app that is running and signed in, so it needs no password.
# It uses the Steam library that comes with the game. Needs PowerShell 7 (pwsh).
#   pwsh -File publishing\publish.ps1                                     only checks and compares, uploads nothing
#   pwsh -File publishing\publish.ps1 -Upload Mod,Text,Pictures           uploads these parts
# Mod:      dist\workshop\CheatStudio (run Package.ps1 first), with publishing\change-notes.txt as the change notes
# Text:     publishing\steam-description.txt
# Cover:    publishing\cover-square.jpg
# Pictures: publishing\screenshots\*.jpg, in the order of their names. Only the ones that differ are sent.
# Title, tags and visibility are never touched.
param(
	[string[]]$Upload = @(),
	[switch]$GameOpen,	# upload although the game is running. Steam may refresh the subscribed copy, so save first.
	[string]$Game = "D:\SteamLibrary\steamapps\common\Sid Meier's Civilization VI"
)
$ErrorActionPreference = 'Stop'
$Upload = @($Upload -split ',' | ForEach-Object Trim | Where-Object { $_ })		# pwsh -File hands over "Mod,Text" as one word
foreach ($part in $Upload) { if ($part -notin 'Mod', 'Text', 'Cover', 'Pictures') { throw "Unknown part: $part" } }
$ITEM = [uint64]3864409004; $APP = [uint32]289070
$TOOLS = [uint32]404350	# the development tools made the item, and Steam only takes pictures from the program that did
$root = Split-Path $PSScriptRoot

# --- What is here
$source = Join-Path $root 'CheatStudio'; $content = Join-Path $root 'dist\workshop\CheatStudio'
[xml]$modinfo = Get-Content -Raw -LiteralPath (Join-Path $source 'CheatStudio.modinfo')
$version = $modinfo.Mod.version
$text = [IO.File]::ReadAllText("$PSScriptRoot\steam-description.txt").Trim().Replace("`r`n", "`n")
$cover = Get-Item -LiteralPath "$PSScriptRoot\cover-square.jpg"
$pictures = @(Get-ChildItem -LiteralPath "$PSScriptRoot\screenshots" -Filter *.jpg | Sort-Object Name)
$notesFile = "$PSScriptRoot\change-notes.txt"
$notes = if (Test-Path -LiteralPath $notesFile) { [IO.File]::ReadAllText($notesFile).Trim().Replace("`r`n", "`n") } else { '' }

$problems = [Collections.Generic.List[string]]::new()
function Add-Problem([string]$part, [string]$what) { $problems.Add("$part`: $what") }
function Get-Listing([string]$folder) {
	Get-ChildItem -LiteralPath $folder -Recurse -File | ForEach-Object {
		$_.FullName.Substring($folder.Length + 1) + ' ' + (Get-FileHash -LiteralPath $_.FullName).Hash }
}
if (-not (Test-Path -LiteralPath $content)) { Add-Problem Mod 'not packaged, run Package.ps1' }
else {
	$built = @(Get-Listing $content | Where-Object { $_ -notlike 'LICENSE *' })
	if (Compare-Object $built @(Get-Listing $source)) { Add-Problem Mod 'the package differs from the source, run Package.ps1' }
}
if (-not $notes.StartsWith("[b]Version $version[/b]")) { Add-Problem Mod "change-notes.txt must start with [b]Version $version[/b]" }
if ([Text.Encoding]::UTF8.GetByteCount($notes) -ge 8000) { Add-Problem Mod 'the change notes are too long for Steam' }
if ([Text.Encoding]::UTF8.GetByteCount($text) -ge 8000) { Add-Problem Text 'the description is too long for Steam' }
if ($cover.Length -ge 1MB) { Add-Problem Cover 'must be smaller than 1 MB' }
foreach ($p in $pictures) { if ($p.Length -ge 1MB) { Add-Problem Pictures "$($p.Name) must be smaller than 1 MB" } }
if (-not $GameOpen -and (Get-Process 'CivilizationVI*' -ErrorAction SilentlyContinue)) { Add-Problem Mod 'the game is running, close it first, or add -GameOpen' }

# --- Steam
$library = Join-Path $Game 'Base\Binaries\Win64Steam\steam_api64.dll'
$signature = Get-AuthenticodeSignature -LiteralPath $library
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Valve') { throw "$library is not signed by Valve." }
[void][Runtime.InteropServices.NativeLibrary]::Load($library)
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Steam {
	const string L = "steam_api64";
	const UnmanagedType U8 = UnmanagedType.LPUTF8Str;
	const UnmanagedType B = UnmanagedType.I1;
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_Init();
	[DllImport(L)] public static extern void SteamAPI_Shutdown();
	[DllImport(L)] public static extern void SteamAPI_RunCallbacks();
	[DllImport(L)] public static extern int SteamAPI_GetHSteamUser();
	[DllImport(L)] public static extern IntPtr SteamInternal_FindOrCreateUserInterface(int user, [MarshalAs(U8)] string version);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUser_BLoggedOn(IntPtr u);
	[DllImport(L)] public static extern ulong SteamAPI_ISteamUser_GetSteamID(IntPtr u);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUtils_IsAPICallCompleted(IntPtr u, ulong call, [MarshalAs(B)] out bool failed);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUtils_GetAPICallResult(IntPtr u, ulong call, byte[] data, int size, int callback, [MarshalAs(B)] out bool failed);
	// Reading
	[DllImport(L)] public static extern ulong SteamAPI_ISteamUGC_CreateQueryUGCDetailsRequest(IntPtr g, ulong[] ids, uint count);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_SetReturnLongDescription(IntPtr g, ulong query, [MarshalAs(B)] bool on);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_SetReturnAdditionalPreviews(IntPtr g, ulong query, [MarshalAs(B)] bool on);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_SetAllowCachedResponse(IntPtr g, ulong query, uint seconds);
	[DllImport(L)] public static extern ulong SteamAPI_ISteamUGC_SendQueryUGCRequest(IntPtr g, ulong query);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_GetQueryUGCResult(IntPtr g, ulong query, uint index, byte[] details);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_GetQueryUGCPreviewURL(IntPtr g, ulong query, uint index, byte[] url, uint urlSize);
	[DllImport(L)] public static extern uint SteamAPI_ISteamUGC_GetQueryUGCNumAdditionalPreviews(IntPtr g, ulong query, uint index);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_GetQueryUGCAdditionalPreview(IntPtr g, ulong query, uint index, uint preview, byte[] url, uint urlSize, byte[] name, uint nameSize, out int type);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_ReleaseQueryUGCRequest(IntPtr g, ulong query);
	// Writing
	[DllImport(L)] public static extern ulong SteamAPI_ISteamUGC_StartItemUpdate(IntPtr g, uint app, ulong item);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_SetItemDescription(IntPtr g, ulong update, [MarshalAs(U8)] string text);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_SetItemContent(IntPtr g, ulong update, [MarshalAs(U8)] string folder);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_SetItemPreview(IntPtr g, ulong update, [MarshalAs(U8)] string file);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_AddItemPreviewFile(IntPtr g, ulong update, [MarshalAs(U8)] string file, int type);
	[DllImport(L)] [return: MarshalAs(B)] public static extern bool SteamAPI_ISteamUGC_UpdateItemPreviewFile(IntPtr g, ulong update, uint index, [MarshalAs(U8)] string file);
	[DllImport(L)] public static extern ulong SteamAPI_ISteamUGC_SubmitItemUpdate(IntPtr g, ulong update, [MarshalAs(U8)] string note);
	[DllImport(L)] public static extern int SteamAPI_ISteamUGC_GetItemUpdateProgress(IntPtr g, ulong update, out ulong done, out ulong total);
}
'@

function Read-Text([byte[]]$bytes, [int]$at = 0) {
	$end = [Array]::IndexOf($bytes, [byte]0, $at)
	if ($end -lt 0) { $end = $bytes.Length }
	[Text.Encoding]::UTF8.GetString($bytes, $at, $end - $at)
}
function Wait-Steam([uint64]$call, [int]$callback, [int[]]$sizes, [string]$what, [double]$minutes, [uint64]$update = 0) {
	if ($call -eq 0) { throw "$what`: Steam did not take the request." }
	$end = (Get-Date).AddMinutes($minutes); $failed = $false; $shown = ''
	while (-not [Steam]::SteamAPI_ISteamUtils_IsAPICallCompleted($utils, $call, [ref]$failed)) {
		if ((Get-Date) -gt $end) { throw "$what`: no answer from Steam. Look at the Workshop page before trying again." }
		if ($update) {
			$done = [uint64]0; $total = [uint64]0
			$state = [Steam]::SteamAPI_ISteamUGC_GetItemUpdateProgress($ugc, $update, [ref]$done, [ref]$total)
			$now = @('waiting', 'preparing', 'preparing the files', 'uploading the files', 'uploading the pictures', 'committing')[$state]
			if ($now -ne $shown) { Write-Host "  $now"; $shown = $now }
		}
		Start-Sleep -Milliseconds 100
	}
	if ($failed) { throw "$what`: the connection to Steam failed." }
	foreach ($size in $sizes) {
		$data = [byte[]]::new($size)
		if ([Steam]::SteamAPI_ISteamUtils_GetAPICallResult($utils, $call, $data, $size, $callback, [ref]$failed) -and -not $failed) { return , $data }
	}
	throw "$what`: Steam's answer could not be read."
}
function Get-Item-Online {
	$query = [Steam]::SteamAPI_ISteamUGC_CreateQueryUGCDetailsRequest($ugc, [uint64[]]@($ITEM), 1)
	try {
		[void][Steam]::SteamAPI_ISteamUGC_SetReturnLongDescription($ugc, $query, $true)
		[void][Steam]::SteamAPI_ISteamUGC_SetReturnAdditionalPreviews($ugc, $query, $true)
		[void][Steam]::SteamAPI_ISteamUGC_SetAllowCachedResponse($ugc, $query, 0)
		$answer = Wait-Steam ([Steam]::SteamAPI_ISteamUGC_SendQueryUGCRequest($ugc, $query)) 3401 @(280, 24) 'reading the item' 1
		$result = [BitConverter]::ToInt32($answer, 8)
		if ($result -ne 1) { throw "reading the item: Steam answered with result $result." }
		$d = [byte[]]::new(32768)
		if (-not [Steam]::SteamAPI_ISteamUGC_GetQueryUGCResult($ugc, $query, 0, $d)) { throw 'The item could not be read.' }
		$url = [byte[]]::new(2048); $name = [byte[]]::new(1024); $type = 0
		[void][Steam]::SteamAPI_ISteamUGC_GetQueryUGCPreviewURL($ugc, $query, 0, $url, 2048)
		$item = [pscustomobject]@{
			Id = [BitConverter]::ToUInt64($d, 0); Result = [BitConverter]::ToInt32($d, 8); App = [BitConverter]::ToUInt32($d, 20)
			Title = Read-Text $d 24; Text = (Read-Text $d 153).Replace("`r`n", "`n").Trim(); Owner = [BitConverter]::ToUInt64($d, 8160)
			Updated = [DateTimeOffset]::FromUnixTimeSeconds([BitConverter]::ToUInt32($d, 8172)).LocalDateTime
			Visibility = [BitConverter]::ToInt32($d, 8180); Cover = Read-Text $url; Pictures = [Collections.Generic.List[object]]::new()
		}
		$count = [Steam]::SteamAPI_ISteamUGC_GetQueryUGCNumAdditionalPreviews($ugc, $query, 0)
		for ($i = [uint32]0; $i -lt $count; $i++) {
			[Array]::Clear($url); [Array]::Clear($name)
			if (-not [Steam]::SteamAPI_ISteamUGC_GetQueryUGCAdditionalPreview($ugc, $query, 0, $i, $url, 2048, $name, 1024, [ref]$type)) { throw "Picture $i could not be read." }
			$item.Pictures.Add([pscustomobject]@{ Index = $i; Name = Read-Text $name; Url = Read-Text $url; Type = $type })
		}
		$item
	} finally { [void][Steam]::SteamAPI_ISteamUGC_ReleaseQueryUGCRequest($ugc, $query) }
}
# Whether each online picture is byte for byte the local file
function Test-Same([object[]]$pairs) {
	$pairs | ForEach-Object -Parallel {
		$pair = $_; $same = $false
		try {
			$bytes = (Invoke-WebRequest -Uri $pair.Url -TimeoutSec 20).Content
			$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([byte[]]$bytes))
			$same = $hash -eq (Get-FileHash -LiteralPath $pair.File).Hash
		} catch { Write-Warning "$($pair.Label) could not be compared, counts as different: $($_.Exception.Message)" }
		[pscustomobject]@{ Label = $pair.Label; Same = $same }
	} -ThrottleLimit 6
}

$env:SteamAppId = "$TOOLS"; $env:SteamGameId = "$TOOLS"
if (-not [Steam]::SteamAPI_Init()) { throw 'Steam could not be reached. Start it and sign in.' }
try {
	$user = [Steam]::SteamAPI_GetHSteamUser()
	$me = [Steam]::SteamInternal_FindOrCreateUserInterface($user, 'SteamUser020')
	$utils = [Steam]::SteamInternal_FindOrCreateUserInterface(0, 'SteamUtils009')
	$ugc = [Steam]::SteamInternal_FindOrCreateUserInterface($user, 'STEAMUGC_INTERFACE_VERSION012')
	if ($me -eq 0 -or $utils -eq 0 -or $ugc -eq 0) { throw 'This Steam library does not fit the script.' }
	if (-not [Steam]::SteamAPI_ISteamUser_BLoggedOn($me)) { throw 'Steam is offline.' }

	$online = Get-Item-Online
	if ($online.Id -ne $ITEM -or $online.Result -ne 1 -or $online.App -ne $APP) { throw 'This is not the expected Workshop item.' }
	$isMine = $online.Owner -eq [Steam]::SteamAPI_ISteamUser_GetSteamID($me)
	"online:      '$($online.Title)', updated $($online.Updated.ToString('yyyy-MM-dd HH:mm')), $(@('public', 'friends only', 'private', 'unlisted')[$online.Visibility]), yours: $isMine"
	"here:        version $version, $($pictures.Count) pictures"

	$images = @($online.Pictures | Where-Object Type -eq 0)
	$pairs = @([pscustomobject]@{ Label = 'cover'; Url = $online.Cover; File = $cover.FullName })
	for ($i = 0; $i -lt [Math]::Min($images.Count, $pictures.Count); $i++) {
		$pairs += [pscustomobject]@{ Label = "$i"; Url = $images[$i].Url; File = $pictures[$i].FullName }
	}
	$same = @{}; Test-Same $pairs | ForEach-Object { $same[$_.Label] = $_.Same }
	"description: $(if ($online.Text -ceq $text) { 'same' } else { "different ($($online.Text.Length) characters online, $($text.Length) here)" })"
	"cover:       $(if ($same['cover']) { 'same' } else { 'different' })"
	$plan = for ($i = 0; $i -lt $pictures.Count; $i++) {
		$todo = if ($i -ge $images.Count) { 'add' } elseif ($same["$i"]) { 'same' } else { 'replace' }
		[pscustomobject]@{ Todo = $todo; File = $pictures[$i]; Index = if ($i -lt $images.Count) { $images[$i].Index }; Old = if ($i -lt $images.Count) { $images[$i].Name } }
	}
	"pictures:    $($images.Count) online, " + (($plan | Group-Object Todo | ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', ')
	$plan | Where-Object Todo -ne 'same' | ForEach-Object { "  $($_.Todo) $($_.File.Name)$(if ($_.Old) { " (now: $($_.Old))" })" }
	if ($images.Count -gt $pictures.Count) { Add-Problem Pictures "$($images.Count - $pictures.Count) more online than here; remove them on the Workshop page" }
	if (-not $isMine) { foreach ($part in 'Mod', 'Text', 'Cover', 'Pictures') { Add-Problem $part 'the item belongs to another account' } }
	$problems | ForEach-Object { "not ready, $_" }

	if (-not $Upload) { 'Only checked, nothing was uploaded.'; return }
	$blocking = @($problems | Where-Object { ($_ -split ':')[0] -in $Upload })
	if ($blocking) { throw "Nothing was uploaded. $($blocking -join '; ')" }

	$update = [Steam]::SteamAPI_ISteamUGC_StartItemUpdate($ugc, $APP, $ITEM)
	$accepted = $update -ne 0 -and $update -ne [uint64]::MaxValue
	if ($Upload -contains 'Mod') { $accepted = $accepted -and [Steam]::SteamAPI_ISteamUGC_SetItemContent($ugc, $update, $content) }
	if ($Upload -contains 'Text') { $accepted = $accepted -and [Steam]::SteamAPI_ISteamUGC_SetItemDescription($ugc, $update, $text) }
	if ($Upload -contains 'Cover') { $accepted = $accepted -and [Steam]::SteamAPI_ISteamUGC_SetItemPreview($ugc, $update, $cover.FullName) }
	if ($Upload -contains 'Pictures') {
		foreach ($p in $plan) {
			if ($p.Todo -eq 'replace') { $accepted = $accepted -and [Steam]::SteamAPI_ISteamUGC_UpdateItemPreviewFile($ugc, $update, $p.Index, $p.File.FullName) }
			elseif ($p.Todo -eq 'add') { $accepted = $accepted -and [Steam]::SteamAPI_ISteamUGC_AddItemPreviewFile($ugc, $update, $p.File.FullName, 0) }
		}
	}
	if (-not $accepted) { throw 'Steam refused to prepare the update. Nothing was uploaded.' }
	"uploading:   $($Upload -join ', ')"
	$note = if ($Upload -contains 'Mod') { $notes } else { $null }
	$answer = Wait-Steam ([Steam]::SteamAPI_ISteamUGC_SubmitItemUpdate($ugc, $update, $note)) 3404 @(16, 8) 'uploading' 8 $update
	$result = [BitConverter]::ToInt32($answer, 0)
	if ($result -ne 1) { throw "Steam refused the update with result $result. Look at the Workshop page before trying again." }
	if ($answer[4]) { 'Steam wants you to accept the Workshop terms on the item page before others can see the update.' }

	$after = Get-Item-Online
	"online now:  updated $($after.Updated.ToString('yyyy-MM-dd HH:mm')), description $(if ($after.Text -ceq $text) { 'same as here' } else { 'different from here' }), $(@($after.Pictures | Where-Object Type -eq 0).Count) pictures"
	"https://steamcommunity.com/sharedfiles/filedetails/?id=$ITEM"
} finally { [Steam]::SteamAPI_Shutdown() }
