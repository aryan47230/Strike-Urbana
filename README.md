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
| **Final build (rev12)** | +0.711 ns setup WNS · 91% LUT · 57.5 BRAM · 27 DSP on a Spartan-7 (`xc7s50`) |

## Repository map

| Path | What it is |
|---|---|
| `rtl/` | Game RTL in SystemVerilog: Nunchuk reader and swing detector, physics, game FSM, renderer, HUD, audio, top level |
| `models/` | Python golden model (`physics_model.py`), test-vector generator and the acceptance statistics (`physics_stats.py`) |
| `sim/` | Testbenches, the physics cross-check against the golden model, and regression scripts |
| `sw/` | MicroBlaze C: ten-frame scoring (host-tested in `sim/bowling_score_test.c`) |
| `swinglab/` | Browser tool that records and labels swings from the UART telemetry |
| `assets/` | Sprite, palette and audio ROM images, plus the scripts that generate them |
| `constraints/` | Pin constraints for the board, Nunchuk and audio |
| `build_rev1.tcl` … `build_rev12.tcl` | Non-project Vivado builds, one per hardware revision |
| `Strike-Urbana-rev*.bit` | The bitstream from each revision |
| `docs/` | Design spec, audit, pinout, resource log and progress notes, written while the project was in progress |

## Build and simulate

Requires Vivado 2022.2 (part `xc7s50csga324-1`) and, for the regressions, Icarus Verilog.

```powershell
# Bitstream for the final revision
vivado -mode batch -source build_rev12.tcl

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
