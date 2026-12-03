# Strike-Urbana v2 — Wii Sports Bowling on the Urbana Board
### Implementation spec for the coding agent

**Course:** ECE 385, UIUC, Fall 2026 · **Team:** aryan15, enricop2
**Target:** RealDigital Urbana, Spartan-7 `xc7s50csga324-1`, Vivado 2022.2, SystemVerilog + MicroBlaze/C over AXI4-Lite, HDMI out, PWM audio
**Controller:** Wii Nunchuk (3-axis accelerometer, 2-axis joystick, C and Z buttons) over a custom I²C master. **There is no gyroscope, no IR pointer and no Wii Remote.**
**Demo deadline:** week of Dec 7–11, 2026

---

## 0. How to use this document

1. **Look at the existing project before you change anything.** The current build is a working prototype. Audio, HDMI, the MicroBlaze/AXI link and the scoreboard text work. Do not rewrite subsystems that work. Before writing code, read every `.sv`, `.c`, `.h`, the block design and the XDC, then write `docs/AUDIT.md`. For each module, record its role, its ports, which spec section below replaces or extends it, and keep / modify / replace.
2. Work through the milestones in §12 in order. Each one ends with a board-verified, committed build. **Never leave `main` in a state that doesn't make a bitstream.**
3. Where this spec gives numbers (dimensions, constants, thresholds), treat them as starting values. Put them in `bowling_pkg.sv` / `tuning.h` and tune them on hardware.
4. Do not change pin assignments that already work in the XDC. Add new pins (I²C SDA/SCL) on a PMOD or Arduino header, take the pin name from the Urbana master XDC, and record it in `docs/PINOUT.md`.
5. **IP rule:** reproduce the *gameplay feel* of Wii Sports Bowling. Do **not** copy Nintendo art, Mii characters, logos, fonts, music or sound samples. Every sprite, texture and sound must be original or properly licensed, with sources credited per the course attribution policy.

---

## 1. Problems in the current build (what this spec fixes)

| # | Symptom | Root cause (likely, confirm in audit) | Fix section |
|---|---|---|---|
| P1 | Graphics are flat 2-D top-down sprites | Fixed-size sprites, no camera, no perspective | §6 |
| P2 | A strike on every hit | Pins packed too close together; hitting any pin clears the rack; no pin-to-pin physics | §5 |
| P3 | Spin does nothing | No spin state, no lane friction model, no hook | §4.4, §5.3 |
| P4 | Swing and release detection unreliable | Threshold on raw acceleration; no calibration, filtering or Z-gated state machine; the Nunchuk saturates near ±2 g | §4 |
| P5 | Player-vs-CPU removed; only PvP | Mode menu / CPU code dropped | §7, §8 |
| P6 | No difficulty levels | — | §7 (Easy / Medium / Hard) |
| ✓ | Audio works well | — | **Keep.** Only add new event hooks (§9) |

---

## 2. What "feels like Wii Bowling" means (target behavior)

Reproduce this behavior loop:

1. **Setup (before the throw):** the camera sits behind the bowler, looking down the lane. The player **moves the bowler left or right** along the foul line, then **rotates the aim angle** (an arrow on the lane). Wii: D-pad, and B + D-pad to turn. **Ours:** joystick X moves the bowler; **C held + joystick X** rotates the aim arrow. Joystick Y (or C+Z) toggles a top-down "pin view" camera.
2. **Grip:** press and **hold Z** (the Wii B button). The bowler raises the ball.
3. **Swing:** physical backswing, then forward swing with the arm. An on-screen arm or ball follows the swing in real time.
4. **Release:** **let go of Z** during the forward swing. Release timing sets launch speed and loft. Releasing too early or late gives a weak or awkward throw. Releasing while backswinging drops the ball behind the bowler, as a soft comedic failure: no score, and the player re-throws. (Wii has the "ball flies backward" gag; a simpler version is fine.)
5. **Twist:** the wrist rotation at release sets the spin. Rolling the hand like turning a doorknob makes the ball hook. **Ours:** roll angle from the gravity vector during the forward swing (§4.4).
6. **Roll:** the camera follows the ball. The ball skids, then hooks once it leaves the oiled zone, then hits the pins.
7. **Pin action:** pins scatter, hit each other, wobble, and sometimes stay standing. The camera holds on the pin deck. Show the result: STRIKE / SPARE / pin count / split / GUTTER.
8. **Sweep:** after ball 1, the sweep bar clears fallen pins and standing pins stay in place. Show the frame and score with a ten-frame scoreboard (strikes, spares, 10th-frame bonus balls, max 300).

