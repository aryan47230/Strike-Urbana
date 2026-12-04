# Strike-Urbana rev8: controls and board test checklist

Bitstream: `Strike-Urbana-rev8.bit` (build script `build_rev8.tcl`).
Status: simulation only. **Board verification pending.**

## Controls (Nunchuk only, Wii-style)
| Where | Action |
|---|---|
| Menu | Stick up/down picks a row (MODE / CPU / OIL). Stick left/right or BTN1 changes it. **Z or C (or BTN2) starts.** After 60 s idle the CPU demo starts. |
| Aim | Stick left/right moves the bowler. **Hold C + stick left/right** turns the yellow aim line. Stick up = pin view. |
| Throw | **Hold Z only**, swing back, swing forward, **let go of Z** at the bottom of the swing. No C press is needed. |
| Speed | Comes from how hard you swing (peak acceleration), 12 to 22 mph. |
| Hook/spin | Twist your wrist (like turning a doorknob) during the forward swing. The blue bar under the ball shows the live twist. |
| Mistakes | Let go of Z without swinging: nothing happens. Let go mid-backswing: "DROPPED!". Let go late: the ball pulls off line. |
| Replay | A strike plays a slow-motion replay from a low pin camera. Z/C skips it. |
| No Nunchuk | BTN1 throws straight, BTN2 throws a hook, both at 17 mph. |
| SW0 | ON = Nunchuk telemetry on the UART for SwingLab (unchanged). |

## What to check on the board, please report
1. The picture is stable (no tearing or flicker). The lane is long, with arrows and dots, and the pins are at the far end.
2. During a roll the camera follows the ball and slows down near the pins. Do the pins look big at the end?
3. A soft swing gives about 12 to 14 mph and a hard swing about 19 to 22 mph (shown at the bottom left after the throw).
4. Twisting during the swing hooks the ball. If the hook goes the **wrong way**, set `ROLL_SIGN` in `rtl/bowling_pkg.sv` to -1.
5. Back pins no longer get knocked by front pins on light hits. A head-on ball should often leave splits (for example 4-6-7 or 7-10).
6. A strike shows STRIKE!, then the replay.
7. The scoreboard (X / -) and the running totals are right over a few frames.
8. Audio still works (rolling sound, strike cue).
