# AI-assisted helper: wave lists for the report figures -> .wcfg files (see mkwcfg.py).
import json, subprocess
L, A = "logic", "array"
def w(tb, name, kind=L, rad="", width="", analog=False):
    return [f"/{tb}/{name}", kind, rad, width] + (["analog"] if analog else [])
figs = {}
t = "swing_replay_tb"
figs["swing"] = (t, ["bowling_pkg", t], [
  ["div", "Nunchuk samples (200 Hz)"], w(t,"sample_tick"), w(t,"z_down"),
  w(t,"ax",A,"unsigned","[9:0]",1), w(t,"ay",A,"unsigned","[9:0]",1), w(t,"az",A,"unsigned","[9:0]",1),
  ["div", "Detector"], w(t,"dut/eng",A,"","[4:0]"), w(t,"swing_state",A,"unsigned","[1:0]"),
  w(t,"mag_live",A,"unsigned","[9:0]",1), w(t,"power_live",A,"unsigned","[5:0]"), w(t,"roll_live",A,"dec","[7:0]"),
  ["div", "Throw output"], w(t,"throw_pulse"), w(t,"drop_pulse"), w(t,"cancel_pulse"),
  w(t,"speed",A,"unsigned","[16:0]"), w(t,"spin",A,"dec","[7:0]"), w(t,"pull",A,"dec","[7:0]"), w(t,"quality",A,"unsigned","[1:0]")])
def game(t, extra):
    return [["div", "Tick and buttons"], w(t,"game_ce"), w(t,"buttons",A,"bin","[1:0]"),
      ["div", "Game state (stage 0 MENU, 1 SETUP, 2 ROLL, 3 RESULT, 6 SWEEP, 7 OVER, 8 THINK, 9 LINTRO, 10 LEND)"],
      w(t,"stage",A,"unsigned","[3:0]"), w(t,"frame",A,"unsigned","[3:0]"), w(t,"ball_no",A,"unsigned","[1:0]"),
      w(t,"player"), w(t,"cpu_turn")] + extra
t = "game_flow_tb"
figs["game"] = (t, ["bowling_pkg", t], game(t, [w(t,"banner",A,"unsigned","[3:0]"), w(t,"pins_this_ball",A,"unsigned","[3:0]"),
  w(t,"rack",A,"bin","[9:0]"), [f"/{t}/total[0]", A, "unsigned", "[8:0]"], [f"/{t}/total[1]", A, "unsigned", "[8:0]"],
  ["div", "Physics handshake"], w(t,"ph_start"), w(t,"ph_step"), w(t,"ph_busy"), w(t,"ph_done"), w(t,"ph_ball_active"),
  w(t,"ev_ball_hit"), w(t,"ph_ball_y",A,"dec","[31:0]",1), w(t,"cam_y",A,"dec","[31:0]",1), w(t,"ph_mask",A,"bin","[9:0]")]))
t = "cpu_think_tb"
figs["cpu"] = (t, ["bowling_pkg", t], game(t, [w(t,"cpu_level",A,"unsigned","[1:0]"),
  ["div", "CPU dry runs (Hard)"], w(t,"display_hold"), w(t,"game/dry"), w(t,"game/cand",A,"unsigned","[3:0]"),
  w(t,"game/best_cand",A,"unsigned","[3:0]"), w(t,"game/best_pins",A,"unsigned","[3:0]"), w(t,"game/plan_done"),
  ["div", "Physics handshake"], w(t,"ph_start"), w(t,"ph_step"), w(t,"ph_busy"), w(t,"ph_done"),
  w(t,"ph_x0",A,"dec","[31:0]"), w(t,"ph_speed",A,"unsigned","[16:0]"), w(t,"ph_spin",A,"dec","[7:0]"), w(t,"ph_mask",A,"bin","[9:0]")]))
t = "chaos_flow_tb"
figs["chaos"] = (t, ["bowling_pkg", t], game(t, [
  ["div", "Chaos level state"], w(t,"chaos"), w(t,"clevel",A,"unsigned","[3:0]"), w(t,"lives",A,"unsigned","[1:0]"),
  w(t,"cshot",A,"unsigned","[3:0]"), w(t,"shots",A,"unsigned","[3:0]"), w(t,"cprog",A,"unsigned","[6:0]"), w(t,"goal",A,"unsigned","[6:0]"),
  w(t,"lend_ok"), w(t,"chaos_win"),
  ["div", "Tools and hazards"], w(t,"jump_en"), w(t,"ph_jump"), w(t,"ph_jumped"), w(t,"ph_picked"), w(t,"ph_blocked"),
  w(t,"ph_pk",A,"unsigned","[2:0]"), w(t,"ph_ball_z",A,"dec","[23:0]",1), w(t,"ph_ball_y",A,"dec","[31:0]",1), w(t,"ph_mask",A,"bin","[9:0]")]))
t = "renderer_frame_tb"
figs["render"] = (t, ["bowling_pkg", t], [
  ["div", "Beam position"], w(t,"clk"), w(t,"dx",A,"unsigned","[9:0]"), w(t,"dy",A,"unsigned","[9:0]"), w(t,"frame_ce"),
  ["div", "Renderer control"], w(t,"dut/fst",A,"","[6:0]"), w(t,"dut/div_go"), w(t,"dut/div_done"), w(t,"dut/sq_go"), w(t,"dut/sq_done"),
  ["div", "Pixel out (4-bit per channel)"], w(t,"red",A,"unsigned","[3:0]",1), w(t,"green",A,"unsigned","[3:0]",1), w(t,"blue",A,"unsigned","[3:0]",1),
  w(t,"hud_mode",A,"unsigned","[1:0]"), w(t,"hud_rgb",A,"hex","[11:0]"),
  ["div", "Scene"], w(t,"stage",A,"unsigned","[3:0]"), w(t,"ball_y",A,"dec","[31:0]"), w(t,"cam_y",A,"dec","[31:0]")])
t = "audio_equiv_tb"
figs["audio"] = (t, ["bowling_pkg", t], [w(t,"clk"), w(t,"rst"), w(t,"rolling"), w(t,"music_enable"),
  w(t,"cue",A,"unsigned","[1:0]"), ["div", "PWM: new packed ROM vs rev9 reference"], w(t,"pwm_new"), w(t,"pwm_ref")])
for k, (t, tops, waves) in figs.items():
    spec = {"wdb": f"{t}_snap.wdb", "tops": tops, "waves": waves, "namew": 330, "valw": 150,
            "figs": [{"out": f"C:/Users/aryan/ECE385Final/sim/waves/{k}.wcfg", "t0": 0, "t1": 1000}]}
    json.dump(spec, open(f"{k}.json", "w"))
    subprocess.run(["python", "mkwcfg.py", f"{k}.json"])
