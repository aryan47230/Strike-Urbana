# Rev20 = rev19 + one-wall Bank Shot (rail ricochet), 12 in giant ball, random heavy-ball spot.
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev20 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev20.tcl -log build/rev20/vivado.log -journal build/rev20/vivado.jou *> build/rev20/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev20/build_console.txt'}
    Copy-Item build/rev20/Strike-Urbana-rev20.bit Strike-Urbana-rev20.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev20.bit'
} finally {Pop-Location}
