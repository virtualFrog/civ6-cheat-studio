# Paints the symbols for the governments (CheatStudio_Governments.dds, 48 px each; the game has one icon for all of them) and the boost mark.
# The order matches GOVERNMENT_ART in CheatStudio.lua. Each symbol is drawn eight times too big and scaled down.
param([string]$ArtDir = "$PSScriptRoot\..\CheatStudio\Art", [Parameter(Mandatory)][string]$PngDir)
Add-Type -AssemblyName System.Drawing.Common
New-Item -ItemType Directory -Force $PngDir | Out-Null
$N = 13; $K = 8; $big = [Drawing.Bitmap]::new(48 * $N * $K, 48 * $K); $g = [Drawing.Graphics]::FromImage($big); $g.SmoothingMode = 'AntiAlias'
function Color($h) { [Drawing.ColorTranslator]::FromHtml("#$h") }
$dark = '1A0E06'
$gold = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, 0), [Drawing.PointF]::new(0, 48), (Color 'FFE9A8'), (Color 'C98F2E'))
$light = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, 0), [Drawing.PointF]::new(0, 48), (Color 'FFFDF2'), (Color 'CFC2A4'))
$red = [Drawing.SolidBrush]::new((Color 'C8452F')); $blue = [Drawing.SolidBrush]::new((Color '4FA3C7')); $ink = [Drawing.SolidBrush]::new((Color $dark))
function Pen($h, $w) { $q = [Drawing.Pen]::new((Color $h), $w); $q.LineJoin = 'Round'; $q.StartCap = 'Round'; $q.EndCap = 'Round'; $q }
function Paint($path, $brush, $edge = 3) { if ($edge) { $g.DrawPath((Pen $dark $edge), $path) }; $g.FillPath($brush, $path) }
function Poly([double[]]$xy, $brush, $edge = 3, [switch]$Curved) {
  $p = [Drawing.Drawing2D.GraphicsPath]::new()
  $pts = [Drawing.PointF[]](0..($xy.Count / 2 - 1) | ForEach-Object { [Drawing.PointF]::new($xy[2 * $_], $xy[2 * $_ + 1]) })
  if ($Curved) { $p.AddClosedCurve($pts, 0.5) } else { $p.AddPolygon($pts) }
  Paint $p $brush $edge }
function Box([double]$x, [double]$y, [double]$w, [double]$h, $brush, $edge = 3) { Poly @($x, $y, ($x + $w), $y, ($x + $w), ($y + $h), $x, ($y + $h)) $brush $edge }
function Disc($x, $y, $r, $brush, $edge = 3) { $p = [Drawing.Drawing2D.GraphicsPath]::new(); $p.AddEllipse([float]($x - $r), [float]($y - $r), [float](2 * $r), [float](2 * $r)); Paint $p $brush $edge }
function Line($x1, $y1, $x2, $y2, $h, $w) { $g.DrawLine((Pen $h $w), [float]$x1, [float]$y1, [float]$x2, [float]$y2) }
function Star($x, $y, $r, $brush, $points = 5, $inner = 0.42, $edge = 3) { Poly ([double[]](0..(2 * $points - 1) | ForEach-Object { $a = [Math]::PI / $points * $_ - [Math]::PI / 2; $q = if ($_ % 2) { $r * $inner } else { $r }; ($x + $q * [Math]::Cos($a)); ($y + $q * [Math]::Sin($a)) })) $brush $edge }
function Cell($i) { $g.ResetTransform(); $g.ScaleTransform($K, $K); $g.TranslateTransform(48 * $i, 0) }

