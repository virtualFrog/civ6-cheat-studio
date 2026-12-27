# Paints the two cover images in publishing. The wide one has worn tiles for the past, brass for now, outlines for the future.
param([string]$OutDir = "$PSScriptRoot\..\publishing")
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing.Common
New-Item -ItemType Directory -Force $OutDir | Out-Null

function Get-Color($hex, $a = 255) { [Drawing.Color]::FromArgb($a, [Convert]::ToInt32($hex.Substring(0,2),16), [Convert]::ToInt32($hex.Substring(2,2),16), [Convert]::ToInt32($hex.Substring(4,2),16)) }
function Get-Mix([Drawing.Color]$a, [Drawing.Color]$b, [double]$k) { [Drawing.Color]::FromArgb(255, [int]($a.R + ($b.R - $a.R) * $k), [int]($a.G + ($b.G - $a.G) * $k), [int]($a.B + ($b.B - $a.B) * $k)) }
function Get-Shade([Drawing.Color]$c, [double]$f) { [Drawing.Color]::FromArgb(255, [Math]::Min(255,[int]($c.R*$f)), [Math]::Min(255,[int]($c.G*$f)), [Math]::Min(255,[int]($c.B*$f))) }
function Get-Hex([double]$cx, [double]$cy, [double]$r) {
  $pts = [Drawing.PointF[]](0..5 | ForEach-Object { $a = [Math]::PI / 180 * (60 * $_ - 90); [Drawing.PointF]::new($cx + $r * [Math]::Cos($a), $cy + $r * [Math]::Sin($a)) })
  return , $pts }
function Get-Star([double]$cx, [double]$cy, [double]$r) {
  $pts = [Drawing.PointF[]](0..7 | ForEach-Object { $a = [Math]::PI / 4 * $_ - [Math]::PI / 2; $q = if ($_ % 2) { $r * 0.26 } else { $r }; [Drawing.PointF]::new($cx + $q * [Math]::Cos($a), $cy + $q * [Math]::Sin($a)) })
  return , $pts }

# clay, ocean, slate, plains, violet, grass, coast, as in make-art.ps1
$paints = '8C4430', '1F5A74', '56626E', '8E6C28', '5F4A84', '4C6B33', '24756F'

function New-Walnut($w, $h) {
  $b = [Drawing.Bitmap]::new($w, $h); $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'
  $g.Clear((Get-Color '2C1B11')); $rand = [Random]::new(6)
  for ($i = 0; $i -lt $h * 1.6; $i++) {
    $y = $rand.NextDouble() * $h; $x = $rand.NextDouble() * $w - $w * 0.3; $len = $w * (0.2 + 0.6 * $rand.NextDouble()); $bend = $h * 0.012 * ($rand.NextDouble() - 0.5)
    $tone = if ($rand.Next(2)) { Get-Color '6B4429' 20 } else { Get-Color '120A05' 34 }
    $g.DrawBezier([Drawing.Pen]::new($tone, 1 + 3 * $rand.NextDouble()), [float]$x, [float]$y, [float]($x + $len / 3), [float]($y + $bend), [float]($x + $len * 2 / 3), [float]($y - $bend), [float]($x + $len), [float]$y)
  }
  $g.Dispose(); $b
}

