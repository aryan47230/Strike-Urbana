# Rev18 = rev17 + echo rounds toward zero so music-off is truly silent (no residual buzz).
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev18 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev18.tcl -log build/rev18/vivado.log -journal build/rev18/vivado.jou *> build/rev18/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev18/build_console.txt'}
    Copy-Item build/rev18/Strike-Urbana-rev18.bit Strike-Urbana-rev18.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev18.bit'
} finally {Pop-Location}
