# Rev15 = rev14 (recorded music) without the USB mouse, Chaos workshop or MicroBlaze.
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev15 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev15.tcl -log build/rev15/vivado.log -journal build/rev15/vivado.jou *> build/rev15/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev15/build_console.txt'}
    Copy-Item build/rev15/Strike-Urbana-rev15.bit Strike-Urbana-rev15.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev15.bit'
} finally {Pop-Location}
