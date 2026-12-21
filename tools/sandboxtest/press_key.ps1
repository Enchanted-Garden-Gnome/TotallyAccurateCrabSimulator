# Sends input to Crab Champions, only if its window is in front (so nothing goes to another program).
#   press_key.ps1 F8 | ESC | W | A | S | D | Q | E | LEFT | UP | RIGHT | DOWN | SPACE | SHIFT | C | V | 1-5   tap a key
#   press_key.ps1 HOLD <key> <ms>                    hold a key
#   press_key.ps1 CLICK | RCLICK                     left / right mouse button at the current position
#   press_key.ps1 MOVE <x> <y>                       move the mouse to x, y inside the game window's client area
#   press_key.ps1 DRAGR <dx> <dy>                    hold the right mouse button and move the mouse by dx, dy
#   press_key.ps1 DRAG <x> <y>                       hold the left mouse button and move the mouse to x, y (client area)
#   press_key.ps1 GLIDE <x> <y> [ms]                  move the mouse smoothly to x, y (client area), default 400 ms
param([string]$Cmd, [string]$A1, [string]$A2, [string]$A3)
Add-Type @"
using System; using System.Runtime.InteropServices;
public class TACSInput {
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
}
"@
$p = Get-Process CrabChampions-Win64-Shipping -ErrorAction SilentlyContinue | Select-Object -First 1
$front = 0
[void][TACSInput]::GetWindowThreadProcessId([TACSInput]::GetForegroundWindow(), [ref]$front)
if (-not $p -or $p.Id -ne $front) { Write-Output "the game isn't in front - $Cmd not sent"; exit 1 }

$keys = @{ F8 = 0x77; ESC = 0x1B; W = 0x57; A = 0x41; S = 0x53; D = 0x44; Q = 0x51; E = 0x45; SHIFT = 0x10
           LEFT = 0x25; UP = 0x26; RIGHT = 0x27; DOWN = 0x28; SPACE = 0x20; C = 0x43; V = 0x56
           '1' = 0x31; '2' = 0x32; '3' = 0x33; '4' = 0x34; '5' = 0x35 }
function Tap([string]$k, [int]$ms) {
  $vk = $keys[$k]; if (-not $vk) { Write-Output "unknown key $k"; exit 1 }
  # (virtual key only, no scan code: the game reads the virtual key)
  [TACSInput]::keybd_event([byte]$vk, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds $ms
  [TACSInput]::keybd_event([byte]$vk, 0, 2, [UIntPtr]::Zero)
}
switch ($Cmd) {
  "CLICK"  { [TACSInput]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [TACSInput]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }
  "RCLICK" { [TACSInput]::mouse_event(8, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [TACSInput]::mouse_event(16, 0, 0, 0, [UIntPtr]::Zero) }
  "MOVE"   { $pt = New-Object TACSInput+POINT; $pt.X = [int]$A1; $pt.Y = [int]$A2
             [void][TACSInput]::ClientToScreen($p.MainWindowHandle, [ref]$pt); [void][TACSInput]::SetCursorPos($pt.X, $pt.Y) }
  "HOLD"   { Tap $A1 ([int]$A2) }
  "DRAGR"  { Add-Type -AssemblyName System.Windows.Forms
             $start = [System.Windows.Forms.Cursor]::Position
             [TACSInput]::mouse_event(8, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60
             # relative moves (MOUSEEVENTF_MOVE): the game captures the cursor while a button is held and reads raw
             # movement, which SetCursorPos does not produce
             for ($i = 1; $i -le 20; $i++) {
               [TACSInput]::mouse_event(1, [uint32]([int]$A1 / 20 -band 0xFFFFFFFF), [uint32]([int]$A2 / 20 -band 0xFFFFFFFF), 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 25 }
             Start-Sleep -Milliseconds 60; [TACSInput]::mouse_event(16, 0, 0, 0, [UIntPtr]::Zero) }
  "DRAG"   { Add-Type -AssemblyName System.Windows.Forms
             $start = [System.Windows.Forms.Cursor]::Position
             $pt = New-Object TACSInput+POINT; $pt.X = [int]$A1; $pt.Y = [int]$A2
             [void][TACSInput]::ClientToScreen($p.MainWindowHandle, [ref]$pt)
             [TACSInput]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 100
             # (absolute steps: the sandbox's screens read the cursor position, which SetCursorPos moves)
             for ($i = 1; $i -le 20; $i++) {
               [void][TACSInput]::SetCursorPos([int]($start.X + ($pt.X - $start.X) * $i / 20), [int]($start.Y + ($pt.Y - $start.Y) * $i / 20))
               Start-Sleep -Milliseconds 40 }
             Start-Sleep -Milliseconds 150; [TACSInput]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }
  "GLIDE"  { Add-Type -AssemblyName System.Windows.Forms
             $start = [System.Windows.Forms.Cursor]::Position
             $pt = New-Object TACSInput+POINT; $pt.X = [int]$A1; $pt.Y = [int]$A2
             [void][TACSInput]::ClientToScreen($p.MainWindowHandle, [ref]$pt)
             $ms = if ($A3) { [int]$A3 } else { 400 }; $steps = [Math]::Max(2, [int]($ms / 12))
             for ($i = 1; $i -le $steps; $i++) {
               $k = $i / $steps; $k = $k * $k * (3 - 2 * $k)
               [void][TACSInput]::SetCursorPos([int]($start.X + ($pt.X - $start.X) * $k), [int]($start.Y + ($pt.Y - $start.Y) * $k))
               Start-Sleep -Milliseconds 12 } }
  default  { Tap $Cmd 80 }
}
