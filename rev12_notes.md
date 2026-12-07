# Rev12: Chaos mode rebuilt around tools you need

Build: `build_rev12.tcl` → `Strike-Urbana-rev12.bit` (same flow as rev11).

## The rule

The goal of every level is a strike or as many pins as possible. A power-up appears only on a level that can't be cleared without it, and the level is built around it. Luck power-ups are gone: the spinner, the x2/x3 score multipliers, slow-mo, and the gold target pin.

## Levels (7, 3 lives for the run; a failed level is retried and costs a life)

Points per shot = pins + 10 for a strike.

| # | Level | Goal | What's on the lane | Tool |
|---|---|---|---|---|
| 1 | First Roll | 15 in 3 shots | nothing | — |
| 2 | Ice Rink | 18 in 3 | ice 12–30 ft (no hook, faster) | — |
| 3 | Hop Over | 18 in 3 | low wall across the lane at 20 ft | jump (C) |
| 4 | Gutter Alley | 18 in 3 | narrow lane, crosswind → | **Guardrails** coin near the foul line |
| 5 | Iron Pins | 15 in 3 | pins that barely topple | **Heavy Ball** coin |
| 6 | Hook Around | 20 in 3 | ice 30–38 ft, narrow low wall in the pocket line at 38 ft | **Super Spin** coin far left (4x hook) |
| 7 | Twin Pins | clear 3 of 4 splits (2-3, 4-5, 5-6, 8-9) | — | **Big Ball** coin (16 in ball) |

- **Power-ups** are spinning, bobbing gold coins floating over the lane, with the face tinted per tool (blue big ball, green guardrails, grey heavy ball, purple super spin). Roll the ball through one to collect it; the effect lasts until the end of that shot, and the HUD pops the name in gold.
- **Jump**: on Hop Over, press C (or BTN1 without a Nunchuk) once while the ball is rolling. The ball flies with real gravity and lands; the HUD shows "C TO JUMP" / "JUMP USED".
- **Walls**: a ball that hits a wall bounces back and the shot is marked "BLOCKED!".

## Balance check (`sim/chaos_probe_tb.sv`)

The physics engine alone sweeps start x × aim × spin for each level, once with the tool and once without, and counts the throws that reach the per-shot target:

| Level | with tool | without |
|---|---|---|
| Gutter Alley | 125 / 175 | 16 |
| Iron Pins | 38 / 175 | 0 |
| Hook Around | needs super spin: on a fine grid, a throw at x −14 in, aim −12, spin −100 gets 8 pins with it and goes in the gutter without | |
| Twin Pins | 82 / 700 | 35 |
| Hop Over | 65 / 175 (auto-jump) | |

## Hardware changes

- Physics: ball height and vertical speed (gravity, jump), a wall, pickup detection, iron pins, narrow lane. With Chaos off it is still bit-exact against `models/physics_model.py`.
- Renderer: a wall panel with hazard stripes, the flying ball and its shadow, the spinning coin, the narrow lane with lit rails, and steel pins.
- HUD: tool icon and name, jump indicator, "BLOCKED!" banner.

## Area cuts

The first rev12 build needed 34,055 LUTs, more than the chip's 32,600. Cut to fit:
- Levels Ramp Run, Split City and Gauntlet are removed, and with them the hardware only they used: the ramp, the split ball, the second wall slot, the moving wall and sand. The remaining 7 levels are renumbered.
- The coin is a plain tinted coin; the icon picture mapped onto it is gone (the HUD still shows the icon and name).
- Hazards no level uses (reverse-oil slick, boost arrows, the second hazard zone) are removed from physics and renderer.
- The SwingLab Nunchuk telemetry logger (SW0 on the UART) is removed; the UART is MicroBlaze only.
- The 7-segment accelerometer readout is removed (displays stay dark); the board buttons still work.

## Before / after (routed)

| | rev11 | rev12 | change |
|---|---|---|---|
| Slice LUTs | 28,794 (88.3%) | 29,773 (91.3%) | +979 |
| Flip-flops | 22,254 | 22,521 | +267 |
| Block RAM tiles | 56.5 | 57.5 (of 75) | +1 |
| DSP | 27 | 27 | 0 |
| WNS | +1.054 ns | +0.711 ns | timing met |

Per module (LUTs): game 2,505 → 2,638, HUD 503 → 498, physics 7,568 → 7,908, renderer 11,989 → 12,791, accel display 110 → 1.

## Verification
- `sim/physics_xcheck_tb.sv`: 200 random throws bit-exact against the Python model with Chaos off.
- `sim/game_flow_tb.sv`: VS CPU game unchanged (P1 15, CPU 17).
- `sim/chaos_flow_tb.sv`: plays all 7 levels with scripted throws, including a jump over the wall; intro → shots → clear/fail card → next level or retry.
- `sim/renderer_frame_tb.sv` (run with `XSIM_O=0`): frames in `sim/` (`frame_chaos_hop/jump/alley/rails/twin/hook/coin/coin2.png`, level cards, menu).

Not yet tested on the board.
