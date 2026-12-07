# AI-assisted helper: closes xsim GUI window(s) (title "Vivado 2022.2"); -Snap limits it to one snapshot.
param([string]$Snap = "")
Get-CimInstance Win32_Process -Filter "Name='xsim.exe'" | Where-Object { $_.CommandLine -like "*-gui*" -and $_.CommandLine -like "*$Snap*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force; "closed $($_.ProcessId)" }
