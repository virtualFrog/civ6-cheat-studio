# Paints Cheat Studio's textures. Writes .dds for the game and .png for previews.
param([string]$ArtDir = "$PSScriptRoot\..\CheatStudio\Art", [Parameter(Mandatory)][string]$PngDir)
Add-Type -AssemblyName System.Drawing.Common
New-Item -ItemType Directory -Force $ArtDir, $PngDir | Out-Null

function Save-Art([Drawing.Bitmap]$bmp, [string]$name) {
  $w = $bmp.Width; $h = $bmp.Height
  $rect = [Drawing.Rectangle]::new(0, 0, $w, $h)
  $data = $bmp.LockBits($rect, 'ReadOnly', 'Format32bppArgb')
  $px = [byte[]]::new($w * $h * 4)
  [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $px, 0, $px.Length)
  $bmp.UnlockBits($data)
  $hdr = [byte[]]::new(128)
  $put = { param($off, [uint32]$v) [BitConverter]::GetBytes($v).CopyTo($hdr, $off) }
  [Text.Encoding]::ASCII.GetBytes('DDS ').CopyTo($hdr, 0)
  & $put 4 124; & $put 8 0x100F; & $put 12 $h; & $put 16 $w; & $put 20 ($w * 4); & $put 28 1
  & $put 76 32; & $put 80 0x41; & $put 88 32
  & $put 92 0xFF0000; & $put 96 0xFF00; & $put 100 0xFF; & $put 104 ([uint32]4278190080); & $put 108 0x1000
  [IO.File]::WriteAllBytes("$ArtDir\$name.dds", $hdr + $px)
  $bmp.Save("$PngDir\$name.png")
  $bmp.Dispose()
}
function New-Bmp($w, $h) { [Drawing.Bitmap]::new($w, $h, [Drawing.Imaging.PixelFormat]::Format32bppArgb) }
function New-Gfx($bmp) { $g = [Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g }
function Get-Color($hex, $a = 255) { [Drawing.Color]::FromArgb($a, [Convert]::ToInt32($hex.Substring(0,2),16), [Convert]::ToInt32($hex.Substring(2,2),16), [Convert]::ToInt32($hex.Substring(4,2),16)) }
function Get-Shade([Drawing.Color]$c, [double]$f) { [Drawing.Color]::FromArgb($c.A, [Math]::Min(255,[int]($c.R*$f)), [Math]::Min(255,[int]($c.G*$f)), [Math]::Min(255,[int]($c.B*$f))) }
# Pointy-top hexagon, like the tiles on the map
function Get-Hex([double]$cx, [double]$cy, [double]$r) {
  $pts = [Drawing.PointF[]](0..5 | ForEach-Object { $a = [Math]::PI / 180 * (60 * $_ - 90); [Drawing.PointF]::new($cx + $r * [Math]::Cos($a), $cy + $r * [Math]::Sin($a)) })
  return , $pts }

$rand = [Random]::new(6)
$TW = 104; $TH = 120; $R = 57
# Terrain paints: clay, ocean, slate, plains, violet, grass, coast
$paints = '8C4430', '1F5A74', '56626E', '8E6C28', '5F4A84', '4C6B33', '24756F'

# Tiles: beveled rim, brushed fill, darker foot so names stay readable
$b = New-Bmp ($TW * $paints.Count) $TH; $g = New-Gfx $b
for ($i = 0; $i -lt $paints.Count; $i++) {
  $cx = $TW * $i + $TW / 2; $cy = $TH / 2; $c = Get-Color $paints[$i]
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Shade $c 0.42)), (Get-Hex $cx $cy $R))
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Shade $c 1.32)), (Get-Hex $cx ($cy - 1) ($R - 2)))
  $inner = Get-Hex $cx ($cy + 0.5) ($R - 4)
  $grad = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, 0), [Drawing.PointF]::new(0, $TH), (Get-Shade $c 1.08), (Get-Shade $c 0.72))
  $g.FillPolygon($grad, $inner)
  $path = [Drawing.Drawing2D.GraphicsPath]::new(); $path.AddPolygon($inner); $g.SetClip($path)
  for ($s = 0; $s -lt 70; $s++) {
    $y = $rand.Next(0, $TH); $x = $cx - 60 + $rand.Next(0, 90); $len = $rand.Next(14, 50)
    $tone = if ($rand.Next(2)) { Get-Color 'FFFFFF' 9 } else { Get-Color '000000' 13 }
    $g.DrawLine([Drawing.Pen]::new($tone, $rand.Next(1, 4)), [float]$x, [float]$y, [float]($x + $len), [float]($y - 5))
  }
  $g.ResetClip()
}
$g.Dispose(); Save-Art $b 'CheatStudio_Tiles'