function Add-Tile($g, $cx, $cy, $r, $era, $paint) {
  $base = Get-Color $paints[$paint]
  if ($era -eq 'future') {
    $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color '120A05' 120)), (Get-Hex $cx $cy ($r * 0.97)))
    $pen = [Drawing.Pen]::new((Get-Shade $base 1.5), $r * 0.028); $pen.DashPattern = [single[]](4.4, 3); $g.DrawPolygon($pen, (Get-Hex $cx $cy ($r * 0.93))); return
  }
  if ($era -eq 'past') { $c = Get-Mix $base (Get-Color '5A4532') 0.62; $rim = Get-Shade $c 1.2 } else { $c = Get-Shade $base 1.12; $rim = Get-Shade $base 1.75 }
  if ($era -eq 'now') { $c = Get-Color 'C99A48'; $rim = Get-Color 'FBE7B4' }
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color '120A05' 170)), (Get-Hex $cx ($cy + $r * 0.045) ($r * 1.01)))
  $g.FillPolygon([Drawing.SolidBrush]::new($rim), (Get-Hex $cx $cy ($r * 0.97)))
  $grad = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, $cy - $r), [Drawing.PointF]::new(0, $cy + $r), (Get-Shade $c 1.16), (Get-Shade $c 0.76))
  $g.FillPolygon($grad, (Get-Hex $cx $cy ($r * 0.925)))
  if ($era -eq 'now') {
    $ink = [Drawing.SolidBrush]::new((Get-Color '2A1708'))
    $g.FillPolygon($ink, (Get-Star ($cx - $r * 0.06) ($cy + $r * 0.06) ($r * 0.56)))
    $g.FillPolygon($ink, (Get-Star ($cx + $r * 0.42) ($cy - $r * 0.36) ($r * 0.2)))
  }
}

# tiles: column, row, era, paint. Drawn at twice the size, then scaled down.
function New-Cover($name, $w, $h, $r, $x0, $y0, $tiles, $text) {
  $b = New-Walnut ($w * 2) ($h * 2); $g = [Drawing.Graphics]::FromImage($b)
  $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.ScaleTransform(2, 2)
  $stepX = $r * [Math]::Sqrt(3) * 1.02; $stepY = $r * 1.53
  foreach ($t in $tiles) { Add-Tile $g ($x0 + ($t[0] + ([Math]::Abs($t[1]) % 2) / 2) * $stepX) ($y0 + $t[1] * $stepY) $r $t[2] $t[3] }
  & $text $g
  $g.Dispose()
  $out = [Drawing.Bitmap]::new($w, $h); $g = [Drawing.Graphics]::FromImage($out); $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
  $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $w, $h)); $g.Dispose(); $b.Dispose()
  $out.Save((Join-Path $OutDir $name)); $out.Dispose()
}
$cream = [Drawing.SolidBrush]::new((Get-Color 'F6E4BC')); $soft = [Drawing.SolidBrush]::new((Get-Color 'D3BC94'))

