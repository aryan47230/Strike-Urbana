# Bug log (board testing)

FIXED in revN = changed in RTL and checked in simulation; still needs a board check.

| # | Found in | Status | Bug | Cause / fix |
|---|----------|--------|-----|-------------|
| 1 | rev17/18 | FIXED in rev19 | After clearing a level, tapping C opens the EXIT GAME popup but the level-end stars are drawn on top of it. | The popup's "hide icons" line ran before the level-end stars were drawn; moved after all icon drawing (`rtl/bowling_hud.sv`). Checked on a rendered frame. |
| 2 | rev17/18 | FIXED in rev19 | Footer says "C+STICK AIM" but aiming seemed gone. | Real bug: aim stepped on `anim[1:0] == 0`, and `anim` stops at 255, so C + stick stopped working ~4 s into every turn. Aim now has its own frame divider (`rtl/bowling_game.sv`). `sim/aim_hold_tb.sv` passes. |
| 3 | rev17 | FIXED in rev18 | With music off a static/buzz remained; only volume 0 silenced it. | Echo feedback rounded toward -inf and left a looping -1 residue; now rounds toward zero. `sim/audio_mute_tb.sv` passes. |
| 4 | rev18 | FIXED in rev19, rev20 | Twin Pins giant ball too big (too easy). | 22 in -> 16 in (rev19) -> 12 in (rev20). Goal stays 2 of 4 splits. |
| 5 | rev18/19 | FIXED in rev20 | Bank Shot impossible (hook starts too deep; two walls). | Rev19 added the bouncing aim guide. Rev20 replaced the two walls with one tall wall right of centre at ~29 ft; grab the rails pickup and ricochet off the left rail. Probe: 68 of 697 throws make 4+ pins with rails, 5 without. |
| 6 | rev18 | ADDRESSED in rev19/20 | Level 5 power-up seemed to do nothing; spin hard to control. | The pickup is RAILS (rails glow and turn bouncy). The bounce guide shows where it sends the ball. Easier spin control (snapped steps) still only an idea. |
| 7 | rev19 | FIXED in rev20 | Iron Pins: the heavy-ball pickup spawns in the same place every time. | It now appears at a random spot each shot (8-17 ft, +-16 in), kept through the roll and replay. |
| 8 | rev20 | FIXED in rev21 | The yellow guide line keeps the previous shot's angle (including the CPU's). | Aim resets to straight on every throw and at the start of every human turn. |
