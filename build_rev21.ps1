# Rev21 = rev20 + aim resets to straight after each shot, ceiling light strip and lane score monitors.
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev21 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev21.tcl -log build/rev21/vivado.log -journal build/rev21/vivado.jou *> build/rev21/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev21/build_console.txt'}
    Copy-Item build/rev21/Strike-Urbana-rev21.bit Strike-Urbana-rev21.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev21.bit'
} finally {Pop-Location}
