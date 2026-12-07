#!/usr/bin/env bash
# AI-assisted helper: builds debug xsim snapshots for the report waveform figures.
VIV=/c/Xilinx/Vivado/2022.2/bin; ROOT=$(pwd)
build() { TOP=$1; shift; W=$ROOT/sim/xsim_gui/$TOP; mkdir -p $W; cd $W
  cp -f $ROOT/sim/*.mem $ROOT/sim/*.txt $ROOT/assets/*.mem . 2>/dev/null
  S=(); for f in "$@"; do S+=("$ROOT/$f"); done
  $VIV/xvlog.bat -sv $ROOT/rtl/bowling_pkg.sv "${S[@]}" > xvlog.log 2>&1 && \
  $VIV/xelab.bat -debug typical -O0 $TOP -s ${TOP}_snap > xelab.log 2>&1 && echo "OK $TOP" || { echo "FAIL $TOP"; grep ERROR xvlog.log xelab.log | head -5; }
  cd $ROOT; }
build nunchuk_reader_tb rtl/nunchuk_reader.sv sim/nunchuk_reader_tb.sv &
build nunchuk_swing_tb rtl/nunchuk_swing.sv rtl/bowling_motion.sv sim/nunchuk_swing_tb.sv &
build game_flow_tb rtl/bowling_physics.sv rtl/bowling_game.sv sim/game_flow_tb.sv &
build cpu_think_tb rtl/bowling_physics.sv rtl/bowling_game.sv sim/cpu_think_tb.sv &
build chaos_flow_tb rtl/bowling_physics.sv rtl/bowling_game.sv sim/chaos_flow_tb.sv &
build audio_equiv_tb rtl/bowling_audio.sv sim/bowling_audio_ref.sv sim/audio_equiv_tb.sv &
build renderer_frame_tb rtl/render_units.sv rtl/bowling_renderer.sv rtl/bowling_hud.sv sim/renderer_frame_tb.sv &
wait