$b = New-Bmp $TW $TH; $g = New-Gfx $b
$g.DrawPolygon([Drawing.Pen]::new((Get-Color '2A1708' 200), 7), (Get-Hex 52 60 54))
$g.DrawPolygon([Drawing.Pen]::new((Get-Color 'F0CF86'), 4), (Get-Hex 52 60 54))
$g.Dispose(); Save-Art $b 'CheatStudio_Ring'

$b = New-Bmp $TW $TH; $g = New-Gfx $b
$g.FillPolygon([Drawing.SolidBrush]::new((Get-Color 'FFFFFF' 38)), (Get-Hex 52 60 53))
$g.Dispose(); Save-Art $b 'CheatStudio_Hover'

# Tick for techs, civics and buildings the player already has
$b = New-Bmp 24 24; $g = New-Gfx $b
$g.FillEllipse([Drawing.SolidBrush]::new((Get-Color '2A1708')), 0, 0, 23, 23)
$g.FillEllipse([Drawing.SolidBrush]::new((Get-Color 'E3BE72')), 2, 2, 19, 19)
$pen = [Drawing.Pen]::new((Get-Color '2A1708'), 3)
$g.DrawLines($pen, [Drawing.PointF[]]([Drawing.PointF]::new(6.5, 11.5), [Drawing.PointF]::new(10.5, 15.5), [Drawing.PointF]::new(17, 7.5)))
$g.Dispose(); Save-Art $b 'CheatStudio_Owned'

# Walnut: seamless in both directions, grain runs across
$b = New-Bmp 256 256
$phase = 1..5 | ForEach-Object { $rand.NextDouble() * 6.28 }
$row = 0..255 | ForEach-Object { ($rand.NextDouble() - 0.5) * 0.13 }
for ($y = 0; $y -lt 256; $y++) { for ($x = 0; $x -lt 256; $x++) {
  $u = 2 * [Math]::PI * $x / 256; $v = 2 * [Math]::PI * $y / 256
  $warp = 0.7 * [Math]::Sin($u + $phase[0]) + 0.35 * [Math]::Sin(2 * $u + 3 * $v + $phase[1])
  $f = 0.96 + 0.09 * [Math]::Sin(9 * $v + $warp + $phase[2]) + 0.05 * [Math]::Sin(23 * $v + 2 * $warp + $phase[3]) + $row[$y] + ($rand.NextDouble() - 0.5) * 0.04
  $b.SetPixel($x, $y, [Drawing.Color]::FromArgb(255, [int](64 * $f), [int](41 * $f), [int](27 * $f)))
} }
Save-Art $b 'CheatStudio_Wood'

# The parchment slip, one piece with worn edges
$W = 232; $H = 574; $b = New-Bmp $W $H
$edgeN = 0..1200 | ForEach-Object { $rand.NextDouble() }
$smooth = { param($t) $i = [Math]::Floor($t); $k = $t - $i; $edgeN[$i % 1200] * (1 - $k) + $edgeN[($i + 1) % 1200] * $k }
for ($y = 0; $y -lt $H; $y++) { for ($x = 0; $x -lt $W; $x++) {
  $dl = $x - 2.5 * (& $smooth ($y / 9)); $dr = $W - 1 - $x - 2.5 * (& $smooth (300 + $y / 9))
  $dt = $y - 2.5 * (& $smooth (600 + $x / 9)); $db = $H - 1 - $y - 2.5 * (& $smooth (900 + $x / 9))
  $d = [Math]::Min([Math]::Min($dl, $dr), [Math]::Min($dt, $db))
  if ($d -lt 0) { continue }
  $f = 1 - 0.32 * [Math]::Exp(-$d / 7) - 0.10 * [Math]::Exp(-$d / 40) + 0.025 * [Math]::Sin($x / 31 + $y / 47) * [Math]::Sin($y / 23) + ($rand.NextDouble() - 0.5) * 0.035
  $b.SetPixel($x, $y, [Drawing.Color]::FromArgb([int][Math]::Min(255, 255 * $d), [int][Math]::Min(255, 222 * $f), [int][Math]::Min(255, 200 * $f), [int][Math]::Min(255, 156 * $f)))
} }
Save-Art $b 'CheatStudio_Paper'

