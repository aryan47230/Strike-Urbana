# Strike Urbana

Wii-style bowling built in FPGA hardware for the ECE 385 (Digital Systems Laboratory) final project at UIUC, Fall 2026, by a two-person team.

You swing a Wii Nunchuk. The FPGA reads it over I²C, turns the swing into a throw, runs a true-scale physics engine at 240 Hz and draws a pseudo-3D lane over HDMI without a frame buffer. A CPU opponent picks its throws by dry-running the same physics.

Write-up with video and figures: <https://aryan47230.github.io/strike-urbana.html>

## Highlights

| | |
|---|---|
| **Swing input** | Nunchuk polled over open-drain I²C at about 200 Hz. Speed (12–22 mph) comes from peak acceleration, and hook comes from wrist roll. There's no gyro. |
| **Physics** | 60 ft lane, ball and 10 pins, pin-to-pin collisions, an oil pattern that shapes the hook. Fixed point, stepped at 240 Hz, and bit-exact with the Python golden model in `models/`. |
| **Renderer** | Racing-the-beam pseudo-3D: every pixel is computed as the beam scans, with one divider per row and no frame buffer. |
| **CPU opponent** | Easy, Medium and Hard. It runs headless physics dry runs to pick a line and adapts between frames. |
| **Chaos mode** | 7 levels scored on pins and strikes, 3 lives. Walls, a jump button, ice and wind; on the levels that need one, a floating power-up coin on the lane (guardrails, heavy ball, super spin, big ball). |
| **Baseline build (rev12)** | +0.711 ns setup WNS · 91% LUT · 57.5 BRAM · 27 DSP on a Spartan-7 (`xc7s50`) |

## Revision 14: Feel the Heat

Revision 14 adds the single user-selected 12 kHz mono excerpt of **Feel the Heat**
from SEGA Bass Fishing: 22.857 seconds, from 16.576 to 39.433 seconds of the supplied
BWAV. Its 274,284 samples are stored as 137,142 bytes of IMA ADPCM in two ROM banks.
The decoder restarts its predictor at the loop boundary and uses four clock cycles
per sample. Playback is half volume, ducks for hit/result effects, and shares the
existing echo and saturating mixer. The recording pauses on game-over and level-end
screens, where the original FM result music plays; it resumes when play continues.

Build with `./build_rev14.ps1`; the final programming file is
`Strike-Urbana-rev14-mouse.bit`, including USB mouse firmware. Revision 13 remains
selectable by its existing script; the top-level `MUSIC_TRACK` parameter defaults
to its original music and revision 14 sets it to 1.

**Build status:** placement, routing, timing and bitstream generation passed.
The routed design uses 28,420/32,600 LUTs (87.18%), 65.5/75 BRAM tiles (87.33%),
and 91/120 DSPs. Setup WNS is +1.252 ns and hold slack is +0.023 ns, with no
violating endpoints. Slice occupancy is 8,082/8,150 (99.17%). Reports are in
`build/rev14/`. The programming file includes the USB mouse firmware. Physical
board testing is still needed for audio output and controller operation.

The compressed source is frozen in `assets/feel_heat_12k.adpcm` with provenance in
`assets/feel_heat.json`. `assets/make_rev14_audio.py` regenerates the ROM banks and
an independent Python-decoded reference without requiring the original Downloads
file. The full original recording is not needed to rebuild revision 14.

```powershell
python assets/make_rev14_audio.py
./sim/run_xsim.ps1 -Top adpcm_music_tb -Sources @('rtl/adpcm_music.sv','sim/adpcm_music_tb.sv') -Optimize 2
./sim/run_xsim.ps1 -Top dynamic_audio_track_tb -Sources @('rtl/adpcm_music.sv','rtl/rice_audio.sv','rtl/fm_music.sv','rtl/dynamic_audio.sv','sim/dynamic_audio_track_tb.sv') -Optimize 2
```

## Revision 13 workshop and audio

**Build status:** revision 13 completed placement, routing, timing, bitstream
generation and USB mouse firmware embedding. Program **`Strike-Urbana-rev13-mouse.bit`**
in the project root. Physical board operation has not yet been tested.

The routed design uses 28,221/32,600 LUTs (86.57%), 31.5/75 block-RAM tiles (42%),
and 91/120 DSPs. Setup WNS is +1.378 ns and hold slack is +0.006 ns, with no
violating endpoints. The layout occupies 8,087/8,150 slices (99.23%), so further
logic additions still need a fresh placement check despite unused LUT capacity.
Reports are `build/rev13/utilization.rpt` and `build/rev13/timing.rpt`.

Run `./build_rev13.ps1` in PowerShell with Vivado and Vitis 2022.2 installed.
The script generates the assets, imports the block design into an isolated build,
checks setup/hold timing, builds the MicroBlaze mouse firmware and embeds it in
`build/rev13/Strike-Urbana-rev13-mouse.bit`, then copies it to the project root.
The firmware linker rejects any image
that exceeds the existing 32 KB local memory, including its reserved 4 KB stack.
The memory-map exporter derives the eight RAM locations from the routed design
and uses the MicroBlaze nibble ordering; it rejects changes to RAM count or width.
The renderer keeps perspective textures, rotated pins, shaded ball and highlight;
separate object shadows and rotating finger holes were removed to save logic.

