param(
    [string]$LlvmBin='C:/Xilinx/Vivado/2022.2/tps/llvm/7.0/win64/bin'
)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$output=Join-Path $PSScriptRoot 'results'
New-Item -ItemType Directory -Force $output | Out-Null
$clang=Join-Path $LlvmBin 'clang.exe'
$link=Join-Path $LlvmBin 'lld-link.exe'
foreach($source in @('sw/bowling_score.c','sim/bowling_score_test.c')){
    $name=[IO.Path]::GetFileNameWithoutExtension($source)
    & $clang --target=x86_64-pc-windows-msvc -ffreestanding -fno-stack-protector -DBOWLING_NO_TEST_MAIN -O0 -c "$root/$source" -o "$output/$name.obj"
    if($LASTEXITCODE -ne 0){throw "C compile failed for $source"}
}
& $link /dll /noentry /export:run_score_tests "$output/bowling_score.obj" "$output/bowling_score_test.obj" "/out:$output/bowling_score_tests.dll"
if($LASTEXITCODE -ne 0){throw 'C test link failed'}
@"
import ctypes,sys
from pathlib import Path
library=ctypes.CDLL(str(Path(sys.argv[1]).resolve()))
test=library.run_score_tests
test.restype=ctypes.c_int
result=test()
if result:
    print('FAIL scoring assertion at C source line',result)
else:
    print('PASS compiled C scoring: 300/150/90/0, mixed 167, pending bonuses, invalid rolls, all 241 legal tenth-frame combinations')
sys.exit(0 if result==0 else 1)
"@ | python - "$output/bowling_score_tests.dll"
exit $LASTEXITCODE