# Buttons: five stacked 32px states (normal, hover, pressed, disabled, selected)
function New-ButtonArt($name, $fills, $rims) {
  $b = New-Bmp 32 160; $g = New-Gfx $b
  for ($s = 0; $s -lt 5; $s++) {
    $g.SetClip([Drawing.Rectangle]::new(0, 32 * $s, 32, 32))
    foreach ($layer in @(@(0, '1A0E06', 0), @(1, $rims[$s], 0), @(2, $fills[$s], 1))) {
      $k = $layer[0]; $p = [Drawing.Drawing2D.GraphicsPath]::new(); $y0 = 32 * $s + $k; $side = 32 - 2 * $k; $rad = 8 - 2 * $k
      $p.AddArc($k, $y0, $rad, $rad, 180, 90); $p.AddArc($k + $side - $rad, $y0, $rad, $rad, 270, 90)
      $p.AddArc($k + $side - $rad, $y0 + $side - $rad, $rad, $rad, 0, 90); $p.AddArc($k, $y0 + $side - $rad, $rad, $rad, 90, 90); $p.CloseFigure()
      $c = Get-Color $layer[1]
      $brush = if ($layer[2]) { [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, $y0 - 1), [Drawing.PointF]::new(0, $y0 + $side + 1), (Get-Shade $c 1.12), (Get-Shade $c 0.86)) } else { [Drawing.SolidBrush]::new($c) }
      $g.FillPath($brush, $p)
    }
  }
  $g.Dispose(); Save-Art $b $name
}
New-ButtonArt 'CheatStudio_ButtonBrass' @('B98A3C', 'D0A24E', '94692A', '7D705A', 'D0A24E') @('E6C680', 'F6DDA2', 'B98A3C', '94876E', 'F6DDA2')
New-ButtonArt 'CheatStudio_ButtonWood'  @('4A3020', '64432D', '33200F', '3A3029', '7A5324') @('80603F', 'B08B5C', '5E452C', '554A41', 'F0CF86')

# Top bar button: a small hex with a spark. Four 29px states
$b = New-Bmp 29 116; $g = New-Gfx $b
$tones = 'B98A3C', 'E6BE6C', '94692A', '6F6655'
for ($s = 0; $s -lt 4; $s++) {
  $cy = 29 * $s + 14.5
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color '1A0E06')), (Get-Hex 14.5 $cy 14))
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color $tones[$s])), (Get-Hex 14.5 $cy 12.3))
  $star = [Drawing.PointF[]](0..7 | ForEach-Object { $a = [Math]::PI / 4 * $_ - [Math]::PI / 2; $rr = if ($_ % 2) { 2.4 } else { 8 }; [Drawing.PointF]::new(14.5 + $rr * [Math]::Cos($a), $cy + $rr * [Math]::Sin($a)) })
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color '2A1708')), $star)
}
$g.Dispose(); Save-Art $b 'CheatStudio_Launch'