# Chiefdom: a camp fire
Cell 0; Line 9 41 39 34 $dark 7; Line 39 41 9 34 $dark 7; Line 9 41 39 34 'A8733F' 4; Line 39 41 9 34 'A8733F' 4
Poly @(24, 4, 31, 15, 36, 24, 32, 33, 24, 36, 16, 33, 12, 24, 18, 17) $red 3 -Curved; Poly @(24, 16, 29, 25, 27, 32, 24, 33.5, 21, 32, 19, 25) $gold 0 -Curved
# Autocracy: a laurel wreath
Cell 1
foreach ($side in -1, 1) { foreach ($t in 0..5) { $a = [Math]::PI * (0.42 - 0.17 * $t); $x = 24 + $side * 15 * [Math]::Cos($a); $y = 25 + 15 * [Math]::Sin($a); $m = $g.Save(); $g.TranslateTransform([float]$x, [float]$y); $g.RotateTransform([float]($side * (50 - 26 * $t))); Poly @(0, -6.5, 3.4, 0, 0, 6.5, -3.4, 0) $gold 2.4 -Curved; $g.Restore($m) } }
Star 24 24 6 $light
# Oligarchy: three people
Cell 2
foreach ($d in @(@(12, 18, 0.85), @(36, 18, 0.85), @(24, 15, 1.1))) { $x = $d[0]; $y = $d[1]; $s = $d[2]; Poly @(($x - 10 * $s), 41, ($x - 8 * $s), ($y + 11 * $s), $x, ($y + 7 * $s), ($x + 8 * $s), ($y + 11 * $s), ($x + 10 * $s), 41) $(if ($s -gt 1) { $gold } else { $light }); Disc $x $y (6 * $s) $(if ($s -gt 1) { $gold } else { $light }) }
# Classical republic: a temple
Cell 3; Poly @(24, 5, 43, 17, 5, 17) $light; Box 7 17 34 4 $gold; foreach ($x in 9, 17.7, 26.3, 35) { Box $x 22 4 14 $light 2.4 }; Box 5 37 38 5 $gold
# Monarchy: a crown
Cell 4; Poly @(7, 36, 4, 13, 15, 23, 24, 7, 33, 23, 44, 13, 41, 36) $gold; Box 7 36 34 6 $gold; Disc 24 7 3 $red 2; Disc 4.5 13 2.6 $red 2; Disc 43.5 13 2.6 $red 2; foreach ($x in 15, 24, 33) { Disc $x 39 1.8 $red 0 }
# Theocracy: a sun over an altar
Cell 5; Star 24 18 15 $gold 12 0.62; Disc 24 18 7 $light 2; Box 12 35 24 4 $light; Box 8 39 32 4.5 $gold
# Merchant republic: scales
Cell 6; Line 24 7 24 40 $dark 6; Line 8 13 40 13 $dark 6; Line 24 7 24 40 'E6BE6C' 3; Line 8 13 40 13 'E6BE6C' 3; Box 14 39 20 4 $gold
foreach ($x in 10.5, 37.5) { Line $x 13 ($x - 6) 27 $dark 2; Line $x 13 ($x + 6) 27 $dark 2; Poly @(($x - 8), 27, ($x + 8), 27, ($x + 4), 33, ($x - 4), 33) $light }
# Fascism: a shield with an upright sword
Cell 7; Poly @(8, 7, 40, 7, 40, 25, 33, 37, 24, 43, 15, 37, 8, 25) $red; Poly @(24, 9, 26.5, 13, 26.5, 28, 21.5, 28, 21.5, 13) $light 2.4; Box 16 28 16 3.5 $gold 2.4; Box 22.3 31.5 3.4 7 $gold 2.4
# Communism: a cog with a star
Cell 8; foreach ($t in 0..7) { $m = $g.Save(); $g.TranslateTransform(24, 24); $g.RotateTransform(45 * $t); Box -4 -20 8 8 $gold; $g.Restore($m) }; Disc 24 24 15 $gold 0; Star 24 24 11 $red 5 0.42 2
# Democracy: a ballot box
Cell 9; Box 7 22 34 20 $gold; Box 14 24.5 20 3 $ink 0; Poly @(16, 6, 32, 6, 32, 26, 16, 26) $light; Line 19.5 14 23 18 $dark 2.6; Line 23 18 29 10 $dark 2.6
# Corporate libertarianism: towers
Cell 10; Box 6 20 12 22 $light; Box 30 14 12 28 $light; Box 17 6 14 36 $gold; foreach ($y in 11, 18, 25, 32) { Box 20 $y 3 3.6 $ink 0; Box 25 $y 3 3.6 $ink 0 }; foreach ($y in 25, 32) { Box 9 $y 4 3 $ink 0; Box 35 $y 4 3 $ink 0 }
# Digital democracy: a screen with a tick
Cell 11; Box 5 8 38 25 $light; Box 8.5 11.5 31 18 $blue 0; Box 20 34 8 5 $light; Box 13 39 22 4 $light; Line 17 20 22 25.5 $dark 6; Line 22 25.5 32 14.5 $dark 6; Line 17 20 22 25.5 'FFFDF2' 3.2; Line 22 25.5 32 14.5 'FFFDF2' 3.2
# Synthetic technocracy: a chip
Cell 12; foreach ($t in 14, 21, 27, 34) { Line $t 5 $t 43 $dark 4.4; Line 5 $t 43 $t $dark 4.4 }; foreach ($t in 14, 21, 27, 34) { Line $t 5 $t 43 'E6BE6C' 2; Line 5 $t 43 $t 'E6BE6C' 2 }; Box 10 10 28 28 $light; Box 16 16 16 16 $blue 2.4; Star 24 24 6 $gold 4 0.35 0

