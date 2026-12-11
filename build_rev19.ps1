# Rev19 = rev18 + Bank Shot bounce guide, C+stick aim fix, popup hides stars, 16 in giant ball again.
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev19 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev19.tcl -log build/rev19/vivado.log -journal build/rev19/vivado.jou *> build/rev19/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev19/build_console.txt'}
    Copy-Item build/rev19/Strike-Urbana-rev19.bit Strike-Urbana-rev19.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev19.bit'
} finally {Pop-Location}
