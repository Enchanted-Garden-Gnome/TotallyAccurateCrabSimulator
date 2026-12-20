# Saves pictures of the Crab Champions window in a burst (about 10 a second, 640 wide), for effects too quick
# for single screenshots: <Out>/<Name>-<ms since start>.png for <Seconds> seconds.
param([string]$Out, [string]$Name, [double]$Seconds = 3)
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public class CTBurst {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
}
"@
$p = Get-Process CrabChampions-Win64-Shipping -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p -or $p.MainWindowHandle -eq 0) { Write-Error "game window not found"; exit 1 }
$r = New-Object CTBurst+RECT
[void][CTBurst]::GetWindowRect($p.MainWindowHandle, [ref]$r)
$w = $r.R - $r.L; $h = $r.B - $r.T
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
  $bmp = New-Object Drawing.Bitmap $w, $h
  $g = [Drawing.Graphics]::FromImage($bmp); $hdc = $g.GetHdc()
  [void][CTBurst]::PrintWindow($p.MainWindowHandle, $hdc, 2)
  $g.ReleaseHdc($hdc); $g.Dispose()
  $small = New-Object Drawing.Bitmap $bmp, 640, ([int](640 * $h / $w))
  $small.Save((Join-Path $Out ("{0}-{1:D5}.png" -f $Name, [int]$sw.Elapsed.TotalMilliseconds)))
  $small.Dispose(); $bmp.Dispose()
}
