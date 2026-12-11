# Strike-Urbana: design guide (as built, rev21)

This guide is for someone who has never seen the project and wants to rebuild it by hand.
It describes every block, the numbers that matter, and the order to build things in.
File names refer to this repository. The system map is
`docs/diagrams/strike_urbana_system_map_rev21.png` (in the main repo).

## 1. What it is

A Wii-Sports-style ten-pin bowling game that runs entirely in SystemVerilog on a
Spartan-7 FPGA (RealDigital Urbana board, xc7s50csga324-1). There is no processor and no
frame buffer.

- **Input:** a Wii Nunchuk on I2C, swung like a bowling arm (hold Z, swing, let go of Z).
- **Video:** a pseudo-3D lane drawn pixel by pixel as the beam scans ("racing the beam"),
  640x480 at 60 Hz, sent over HDMI.
- **Physics:** fixed-point physics for the ball and 10 pins, bit-exact with a Python model.
- **Modes:** 1P practice, 2P alternating, 1P vs CPU (3 difficulty levels), and Chaos (6 levels).
- **Audio:** sampled sound effects, synthesised music and a recorded song, mixed into a
  PWM output for the board's audio jack.

## 2. Hardware and pins

| Item | Detail |
|---|---|
| Board | RealDigital Urbana, Spartan-7 xc7s50csga324-1, 100 MHz oscillator |
| Nunchuk | I2C on PMOD: `nunchuk_sda` H14, `nunchuk_scl` H13 (LVCMOS33). The adapter provides the pull-ups. The FPGA only pulls low (open drain). |
| Audio | `spkl` B13, `spkr` B14: the same 1-bit PWM on both channels, into the audio jack's RC filter |
| Buttons | `bowl_button[2:0]` J1/G2/H2, `accel_debug` switch G1 (LVCMOS25) |
| HDMI | TMDS clock + 3 data pairs from the board's standard ECE 385 constraints |
| Hex displays | two 4-digit displays, held dark since rev12 (pins kept, outputs tied off) |

Constraints: `lab6_baseline/constraints/mb_usb_hdmi_top.xdc` (HDMI, clock, reset, hex)
plus `constraints/nunchuk.xdc`, `bowling_audio.xdc` and `bowling_controls.xdc`.

The top-level port list still has the old USB/SPI/UART pins from the course starter.
They are tied off (UART TX idles high) because the MicroBlaze was removed in rev15.

## 3. Source inventory

| Kind | Count | Where |
|---|---|---|
| SystemVerilog files in `rtl/` | 18 files, 20 modules | `rtl/*.sv` |
| Modules in the rev21 bitstream | 17 of ours + 2 course files + 2 Vivado IPs | see section 4 |
| Testbenches | 27 | `sim/*_tb.sv` |
| Python golden models | 5 files, ~730 lines | `models/` |
| Asset generators | 10 Python scripts | `assets/*.py` |
| Build scripts | `build_revNN.tcl` + `.ps1` | repository root |

Files in `rtl/` that are not in the bitstream: `bowling_motion.sv` (old v1 game plus
`bowling_cpu`), `swing_telemetry.sv`, `nunchuk_uart_logger.sv` (all excluded by the build
script), and `bowling_audio.sv` (read but never instantiated, so it is optimised away).

Approximate line counts of the main files: renderer 1,200, game 800, HUD 660, physics 620,
swing 345, top 320, package 200, I2C reader 190.

## 4. Module hierarchy (instance names in brackets)

