# Rev11: mode cards and Chaos mode

Build: `build_rev11.tcl` → `Strike-Urbana-rev11.bit` (same flow as rev10: AreaOptimized_high synthesis, ExploreArea opt).

## What changed

**Menu**
- The oil-pattern option is gone; every mode bowls on the house pattern (the CPU already played it by default).
- Mode select is a row of title cards: Practice · 2 Players · VS CPU · Chaos. The centre card shows a 2x screenshot of that mode on a gold-edged card, the neighbours show 1x dimmed screenshots, and the cards slide when you move left/right. Up/down selects the option row (CPU level, or the Chaos start level).
- The screenshots are real frames rendered by the RTL in simulation (`sim/renderer_frame_tb.sv`), shrunk to 96x72 with a 16-colour palette per card (`assets/make_mode_cards.py`).

**Chaos mode** (8 levels, 3 lives for the whole run; a failed level is retried and costs a life)

| # | Level | Goal | Hazards |
|---|---|---|---|
| 1 | Warm Up | 30 points in 3 shots | none |
| 2 | Ice Rink | 40 points in 3 | ice 16–40 ft |
| 3 | Slick Trick | 40 points in 3 | reverse-oil slick 35–51 ft |
| 4 | Split City | clear 2 of 4 splits (2-7, 3-10, 5-10, 6-7-10) | none |
| 5 | Sandstorm | 45 points in 3 | sand 24–37 ft, wind → |
| 6 | Bullseye | knock the gold pin 3 of 5 | wind ← |
| 7 | Turbo Lane | 50 points in 3 | boost arrows 7–11 ft, slick 40–53 ft, wind ← |
| 8 | Strike Streak | 3 strikes in a row within 8 | ice 13–29 ft |

Points per shot = pins + 10 for a strike, times the score power-up. Each level opens with a level card (number, name, goal, hint) and closes with LEVEL CLEAR (1–3 stars by shots to spare) or TRY AGAIN.

- **Power-up spinner** before every shot (slot-machine ribbon, slows down and lands): Big Ball (1.5x, physics and picture), Guardrails (ball bounces off lit rails, no gutters), Heavy Ball (pins fly harder, ball deflects less), Super Spin (2x hook), Double / Triple Score, Slow-Mo (quarter speed for the last 5 ft). Each level has its own power-up pool.
- **Hazards** change the physics in their lane zone and are painted on the lane: ice (no hook, speeds up; frosted with sparkles), reverse-oil slick (hook pulls the other way; drifting rainbow sheen), sand (heavy drag; speckled), boost arrows (strong push; scrolling chevrons), crosswind (steady sideways push, shown in the HUD).
- **Polish**: camera jolt when the ball hits the pins, pulsing rim on a powered-up ball, purple chaos ball, gold target pin, purple/teal masking unit in Chaos.
- **HUD**: chaos panel (level, goal, progress, shots left, power-up icon, wind, hearts), 16x16 icon ROM (hearts, power-ups, stars).

**Optimisation**
- Every fixed HUD sentence now lives in a block-RAM text ROM (`assets/hud_text.mem`, built by `assets/make_hud_assets.py`) instead of LUT string multiplexers; only numbers are generated in logic.
- The chaos level table is one small constant table (`chaos_level()` in `bowling_pkg.sv`).
- Hazards reuse the physics engine's existing oil-zone path and its one shared multiplier.

## Before / after (routed)

| | rev10 | rev11 | change |
|---|---|---|---|
| Slice LUTs | 28,372 (87.0%) | 28,794 (88.3%) | +422 |
| Flip-flops | 22,136 | 22,254 | +118 |
| Block RAM tiles | 51 | 56.5 (of 75) | +5.5 (mode-card screenshots 4, text ROM 1, icons 0.5) |
| DSP | 25 | 27 | +2 |
| WNS | +0.854 ns | +1.054 ns | timing met, better |

Per module (LUTs): game 2,391 → 2,505, HUD 386 → 503, physics 7,756 → 7,568, renderer 12,002 → 11,989.

## Verification
- `sim/physics_xcheck_tb.sv`: 200 random throws still bit-exact against `models/physics_model.py` with Chaos off.
- `sim/game_flow_tb.sv`: the 10-frame VS CPU game gives the same totals as rev10 (P1 15, CPU 17).
- `sim/cpu_think_tb.sv`: CPU still plans and throws.
- `sim/chaos_flow_tb.sv`: starts Chaos at each of the 8 levels and plays one attempt with the button fallback; level intro → shots → clear/fail card → next level or retry with one life fewer.
- `sim/renderer_frame_tb.sv`: frames in `sim/` (`frame_menu.png`, `frame_level_intro.png`, `frame_level_clear.png`, `frame_chaos_*.png`).
- Note: Vivado 2022.2 xsim at `-O3` miscompiles one HUD block (2x text digits came out blank). The RTL is correct at `-O0`; run the frame testbench with `XSIM_O=0 bash sim/run_xsim.sh ...`. Synthesis is unaffected.

Not yet tested on the board.