# Docked menu: the same paints on small tiles, and even smaller ones as the colour key on the filters
function New-HexSheet($name, $w, $h, $r, $rim) {
  $b = New-Bmp ($w * $paints.Count) $h; $g = New-Gfx $b
  for ($i = 0; $i -lt $paints.Count; $i++) {
    $cx = $w * $i + $w / 2; $c = Get-Color $paints[$i]
    $g.FillPolygon([Drawing.SolidBrush]::new((Get-Shade $c 0.42)), (Get-Hex $cx ($h / 2) $r))
    $g.FillPolygon([Drawing.SolidBrush]::new((Get-Shade $c 1.4)), (Get-Hex $cx ($h / 2 - $rim / 2) ($r - $rim)))
    $grad = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, 0), [Drawing.PointF]::new(0, $h), (Get-Shade $c 1.12), (Get-Shade $c 0.78))
    $g.FillPolygon($grad, (Get-Hex $cx ($h / 2) ($r - 2 * $rim)))
  }
  $g.Dispose(); Save-Art $b $name
}
New-HexSheet 'CheatStudio_TilesSmall' 48 54 26 1.2
New-HexSheet 'CheatStudio_Pips' 14 16 7.5 0.8
$b = New-Bmp 48 54; $g = New-Gfx $b
$g.FillPolygon([Drawing.SolidBrush]::new((Get-Color 'FFFFFF' 34)), (Get-Hex 24 27 24))
$g.DrawPolygon([Drawing.Pen]::new((Get-Color 'F0CF86'), 2), (Get-Hex 24 27 24.6))
$g.Dispose(); Save-Art $b 'CheatStudio_HoverSmall'

# Filters: nothing at rest, a faint plate under the mouse
$b = New-Bmp 32 160; $g = New-Gfx $b
$g.FillRectangle([Drawing.SolidBrush]::new((Get-Color 'F0DCB2' 30)), 0, 32, 32, 32)
$g.FillRectangle([Drawing.SolidBrush]::new((Get-Color 'F0DCB2' 16)), 0, 64, 32, 32)
$g.Dispose(); Save-Art $b 'CheatStudio_ButtonQuiet'

# Tiles by era, one row each: past (a worn map), now (fresh paint, brass edge), future (uncharted)
function Get-Mix([Drawing.Color]$a, [Drawing.Color]$b, [double]$k) { [Drawing.Color]::FromArgb(255, [int]($a.R + ($b.R - $a.R) * $k), [int]($a.G + ($b.G - $a.G) * $k), [int]($a.B + ($b.B - $a.B) * $k)) }
function Get-Rich([Drawing.Color]$c, [double]$k) { $m = ($c.R + $c.G + $c.B) / 3; [Drawing.Color]::FromArgb(255, [int][Math]::Clamp($m + ($c.R - $m) * $k, 0, 255), [int][Math]::Clamp($m + ($c.G - $m) * $k, 0, 255), [int][Math]::Clamp($m + ($c.B - $m) * $k, 0, 255)) }
$rand = [Random]::new(11)
$b = New-Bmp ($TW * $paints.Count) ($TH * 3); $g = New-Gfx $b
for ($e = 0; $e -lt 3; $e++) { for ($i = 0; $i -lt $paints.Count; $i++) {
  $cx = $TW * $i + $TW / 2; $top = $TH * $e; $cy = $top + $TH / 2; $base = Get-Color $paints[$i]
  if ($e -eq 0) { $c = Get-Mix (Get-Rich $base 0.55) (Get-Color '5A4532') 0.5; $rim = Get-Shade $c 1.15; $hi = 0.92; $lo = 0.74 }
  if ($e -eq 1) { $c = Get-Shade (Get-Rich $base 1.3) 1.1; $rim = Get-Color 'E6BE6C'; $hi = 1.25; $lo = 0.74 }
  if ($e -eq 2) { $c = Get-Mix $base (Get-Color '16100C') 0.8; $rim = $c; $hi = 1.0; $lo = 0.85 }
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Shade $c 0.42)), (Get-Hex $cx $cy $R))
  $g.FillPolygon([Drawing.SolidBrush]::new($rim), (Get-Hex $cx $cy ($R - 1.5)))
  $inner = Get-Hex $cx $cy ($R - 3.5)
  $grad = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, $top), [Drawing.PointF]::new(0, $top + $TH), (Get-Shade $c $hi), (Get-Shade $c $lo))
  $g.FillPolygon($grad, $inner)
  if ($e -eq 2) {
    $pen = [Drawing.Pen]::new((Get-Shade (Get-Rich $base 1.1) 1.45), 1.8); $pen.DashPattern = [single[]](4, 2.6)
    $g.DrawPolygon($pen, (Get-Hex $cx $cy ($R - 3.5)))
    continue
  }
  $path = [Drawing.Drawing2D.GraphicsPath]::new(); $path.AddPolygon($inner); $g.SetClip($path)
  for ($s = 0; $s -lt 70; $s++) {
    $y = $top + $rand.Next(0, $TH); $px = $cx - 60 + $rand.Next(0, 90); $len = $rand.Next(14, 50)
    $tone = if ($rand.Next(2)) { Get-Color 'FFFFFF' 9 } else { Get-Color '000000' 13 }
    $g.DrawLine([Drawing.Pen]::new($tone, $rand.Next(1, 4)), [float]$px, [float]$y, [float]($px + $len), [float]($y - 5))
  }
  $g.ResetClip()
} }
$g.Dispose(); Save-Art $b 'CheatStudio_TilesEra'
# Empire tab: large versions of the symbols for gold, faith, favor, envoys, governor titles and era score.
# Each is drawn on a 48 unit square, eight times too big, and then scaled down.
$K = 8; $big = New-Bmp (48 * 6 * $K) (48 * $K); $g = New-Gfx $big; $g.ScaleTransform($K, $K)
$dark = '1A0E06'
function Get-Fill($top, $bottom) { [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, 2), [Drawing.PointF]::new(0, 46), (Get-Color $top), (Get-Color $bottom)) }
function Get-Line($hex, $width) { $q = [Drawing.Pen]::new((Get-Color $hex), $width); $q.LineJoin = 'Round'; $q.StartCap = 'Round'; $q.EndCap = 'Round'; $q }
function New-Shape([double[]]$xy, [switch]$Curved) {
  $q = [Drawing.Drawing2D.GraphicsPath]::new()
  $pts = [Drawing.PointF[]](0..($xy.Count / 2 - 1) | ForEach-Object { [Drawing.PointF]::new($xy[2 * $_], $xy[2 * $_ + 1]) })
  if ($Curved) { $q.AddClosedCurve($pts, 0.5) } else { $q.AddPolygon($pts) }
  $q }
