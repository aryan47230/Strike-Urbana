param([string]$Vivado='C:\Xilinx\Vivado\2022.2', [string]$Vitis='C:\Xilinx_Vitis\Vitis\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev14 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_rev14_audio.py','make_editor_text.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    Remove-Item Env:SYNTH_ONLY -ErrorAction SilentlyContinue
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev14.tcl -log build/rev14/vivado.log -journal build/rev14/vivado.jou *> build/rev14/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev14/build_console.txt'}
    & ./sw/build_mouse.ps1 -Vitis $Vitis -BuildDir build/rev14 -HardwareXsa rev14.xsa -GenerateBsp
    if($LASTEXITCODE) {throw 'Firmware build failed'}
    $embedStarted=Get-Date
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\updatemem.bat" -force -meminfo build/rev14/microblaze.mmi -data build/rev14/mouse.elf `
        -bit build/rev14/Strike-Urbana-rev14.bit -proc mb_block_i/microblaze_0 `
        -out build/rev14/Strike-Urbana-rev14-mouse.bit *> build/rev14/updatemem_console.txt
    $embedExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    $image=Get-Item build/rev14/Strike-Urbana-rev14-mouse.bit -ErrorAction SilentlyContinue
    if($embedExit -or !$image -or $image.LastWriteTime -lt $embedStarted -or
       !(Select-String -Path build/rev14/updatemem_console.txt -SimpleMatch 'update_mem completed successfully' -Quiet)) {
        throw 'Firmware embedding failed: see build/rev14/updatemem_console.txt'
    }
    Copy-Item $image.FullName Strike-Urbana-rev14-mouse.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev14-mouse.bit'
} finally {Pop-Location}
