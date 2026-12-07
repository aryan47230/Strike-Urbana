# AI-assisted helper: makes the report copies of the Vivado / xsim screenshots.
#   <name>_raw.png : the screenshot cropped to the waveform / diagram panel (pixels unchanged)
#   <name>_ann.png : the same crop with orange boxes and numbered callouts drawn on top
# Coordinates below are in half-size screenshot pixels (the captures are 2904 x 1824).
import subprocess, os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "report")
os.makedirs(OUT, exist_ok=True)
WAVE = (30, 160, 1440, 860)        # waveform panel (names, values, waves)
S = 2                              # half-size -> full-size

FIGS = {
 "w_phys_A": (WAVE, [
   ((700, 255, 718, 332), "1  done ends throw 1, start launches throw 2", (420, 232)),
   ((266, 440, 708, 545), "2  ball x / y (analog): straight run, then the hook", (300, 452)),
   ((920, 606, 1034, 650), "3  ev_ball_hit / ev_pin_fall at each contact", (1036, 600)),
   ((708, 652, 1420, 672), "4  standing_mask 1111111111 -> 0000000000 (strike)", (900, 676)),
   ((920, 272, 1194, 312), "5  substeps take longer while pins move", (1000, 316))]),
 "w_phys_B": (WAVE, [
   ((266, 272, 1420, 312), "1  one step / busy pair per 240 Hz substep; spacing grows after impact", (300, 316)),
   ((712, 606, 727, 650), "2  first ball-pin contact", (734, 604)),
   ((710, 652, 1290, 672), "3  pins leave standing_mask one at a time", (880, 676)),
   ((709, 733, 1420, 775), "4  pin-pair loop (pi, pj) now has work", (900, 780)),
   ((266, 548, 1420, 568), "5  spin_q decays 15168 -> 14466", (1000, 526))]),
 "w_phys_C": (WAVE, [
   ((268, 272, 1370, 312), "1  one substep: step pulse, busy for 182 clocks (1.82 us)", (420, 318)),
   ((289, 692, 664, 712), "2  ST_P0 pin update, then pair geometry (Q11, Q12A/B = 29-step divide)", (290, 666)),
   ((668, 606, 720, 650), "3  ball hits the head pin; pin falls", (726, 604)),
   ((706, 652, 720, 672), "4  standing_mask bit 0 clears", (1000, 628)),
   ((742, 733, 1166, 775), "5  ST_PP pair loop: every (pi, pj) pin pair", (760, 780))]),
 "w_i2c_A": (WAVE, [
   ((386, 232, 525, 356), "1  init: register writes (A4 F0 55, A4 FB 00, A4 00)", (390, 232)),
   ((561, 232, 672, 400), "2  read: address A5 + 6 data bytes", (560, 404)),
   ((673, 460, 1420, 600), "3  report decoded: joy_x 200, accel 73 / 210 / 347, C down", (760, 470)),
   ((1360, 232, 1420, 660), "4  NACK test: error counted, reader starts over", (1000, 664))]),
 "w_i2c_B": (WAVE, [
   ((386, 358, 527, 376), "1  byte 0: address A5 (read) from the FPGA", (390, 334)),
   ((505, 398, 531, 416), "2  ACK bit after every byte", (536, 398)),
   ((527, 276, 1420, 294), "3  6 bytes from the Nunchuk model (slave_low pulls SDA)", (700, 300)),
   ((1398, 458, 1422, 620), "4  last byte in: valid rises, outputs update", (1000, 626))]),
 "w_i2c_C": (WAVE, [
   ((386, 254, 1284, 274), "1  SDA = 1 1 0 0 1 0 0 0 = 0xC8 = 200 (joy_x)", (600, 278)),
   ((398, 380, 1393, 398), "2  bit_index 7 -> 0: MSB first, sampled on SCL rising edges", (500, 402)),
   ((1284, 397, 1396, 416), "3  FPGA ACK (SDA low): more bytes follow", (1000, 420)),
   ((386, 236, 700, 254), "4  SCL timing scaled down for simulation", (720, 236))]),
 "w_swing": (WAVE, [
   ((537, 256, 1248, 272), "1  Z held: swing armed", (700, 276)),
   ((276, 290, 1385, 440), "2  raw accelerometer at 200 Hz (analog view)", (300, 296)),
   ((276, 482, 1385, 500), "3  swing_state 0 idle -> 1 grip -> 2 forward swing -> 0", (300, 504)),
   ((1000, 500, 1150, 548), "4  |a| peak sets the speed", (1160, 506)),
   ((1243, 618, 1385, 760), "5  release: speed 87368, spin -127, pull -2, q 2 (matches model)", (700, 766))]),
 "w_game_A": (WAVE, [
   ((276, 298, 1420, 314), "1  stage per ball: 2 ROLL -> 3 RESULT -> 6 SWEEP -> 1 SETUP (8 THINK for CPU)", (300, 274)),
   ((789, 356, 1420, 395), "2  turn passes to the CPU after P1 two balls", (820, 398)),
   ((276, 441, 1420, 457), "3  rack left for ball 2", (560, 422)),
   ((276, 462, 1420, 498), "4  running totals: P1 7, CPU 8", (300, 500)),
   ((276, 640, 1420, 755), "5  ball_y rolls down the lane; cam_y follows", (300, 760))]),
 "w_game_B": (WAVE, [
   ((276, 235, 1420, 252), "1  game_ce: one tick per video frame (shortened in the testbench)", (420, 214)),
   ((360, 256, 526, 273), "2  BTN press (button fallback)", (540, 256)),
   ((400, 521, 412, 539), "3  ph_start: throw launched, stage 1 -> 2", (420, 500)),
   ((440, 540, 1420, 580), "4  physics substeps requested after each tick", (700, 584))]),
 "w_cpu_A": (WAVE, [
   ((325, 598, 1077, 642), "1  P1 two real throws", (500, 646)),
   ((1297, 298, 1420, 314), "2  stage 8 THINK", (1150, 276)),
   ((1297, 478, 1420, 540), "3  candidates tried", (1150, 544)),
   ((1297, 598, 1420, 642), "4  headless dry runs on the same engine", (1000, 660))]),
 "w_cpu_B": (WAVE, [
   ((349, 480, 1366, 499), "1  10 candidate throws dry-run one after another", (500, 458)),
   ((349, 500, 1366, 540), "2  best so far: candidate 4, 10 pins", (700, 544)),
   ((349, 440, 1250, 457), "3  display_hold freezes the picture during dry runs", (500, 418)),
   ((1250, 598, 1366, 745), "4  real throw on the planned line", (1000, 750))]),
 "w_chaos_A": (WAVE, [
   ((276, 441, 1420, 457), "1  three levels in a row (clevel 0, 1, 2)", (500, 418)),
   ((276, 523, 1420, 560), "2  progress vs goal: 20/15, 23/18, 19/18 -> cleared", (420, 498)),
   ((636, 563, 1420, 581), "3  lend_ok: level-end banner (cleared)", (700, 584)),
   ((1035, 625, 1420, 685), "4  level 3 HOP OVER enables the jump", (1000, 600)),
   ((1060, 745, 1310, 800), "5  ball_z rises on each jump", (1000, 806))]),
 "w_chaos_B": (WAVE, [
   ((458, 256, 472, 273), "1  button pressed mid-roll", (480, 236)),
   ((462, 644, 474, 663), "2  ph_jump pulse", (480, 640)),
   ((466, 665, 1420, 683), "3  ph_jumped latched for the level goal", (700, 686)),
   ((466, 744, 582, 800), "4  ball_z: up and back down", (600, 760)),
   ((1068, 480, 1420, 540), "5  shot counted: 7 pins, cprog 7 / 18", (1100, 456))]),
 "w_render_A": (WAVE, [
   ((276, 458, 1232, 624), "1  visible lines: RGB changes every pixel clock", (500, 436)),
   ((1292, 294, 1306, 314), "2  frame_ce at line 480", (1110, 296)),
   ((1296, 336, 1322, 438), "3  per-frame setup in vertical blank", (1000, 410)),
   ((276, 626, 1420, 664), "4  HUD overlay mixes in where hud_mode is not 0", (500, 668))]),
 "w_render_B": (WAVE, [
   ((276, 277, 1420, 294), "1  line counter dy 462 ... 500", (300, 300)),
   ((800, 294, 812, 314), "2  frame_ce at dy = 480", (820, 300)),
   ((806, 336, 1074, 438), "3  setup FSM: about 8 lines, shared divider and square root", (820, 442)),
   ((276, 458, 806, 624), "4  last visible lines of the frame", (300, 630))]),
 "w_render_C": (WAVE, [
   ((276, 277, 1420, 294), "1  one scanline = 800 clocks", (300, 300)),
   ((325, 458, 457, 624), "2  lane texture: colour changes per pixel", (300, 630)),
   ((457, 458, 537, 624), "3  flat regions: no change", (660, 630)),
   ((276, 338, 1420, 356), "4  no FSM work inside a line: per-pixel units, no frame buffer", (420, 360))]),
 "w_audio_A": ((30, 160, 1440, 420), [
   ((276, 254, 563, 272), "1  rolling clip", (300, 232)),
   ((557, 295, 1140, 314), "2  cue pulses 1, 2, 3 start the result clips", (600, 274)),
   ((276, 336, 1420, 376), "3  pwm_new (packed ROM) = pwm_ref (rev9 ROM): 0 mismatches", (500, 380))]),
 "w_audio_B": ((30, 160, 1440, 420), [
   ((276, 336, 1420, 376), "1  identical PWM pulse trains from both ROMs", (500, 380)),
   ((290, 336, 372, 376), "2  pulse width = sample value", (380, 300))]),
 "v_blocks": ((228, 160, 1438, 868), [
   ((742, 170, 792, 555), "game: bowling_game (modes, stages, scoring, CPU, Chaos)", (300, 175)),
   ((998, 187, 1037, 490), "hud: bowling_hud (text, scoreboard, cards)", (1045, 175)),
   ((629, 619, 656, 821), "physics: bowling_physics (ball + 10 pins)", (240, 680)),
   ((1118, 581, 1158, 862), "renderer: bowling_renderer", (1165, 690)),
   ((524, 360, 540, 392), "controller: nunchuk_reader (I2C)", (240, 300)),
   ((626, 360, 641, 397), "swing", (650, 340)),
   ((626, 404, 641, 432), "diagnostics", (650, 440)),
   ((476, 563, 492, 612), "clk_wiz + mb_block_i", (240, 520)),
   ((524, 580, 540, 604), "vga", (545, 615)),
   ((994, 492, 1008, 512), "audio", (1015, 505)),
   ((1188, 548, 1206, 592), "vga_to_hdmi", (1215, 545))]),
 "v_block_design": ((228, 330, 1438, 730), [
   ((873, 524, 996, 568), "MicroBlaze CPU", (860, 690)),
   ((1050, 517, 1100, 565), "local memory (LMB BRAM)", (1000, 475)),
   ((1186, 542, 1258, 678), "AXI interconnect", (1100, 690)),
   ((1305, 593, 1365, 652), "interrupt ctrl", (1280, 560)),
   ((910, 570, 956, 608), "clk_wiz_1", (800, 600)),
   ((1030, 572, 1130, 628), "reset", (1050, 640)),
   ((908, 618, 958, 652), "debug (MDM)", (750, 650)),
   ((362, 352, 522, 445), "AXI GPIO (USB keycodes, reset)", (250, 335)),
   ((362, 438, 424, 498), "timer", (240, 505)),
   ((458, 452, 520, 508), "Quad SPI (USB host chip)", (440, 515)),
   ((780, 466, 835, 512), "UART lite", (760, 430))]),
 "v_io_package": ((210, 110, 1450, 890), [
   ((816, 200, 1225, 615), "used pins of the csga324 package (xc7s50)", (240, 150)),
   ((220, 752, 1430, 872), "I/O ports: LVCMOS33 / LVCMOS25 pins, TMDS_33 for HDMI", (240, 690))]),
 "v_schematic_top": ((228, 160, 1438, 868), []),
 "v_ip_symbols": ((640, 280, 1040, 770), []),
 "v_ip_clkwiz": ((0, 60, 1452, 912), [
   ((345, 244, 1428, 292), "clk_out1 25.2 MHz pixel clock, clk_out2 126 MHz (5x) for the TMDS serialiser", (300, 300))]),
 "v_ip_hdmi": ((0, 60, 1452, 912), [
   ((452, 166, 720, 270), "4 bits per colour, HDMI mode", (740, 200))]),
 "v_util": ((10, 105, 1440, 600), [
   ((248, 198, 1440, 218), "1  whole design: 29,773 LUTs (91%), 22,521 FFs, 57.5 BRAM, 27 DSP", (260, 480)),
   ((248, 382, 1100, 402), "2  renderer: 12,791 LUTs, the largest block", (260, 530)),
   ((248, 362, 1100, 381), "3  physics: 7,908 LUTs, 5 DSP", (900, 530)),
   ((960, 218, 1040, 238), "4  audio: 36 BRAM tiles of samples", (1050, 236))]),
 "v_timing": ((300, 140, 1100, 420), [
   ((310, 200, 520, 220), "1  setup WNS +0.711 ns", (320, 320)),
   ((540, 200, 735, 220), "2  hold WHS +0.028 ns", (620, 320)),
   ((310, 280, 535, 298), "3  all constraints met", (320, 366))]),
 "v_power": ((10, 105, 800, 480), [
   ((252, 226, 470, 243), "1  total on-chip 0.55 W", (260, 425)),
   ((566, 194, 776, 213), "2  dynamic 0.475 W (86%)", (560, 425)),
   ((566, 316, 776, 335), "3  MMCM 0.202 W", (560, 140)),
   ((566, 364, 776, 383), "4  static 0.076 W", (300, 140))]),
 "v_device": ((300, 165, 1180, 850), [
   ((570, 200, 740, 300), "renderer (red)", (320, 220)),
   ((860, 410, 900, 510), "physics (yellow)", (945, 420)),
   ((840, 625, 900, 700), "game (green)", (945, 640)),
   ((568, 735, 650, 800), "hud (magenta), vga (blue)", (310, 790)),
   ((750, 740, 900, 835), "MicroBlaze (cyan)", (945, 760)),
   ((745, 750, 790, 830), "swing (orange)", (945, 805))]),
}

