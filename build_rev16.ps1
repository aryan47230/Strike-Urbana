# Rev16 = rev15 + tuned CPU levels, reworked Chaos levels (6), menu stars, steadier swing spin.
param([string]$Vivado='C:\Xilinx\Vivado\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev16 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev16.tcl -log build/rev16/vivado.log -journal build/rev16/vivado.jou *> build/rev16/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev16/build_console.txt'}
    Copy-Item build/rev16/Strike-Urbana-rev16.bit Strike-Urbana-rev16.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev16.bit'
} finally {Pop-Location}
