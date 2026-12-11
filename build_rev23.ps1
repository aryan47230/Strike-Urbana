# Rev23 = rev22 + flipped and widened wrist-spin range, and slow balls (under 17 mph) need harder hits to topple pins.
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev23 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev23.tcl -log build/rev23/vivado.log -journal build/rev23/vivado.jou *> build/rev23/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev23/build_console.txt'}
    Copy-Item build/rev23/Strike-Urbana-rev23.bit Strike-Urbana-rev23.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev23.bit'
} finally {Pop-Location}