```
bowling_top                       top level, clocks, reset, glue, brightness
├─ clk_wiz_0 [clk_wiz]            Vivado Clocking Wizard IP: 100 MHz -> 25.2 MHz + 126 MHz
├─ vga_controller [vga]           course file: 800x525 counters, hsync/vsync, drawX/drawY
├─ hdmi_tx_0 [vga_to_hdmi]        RealDigital RGB->HDMI IP (TMDS encode + 10:1 serialise)
├─ nunchuk_reader [controller]    I2C master + 6-byte report decoder
├─ accel_display [diagnostics]    button synchroniser, keeps the hex displays dark
├─ nunchuk_swing [swing]          swing detector: speed, spin, pull, quality
├─ bowling_game [game]            stage FSM, modes, scoring, camera, CPU, Chaos, settings
├─ bowling_physics [physics]      240 Hz fixed-point ball + 10 pins
├─ dynamic_audio [audio]          mixer, echo, volume, PWM
│  ├─ rice_audio [effects]        3 sampled voices from a Rice-coded ROM
│  ├─ fm_music [synth]            2-operator FM music sequencer
│  └─ adpcm_music [recorded...]   4-bit IMA-ADPCM recorded song (when MUSIC_TRACK=1)
├─ bowling_hud [hud]              text, scoreboard, icons, menus, settings, popup
└─ bowling_renderer [renderer]    pseudo-3D scene, compositor (HUD over scene)
   ├─ seq_div [rdiv], [fdiv]      sequential dividers (row depth, object projection)
   ├─ seq_isqrt [fsqrt]           sequential integer square root
   ├─ ell_unit x3 [g_ell]         ellipse coverage (ball, highlight, pickup coin)
   ├─ pin_unit x10 [g_pin]        per-pin "lathe profile" coverage
   └─ (gu)                        small guide/ghost helper
```

`hex_driver` (course `lab5/hex_driver.sv`) is read by the build but not instantiated, so it is optimised away.
`bowling_pkg.sv` is a package of shared constants, not a module.

## 5. Clocks, reset and the frame tick

- The Clocking Wizard (`clk_wiz_0`, no input buffer) makes **25.2 MHz** (`pix_clk`, 39.68 ns)
  and **126 MHz** (5x, for the HDMI serialiser).
- **Every piece of game logic runs on `pix_clk`.** There is one clock domain apart from the
  HDMI IP's internal 5x domain.
- Reset: the board reset is synchronised into a 2-flop pipe (`game_reset_pipe`). Its output
  resets every block.
- **Frame tick:** `game_ce = (drawX == 0 && drawY == 480)`, one pulse per frame at the start
  of vertical blanking. The game FSM advances on it, and physics runs 4 substeps after it
  (4 x 60 Hz = 240 Hz). Physics finishes inside vertical blanking, so the renderer only ever
  sees a stable snapshot.

## 6. Video path, including how HDMI is driven

1. **`vga_controller`** counts `hc` 0..799 and `vc` 0..524 on `pix_clk`.
   - `drawX = hc`, `drawY = vc`.
   - Active video is 640x480.
   - hsync is low while `hc+1` is in [656, 752); vsync is the standard 640x480 pulse.
   - It also outputs `active_nblank`.
2. **HUD and renderer** compute a 12-bit colour (4 bits each for R, G, B) for every
   `(drawX, drawY)`.
   - The renderer is pipelined: a pixel's colour appears **LAT = 5 clocks** after its
     coordinates.
   - `bowling_hud` is also pipelined and delivers its layer 4 clocks after its coordinates.
     The renderer composites it on top.
3. **Sync delay:** `bowling_top` delays `{hsync, vsync, vde}` through a 5-deep shift register
   (`sync_pipe`) so they line up with the 5-clock-late colour.
4. **Brightness:** `bowling_top` scales each channel by `(5 + bright)/8`, with `bright` 0..3
   from the settings screen (3 = unchanged).
5. **`hdmi_tx_0`** (RealDigital "RGB to HDMI" IP from `ip_repo/`) takes `pix_clk`,
   `pix_clkx5`, `pix_clk_locked`, `rst`, `red`/`green`/`blue` (4 bits each), `hsync`, `vsync`
   and `vde`.
   - It TMDS-encodes each channel (8b/10b with DC balance; control symbols during blanking).
   - It serialises 10:1 with OSERDES at 5x the pixel clock, double data rate, so 126 MHz DDR
     gives 252 Mb/s per lane.
   - It drives the 4 differential pairs.
   - We do not write HDMI ourselves. To rebuild it, add the IP, connect the ports above, and
     constrain the pairs.

## 7. The renderer (`bowling_renderer.sv`)

**Camera.** A pinhole camera at `(0, cam_y, cam_h)` looks down the lane, with focal length
F = 1024 px and horizon row HZ. The game sets `cam_y`/`cam_h` per stage: setup, follow the
ball, pin close-up, replay.

