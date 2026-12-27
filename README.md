# Strike Urbana

**Wii-style bowling built entirely in FPGA hardware.** Swing a Wii Nunchuk, and a Spartan-7 reads it, simulates the ball and pins, draws a pseudo-3D lane over HDMI and mixes the sound. It's all SystemVerilog, with no processor and no frame buffer.

Built by Aryan Aryan and Enrico Persico for the ECE 385 (Digital Systems Laboratory) final project at UIUC, Fall 2026. Selected as a top project and invited to the course's FPGA showcase.

**Write-up with video and figures:** <https://aryan47230.github.io/strike-urbana.html>

| Setting up a throw | Ball meets pins | Chaos mode: Hop Over |
|---|---|---|
| ![Bowler and lane before a throw, with power and spin meters](docs/images/setup.png) | ![Close view of the ball hitting the pins](docs/images/pins.png) | ![A striped wall across the lane in Chaos mode](docs/images/chaos_hop_over.png) |

*Frames from the rev23 renderer, captured in simulation with `sim/renderer_frame_tb.sv`.*

## Highlights

| | |
|---|---|
| **Swing input** | I²C master reads the Nunchuk about 200 times a second. Peak acceleration sets the speed (12–22 mph) and wrist roll at release sets the spin. |
| **Physics** | Ball and 10 pins in fixed point at 240 Hz: oil pattern, late hook, impulse-based collisions, pins that wobble, topple and sweep into each other. Matches a Python golden model bit for bit over 200 throws. |
| **Renderer** | Every pixel is computed as the screen scans, 640×480 at 60 Hz. Perspective wood lane, shaded ball, tilting pins and an animated bowler. |
| **CPU opponent** | Easy, Medium and Hard. Hard test-throws 33 candidate shots with two random seeds each (66 runs) in the real physics engine, then bowls the one with the best worst case. |
| **Audio** | Three compressed effect voices, FM music and a recorded song, mixed at 12 kHz with ducking and echo, then sent out as PWM. |
| **Game modes** | Practice, 2 Players, VS CPU and Chaos, with ten-frame scoring, strike replays, and settings for brightness, volume, music and effects. |

## Final build (rev23)

Routed for the Spartan-7 `xc7s50csga324-1` in Vivado 2022.2. All timing constraints are met.

| Metric | Result |
|---|---|
| LUTs | 22,872 / 32,600 (70%) |
| Registers | 11,911 / 65,200 (18%) |
| Block RAM tiles | 56 / 75 (75%) |
| DSPs | 88 / 120 (73%) |
| Setup slack (WNS) | +4.882 ns on the 25.2 MHz pixel clock |
| Hold slack (WHS) | +0.047 ns |

Rev12 used 91% of the LUTs with +0.711 ns of setup slack. Removing the MicroBlaze and unused logic, along with later rewrites, freed the space for better graphics.

**New in rev23:**
- Spin covers its full range instead of snapping to the ends, and it curves the way a real ball does.
- Balls slower than 17 mph need a harder hit to topple pins. In simulation, a 12 mph ball down the middle with no spin knocks down 2.

## How it works

![System block diagram](docs/diagrams/strike_urbana_final_diagram.png)

All game logic runs on one 25.2 MHz pixel clock. Physics runs four substeps per video frame during vertical blank, using one main shared multiplier and bit-serial divide and square root to save logic. For what each module does, see [docs/presentation_breakdown.md](docs/presentation_breakdown.md).

## Chaos mode

Six levels, three lives, and up to three stars per level.

| Level | Goal | Twist |
|---|---|---|
| 1. First Roll | 15 points in 3 shots | Plain lane to warm up |
| 2. Ice Rink | 18 points in 3 shots | Ice speeds the ball up and delays the hook |
| 3. Hop Over | 18 points in 3 shots | Jump the wall from the orange pad |
| 4. Iron Pins | 15 points in 3 shots | Pins only fall to the heavy ball, which moves each shot |
| 5. Bank Shot | 12 points in 3 shots | Grab the guardrails and bounce around the wall |
| 6. Twin Pins | 2 of 4 splits | Clear splits with the big ball |

## Controls

| Action | Nunchuk |
|---|---|
| Move left or right | Stick |
| Aim | C + stick |
| Throw | Hold Z, swing, let go of Z |
| Jump (Hop Over) | C or Z while the ball rolls |
| Quit menu | Tap C during setup |
| Settings | C on the main menu |

Without a Nunchuk, the board buttons work as backup: BTN1 throws straight and BTN2 throws with spin.

## Run it

**Program the board:** load [`Strike-Urbana-rev23.bit`](Strike-Urbana-rev23.bit) onto a Real Digital Urbana Board with Vivado's Hardware Manager. Wiring is in [docs/PINOUT.md](docs/PINOUT.md).

**Rebuild the bitstream** (needs Vivado 2022.2 and Python):

```powershell
./build_rev23.ps1
```

**Run the main simulations** (Vivado's xsim):

```powershell
# Physics against the golden model, 200 throws
./sim/run_xsim.ps1 -Top physics_xcheck_tb -Sources @('rtl/bowling_physics.sv','sim/physics_xcheck_tb.sv') -Optimize 2

# Recorded swings against the golden model, 36 events
./sim/run_xsim.ps1 -Top swing_replay_tb -Sources @('rtl/nunchuk_swing.sv','sim/swing_replay_tb.sv') -Optimize 2

# Nunchuk I2C: start-up, read, error and retry
./sim/run_xsim.ps1 -Top nunchuk_reader_tb -Sources @('rtl/nunchuk_reader.sv','sim/nunchuk_reader_tb.sv') -Optimize 2

# A full VS CPU game (the result is in sim/xsim_work/game_flow_tb/run.log)
./sim/run_xsim.ps1 -Top game_flow_tb -Sources @('rtl/bowling_physics.sv','rtl/bowling_game.sv','sim/game_flow_tb.sv') -Optimize 2
```

## Repository map

| Path | What it is |
|---|---|
| `rtl/` | Game hardware in SystemVerilog |
| `sim/` | Testbenches, test vectors and run scripts |
| `models/` | Python golden models for the physics and swing detector |
| `assets/` | Sprite, texture, font and audio ROM files, plus the scripts that make them |
| `constraints/` | Pin constraints for the Nunchuk, buttons and audio |
| `docs/` | Block diagram, module guide, pinout, bug log, and the final report draft from rev12 |
| `swinglab/` | Browser tool used to record and label swings |
| `build_rev*.tcl`, `build_rev*.ps1`, `Strike-Urbana-rev*.bit` | Build scripts and bitstreams from each revision |
| `old/`, `sw/`, `rev*_notes.md`, `rev*_controls.md` | Reference code, notes and controls from earlier revisions |

## Credits

- **Course starter code:** `VGA_controller.sv`, the Lab 5 and Lab 6 files, and the structure of the top level.
- **Vendor IP:** Real Digital's HDMI transmitter (`ip_repo/hdmi_tx_1.0/`, original notices kept) and Xilinx's Clocking Wizard.
- **Third-party library:** `swinglab/vendor/three.min.js` (MIT, see `THREE-LICENSE.txt`).
- **Audio:** effect sources are in [assets/audio_credits.md](assets/audio_credits.md). The recorded song is an excerpt of *Feel the Heat* from SEGA Bass Fishing. The FM score was made for this project with AI assistance.
- **AI assistance:** AI tools helped with parts of the RTL, testbenches, debugging and docs. Source file headers say which files were AI-assisted and which the team rewrote.
