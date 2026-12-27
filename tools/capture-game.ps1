# Takes screenshots of Civilization VI while you play. It only captures while the game is the window
# in front, and skips pictures that look like the one before. Stop it with Ctrl+C.
param(
  [string]$OutDir = "$PSScriptRoot\..\dist\captures",
  [double]$Seconds = 2,     # time between looks at the game
  [double]$Minutes = 15,    # stops by itself after this long
  [int]$Max = 200           # and after this many pictures
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing.Common
Add-Type -Namespace Native -Name Win -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
[StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
[DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
'@
New-Item -ItemType Directory -Force $OutDir | Out-Null

function Get-GameWindow {
  $h = [Native.Win]::GetForegroundWindow(); $id = [uint32]0
  [void][Native.Win]::GetWindowThreadProcessId($h, [ref]$id)
  $p = Get-Process -Id $id -ErrorAction SilentlyContinue
  if ($p -and $p.ProcessName -like 'CivilizationVI*') { $h }
}

# A tiny grey copy, to tell whether anything changed
function Get-Thumb([Drawing.Bitmap]$bmp) {
  $s = [Drawing.Bitmap]::new(64, 18); $g = [Drawing.Graphics]::FromImage($s)
  $g.InterpolationMode = 'HighQualityBilinear'; $g.DrawImage($bmp, 0, 0, 64, 18); $g.Dispose()
  $v = for ($y = 0; $y -lt 18; $y++) { for ($x = 0; $x -lt 64; $x++) { $c = $s.GetPixel($x, $y); ($c.R + $c.G + $c.B) / 3 } }
  $s.Dispose(); , $v
}

$end = (Get-Date).AddMinutes($Minutes); $taken = 0; $last = $null
while ((Get-Date) -lt $end -and $taken -lt $Max) {
  # Real pixels, whatever the display scaling. Set each time, since a loop may change threads.
  [void][Native.Win]::SetThreadDpiAwarenessContext([IntPtr]::new(-4))
  $h = Get-GameWindow
  if ($h) {
    $r = [Native.Win+RECT]::new(); $o = [Native.Win+POINT]::new()
    [void][Native.Win]::GetClientRect($h, [ref]$r); [void][Native.Win]::ClientToScreen($h, [ref]$o)
    if ($r.R -gt 0 -and $r.B -gt 0) {
      $bmp = [Drawing.Bitmap]::new($r.R, $r.B); $g = [Drawing.Graphics]::FromImage($bmp)
      try {
        $g.CopyFromScreen($o.X, $o.Y, 0, 0, $bmp.Size)
        # Throw it away if another window came to the front in the meantime
        if ((Get-GameWindow) -eq $h) {
          $thumb = Get-Thumb $bmp; $diff = 255.0
          if ($last) { $sum = 0.0; for ($i = 0; $i -lt $thumb.Count; $i++) { $sum += [Math]::Abs($thumb[$i] - $last[$i]) }; $diff = $sum / $thumb.Count }
          if ($diff -gt 1.2) {
            $taken++; $last = $thumb
            $file = Join-Path $OutDir ('{0:HHmmss}.png' -f (Get-Date)); $bmp.Save($file)
            "$file $($r.R)x$($r.B) brightness $([int](($thumb | Measure-Object -Average).Average))"
          }
        }
      } catch { "Skipped one: $($_.Exception.Message)" } finally { $g.Dispose(); $bmp.Dispose() }
    }
  }
  Start-Sleep -Milliseconds ([int]($Seconds * 1000))
}
"Done: $taken pictures in $OutDir"
