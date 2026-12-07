#!/usr/bin/env bash
# Usage: sim/run_xsim.sh <tb_top> <src.sv>...   (run from the project root)
# XSIM_O=0 disables xelab optimisation (xsim 2022.2 -O3 miscompiles one bowling_hud block).
# AI-assisted helper: compiles with Vivado 2022.2 xvlog/xelab and runs xsim in sim/xsim_work.
set -e
VIV=/c/Xilinx/Vivado/2022.2/bin
ROOT=$(pwd)
TOP=$1; shift
WORK=$ROOT/sim/xsim_work/$TOP
mkdir -p "$WORK"; cd "$WORK"
cp -f "$ROOT"/sim/*.mem "$ROOT"/sim/*.txt . 2>/dev/null || true
SRCS=(); for f in "$@"; do SRCS+=("$ROOT/$f"); done
"$VIV/xvlog.bat" -sv "$ROOT/rtl/bowling_pkg.sv" "${SRCS[@]}" > xvlog.log 2>&1 || { grep -E "ERROR|WARNING: \[VRFC" xvlog.log | head -30; exit 1; }
"$VIV/xelab.bat" -debug off -O${XSIM_O:-3} "$TOP" -s "${TOP}_snap" > xelab.log 2>&1 || { grep -E "ERROR" xelab.log | head -30; exit 1; }
"$VIV/xsim.bat" "${TOP}_snap" -R 2>&1 | grep -vE "^(INFO|\*\*\*\*|  \*\*|Vivado|SW Build|IP Build|Start|Time resolution|Copyright|# run|# exit|exit|source)" | sed '/^\s*$/d'