**Per-row work (floor and back wall).** During each scanline, a small state machine prepares
the next row:
- `rs` 0..6, one `seq_div` and one 25x18 multiply per step;
- the row's depth `D = F*h / (row - HZ)`;
- whether it is floor, pit or back wall;
- world Y and the board step dU.

On the floor, a point at depth D appears on row `HZ + F*h/D`, so each row has a single
depth. This is what makes the lane cheap.

**Per pixel.** An accumulator U (lane boards, Q16) steps by dU each pixel. From U the pixel
knows:
- whether it is on the board, gutter, cap or a neighbouring lane (lanes repeat every
  64 boards);
- the wood texture address (64 x 256 texels, 4 bits, block RAM), which is
  perspective-correct automatically.

Rows past the pin deck are the pit. The back wall ("masking unit") is a vertical plane at
`BACK_Y`, with coloured panels per lane. In rev21 the upper wall has a ceiling light strip
and a score monitor above every lane.

**Fog.** Each row has a 2-bit fog level. Far colours blend up to 3/8 toward a haze colour,
and far rows drop the texture to avoid aliasing.

**Objects.** During vertical blanking the 60 Hz physics snapshot is projected once per
frame with the shared divider:
- 10 pins become `pin_unit`s, each an affine "lathe profile" test that handles standing,
  tilted and lying pins;
- the ball and its highlight become `ell_unit` ellipses;
- Chaos walls become screen rectangles;
- the power-up pickup becomes a spinning coin (an ellipse whose width follows |cos|).

Each object gets a depth key. A rank sort orders them nearest-first, and per pixel the
nearest covering object wins.

**Bowler.** A translucent humanoid seen from behind: 8 poses of 128x64, 4 bits per texel,
in block RAM (`assets/bowler_sprite.mem`). It is texture-mapped onto a perspective billboard
at the bowler's position and drawn last as a see-through ghost.

**Aim guide.** A dashed yellow ray from the bowler at angle `aim`. On Bank Shot it is 45 ft
long and folds off the guardrails; the part after a bounce is cyan.

**Compositing order.** Scene, then objects, then bowler, then HUD. The HUD's `hud_mode`
means 0 = none, 1 = opaque, 2 = dim the scene, 3 = translucent.

## 8. The HUD (`bowling_hud.sv`)

Four layers are tested per pixel:

1. **Small text grid** (8x16-pixel cells): footer help line, Chaos panel, menu descriptions.
2. **Big text grid** (2x, 16x32 cells): mode names, START LEVEL row, settings rows, popup.
3. **Title layer** (4x): "STRIKE URBANA", "SETTINGS", "LEVEL CLEAR", with a ribbon behind it.
4. **Icons** (16x16, 4-bit, own palette): hearts, power-ups, full/empty stars.

Memories:
- `glyph.mem`: the font.
- `hud_text.mem`: 64 lines x 64 characters of pre-written text; the logic only picks a line
  and column.
- `hud_icons.mem`.
- `hud_thumb.mem` + `hud_thumb_pal.mem`: four 96x72 mode-card pictures, 4-bit with a palette.

The ten-frame scoreboard is drawn from the game's `marks` and `tot_bcd` arrays. All text is
generated by `assets/make_hud_assets.py`: change the text there and rerun it. Never edit the
`.mem` file by hand.

## 9. Input

**`nunchuk_reader`: the I2C master.** Rough timing:
- `QUARTER_CYCLES = 63`, so 25.2 MHz / (4*63) is about 100 kHz SCL.
- About 200 Hz polling.

Init sequence (WiiBrew "unencrypted" method):
1. Write `0xF0 = 0x55`.
2. Write `0xFB = 0x00` to device `0x52` (`0xA4` write / `0xA5` read).
3. Then repeat: write `0x00`, wait, read 6 bytes.

Decoding the 6 bytes:
- joystick X/Y (8 bits each);
- accelerometer X/Y/Z (10 bits: 8 high bits plus 2 low bits packed in byte 5);
- C and Z buttons (active low in byte 5).

Error handling: bad or stale reports count as errors, and `valid` drops after 3 bad reports.
Buttons must be seen in `BUTTON_REPORTS = 3` reports in a row.

**`nunchuk_swing`: swing detector.** It works whichever way the Nunchuk is held.
- `|a| = sqrt(ax^2 + ay^2 + az^2)` around the 512 zero point; 1 g is about 207 counts.
- At the bottom of a pendulum swing the arm reads g + v^2/r. The peak excess of |a| over 1 g
  measures hand speed squared.
