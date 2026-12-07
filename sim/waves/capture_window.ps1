# AI-assisted helper: maximises the first visible window whose title matches -Title and saves a
# screenshot of it (report figures are real Vivado / xsim GUI screenshots).
param([string]$Title = "Vivado", [string]$Out = "shot.png", [switch]$List, [switch]$Exact, [string[]]$Keys = @(), [string]$Snap = "")
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @"
using System; using System.Runtime.InteropServices; using System.Text;
public class W {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
}
"@
[W]::SetProcessDPIAware() | Out-Null
$found = @()
# -Snap picks the xsim process whose command line names that snapshot
$want = 0
if ($Snap) { $want = (Get-CimInstance Win32_Process -Filter "Name='xsim.exe'" | Where-Object { $_.CommandLine -like "*$Snap*" -and $_.CommandLine -like "*-gui*" } | Select-Object -First 1).ProcessId }
[W]::EnumWindows({ param($h, $l)
    $sb = New-Object System.Text.StringBuilder 512
    [void][W]::GetWindowText($h, $sb, 512)
    $t = $sb.ToString()
    $hit = if ($Exact) { $t -eq $Title } else { $t -like "*$Title*" }
    $wp = 0; [void][W]::GetWindowThreadProcessId($h, [ref]$wp)
    if ($want -and $wp -ne $want) { $hit = $false }
    if ([W]::IsWindowVisible($h) -and $hit) { $script:found += ,@($h, $sb.ToString()) }
    return $true }, [IntPtr]::Zero) | Out-Null
if ($List -or $found.Count -eq 0) { $found | ForEach-Object { $_[1] }; if ($found.Count -eq 0) { "no window matching $Title" }; return }
$h = $found[0][0]
[W]::ShowWindow($h, 3) | Out-Null          # maximise
[W]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 1500
foreach ($k in $Keys) { [System.Windows.Forms.SendKeys]::SendWait($k); Start-Sleep -Milliseconds 1500 }
$r = New-Object W+RECT
[W]::GetWindowRect($h, [ref]$r) | Out-Null
$w = $r.R - $r.L; $ht = $r.B - $r.T
$bmp = New-Object System.Drawing.Bitmap $w, $ht
$g = [System.Drawing.Graphics]::FromImage($bmp)
# PrintWindow (PW_RENDERFULLCONTENT) reads the window's own pixels, so other windows on top
# of it are not captured
$hdc = $g.GetHdc()
[W]::PrintWindow($h, $hdc, 2) | Out-Null
$g.ReleaseHdc($hdc)
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
"saved $Out ($w x $ht) from '$($found[0][1])'"