$g.Dispose(); $w = 48 * $N; $h = 48
$b = [Drawing.Bitmap]::new($w, $h, [Drawing.Imaging.PixelFormat]::Format32bppArgb); $g = [Drawing.Graphics]::FromImage($b); $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'; $g.DrawImage($big, [Drawing.Rectangle]::new(0, 0, $w, $h)); $g.Dispose()
$data = $b.LockBits([Drawing.Rectangle]::new(0, 0, $w, $h), 'ReadOnly', 'Format32bppArgb'); $px = [byte[]]::new($w * $h * 4); [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $px, 0, $px.Length); $b.UnlockBits($data)
$hdr = [IO.File]::ReadAllBytes("$ArtDir\CheatStudio_Empire.dds")[0..127]
[BitConverter]::GetBytes([uint32]$h).CopyTo($hdr, 12); [BitConverter]::GetBytes([uint32]$w).CopyTo($hdr, 16); [BitConverter]::GetBytes([uint32]($w * 4)).CopyTo($hdr, 20)
[IO.File]::WriteAllBytes("$ArtDir\CheatStudio_Governments.dds", [byte[]]($hdr + $px))
# Preview at double size on the tile's colour
$q = [Drawing.Bitmap]::new(96 * 7, 192); $g = [Drawing.Graphics]::FromImage($q); $g.Clear((Color '8E6C28')); $g.InterpolationMode = 'HighQualityBicubic'
for ($i = 0; $i -lt $N; $i++) { $g.DrawImage($b, [Drawing.Rectangle]::new(96 * ($i % 7), 96 * [Math]::Floor($i / 7), 96, 96), [Drawing.Rectangle]::new(48 * $i, 0, 48, 48), 'Pixel') }
$g.Dispose(); $q.Save("$PngDir\CheatStudio_Governments.png")

# The mark for techs and civics that already got their boost: blue with an arrow, beside the brass tick for complete ones
$m = [Drawing.Bitmap]::new(24, 24, [Drawing.Imaging.PixelFormat]::Format32bppArgb); $g = [Drawing.Graphics]::FromImage($m); $g.SmoothingMode = 'AntiAlias'
$g.FillEllipse([Drawing.SolidBrush]::new((Color '2A1708')), 0, 0, 23, 23); $g.FillEllipse([Drawing.SolidBrush]::new((Color '7CC8E8')), 2, 2, 19, 19)
$g.DrawLines((Pen '2A1708' 3), [Drawing.PointF[]]([Drawing.PointF]::new(6.5, 11), [Drawing.PointF]::new(11.5, 6), [Drawing.PointF]::new(16.5, 11))); $g.DrawLine((Pen '2A1708' 3), 11.5, 6.5, 11.5, 17); $g.Dispose()
$data = $m.LockBits([Drawing.Rectangle]::new(0, 0, 24, 24), 'ReadOnly', 'Format32bppArgb'); $px = [byte[]]::new(24 * 24 * 4); [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $px, 0, $px.Length); $m.UnlockBits($data)
[IO.File]::WriteAllBytes("$ArtDir\CheatStudio_Boosted.dds", [byte[]]([IO.File]::ReadAllBytes("$ArtDir\CheatStudio_Owned.dds")[0..127] + $px))
$z = [Drawing.Bitmap]::new(96, 96); $g = [Drawing.Graphics]::FromImage($z); $g.Clear((Color '1F5A74')); $g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($m, 12, 12, 72, 72); $g.Dispose(); $z.Save("$PngDir\CheatStudio_Boosted.png")