Success criterion: someone who has played Wii Bowling can pick up the Nunchuk and bowl a game with no explanation beyond "hold Z, swing, let go, twist to curve."

---

## 3. System architecture

```
 Nunchuk ──I²C──► nunchuk_i2c.sv ──► nunchuk_decode.sv ──► motion_frontend.sv ─┐
                                                       (calib, filter, gravity)  │
                     keyboard/buttons (fallback) ──► input_adapter.sv ◄─────────┘
                                                            │  (unified control bus)
                                                            ▼
                                                   swing_fsm.sv  ──► throw_params {speed, angle, x0, spin, loft, quality}
                                                            │
     MicroBlaze/C  ◄──AXI4-Lite──► bowling_axi.sv ◄──────────┤
     • ten-frame scoring                                     ▼
     • menus, modes, players                         physics_engine.sv  (ball + 10 pins, fixed point, 2-D + tilt state)
     • CPU AI (all levels)                                   │
     • CPU throw → injects throw_params                      ├──► game_events (hit, pin_pin, gutter, strike…) ──► audio (existing)
                                                             ▼
                                                  camera.sv ──► renderer_3d.sv (pseudo-3D, line buffer) ──► existing HDMI path
```

Design rules:
- **Physics, rendering, swing detection, I²C and audio run in hardware (SV).** MicroBlaze runs the game rules, menus, scoring and **AI decision-making**. AI may call a **hardware physics "dry-run"** (§7.3) or a C copy of the same physics.
- **Physics tick:** fixed **240 Hz** (4 substeps per 60 Hz video frame), enabled by a clock-enable. **The renderer reads a snapshot latched at vblank.** No state may change mid-frame.
- All game logic is on one clock domain, `pix_clk` (≈25 MHz), or one clean system clock. Every AXI crossing uses a handshake and a sequence ID (keep the existing working AXI pattern).
- **One shared `bowling_pkg.sv`** holds the geometry, fixed-point formats, pin positions and tuning constants. The renderer, physics and AI all import it, so nothing can disagree about where pin 7 is.
- Synchronous active-high `rst` inside new logic. A game restart is separate from hardware reset.

---

## 4. Controller: Nunchuk input, swing and release detection (fixes P4, P3)