function Add-Shape($path, $brush, $outline = 3.2) { if ($outline) { $g.DrawPath((Get-Line $dark $outline), $path) }; $g.FillPath($brush, $path) }
function Add-Disc($cx, $cy, $rad, $brush, $outline = 3.2) { $q = [Drawing.Drawing2D.GraphicsPath]::new(); $q.AddEllipse([float]($cx - $rad), [float]($cy - $rad), [float](2 * $rad), [float](2 * $rad)); Add-Shape $q $brush $outline }
function Move-Cell($i) { $g.ResetTransform(); $g.ScaleTransform($K, $K); $g.TranslateTransform(48 * $i, 0) }

# Gold: three coins
Move-Cell 0
foreach ($coin in @(@(32, 15), @(16, 18), @(26, 30))) {
  $x, $y = $coin
  Add-Disc $x $y 13 (Get-Fill 'FFE27A' 'C98A1E')
  $g.DrawEllipse((Get-Line '9A6412' 1.5), [float]($x - 9.2), [float]($y - 9.2), 18.4, 18.4)
  $g.DrawArc((Get-Line 'FFF6C4' 1.8), [float]($x - 11.4), [float]($y - 11.4), 22.8, 22.8, 195, 75)
  $star = [double[]](0..9 | ForEach-Object { $a = [Math]::PI / 5 * $_ - [Math]::PI / 2; $q = if ($_ % 2) { 2.6 } else { 6.2 }; $x + $q * [Math]::Cos($a); $y + $q * [Math]::Sin($a) })
  Add-Shape (New-Shape $star) (Get-Fill 'FFF1B0' 'F0C050') 1.2
}

# Faith: white wings on a blue disc
Move-Cell 1
Add-Disc 24 24 20.5 (Get-Fill '8FB4E6' '2F5596')
$g.DrawEllipse((Get-Line 'DCE8F8' 1.4), 5.4, 5.4, 37.2, 37.2)
foreach ($side in 1, -1) {
  foreach ($f in @(@(0,33, 6,31, 15.5,13, 12,15, 5,22), @(0,34, 7,32, 16.5,20, 12.5,20.5, 5,26), @(0,35, 7,34.5, 15,27.5, 10.5,27, 4,30))) {
    $q = [double[]](0..4 | ForEach-Object { 24 + $side * $f[2 * $_]; $f[2 * $_ + 1] })
    Add-Shape (New-Shape $q -Curved) (Get-Fill 'FFFFFF' 'CFDDF2') 1.3
  }
}
Add-Shape (New-Shape (24,12, 27.5,20, 26.5,33, 24,39, 21.5,33, 20.5,20) -Curved) (Get-Fill 'FFFFFF' 'DCE6F6') 1.3