- Ball speed is `isqrt(excess)` mapped to 12..22 mph.
- Spin is the wrist roll, `atan2(ax, az)` via CORDIC, averaged over the last 8 loaded
  samples. It is compared with the roll at the start of the forward swing (the "doorknob"
  twist).
- Letting go of Z late adds a small pull (at most `PULL_MAX = 3` aim steps).
- Letting go of Z without a forward swing cancels the throw; letting go mid-backswing drops
  the ball.
- Each sample runs a short sequential datapath of about 60 clocks: one multiplier,
  bit-serial square root and CORDIC.
- `models/swing_model.py` is the reference; `sim/swing_replay_tb.sv` replays real logged
  swings and must match it bit for bit.

**Buttons.** With no Nunchuk, BTN0 is a straight throw and BTN1 a hook (17 mph).

## 10. The game controller (`bowling_game.sv`)

**Stages** (4 bits, shared with the HUD):

| Code | Stage | Meaning |
|---|---|---|
| 0 | MENU | Choose the mode |
| 1 | SETUP | Aim and swing |
| 2 | ROLL | Ball rolling |
| 3 | RESULT | Result banner |
| 4 | REPLAY | Strike replay |
| 5 | DROP | Ball dropped |
| 6 | SWEEP | Clear pins |
| 7 | OVER | Game over |
| 8 | THINK | CPU planning |
| 9 | LINTRO | Chaos level card |
| 10 | LEND | Chaos level end |
| 11 | SETTINGS | Settings screen |

**Controls.**
- Stick moves the bowler.
- Hold C + stick to turn the aim (1 step every 4 frames, -40..40; 1 step is
  0.12 degrees).
- Stick up shows the pins.
- Hold Z, swing, let go of Z to throw.
- Z (or C) jumps on jump levels.
- Z confirms.
- A quick C tap (pressed and released in under half a second without steering) opens the
  EXIT GAME popup, where the stick picks YES/NO and Z confirms. At the main menu, a C tap
  opens Settings.
- The aim resets to straight after every shot.

**Scoring.** Standard ten-frame scoring in hardware: strikes, spares, the 10th-frame bonus
balls. Results are stored as `marks` and as BCD running totals for the HUD.

**Camera.** The game sets camera targets per stage and eases toward them. Impacts add a
small vertical shake.

**Replay.** Physics is deterministic, so a strike replays by re-running the same throw
parameters and seed with a slow-motion camera.

**CPU opponent (THINK).** It first plans a line toward the pocket or the remaining pins.
Hard mode then dry-runs **33 candidate throws x 2 random seeds** in the real physics engine
(headless, while the screen shows "thinking"). It keeps the throw with the best worst case,
then the best total. Easy and Medium add more aiming noise. LMS-style adjustment learns the
lane after the first ball. Simulated averages: Easy ~100, Medium ~145, Hard ~180.

**Chaos mode.** Six levels, each a record (`chaos_lvl_t` in `bowling_pkg.sv`): goal type and
amount, shots, up to 2 hazard zones, wind, jump, iron pins, narrow lane, 2 walls, ramp, and
a pickup (kind and place).

| # | Level | What it adds |
|---|---|---|
| 1 | First Roll | Plain lane, 15 points in 3 shots |
| 2 | Ice Rink | Ice speeds the ball up and delays the hook |
| 3 | Hop Over | Tall wall; jump from the orange pad (super jump) |
| 4 | Iron Pins | Pins only fall to the heavy ball, which appears at a random spot each shot |
| 5 | Bank Shot | One tall wall; the rails pickup makes the rails bouncy; ricochet off the left rail |
| 6 | Twin Pins | Clear 2 of 4 splits; the 12 in giant ball helps |

Other Chaos rules: 3 lives, 1 to 3 stars per clear depending on shots left, and the best
stars per level are kept and shown on the menu.

**Settings.** Brightness (4 levels), volume (0..7), music on/off, sound effects on/off.
These are plain registers sent to the top level and the audio block.

## 11. Physics (`bowling_physics.sv`) and the golden model