# The square one for the Workshop: tiles on a real map, one of them brass. Has to work as a small thumbnail.
function New-SquareCover($map, $cropX, $cropY, $crop) {
  $n = 1024; $b = [Drawing.Bitmap]::new($n, $n); $g = [Drawing.Graphics]::FromImage($b)
  $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'; $g.TextRenderingHint = 'AntiAlias'
  $photo = [Drawing.Image]::FromFile((Resolve-Path $map)); $all = [Drawing.Rectangle]::new(0, 0, $n, $n)
  $g.DrawImage($photo, $all, $cropX, $cropY, $crop, $crop, 'Pixel'); $photo.Dispose()
  $cx = 512; $cy = 392; $r = 232; $stepX = $r * [Math]::Sqrt(3) * 1.035; $stepY = $r * 1.553
  # Neighbours are tinted glass, so the map shows through
  foreach ($q in @(-1, 0, 0), @(1, 0, 6), @(-0.5, -1, 1), @(0.5, -1, 5), @(-0.5, 1, 4), @(0.5, 1, 3), @(-1.5, -1, 3), @(1.5, -1, 0), @(-1.5, 1, 5), @(1.5, 1, 1)) {
    $x = $cx + $q[0] * $stepX; $y = $cy + $q[1] * $stepY; $c = Get-Color $paints[$q[2]]
    $hex = Get-Hex $x $y ($r * 0.955)
    $g.FillPolygon([Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, $y - $r), [Drawing.PointF]::new(0, $y + $r), [Drawing.Color]::FromArgb(125, (Get-Shade $c 1.5)), [Drawing.Color]::FromArgb(185, (Get-Shade $c 0.95))), $hex)
    $g.DrawPolygon([Drawing.Pen]::new((Get-Shade $c 1.95), 7), $hex)
  }
  # Dark towards the title
  $fade = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.Rectangle]::new(0, 560, $n, 466), (Get-Color '1C100A' 0), (Get-Color '1C100A' 250), 90)
  $blend = [Drawing.Drawing2D.Blend]::new(3); $blend.Positions = [single[]](0, 0.5, 1); $blend.Factors = [single[]](0, 0.86, 1); $fade.Blend = $blend
  $g.FillRectangle($fade, 0, 561, $n, 463)
  # The brass tile, lifted off the map
  for ($i = 14; $i -ge 1; $i--) { $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color '120A05' 16)), (Get-Hex $cx ($cy + 16) ($r * 1.04 + $i * 4))) }
  for ($i = 8; $i -ge 1; $i--) { $g.DrawPolygon([Drawing.Pen]::new((Get-Color 'FFDC8C' 20), $i * 7), (Get-Hex $cx $cy ($r * 1.04))) }
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color 'FFF1C9')), (Get-Hex $cx $cy ($r * 1.06)))
  $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color '7A5420')), (Get-Hex $cx $cy ($r * 1.015)))
  $g.FillPolygon([Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, $cy - $r), [Drawing.PointF]::new(0, $cy + $r), (Get-Color 'F3CC78'), (Get-Color 'A9742B')), (Get-Hex $cx $cy ($r * 0.985)))
  foreach ($star in @(-10, 18, 0.62), @(100, -92, 0.24)) {
    $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color 'FFE9B0' 150)), (Get-Star ($cx + $star[0]) ($cy + $star[1] + 5) ($r * $star[2])))
    $g.FillPolygon([Drawing.SolidBrush]::new((Get-Color '2A1708')), (Get-Star ($cx + $star[0]) ($cy + $star[1]) ($r * $star[2])))
  }
  $f = [Drawing.StringFormat]::new(); $f.Alignment = 'Center'; $f.FormatFlags = 'NoWrap'; $font = [Drawing.Font]::new('Constantia', 144, 'Bold', 'Pixel')
  $g.DrawString('Cheat Studio', $font, [Drawing.SolidBrush]::new((Get-Color '0C0603' 200)), [Drawing.RectangleF]::new(-100, 797, $n + 200, 210), $f)
  $g.DrawString('Cheat Studio', $font, $cream, [Drawing.RectangleF]::new(-100, 790, $n + 200, 210), $f)
  $g.DrawRectangle([Drawing.Pen]::new((Get-Color 'C99A48'), 12), 6, 6, $n - 12, $n - 12)
  $g.Dispose()
  $jpeg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
  $quality = [Drawing.Imaging.EncoderParameters]::new(1); $quality.Param[0] = [Drawing.Imaging.EncoderParameter]::new([Drawing.Imaging.Encoder]::Quality, [long]92)
  $b.Save((Join-Path $OutDir 'cover-square.jpg'), $jpeg, $quality); $b.Dispose()
}
New-SquareCover "$PSScriptRoot\..\publishing\map-for-cover.jpg" 0 0 800

New-Cover 'cover.png' 1280 720 114 930 360 @(
  @(-1, -2, 'past', 2), @(0, -2, 'full', 5), @(1, -2, 'future', 1),
  @(-2, -1, 'past', 3), @(-1, -1, 'full', 1), @(0, -1, 'full', 4), @(1, -1, 'future', 5),
  @(-1, 0, 'past', 0), @(1, 0, 'future', 3), @(2, 0, 'future', 4),
  @(-1, 1, 'full', 5), @(0, 1, 'full', 0), @(1, 1, 'future', 6),
  @(-1, 2, 'past', 6), @(0, 2, 'full', 3), @(1, 2, 'future', 0),
  @(0, 0, 'now', 3)) {
  param($g)
  $title = [Drawing.Font]::new('Constantia', 116, 'Regular', 'Pixel')
  $g.DrawString('Cheat', $title, $cream, 66, 196); $g.DrawString('Studio', $title, $cream, 66, 306)
  $sub = [Drawing.Font]::new('Segoe UI', 29, 'Regular', 'Pixel')
  $g.DrawString("Spawn units, add resources and`nfinish research in Civ VI", $sub, $soft, 86, 456)
}
Get-ChildItem $OutDir -Filter cover* | ForEach-Object { "$($_.Name) $($_.Length) bytes" }
