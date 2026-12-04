param(
    [Parameter(Mandatory=$true)][string]$SimulatorBin,
    [string]$ResultsDir = (Join-Path $PSScriptRoot 'results')
)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$SimulatorBin=[IO.Path]::GetFullPath($SimulatorBin)
$ResultsDir=[IO.Path]::GetFullPath($ResultsDir)
@"
import sys,os,subprocess,json
from pathlib import Path
root=Path(sys.argv[1])
binary=Path(sys.argv[2])
output=Path(sys.argv[3]);output.mkdir(parents=True,exist_ok=True)
environment=dict(os.environ);environment['PATH']=str(binary)+os.pathsep+environment['PATH']
# Flatten the provided nested HEX module for Icarus only.
source=(root/'lab5/hex_driver.sv').read_text()
a=source.index('    module nibble_to_hex');b=source.index('    endmodule',a)+len('    endmodule')
flat=output/'hex_driver_flat.sv';flat.write_text(source[a:b]+'\n'+source[:a]+source[b:])
cases={
'nunchuk_reader_tb':[root/'rtl/nunchuk_reader.sv',root/'sim/nunchuk_reader_tb.sv'],
'nunchuk_link_tb':[root/'rtl/nunchuk_reader.sv',root/'sim/nunchuk_link_tb.sv'],
'nunchuk_swing_tb':[root/'rtl/nunchuk_swing.sv',root/'rtl/bowling_motion.sv',root/'sim/nunchuk_swing_tb.sv'],
'bowling_match_tb':[root/'rtl/bowling_motion.sv',root/'sim/bowling_match_tb.sv'],
'accel_display_tb':[flat,root/'rtl/accel_display.sv',root/'sim/accel_display_tb.sv'],
'swing_telemetry_tb':[root/'rtl/swing_telemetry.sv',root/'sim/swing_telemetry_tb.sv'],
'nunchuk_uart_logger_tb':[root/'rtl/nunchuk_uart_logger.sv',root/'sim/nunchuk_uart_logger_tb.sv']}
results={}
for name,files in cases.items():
    artifact=os.path.relpath(output/(name+'.vvp')).replace(os.sep,'/')
    compile=subprocess.run([str(binary/'iverilog.exe'),'-g2012','-s',name,'-o',artifact,*map(str,files)],
                           env=environment,capture_output=True,text=True)
    (output/(name+'-compile.log')).write_text(compile.stdout+compile.stderr)
    if compile.returncode:
        results[name]={'pass':False,'compile_code':compile.returncode}
        print(name,'COMPILE FAILED',flush=True)
        continue
    try:
        run=subprocess.run([str(binary/'vvp.exe'),artifact],env=environment,capture_output=True,text=True,timeout=30)
        log=run.stdout+run.stderr
        passed=run.returncode==0 and 'PASS' in log
    except subprocess.TimeoutExpired:
        passed=False;log='Simulation timeout'
    (output/(name+'-run.log')).write_text(log)
    results[name]={'pass':passed,'output':log.strip()}
    print(name,'PASS' if passed else 'FAILED',log.strip().splitlines()[:2],flush=True)
(output/'summary.json').write_text(json.dumps(results,indent=2))
sys.exit(0 if all(x['pass'] for x in results.values()) else 1)
"@ | python -u - $root $SimulatorBin $ResultsDir
exit $LASTEXITCODE