def run(args):
    subprocess.run(["magick"] + args, check=True)

def make(name, crop, notes):
    src = os.path.join(HERE, name + ".png")
    x0, y0, x1, y1 = [v * S for v in crop]
    geo = f"{x1-x0}x{y1-y0}+{x0}+{y0}"
    run([src, "-crop", geo, "+repage", os.path.join(OUT, name + "_raw.png")])
    draw = []
    for (bx0, by0, bx1, by1), text, (lx, ly) in notes:
        draw += ["-fill", "none", "-stroke", "#FF8C00", "-strokewidth", "6",
                 "-draw", f"rectangle {bx0*S},{by0*S} {bx1*S},{by1*S}"]
    for (bx0, by0, bx1, by1), text, (lx, ly) in notes:
        w = int(len(text) * 15.5) + 30
        draw += ["-fill", "#FFF3B0", "-stroke", "#FF8C00", "-strokewidth", "3",
                 "-draw", f"roundrectangle {lx*S},{ly*S} {lx*S+w},{ly*S+44} 8,8",
                 "-stroke", "none", "-fill", "black", "-font", "Arial-Bold", "-pointsize", "28",
                 "-draw", f"text {lx*S+14},{ly*S+33} '{text}'"]
    run([src] + draw + ["-crop", geo, "+repage", os.path.join(OUT, name + "_ann.png")])
    print("made", name)

if __name__ == "__main__":
    import sys
    for n in (sys.argv[1:] or FIGS):
        make(n, *FIGS[n])