### 4.1 I²C driver (`nunchuk_i2c.sv`)
- 7-bit address **0x52**, 100 kHz to start (400 kHz once stable). Open-drain: drive `0` or `Z`, never drive `1`. Use **external 2.2–4.7 kΩ pull-ups to 3.3 V**. Do not rely on the FPGA's weak internal pull-ups alone. A 2-FF synchronizer on SDA/SCL input.
- **Init (unencrypted mode, works on clones too):** write `0xF0 ← 0x55`, wait ≥1 ms, write `0xFB ← 0x00`.
- **Poll loop at 200 Hz:** write register pointer `0x00`; wait ≥200 µs; read 6 bytes.
- Decode (`nunchuk_decode.sv`):
  - `jx = b0`, `jy = b1` (8-bit, centre ≈128)
  - `ax = {b2, b5[3:2]}`, `ay = {b3, b5[5:4]}`, `az = {b4, b5[7:6]}` (10-bit, ≈512 = 0 g, ≈±200 counts per g; calibrate, don't hard-code)
  - `z_btn = ~b5[0]`, `c_btn = ~b5[1]` (active low on the wire)
- Robustness: a NACK or `0xFF ×6` frame triggers re-init. Add a `link_ok` status bit to the AXI registers, and show "CONNECT NUNCHUK" on screen if the link drops. Keep the button/keyboard fallback working for debugging.
- **Simulate first:** write an XSim testbench with a behavioral I²C slave model returning scripted 6-byte frames. Verify on the board with an ILA before connecting it to gameplay.

### 4.2 Motion front-end (`motion_frontend.sv`)
- **Calibration:** at power-up and from the menu ("hold still"), average 64 samples at rest. Store the zero offsets and the **1 g vector magnitude**. Also run continuous slow re-centering of the joystick deadzone.
- **Filtering:** a 1st-order IIR low-pass, α≈1/4 (shift-based), for the "fast" signal. A second IIR, α≈1/32, tracks the **gravity estimate `g_est`** while the device is near 1 g (|a| within ±15 %). Linear acceleration `a_lin = a_fast − g_est` (held at the pre-grip gravity during the swing).
- **Saturation:** the Nunchuk clips near ±2 g and a real swing exceeds that. **Never estimate speed from the peak alone.** Use (a) the time-integral of forward acceleration over the forward-swing window, (b) the swing duration, and (c) saturated-sample count as a bonus term. See §4.3.
- Outputs per 200 Hz sample: `a_fwd`, `a_up`, `a_side` (projected using the grip-time orientation), `|a|`, `roll_angle`, `pitch_angle`, `sat_flag`.

**Orientation convention (document it in the in-game help):** hold the Nunchuk like a bowling ball, cable toward the wrist, joystick facing up, arm hanging down. Determine the axis mapping on hardware once and put it in `bowling_pkg.sv`. Don't guess it.

### 4.3 Swing state machine (`swing_fsm.sv`)

```
 IDLE ──Z pressed & joystick neutral──► GRIP (capture g_ref, orientation; ball raised on screen)
 GRIP ──|a_lin| > T_move for ≥ 3 samples, direction = back──► BACKSWING
 GRIP ──Z released w/o motion──► IDLE                      (cancel, no throw)
 BACKSWING ──a_fwd changes sign & stays > T_fwd ≥ 3 samples──► FORWARD   (record t_bottom)
 FORWARD ──Z released──► RELEASE (latch params) ──► THROWN
 BACKSWING ──Z released──► DROP  (ball drops behind bowler, re-throw, no pinfall)
 any ──timeout 3 s in GRIP/BACKSWING──► IDLE
```

- Hysteresis on every threshold. Require N consecutive samples to change state. Debounce Z (≥10 ms).
- **Speed:** `v = k1·∫a_fwd dt (FORWARD window) + k2·sat_count − k3·|timing_error|`, clamped to `[V_MIN, V_MAX]`. Map to ball speed **≈ 12–22 mph on screen** (Wii-like range; ~17 mph is a good throw).
- **Release timing:** the ideal release is near the bottom of the arc / start of the up-swing (an `a_up` sign change). Early release gives a lower speed and lofted ball; late release gives a lower speed and slight pull to the side. This is Wii-like and easy to learn.
- **Direction error:** `a_side` integrated over FORWARD adds a small launch-angle offset (±3°). A wild sideways swing should miss. Scale by difficulty-of-control setting if you want a beginner mode.
- Also provide a **button-only path** (keyboard / board buttons → a power meter on screen) through the same `input_adapter` bus, for debugging and as a fallback demo.
- **Swing visualization:** a live "swing meter" HUD (like the PWR bar in the current build) driven by the filtered signals, plus the bowler arm/ball sprite posed from `pitch_angle`. Players need this feedback, and it makes tuning the thresholds far easier.

### 4.4 Spin from a 3-axis accelerometer (no gyro)
With no gyro, spin comes from **how the wrist rolled during the forward swing**, read from the gravity direction:
- At GRIP, record `roll_0 = atan2(g_side, g_up)` (use a 256-entry atan LUT/CORDIC; 8-bit angle is plenty).
- During FORWARD, track `roll(t)` from the slow-filtered vector. Weight samples where `|a|` is close to 1 g more heavily, because gravity is more trustworthy there. At release, `Δroll = roll_release − roll_0`.
- **Spin = clamp(k_spin · Δroll, −S_MAX, +S_MAX)**, with a deadzone of about ±10° so a straight throw stays straight. Sign: turning the hand counter-clockwise (right-hander, "doorknob") gives a left hook, as in Wii.
- Secondary cue: the sideways linear acceleration at release (`a_side` in the last 30 ms) adds a small amount to spin. Its weight is a tunable.
- Show the spin on the HUD at release (arrow curving left/right). This addresses the "NO HOOK / LEFT HOOK / RIGHT HOOK" list in the current UI.
- **Fallback:** C held + joystick X *during the grip* biases spin, for players who can't twist reliably. Document it as an accessibility option. It must not replace the twist.

**Testbench requirement:** record real Nunchuk traces (a straight throw, a hook, a weak throw, a backswing release and a cancel). Do this with an ILA or a UART dump of the 200 Hz samples through MicroBlaze. Save them as `.mem` files and replay them in XSim against `swing_fsm.sv`. Every threshold change must still pass all recorded traces.

---

## 5. Physics engine (fixes P2, P3) — `physics_engine.sv`

### 5.1 Real geometry (put in `bowling_pkg.sv`)
Use **world units of 1/16 inch** (signed Q-format, e.g. 20-bit integer + 8 fractional) so pins and ball are true to scale.

| Item | Real value |
|---|---|
| Foul line → head pin centre | 60 ft (720 in) |
| Lane width | 41.5 in (39 boards, ~1.064 in each) |
| Gutters | ~9.25 in each side |
| Pin spacing | **12 in centre-to-centre**, equilateral triangle; row spacing = 12·sin60° ≈ 10.39 in |
| Pin max diameter / base / height | 4.766 in / ~2.03 in / 15 in |
| Ball diameter / mass | 8.5 in / ~6.4 kg (14 lb); pin mass ~1.5 kg |
| Pin deck behind pin 7–10 row | ~ 2 ft, then pit |

Pin centres (x across the lane, 0 = centre board; y down-lane from the head pin):
`1:(0,0) 2:(−6,10.39) 3:(6,10.39) 4:(−12,20.78) 5:(0,20.78) 6:(12,20.78) 7:(−18,31.18) 8:(−6,31.18) 9:(6,31.18) 10:(18,31.18)` (inches).

With true spacing, a ball (8.5 in) **cannot** touch every pin directly. The current "every hit is a strike" bug disappears once the geometry is right and pins knock each other down.

### 5.2 State
- Ball: `pos(x,y)`, `vel(vx,vy)`, `spin ω` (signed, side-rotation proxy), `phase ∈ {SKID, HOOK, ROLL}`, `in_gutter`, `in_pit`.
- Each pin i (10): `pos`, `vel`, `state ∈ {STANDING, WOBBLE, TOPPLING, DOWN, OFF_DECK}`, `tilt` (0…90°), `tilt_rate`, `fall_dir` (8-bit angle), `wobble_timer`.
- Top-down 2-D circles are enough for collisions. The **tilt** state gives the 3-D look of falling. A pin's collision radius depends on its state: a standing pin is a circle of r≈2.4 in at belly height. A toppled pin is a **capsule** of length 15 in along `fall_dir`, so lying pins sweep and take out neighbours (messenger pins, the "domino" effect).

### 5.3 Ball model and spin/hook
- **Oil pattern:** the lane friction μ(y) is low (≈0.04) for the first ~38–40 ft, then rises (≈0.20) on the backend (a LUT indexed by y). Expose three patterns (Easy "house", Medium, Hard "sport" with a narrower dry boundary) as a difficulty and venue option.
- Per substep:
  - Lateral (hook) acceleration: `ax_hook = μ(y) · g · f(ω, v)`, where `f` grows with spin and falls as the ball speeds up. In the oil, the ball **skids** nearly straight. Past the breakpoint it **hooks**. The hook decays as spin converts into forward roll (`ω ← ω·(1−k_roll·μ)`), and the ball enters ROLL.
  - Along-lane deceleration: small, `μ(y)·g·c`. The ball should lose about 10–15 % of its speed over 60 ft.
  - Tune so that a max-spin throw from board ~10 hooks about **8–12 boards**. That is a realistic Wii-like curve and lets a hooked ball hit the 1–3 pocket.
- **Gutter:** when the ball centre crosses the lane edge, it drops into the gutter. Its x is locked, it continues down-lane and it cannot hit pins. A pin may still fall from a pin that slides in from the deck (rare).
- **Pit:** when y passes the pin deck, the ball is removed.

### 5.4 Collisions
Check every pair each substep: ball–pin (10), pin–pin (45), pin–kickback/side wall (10). That is 65 small checks; do them **sequentially** with one shared multiplier set. At 240 Hz × 65 pairs, the FPGA has thousands of clock cycles per pair, so a sequential state machine sharing **one or two DSP48 multipliers** is fine and keeps area small.
- Circle–circle (or circle–capsule, approximated as the closest point on a segment) test with squared distances. No square root is needed except for normalization. Use a small reciprocal-sqrt LUT, or CORDIC.
- **Response:** a 2-D impulse with mass ratio (ball ≈ 4.3× pin), restitution e≈0.6 for ball→pin and e≈0.5 for pin→pin, plus a positional push-apart to prevent overlap.
- **Fall decision (makes it not-always-a-strike):** a standing pin becomes TOPPLING if the impulse it received exceeds `J_fall`. Its fall direction is the impulse direction plus a small pseudo-random jitter (LFSR, ±10°). If the impulse is below `J_fall` but above `J_wobble`, it **wobbles** for 0.5–1.5 s and has a small, impulse-scaled chance of falling at the end. This creates the dramatic "pin wobbling, then falls/stays" moments from Wii.
- Toppling pins rotate at an accelerating `tilt_rate`. Each pin keeps sliding with friction. Pins with `y` past the deck become OFF_DECK. Walls (the kickbacks) reflect pins with e≈0.4. This makes wall-bounce pins come back and knock down the 7 or 10 pin, as in Wii.
- **Settle:** the throw ends when all speeds stay below ε for 0.75 s, or after 6 s maximum. Then commit the `standing_mask[9:0]`. Pins counted as down are `TOPPLING | DOWN | OFF_DECK`.
- **Determinism:** the physics must be bit-exact and deterministic given (throw_params, LFSR seed). The AI and the testbenches depend on this.

### 5.5 Expected outcome statistics (acceptance test)
Write a C (or Python) **golden model** with exactly the same fixed-point math. Run it over a sweep of throws and check the distribution against reality:
- A straight ball hitting the head pin full-on: **should usually leave pins** (a split or 4–6 pins standing), not a strike.
- A pocket hit (1–3 for a right-hander) with hook at ~17 mph: **strike ≥ 60–75 %**, with sometimes a 10-pin or 4-pin left.
- Light pocket hit: the 10-pin is often left. Brooklyn (1–2): mixed results.
- A ball through the 7–10 gap: possible near-miss.
- Gutter: 0.
Then cross-check the RTL against the golden model in XSim on ≥200 randomized throws: **identical final masks**.

---

## 6. Graphics: pseudo-3D Wii-style renderer (fixes P1)

The Spartan-7 has no GPU, and there isn't enough BRAM for a 640×480 true-colour framebuffer (the xc7s50 has ~2.7 Mb of BRAM). So build a **racing-the-beam, line-buffered pseudo-3D renderer**, the way SNES Mode-7 and old racing games did it.

### 6.1 Camera and projection
- **Behind-ball camera** (eye height ~5 ft, behind the foul line, pitched down a few degrees), like the Wii default view. During the roll, the camera **dollies down-lane** after the ball and stops ~10 ft before the pins. Then it holds on the pin deck. Optional: a top-down "pin view" (set by joystick Y during setup), and a slow-motion replay of strikes if time allows.
- Projection for the ground plane: for each screen row `sy`, a precomputed (or per-frame from camera z, through a small divider) **`depth[sy]`** and **`scale[sy] = f/depth`**. Store it in a 480-entry line LUT that is recomputed during vblank when the camera moves.
- Lane texture lookup per pixel: `world_x = (sx − cx) · depth[sy] / f`, `world_y = cam_y + depth[sy]`, then sample the **lane texture** (wood boards, arrows, dots, foul line, oil sheen gradient) and the gutters. This gives correct perspective with converging boards.
- Objects (ball, pins, bowler, sweep bar) are **scaled billboard sprites**: project the base point to `(sx, sy)` and scale. Draw the sprite with a per-sprite integer step of `1/scale` (precomputed, Q8.8) through **a nearest-neighbour scaler**. Sort by depth (back to front), at most ~13 objects.

### 6.2 Pipeline
- Two line buffers (640×12-bit each): render line N+1 while line N scans out. A budget of ~800 pixel clocks per line is enough to (a) fill the lane background for 640 px and then (b) overlay a handful of sprite spans, so it needs **≥2 pixels per clock or a 2× render clock**. Recommend a **50 MHz render clock** (2× pix clock, from the existing MMCM) with a dual-port BRAM line buffer.
- A per-line **span list**: at the start of each line, the object list (≤16 entries, depth-sorted) is scanned to build spans. Pins that are toppling select a rotated/tilted frame (below).
- Palette: 8-bit indexed sprites with transparency index 0, and a 256×12-bit (or 24-bit) palette. Use **2–3 shading palettes** (lit / shadow / far fog) chosen by depth for an atmospheric look.

### 6.3 Assets (original, BRAM budget ≈ 1.5 Mb)
- **Pin:** 32×64 base sprite, **16 rotation/tilt frames** (standing → lying in 8 directions merged by mirroring), plus 3 wobble frames. Draw these from a simple 3-D model, generated offline with a Python script that rasterizes a lathed pin profile. Commit the script, not just the `.coe`.
- **Ball:** 32×32 with **8 rotation frames**, so the ball visibly rolls and the finger holes rotate. The frame advances with the distance travelled, and spin tilts the rotation axis. Several colour palettes for player 1, player 2 and the CPUs.
- **Lane texture:** a 64-board-wide × 256-row tileable wood texture, plus overlays for arrows/dots/foul line. Pin deck and pit back wall. Masking unit (the "LANE 01" panel), sweep bar, side walls / adjacent lanes in the distance.
- **Bowler:** an original simple character (not a Mii) with ~6 poses, posed from the swing FSM: stance, raise, backswing, forward, release, follow-through.
- **Shadows:** a dark ellipse under the ball and under each pin, scaled by depth. Cheap and adds a lot of depth.
- **Effects:** a pin-scatter flash, a "STRIKE!" / "SPARE!" banner that zooms in, simple confetti particles (≤32 particles, from an LFSR) on strikes and turkeys.

### 6.4 HUD and screens
- Keep the current HUD layout from the screenshot (it's good): title bar, **pin deck mini-map**, FRAME/BALL, player rows, PWR meter, hook indicator, and step bar POSITION → ANGLE → READY → SWING → ROLL.
- Add: a **full ten-frame scoreboard** shown between throws (2 rows per player, X / / / − marks, running totals), a ball speed readout in mph after release, a spin readout, and the CPU's name and level.
- Screens: Title → Mode select (1P, 2P PvP, 1P vs CPU, CPU vs CPU demo/attract) → CPU level (Easy / Medium / Hard) → Oil pattern → Calibrate ("hold still") → Game → Results.
- Text: reuse the Lab 7 font ROM, drawn as an overlay layer.

---

## 7. CPU opponents: Easy / Medium / Hard (fixes P5, P6)

Restore the **1P vs CPU** mode and add **CPU vs CPU** as an attract/demo mode. The AI runs in **MicroBlaze C**. It produces the same `throw_params` as a human, so physics, rendering and audio don't know whether a human or the CPU threw.

### 7.1 Model: "aim, then execute with human-like error"
Each CPU throw has two stages:
1. **Plan (decide the target):** choose an intended `(x0, angle, speed, spin)` for the current `standing_mask`.
2. **Execute:** add Gaussian noise (sum of LFSR uniforms) to each parameter. **The difficulty level mostly controls the noise and the quality of the plan**, so the CPU misses the way people do, not by acting randomly.

### 7.2 Planning per level

| Level | Planner | Execution noise σ (speed / board / angle / spin) | Character |
|---|---|---|---|
| **Easy** | Rule-based: always aims at the head pin, mostly straight ball; for spares aims at the centre of the standing pins | large (±2 mph / ±3 boards / ±1.5° / ±40 %) | Mostly 100–140 games, many splits and the occasional gutter |
| **Medium** | Rule-based **pocket strategy** with a mild hook. A **spare table** (by `standing_mask`): cross-lane for the 10-pin and 7-pin, key-pin targeting for clusters, chops off multi-pin leaves | medium (±1 / ±1.5 / ±0.7° / ±20 %) | 150–190 games |
| **Hard** | **Search with forward simulation:** sample ~64–200 candidate throws around the strategic targets. Evaluate each with the **physics engine in dry-run mode** (§7.3) under K=4 noise draws using its own execution noise. Choose the best **expected pinfall**, plus a bonus for leaving easy spares and avoiding splits (risk-aware). Adapts to the oil: it learns the breakpoint from its own previous throws (a small running correction to `x0` / angle, as a real bowler "moves" on the approach) | small (±0.5 / ±0.7 / ±0.3° / ±10 %) | 200–260 games, not perfect |

Extras for Hard (and for the "sophisticated AI" difficulty claim):
- **Lane-adaptation:** after each throw, compare the predicted versus actual entry board at the pins. Update a bias term (an LMS step) so the CPU corrects its line as the game goes on.
- **Situational play:** in the 10th frame, or when behind, take more risk (more spin, a narrower pocket); when ahead, play safe.
- **"Pressure":** slight extra noise when the CPU is on a 3+ strike streak, so a 300 game stays rare.
- CPU "thinking" and anticipation: a short delay plus an animated swing using the same bowler poses, so a CPU throw looks like a person bowling.

### 7.3 Physics dry-run interface
Add an AXI-controlled **simulation mode** to `physics_engine.sv`. MicroBlaze writes `(throw_params, seed, start_mask)`, sets `SIM_GO`, and the engine runs **headless** (no render snapshot, no audio events) at full clock speed, not at 240 Hz. Then it returns `final_mask` and `entry_board`. At 50 MHz, one simulated throw (~1500 substeps × ~65 pair checks × ~20 cycles) takes about 2 ms, so 200 evaluations take about 0.4 s. That's a believable "thinking" pause. The engine is time-shared: dry-runs only happen while no live throw is running. If this is too much area or schedule risk, use the **C golden model** from §5.5 on MicroBlaze instead (slower; reduce the candidate count). Hard still works, just with fewer samples.

### 7.4 AI tests
Run 50 simulated games per level in the golden model and record the average and standard deviation of the score. Put the table in `docs/AI_RESULTS.md`. Levels must be clearly ordered (Easy < Medium < Hard, with at least ~30 pins of separation between averages). Hard must not average above ~250.

---

## 8. Game flow, modes and scoring (MicroBlaze/C)
- Modes: **1P practice**, **2P PvP (alternating, as now)**, **1P vs CPU (Easy/Medium/Hard)**, **CPU vs CPU attract mode** (starts after 60 s idle on the title).
- Full **USBC ten-frame scoring** (strike = 10 + next two balls, spare = 10 + next ball, 10th-frame bonus balls, 300 max). Unit-test it on the host with gcc using known games (all strikes = 300, all spares with 5s = 150, all 9-0 = 90, a gutter game = 0, and mixed real game sheets).
- Hardware ⇄ software handshake (as now, extended): HW posts `{seq_id, pins_this_ball, standing_after, foul, gutter, speed, spin}`. SW acks, then writes `{rack_cmd: RESET_RACK | KEEP_STANDING, next_player, cpu_throw_params?, hud fields}`.
- **Foul line:** if the bowler walks or releases past the foul line (if you add a walking approach), score 0 for that ball, as in real bowling. Optional.
- Rack handling: the sweep animation, then a reset to the full rack or a respot of the standing pins in their **current** (possibly displaced) positions. Wii keeps the knocked-but-standing pins where they ended up. Copy that.

---

## 9. Audio (keep; add hooks only)
Audio already works well. Don't restructure it. Only add or route events from the new physics: `ball_release`, `rolling(speed)` (pitch/volume by speed), `ball_pin_hit(impulse)` (louder for bigger impulses), `pin_pin_hit` (clatter, rate-limited), `pin_wall`, `gutter`, `strike`, `spare`, `split`, `crowd`, `menu`. Map multiple simultaneous pin collisions to a **single clatter voice with intensity**, so one strike doesn't play 20 overlapping sounds. All samples must be original/licensed.

---

## 10. Resource and timing budget (check after every milestone)
- BRAM: line buffers + palette + sprites + lane texture + font + MicroBlaze memory ≤ ~85 % of the device. Record usage in `docs/RESOURCES.md`.
- DSP: physics ≤ 6 DSP48, renderer ≤ 6, motion front-end ≤ 2.
- **Timing must close with WNS ≥ 0 on all clocks.** (The Lab 7 reference had −1.4 ns. Don't inherit that; pipeline the AXI text path or keep it off the critical path.)
- Any multi-cycle math (divide, sqrt, atan) is done with iterative units or LUTs, not combinationally.

---

## 11. Verification
- XSim unit testbenches: `nunchuk_i2c` (slave model), `swing_fsm` (recorded traces), `physics_engine` (vs golden model, ≥200 random throws, bit-exact), `renderer_3d` (dump one frame to a `.ppm` and compare with a Python reference renderer), scoring C (host gcc).
- On-board: ILA on I²C and swing signals; a UART/MicroBlaze debug print of throw params and final masks.
- **Play-testing checklist** (both partners and at least two outside people): straight throws are not always strikes; hooks visibly curve and are controllable; a cancel (Z released with no swing) never throws; a backswing release never scores; CPU levels feel different; 10 consecutive games without a hang or desync.

---

## 12. Milestones (in order; each ends with a board-verified commit)

| # | Deliverable | Done when |
|---|---|---|
| M0 | `docs/AUDIT.md` of the existing project; branch `v2`; golden-model C/Python skeleton | Audit merged; current build still makes a bitstream |
| M1 | **Physics rewrite** (true geometry, pin–pin, wobble, walls, settle) on the *existing 2-D renderer* | Golden-model statistics in §5.5 pass; board shows non-strike leaves |
| M2 | **I²C + motion front-end + swing FSM + spin**, button fallback kept | Recorded-trace tests pass; on board, hold-Z / swing / release / twist work ≥ 9/10 throws for both partners |
| M3 | **Spin/hook + oil patterns** linked to physics | Max-spin throw hooks 8–12 boards; pocket strike rate in range |
| M4 | **CPU Easy/Medium**, restore the PvCPU mode and menus, full ten-frame scoring | Complete PvCPU game on the board; scoring tests pass |
| M5 | **Pseudo-3D renderer** (lane perspective, scaled sprites, follow camera, shadows) | Visual matches a reference frame; timing closes |
| M6 | **Hard AI** with physics dry-run + adaptation; CPU-vs-CPU attract | `AI_RESULTS.md` table meets §7.4 |
| M7 | Polish: pin tilt frames, ball rotation, strike banner/confetti, replay (optional), audio hooks | Play-testing checklist all pass |

If time runs short, cut in this order: replay → confetti → attract mode → Hard's dry-run (fall back to the C golden model) → the bowler character (keep the ball). **Never cut M1–M4.** Those fix the bugs the TA will notice first.

---

## 13. Difficulty-rubric mapping (planning only — TA decides)
Check every claim against `Updated Difficulty Example.xlsx` before the demo. Likely claims: the graphics rows (basic/sprite/background/multicolour/animation/per-pixel, plus bitmap background); **Advanced Physics** (real geometry, pin–pin, hook model); **Score keeping** (full ten-frame); **Gameplay + Multiple levels** (Easy/Medium/Hard); **Basic and Advanced AI** (Hard = search over a physics model, plus adaptation, is the "sophisticated AI" claim); **non-keyboard controller input** (custom I²C Nunchuk, plus gesture/swing recognition); audio rows (already working). The overall cap is 15. Write the justification for each claimed row in `docs/DIFFICULTY.md`, with the module and testbench that demonstrates it.

---

## 14. Things the agent must NOT do
- Don't remove or restructure the working audio path, HDMI path or AXI link without a measured reason.
- Don't make up Urbana pin names, Nunchuk axis signs or rubric point values. Measure them, look them up, or ask.
- Don't use floating point in RTL, combinational dividers on the pixel path, or pixel-clock-rate game updates.
- Don't copy Nintendo or other copyrighted assets (art, sounds, characters, fonts).
- Don't mark a milestone done from simulation alone. It must run on the board.
