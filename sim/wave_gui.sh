#!/usr/bin/env bash
# Usage: sim/wave_gui.sh <tb_top> <wave.tcl> <src.sv>...   (run from the project root)
# AI-assisted helper: compiles a testbench with full debug visibility and opens it in the
# Vivado 2022.2 xsim GUI, running the given Tcl script (add_wave / run) for report figures.
set -e
VIV=/c/Xilinx/Vivado/2022.2/bin
ROOT=$(pwd)
TOP=$1; shift
WAVE=$ROOT/$1; shift
WORK=$ROOT/sim/xsim_gui/$TOP
mkdir -p "$WORK"; cd "$WORK"
cp -f "$ROOT"/sim/*.mem "$ROOT"/sim/*.txt . 2>/dev/null || true
SRCS=(); for f in "$@"; do SRCS+=("$ROOT/$f"); done
"$VIV/xvlog.bat" -sv "$ROOT/rtl/bowling_pkg.sv" "${SRCS[@]}" > xvlog.log 2>&1 || { grep -E "ERROR" xvlog.log | head -30; exit 1; }
"$VIV/xelab.bat" -debug typical -O${XSIM_O:-0} "$TOP" -s "${TOP}_snap" > xelab.log 2>&1 || { grep -E "ERROR" xelab.log | head -30; exit 1; }
cmd //c start "" "$VIV/xsim.bat" "${TOP}_snap" -gui -tclbatch "$WAVE"