**Units** (all in `bowling_pkg.sv`, which is the single source of truth):
- positions in Q16 inches (x = 0 at the centre board, y = 0 at the foul line);
- velocities in Q16 inches per substep (240 Hz);
- collision geometry in Q10 inches;
- unit vectors in Q14.
- The head pin is at 60 ft (`PIN_Y0 = 720 in`) with true 12 in pin spacing. The ball
  diameter is 8.5 in.

**Ball model.** The oil pattern goes to 40 ft:
- on oil the ball skids with a tiny hook (`HOOK_OIL`);
- after a 5 ft transition, the dry lane gives a strong hook (`HOOK_DRY`) while spin decays;
- the ball has drag, gutters and the pit.

Chaos hazard zones override the oil pattern per 16 in band (ice, sand, slick, pad).

**Pins.** States are STANDING, WOBBLE, TOPPLING, DOWN and OFF.
- A falling pin is a capsule along its fall direction, so lying pins sweep their neighbours
  (messenger pins).
- Ball-pin and pin-pin collisions are impulse collisions with mass ratio and restitution.
- Side kickback walls bounce at 0.7.
- Fall and wobble thresholds have random jitter from an LFSR.

**Hardware style.**
- One shared signed 25x18 multiplier (one DSP48), bit-serial square root and divide.
- A substep is a few thousand clocks, so 4 substeps fit in vertical blanking.
- The game can also step physics headlessly for the CPU.

**Golden model.** `models/physics_model.py` is the bit-exact twin.
- It parses every `localparam int NAME = value;` from `bowling_pkg.sv` with a regex, so
  the constants cannot disagree. Keep each such line on one line.
- It uses the same operations in the same order, with the same widths, truncating division
  (`tdiv`), integer `isqrt`, the same LFSR and saturation.
- `physics_vectors.py` writes test throws; `sim/physics_*` testbenches run the RTL and
  compare every substep's state.
- `physics_stats.py` and `bowling_reference.py` give statistics (strike rate per speed and
  line) and a reference scorer.
- Chaos features (walls, pickups) are not in the Python model; they are checked with
  `sim/chaos_probe_tb.sv`, which sweeps throws on the RTL.

## 12. Audio (`dynamic_audio.sv` and children)

**Sample rate.** 12 kHz mono: one sample every 2100 clocks at 25.2 MHz.

**Effects (`rice_audio`).** Three voices (rolling, pin hit, result cue) from a Rice-coded
ROM, about 18 KB for all effects.
- The rolling voice's playback rate follows ball speed.
- Hits are scaled by impact strength, with a short cooldown.

**Music.**
- `fm_music`: a 2-operator FM synth playing an original melody from a sine table and a note
  table.
- `adpcm_music`: a recorded song in 4-bit IMA-ADPCM, about 137 KB in block RAM (34 BRAM
  tiles). Built with `MUSIC_TRACK=1`.

**Mixer.**
1. Sum the effects (if enabled) and the music (if enabled).
2. Halve the music while hits or cues play (ducking).
3. Add a 170 ms feedback echo: a 2048-sample block RAM loop, fed back at 1/4, rounded
   toward zero so it dies to true silence.
4. Apply the volume gain (0..8 eighths).
5. Saturate to 8 bits and output as **PWM**: an 8-bit carrier at 25.2 MHz/256, about
   98 kHz, filtered by the board.

## 13. Assets (generated by scripts, never hand-edited)

| Script | Produces |
|---|---|
| `make_wood_texture.py` | `wood_texture.mem` (64x256 grain, 4-bit) |
| `make_bowler_sprite.py` | `bowler_sprite.mem` (8 poses of 128x64, 4-bit) |
| `make_hud_assets.py` | `glyph.mem`, `hud_text.mem`, `hud_icons.mem` |
| `make_mode_cards.py` | `hud_thumb.mem` + palette (from rendered frames) |
| `make_rev13_audio.py`, `make_rev14_audio.py`, `pack_audio.py`, `pack_bowling_music.py` | effect ROMs, ADPCM song, FM tables |

The build script re-runs the generators, so the `.mem` files always match the scripts.

## 14. Build