Connect a USB HID **boot mouse** to the board's USB host port. Click **CHAOS
WORKSHOP** in the menu (also available between shots and after a challenge).
Click pins to select the rack; at least one pin must remain. Select WALL, PICKUP
or ICE ZONE, then drag on the lane to place it. The wall width and pickup type
have controls on the left. Dragging an ice zone sets its beginning and end.
Right-click the lane to remove the selected kind of object. **PLAY COURSE**
launches the actual game with that geometry: use the Nunchuk to bowl, and C to
jump over the wall. Clear the selected rack within three shots. Courses are
retained while powered, including when revisiting the editor, and reset on board
reset. USB hubs and non-boot HID mice are not supported by the Lab 6 host stack.

Revision 13 also adds an eight-pose, player-colored bowler; a Hard CPU that
simulates 33 position/aim/speed/spin trajectories with two collision seeds each;
and three overlapping sampled audio voices, speed-dependent rolling pitch,
collision-strength volume, original two-operator FM music, ducking and a short
feedback echo. The CPU ranks worst-case pinfall, then combined pinfall. Its
sparse-rack search targets both outer standing pins, avoiding empty midpoints.
The search uses the existing physics engine sequentially, without duplicating it.

Current regression entry points use the bundled Vivado simulator:

```powershell
./sim/run_xsim.ps1 -Top rice_audio_tb -Sources @('rtl/rice_audio.sv','sim/rice_audio_tb.sv')
./sim/run_xsim.ps1 -Top dynamic_audio_tb -Sources @('rtl/rice_audio.sv','rtl/fm_music.sv','rtl/dynamic_audio.sv','sim/dynamic_audio_tb.sv') -Optimize 2
./sim/run_xsim.ps1 -Top chaos_editor_tb -Sources @('rtl/chaos_editor.sv','sim/chaos_editor_tb.sv')
./sim/run_xsim.ps1 -Top mouse_bridge_tb -Sources @('rtl/mouse_bridge.sv','sim/mouse_bridge_tb.sv')
./sim/run_xsim.ps1 -Top workshop_flow_tb -Sources @('rtl/bowling_physics.sv','rtl/bowling_game.sv','sim/workshop_flow_tb.sv') -Optimize 2
./sim/run_xsim.ps1 -Top cpu_racks_tb -Sources @('rtl/bowling_physics.sv','rtl/bowling_game.sv','sim/cpu_racks_tb.sv') -Optimize 2
```

The updated difficulty workbook caps graphics/gameplay/audio/input at 5/5/5/3.
For a strict demonstration, show the moving textured view and bowler animation;
custom obstacles and pickups affecting the actual shot; the CPU's distinct
spare plans; concurrent synthesized music and sampled sounds; and editing with
the mouse followed by a Nunchuk-controlled challenge. These support the requested
categories, but the TA decides credit. In particular, reaching gameplay 5 still
requires some Basic AI credit: the non-AI gameplay rows total 4.5.

## Repository map

| Path | What it is |
|---|---|
| `rtl/` | Game RTL in SystemVerilog: Nunchuk reader and swing detector, physics, game FSM, renderer, HUD, audio, top level |
| `models/` | Python golden model (`physics_model.py`), test-vector generator and the acceptance statistics (`physics_stats.py`) |
| `sim/` | Testbenches, the physics cross-check against the golden model, and regression scripts |
| `sw/` | USB mouse host firmware, BSP/linker build scripts, and the scoring reference |
| `swinglab/` | Browser tool that records and labels swings from the UART telemetry |
| `assets/` | Sprite, palette and audio ROM images, plus the scripts that generate them |
| `constraints/` | Pin constraints for the board, Nunchuk and audio |
| `build_rev1.tcl` … `build_rev12.tcl` | Non-project Vivado builds, one per hardware revision |
| `Strike-Urbana-rev*.bit` | The bitstream from each revision |
| `docs/` | Design spec, audit, pinout, resource log and progress notes, written while the project was in progress |

## Build and simulate

Requires Vivado 2022.2 (part `xc7s50csga324-1`) and, for the regressions, Icarus Verilog.

```powershell
# Revision 14 bitstream with recorded music and embedded USB mouse firmware
./build_rev14.ps1

# RTL regressions with Icarus Verilog
.\sim\run_regressions.ps1 -SimulatorBin C:\path\to\iverilog\bin

# Golden model statistics
python models\physics_stats.py
```

Controls and the board test checklist are in `rev8_controls.md`. Rev10 changes and the before/after resource table are in `rev10_notes.md`; rev11 (mode cards, Chaos mode) in `rev11_notes.md`; rev12 (Chaos levels rebuilt around tools) in `rev12_notes.md`.

## Provenance

- **Course-provided starter code**, kept so the project builds: `lab5/hex_driver.sv`, `lab6_baseline/` (MicroBlaze block design, `VGA_controller.sv` and example tops), and the HDMI TX IP in `ip_repo/hdmi_tx_1.0/` with its original notices.
- **Third-party library:** `swinglab/vendor/three.min.js` (MIT, see `THREE-LICENSE.txt`).
- **AI assistance** is cited in each affected file and in `swinglab/README.txt`, as the course AI policy requires.
- Everything else was written by the team for this project.
