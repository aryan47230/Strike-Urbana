param([string]$Vivado='C:\Xilinx\Vivado\2022.2', [string]$Vitis='C:\Xilinx_Vitis\Vitis\2022.2')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build/rev13 | Out-Null
    foreach($generator in @('make_rev13_audio.py','make_editor_text.py','make_hud_assets.py','make_bowler_sprite.py')) {
        & python "assets/$generator"
        if($LASTEXITCODE) {throw "Asset generation failed: $generator"}
    }
    Remove-Item Env:SYNTH_ONLY -ErrorAction SilentlyContinue
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\vivado.bat" -mode batch -source build_rev13.tcl -log build/rev13/vivado.log -journal build/rev13/vivado.jou *> build/rev13/build_console.txt
    $buildExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    if($buildExit) {throw 'Hardware build failed: see build/rev13/build_console.txt'}
    & ./sw/build_mouse.ps1 -Vitis $Vitis -GenerateBsp
    if($LASTEXITCODE) {throw 'Firmware build failed'}
    $embedStarted=Get-Date
    $ErrorActionPreference='Continue'
    & "$Vivado\bin\updatemem.bat" -force -meminfo build/rev13/microblaze.mmi -data build/rev13/mouse.elf `
        -bit build/rev13/Strike-Urbana-rev13.bit -proc mb_block_i/microblaze_0 `
        -out build/rev13/Strike-Urbana-rev13-mouse.bit *> build/rev13/updatemem_console.txt
    $embedExit=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    $image=Get-Item build/rev13/Strike-Urbana-rev13-mouse.bit -ErrorAction SilentlyContinue
    if($embedExit -or !$image -or $image.LastWriteTime -lt $embedStarted -or
       !(Select-String -Path build/rev13/updatemem_console.txt -SimpleMatch 'update_mem completed successfully' -Quiet)) {
        throw 'Firmware embedding failed: see build/rev13/updatemem_console.txt'
    }
    Copy-Item $image.FullName Strike-Urbana-rev13-mouse.bit -Force
    Write-Output 'Ready: Strike-Urbana-rev13-mouse.bit'
} finally {Pop-Location}
