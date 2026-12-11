# Rev22 = rev21 with the team rewrites of bowling_game, bowling_physics and bowling_renderer; comments removed from the RTL.
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev22 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev22.tcl -log build/rev22/vivado.log -journal build/rev22/vivado.jou *> build/rev22/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev22/build_console.txt'}
    Copy-Item build/rev22/Strike-Urbana-rev22.bit Strike-Urbana-rev22.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev22.bit'
} finally {Pop-Location}
