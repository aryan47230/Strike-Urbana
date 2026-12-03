# V2 implementation progress

## Current checkpoint

Rev6 is the first v2 controller-repair checkpoint. It builds with positive setup/hold
slack and preserves the prototype game while the larger milestones are developed.
No v2 gameplay milestone has passed its physical-board gate yet.

| Milestone | Current evidence | Remaining work |
|---|---|---|
| M0 | Audit, versioned baseline/v2 branch, shared geometry and golden-model scaffold exist | Team review and hardware gate |
| M1 | True-scale package and ball/gutter/pit model scaffold pass geometry checks | Integrate 240 Hz sequential ball/pin engine, impulses, wobble, walls, renderer adapter, 200-throw comparison |
| M2 | I2C validation/debounce/recovery regression passes; prototype swing regression passes | Fresh-packet motion frontend, confidence-qualified gravity roll, fallback controls, labeled traces, both-partner play test |
| M3 | Prototype hook remains operational | World-scale spin decay and three oil patterns |
| M4 | Portable C ten-frame rules pass host tests | Bowling AXI/CDC link, MicroBlaze firmware/HUD, Easy/Medium planners, complete game |
| M5 | Existing perspective bitmap renderer retained | Projected lane, scaled object pipeline, following camera and shadows |
| M6 | Prototype SV CPU remains available | C search, measured dry-run throughput, adaptation, attract mode |
| M7 | Existing audio and original sprites retained | Wobble/tilt atlases, sweep, banners and expanded audio hooks |

## Rev6 changes

A published Nunchuk sample now requires an accepted inertial/button block. All-ones
blocks are discarded without changing the previously published accelerometer/buttons.
Three consecutive bad reports reinitialize the controller; NACK and clock timeout also
recover the link. A stale stream invalidates the link. Three consistent C/Z reports at
the approximately 200 Hz poll rate debounce transitions over about 10 ms.
Joystick Y and the packet-error counter are exposed for later integration.

The prototype swing estimator has a 250 ms release window and a quarter of its previous
accumulated-motion power gain. This directly addresses the earlier late releases and
power saturation, but physical sensitivity still requires new recordings.
This checkpoint does not replace the planned gravity-roll spin estimator.

Telemetry keeps the existing sixteen-word wire format. Word 15 bit 0 is z_armed;
bits 15:2 carry the low fourteen bits of packet_errors. The supplied capture script
now writes a packet_errors CSV column and remains compatible with older zero-high-bit logs.

## Verification performed

Six RTL regressions passed in portable Icarus Verilog 13:
Nunchuk decode/NACK, packet validation and button debounce, swing/release integration,
match/CPU/gutter/pin-chain flow, HEX diagnostics, and UART CSV waveform/snapshot.
The nested provided HEX helper is flattened in a temporary simulation copy for Icarus;
the board driver is unchanged. The telemetry test now uses explicit CR/LF byte values,
and the match test observes the registered result cue one clock later.

Compiled native C scoring tests passed for 300, 150, 90, 0, a mixed 167 game,
pending bonuses, illegal rolls and all 241 legal tenth-frame combinations.
Tests use the installed LLVM compiler and load a freestanding native test DLL on the host.
The C core is not yet connected to the MicroBlaze game loop.

The shared world-geometry scaffold passes pin positions, isolated head-pin overlap,
irreversible gutter and pit checks. Full physics statistics are still unimplemented.

## Team hardware check

Program Strike-Urbana-rev6.bit. Use the existing joystick position/aim and C/Z flow.
Calibrate resting gravity, then hold C and push forward gently without a backswing
to learn the forward direction; release C when prompted.
Try stationary Z releases, backward-only releases, gentle forward throws and stronger
throws. Check that a real release exits the swing stage, the power values vary,
and short link errors do not manufacture a release. Record with capture_swing.ps1
using a separate Label for each gesture group. Mark the hardware outcome before M1/M2
is described as board verified.
