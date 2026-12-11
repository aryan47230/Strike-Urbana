param([Parameter(Mandatory=$true)][string]$Top, [string[]]$Sources, [int]$Optimize=0, [switch]$Unisim, [string[]]$PlusArgs=@())
$ErrorActionPreference='Stop'
$root = Split-Path $PSScriptRoot -Parent
$viv = 'C:\Xilinx\Vivado\2022.2\bin'
$work = Join-Path $PSScriptRoot "xsim_work\$Top"
New-Item -ItemType Directory -Force $work | Out-Null
New-Item -ItemType Directory -Force "$work\assets" | Out-Null
Copy-Item "$root\assets\*.mem" "$work\assets" -Force
Get-ChildItem "$PSScriptRoot\*" -Include '*.mem','*.txt' -File | Copy-Item -Destination $work -Force
Push-Location $work
try {
    $files = @("$root\rtl\bowling_pkg.sv") + @($Sources | ForEach-Object { Join-Path $root $_ })
    & "$viv\xvlog.bat" -sv @files *> compile_console.txt
    if ($LASTEXITCODE) { Get-Content xvlog.log -Tail 30; throw 'xvlog failed' }
    $extra=@()
    if($Unisim) {
        & "$viv\xvlog.bat" "$viv\..\data\verilog\src\glbl.v" *> global_console.txt
        if($LASTEXITCODE) {throw 'glbl compile failed'}
        $extra=@('-L','unisims_ver','glbl')
    }
    & "$viv\xelab.bat" -timescale 1ns/1ps -debug typical "-O$Optimize" $Top @extra -s "${Top}_snap" *> elaborate_console.txt
    if ($LASTEXITCODE) { Get-Content xelab.log -Tail 30; throw 'xelab failed' }
    & "$viv\xsim.bat" "${Top}_snap" -R @PlusArgs *> run.log
    Get-Content run.log | Select-String 'PASS|FAIL|ERROR|Fatal|RESULT|INFO:.*finish'
    if ($LASTEXITCODE -or (Select-String -Path run.log -Pattern 'FAIL|Fatal|ERROR:' -Quiet)) { throw 'simulation failed' }
} finally { Pop-Location }