# Diplomatic favor: a golden cup on bronze
Move-Cell 2
Add-Disc 24 24 20.5 (Get-Fill '9A6A4C' '4E2E1E')
$g.DrawEllipse((Get-Line 'D9A878' 1.4), 5.4, 5.4, 37.2, 37.2)
Add-Shape (New-Shape (13,12, 35,12, 32,24, 27,29, 26,33, 32,36, 32,38.5, 16,38.5, 16,36, 22,33, 21,29, 16,24)) (Get-Fill 'FFEBA0' 'D09428') 2.2
$g.DrawLine((Get-Line 'A06E1C' 1.6), 15, 17, 33, 17)
$g.DrawLine((Get-Line 'FFFBE0' 1.8), 18.5, 20, 20.5, 25)

# Envoys: a messenger with a hat, and the pin of a place
Move-Cell 3
Add-Shape (New-Shape (3,43, 4,34, 10,30, 23,30, 29,34, 30,43)) (Get-Fill 'E6EEF4' '9FB4C4')
Add-Disc 16.5 21 7.5 (Get-Fill 'F4F8FB' 'B4C6D4')
Add-Shape (New-Shape (3.5,17, 9,14.5, 10.5,6, 22.5,6, 24,14.5, 29.5,17, 16.5,19.5) ) (Get-Fill 'FFFFFF' 'A8BCCC') 2.8
$g.DrawLine((Get-Line '3A7C9C' 2), 10.2, 13, 22.8, 13)
Add-Shape (New-Shape (37,42, 30.5,29, 31,22, 37,18.5, 43,22, 43.5,29) -Curved) (Get-Fill 'FFE08A' 'D4972E')
Add-Disc 37 26.5 2.8 ([Drawing.SolidBrush]::new((Get-Color $dark))) 0

# Governor titles: a quill signing its line
Move-Cell 4
$g.DrawLine((Get-Line $dark 5.4), 7, 41, 38, 41); $g.DrawLine((Get-Line 'E8D7FF' 2.4), 7, 41, 38, 41)
Add-Shape (New-Shape (12,36, 14,25, 22,13, 34,5.5, 44,4, 41,13, 36.5,15.5, 37.5,18, 31,22, 31.5,25, 24,28.5, 16,31) ) (Get-Fill 'FFFFFF' 'C4B4E0')
$g.DrawLine((Get-Line '6C5494' 1.7), 13, 35, 38.5, 9)
foreach ($v in @(@(20,28,20,20), @(26,22,26.5,13.5), @(26,22,33,20), @(20.5,27.5,27.5,26))) { $g.DrawLine((Get-Line '9A86BE' 1.1), $v[0], $v[1], $v[2], $v[3]) }
Add-Shape (New-Shape (9.5,38.5, 11.5,33, 15,35.5)) (Get-Fill 'E6BE6C' 'D8A848') 2

# Era score: the half dark, half bright disc of a normal age
Move-Cell 5
Add-Disc 24 24 20.5 (Get-Fill 'E6BE6C' 'A87628')
Add-Disc 24 24 16 (Get-Fill '24406E' '14264A') 1.6
$g.FillPie((Get-Fill 'A8D0FF' '4C86D0'), 8, 8, 32, 32, -90, 180)
$g.DrawLine((Get-Line 'E6BE6C' 1.6), 24, 8.5, 24, 39.5)
$g.DrawArc((Get-Line 'E8F4FF' 1.8), 11.5, 11.5, 25, 25, -70, 60)
$g.Dispose()
$b = New-Bmp 288 48; $g = New-Gfx $b; $g.InterpolationMode = 'HighQualityBicubic'
$g.DrawImage($big, [Drawing.Rectangle]::new(0, 0, 288, 48)); $big.Dispose()
$g.Dispose(); Save-Art $b 'CheatStudio_Empire'
Get-ChildItem $ArtDir | Select-Object Name, Length
