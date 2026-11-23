# Starts the Windows release build, captures its own window to a PNG and closes
# it again. Used for the screenshots in the test report.
#
#   powershell -File tool/capture_window.ps1 -Exe <path-to-exe> -Out <png> [-Width 1280 -Height 800]
param(
  [Parameter(Mandatory)][string]$Exe,
  [Parameter(Mandatory)][string]$Out,
  [int]$Width = 1280,
  [int]$Height = 800,
  [int]$WaitSeconds = 5,
  [switch]$KeepOpen
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class Win {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int ht, bool repaint);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
}
'@
# Work in physical pixels so the capture is not cropped on scaled displays.
[Win]::SetProcessDPIAware() | Out-Null
$p = Start-Process -FilePath $Exe -PassThru
try {
  $deadline = (Get-Date).AddSeconds(30)
  while ($p.MainWindowHandle -eq [IntPtr]::Zero -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 300; $p.Refresh()
  }
  if ($p.MainWindowHandle -eq [IntPtr]::Zero) { throw 'window did not appear' }
  $h = $p.MainWindowHandle
  [Win]::MoveWindow($h, 40, 40, $Width, $Height, $true) | Out-Null
  Start-Sleep -Seconds $WaitSeconds
  $sb = New-Object System.Text.StringBuilder 256
  [Win]::GetWindowText($h, $sb, 256) | Out-Null
  $r = New-Object Win+RECT
  [Win]::GetWindowRect($h, [ref]$r) | Out-Null
  $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  # PW_RENDERFULLCONTENT (2): asks the window to draw itself, so nothing else
  # on the desktop is captured.
  [Win]::PrintWindow($h, $hdc, 2) | Out-Null
  $g.ReleaseHdc($hdc); $g.Dispose()
  $bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
  $codes = ($sb.ToString().ToCharArray() | ForEach-Object { 'U+{0:X4}' -f [int]$_ }) -join ' '
  Write-Output "title-codepoints=$codes responding=$($p.Responding) pid=$($p.Id) saved=$Out"
} finally {
  if (-not $KeepOpen -and -not $p.HasExited) { $p.CloseMainWindow() | Out-Null; if (-not $p.WaitForExit(5000)) { $p.Kill() } }
}