`build_rev21.ps1` runs Vivado 2022.2 in batch mode with `build_rev21.tcl`:
1. Create a throwaway project in `build/rev21/`.
2. Import the two IPs (`clk_wiz_0`, `hdmi_tx_0`).
3. Read the RTL (excluding the four unused files) and the constraints.
4. `synth_design -directive AreaOptimized_high -generic MUSIC_TRACK=1`.
5. `opt_design -directive ExploreArea`, `place_design`, `route_design`.
6. Write timing, utilization and CDC reports.
7. **Refuse to write the bitstream if setup or hold slack is negative.**

The original `.xpr` and block design are never touched.

**Rev21 resource use (from rev19/20):**

| Resource | Used |
|---|---|
| LUTs | about 24.4K of 32.6K (75%) |
| Block RAM | 57.5 of 75 tiles (34 are the recorded song) |
| DSP | 88 of 120 |
| Timing | met at 25.2 MHz with about 0.6 to 2 ns slack |

## 15. Verification

Run tests with `sim/run_xsim.ps1 -Top <tb> -Sources ...`, or all of them with
`sim/run_regressions.ps1`.

| Testbench | Checks |
|---|---|
| `physics_*_tb` | RTL physics equals the Python model, substep by substep |
| `swing_replay_tb` | swing detector equals `swing_model.py` on logged swings |
| `game_flow_tb` | menu to full game with the button fallback |
| `cpu_think_tb`, `cpu_racks_tb` | CPU search picks and converts spare racks |
| `chaos_flow_tb` | scripted player through all 6 Chaos levels |
| `chaos_probe_tb` | sweeps throws per level and counts how many reach the goal (difficulty) |
| `aim_hold_tb` | C + stick still aims long into a turn |
| `audio_mute_tb`, `dynamic_audio_tb`, `dynamic_audio_track_tb` | audio mixing, saturation, true silence with music off |
| `renderer_frame_tb` | renders whole frames to `.ppm` images to check the picture |

## 16. Rebuilding it from nothing: suggested order

1. **Video skeleton.** Clocking Wizard (25.2 + 126 MHz), `vga_controller`, `hdmi_tx_0`.
   Draw a colour gradient from `drawX`/`drawY` and confirm HDMI works.
2. **Package of constants** (`bowling_pkg.sv`) with the units in section 11.
3. **Physics in Python first** (`physics_model.py`): ball only, then pins, then collisions.
   Then write `bowling_physics.sv` to match it bit for bit, and a testbench that compares
   them. This is the longest step.
4. **Renderer floor.** The per-row depth state machine and the per-pixel U accumulator; get
   the lane, gutters and neighbouring lanes. Then the back wall, wood texture and fog.
5. **Renderer objects.** Projection in vertical blanking, `ell_unit` for the ball,
   `pin_unit` for pins, the depth rank. Then the bowler sprite.
6. **Game FSM** with the button fallback: SETUP, ROLL, RESULT, SWEEP, then ten-frame
   scoring.
7. **HUD:** fonts and text ROM, scoreboard, menus. Composite it in the renderer with
   matching latency.
8. **Nunchuk:** the I2C reader first (check the joystick values in simulation or on a debug display), then the
   swing detector with a Python model and logged swings.
9. **Audio:** PWM output, then the effects ROM, FM music, mixer, echo.
10. **CPU opponent:** dry runs through the physics engine during THINK.
11. **Chaos levels:** hazard zones, walls, jump, pickups in physics and renderer, then the
    level table, stars, settings and the exit popup.
12. **Probe and tune** each level with `chaos_probe_tb` until the difficulty curve is right.

## 17. Things that are easy to get wrong

- **Latency matching.** Every layer (scene, HUD, sync) must line up to the same clock.
  Here, the scene is 5 clocks, the HUD 4 clocks plus 1 in the compositor, and the sync
  pipe 5.
- **Physics must finish in vertical blanking**, or the picture tears. Count clocks per
  substep.
- **Bit-exactness:** Python `//` floors but hardware division truncates; use a truncating
  divide (`tdiv`) in the model.
- **Signed shifts:** `>>>` on negative numbers rounds toward minus infinity. This caused the
  music-off buzz.
- **Saturating counters:** a counter that stops at 255 must not gate anything periodic.
  This caused the "C + stick stops working" bug.
- **Timing:** the renderer's per-pixel path is the critical path at 25.2 MHz. Keep
  per-pixel logic to compares and small adds, and move divides and multiplies into
  per-row or per-frame work.
