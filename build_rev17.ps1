# Rev17 = rev16 + settings screen, quit popup (C tap), Z jump, menu level stars/descriptions, easier Twin Pins.
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev17 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev17.tcl -log build/rev17/vivado.log -journal build/rev17/vivado.jou *> build/rev17/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev17/build_console.txt'}
    Copy-Item build/rev17/Strike-Urbana-rev17.bit Strike-Urbana-rev17.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev17.bit'
} finally {Pop-Location}
