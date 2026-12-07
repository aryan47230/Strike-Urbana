// Builds docs/Strike_Urbana_Final_Report.docx from the real Vivado / xsim screenshots in
// docs/report_figs/report. Run from the scratchpad: node mkreport.js
const fs = require('fs');
const path = require('path');
const { execSync } = require('child_process');
const {
  Document, Packer, Paragraph, TextRun, ImageRun, HeadingLevel, AlignmentType, Table, TableRow,
  TableCell, WidthType, ShadingType, LevelFormat, PageBreak, TableOfContents, Footer, PageNumber,
  BorderStyle,
} = require('./node_modules/docx');

const ROOT = 'C:/Users/aryan/ECE385Final';
const FIG = ROOT + '/docs/report_figs/report';
const OUT = ROOT + '/docs/Strike_Urbana_Final_Report.docx';

// ---------- helpers ----------
const P = (text, opts = {}) => new Paragraph({ children: runs(text), spacing: { after: 120 }, ...opts });
function runs(text) {
  // **bold** and `code` inline markup
  const out = [];
  const re = /(\*\*[^*]+\*\*|`[^`]+`)/g;
  let last = 0, m;
  while ((m = re.exec(text))) {
    if (m.index > last) out.push(new TextRun(text.slice(last, m.index)));
    const t = m[0];
    if (t.startsWith('**')) out.push(new TextRun({ text: t.slice(2, -2), bold: true }));
    else out.push(new TextRun({ text: t.slice(1, -1), font: 'Consolas', size: 20 }));
    last = m.index + t.length;
  }
  if (last < text.length) out.push(new TextRun(text.slice(last)));
  return out;
}
const H1 = t => new Paragraph({ heading: HeadingLevel.HEADING_1, children: [new TextRun(t)] });
const H2 = t => new Paragraph({ heading: HeadingLevel.HEADING_2, children: [new TextRun(t)] });
const H3 = t => new Paragraph({ heading: HeadingLevel.HEADING_3, children: [new TextRun(t)] });
const bullet = t => new Paragraph({ numbering: { reference: 'bul', level: 0 }, children: runs(t), spacing: { after: 60 } });
let numRef = 0;
function numbered(items) {
  const ref = 'n' + (numRef++);
  numberingConfigs.push({ reference: ref, levels: [{ level: 0, format: LevelFormat.DECIMAL, text: '%1.', alignment: AlignmentType.LEFT,
    style: { paragraph: { indent: { left: 540, hanging: 360 } } } }] });
  return items.map(t => new Paragraph({ numbering: { reference: ref, level: 0 }, children: runs(t), spacing: { after: 60 } }));
}
const numberingConfigs = [{ reference: 'bul', levels: [{ level: 0, format: LevelFormat.BULLET, text: '\u2022', alignment: AlignmentType.LEFT,
  style: { paragraph: { indent: { left: 540, hanging: 360 } } } }] }];

function dims(file) {
  const s = execSync(`magick identify -format "%w %h" "${file}"`).toString().trim().split(' ');
  return [parseInt(s[0]), parseInt(s[1])];
}
let figNo = 0;
function image(file, maxW = 624, maxH = 560) {
  const [w, h] = dims(file);
  let sw = maxW, sh = Math.round(h * maxW / w);
  if (sh > maxH) { sh = maxH; sw = Math.round(w * maxH / h); }
  return new Paragraph({ alignment: AlignmentType.CENTER, keepNext: true, spacing: { before: 120, after: 60 },
    children: [new ImageRun({ type: 'png', data: fs.readFileSync(file), transformation: { width: sw, height: sh },
      altText: { title: path.basename(file), description: path.basename(file), name: path.basename(file) } })] });
}
const caption = t => new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 200 },
  children: [new TextRun({ text: t, italics: true, size: 20 })] });

// figure pair: raw then annotated
function figPair(name, title, intro, callouts, opts = {}) {
  figNo++;
  const n = figNo;
  const out = [H3(`Figure ${n}: ${title}`)];
  for (const t of [].concat(intro)) out.push(P(t));
  out.push(image(`${FIG}/${name}_raw.png`, 624, opts.maxH || 420));
  out.push(caption(`Figure ${n}a: ${title} (raw screenshot)`));
  if (callouts && callouts.length) {
    out.push(image(`${FIG}/${name}_ann.png`, 624, opts.maxH || 420));
    out.push(caption(`Figure ${n}b: ${title} (annotated; numbers match the list below)`));
    out.push(...numbered(callouts));
  }
  return out;
}
function figSingle(file, title, intro) {
  figNo++;
  const out = [H3(`Figure ${figNo}: ${title}`)];
  for (const t of [].concat(intro)) out.push(P(t));
  out.push(image(file, 624, 520));
  out.push(caption(`Figure ${figNo}: ${title}`));
  return out;
}

// tables
const border = { style: BorderStyle.SINGLE, size: 4, color: '999999' };
const borders = { top: border, bottom: border, left: border, right: border };
function table(widths, rows, header = true) {
  const total = widths.reduce((a, b) => a + b, 0);
  return new Table({
    width: { size: total, type: WidthType.DXA }, columnWidths: widths,
    rows: rows.map((r, i) => new TableRow({ tableHeader: header && i === 0, children: r.map((c, j) => new TableCell({
      borders, width: { size: widths[j], type: WidthType.DXA },
      shading: header && i === 0 ? { fill: 'D9E2F3', type: ShadingType.CLEAR, color: 'auto' } : undefined,
      margins: { top: 60, bottom: 60, left: 100, right: 100 },
      children: [new Paragraph({ children: header && i === 0 ? [new TextRun({ text: c, bold: true, size: 20 })]
        : runs(c).map(x => x), spacing: { after: 0 } })] })) })),
  });
}
const spacer = () => new Paragraph({ children: [], spacing: { after: 120 } });

// ---------- content ----------
const C = [];

// Title page
C.push(new Paragraph({ spacing: { before: 2400, after: 240 }, alignment: AlignmentType.CENTER,
  children: [new TextRun({ text: 'Strike Urbana', bold: true, size: 64, font: 'Arial' })] }));
C.push(new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 600 },
  children: [new TextRun({ text: 'Wii-style bowling in FPGA hardware', size: 36 })] }));
for (const t of ['ECE 385 Digital Systems Laboratory, Final Project Report', 'University of Illinois Urbana-Champaign, Fall 2026', '',
  '[Team member 1 name, NetID]', '[Team member 2 name, NetID]', '', 'Lab section: [section]    TA: [TA name]', 'Submitted: [date]'])
  C.push(new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 120 }, children: [new TextRun({ text: t, size: 26 })] }));
C.push(new Paragraph({ children: [new PageBreak()] }));

C.push(new Paragraph({ children: [new TextRun({ text: 'Contents', bold: true, size: 32 })], spacing: { after: 200 } }));
C.push(new TableOfContents('Contents', { hyperlink: true, headingStyleRange: '1-2' }));
C.push(P('(If the table of contents is empty, right-click it in Word and choose Update Field.)', { children: [new TextRun({ text: '(If the table of contents is empty, right-click it in Word and choose Update Field.)', italics: true, size: 18 })] }));
C.push(new Paragraph({ children: [new PageBreak()] }));

// 1 Introduction
C.push(H1('1  Introduction'));
C.push(P('Strike Urbana is a ten-pin bowling game that runs entirely in FPGA hardware on the Urbana board (Spartan-7 `xc7s50csga324-1`). The player swings a Wii Nunchuk like a bowling ball. The FPGA reads the Nunchuk over I\u00b2C, turns the swing into a throw (speed, hook and aim), simulates the ball and all ten pins with a fixed-point physics engine stepped at 240 Hz, and draws a pseudo-3D lane on an HDMI monitor at 640\u00d7480, 60 Hz, without a frame buffer.'));
C.push(P('The game has four modes, chosen from a row of title cards on the menu:'));
C.push(bullet('**Practice:** one bowler, ten frames.'));
C.push(bullet('**2 Players:** two bowlers alternate frames, with a shared score card.'));
C.push(bullet('**VS CPU:** a computer opponent (Easy, Medium or Hard). Before each throw it dry-runs candidate throws through the same physics engine, without drawing them, and bowls the best line it found.'));
C.push(bullet('**Chaos:** seven short levels with a goal each (for example 18 points in 3 shots), 3 lives, and lane hazards such as ice, crosswind and a low wall. Some levels need a tool: a jump button, or a power-up coin floating on the lane (guardrails, heavy ball, super spin, big ball).'));
C.push(P('The project grew through twelve hardware revisions. Revisions 1 to 8 built the input, physics, renderer and game flow; rev9 and rev10 tuned the feel and cut area; rev11 added mode cards and Chaos mode; rev12 rebuilt Chaos mode around tools and made the design fit the chip again. This report describes the final revision (rev12).'));
C.push(P('All figures in this report are screenshots of the Vivado 2022.2 GUI: simulation waveforms from the xsim waveform viewer, and the elaborated schematic, block design, IP configuration, I/O planning and implementation views. Each waveform is shown twice: the raw screenshot, then the same screenshot with numbered boxes, which the text below it explains.'));

// 2 Overview
C.push(H1('2  System overview'));
C.push(H2('2.1  How a throw flows through the hardware'));
C.push(P('Everything in the game runs on the 25.2 MHz pixel clock from the clocking wizard. A one-cycle `game_ce` pulse once per video frame (60 Hz) advances the game logic; the physics engine runs 4 substeps per frame (240 Hz).'));
C.push(...numbered([
  '**Input.** `nunchuk_reader` polls the Nunchuk over open-drain I\u00b2C at about 200 Hz and outputs the 10-bit X/Y/Z accelerometer values, the joystick and the C and Z buttons, with a `valid` pulse after each good packet.',
  '**Swing detection.** `nunchuk_swing` watches the accelerometer while Z is held. The peak of |a| during the forward swing sets the speed (12 to 22 mph), wrist roll at release sets the spin (hook), and sideways pull nudges the aim. It emits `throw_pulse` with these values.',
  '**Game control.** `bowling_game` is the mode and stage state machine (menu, setup, roll, result, sweep, replay, game over, CPU think, Chaos level cards). It keeps the ten-frame score, moves the camera, runs the CPU opponent and the Chaos levels, and starts the physics engine with the throw parameters.',
  '**Physics.** `bowling_physics` steps the ball and ten pins: rolling with oil-dependent hook and drag, ball\u2013pin and pin\u2013pin collisions, pins wobbling and falling, gutters and kickback walls, and in Chaos mode ice, wind, walls, jumps and power-ups. It reports the pin poses, the standing-pin mask and events (ball hit, pin fall).',
  '**Video.** `vga_controller` makes the 640\u00d7480 scan position and syncs. `bowling_renderer` computes the colour of each pixel as the beam reaches it (lane, ball, pins, bowler, Chaos hazards), and `bowling_hud` overlays the text, score card, menu cards and banners. The HDMI encoder IP (`hdmi_tx_0`) serialises the 12-bit colour to TMDS.',
  '**Sound.** `bowling_audio` plays a rolling sound, result clips (strike, spare, gutter) and background music from block-RAM sample ROMs as a PWM signal on the audio jack.',
  '**Processor.** The MicroBlaze block design from Lab 6 is kept (USB host interface, UART, timer). The game itself does not depend on software.',
]));
C.push(H2('2.2  Top-level block diagram'));
C.push(P('The top level (`bowling_top`) instantiates twelve blocks. Figure 1 is the Vivado elaborated-design schematic of those blocks, drawn with `show_schematic` on the non-primitive cells of the elaborated design. Vivado does not print the instance names at this zoom level, so the annotated copy labels each block with its instance name and module.'));
C.push(...figPair('v_blocks', 'Top-level block diagram (Vivado elaborated schematic, 12 blocks)', [], [
  '**game** (`bowling_game`): the largest block on the left of the picture. Most other blocks connect to it: it takes the throw from the swing detector, drives the physics engine, and feeds the score, stage and camera to the renderer and HUD.',
  '**hud** (`bowling_hud`): score card, text, menu cards and banners. Its wide input bus is the score card state from the game.',
  '**physics** (`bowling_physics`): ball and ten pins. Its output bus (pin positions, tilts, states, ball position) goes to the renderer.',
  '**renderer** (`bowling_renderer`): computes each pixel and mixes in the HUD colour.',
  '**controller** (`nunchuk_reader`): I\u00b2C master for the Nunchuk.',
  '**swing** (`nunchuk_swing`): turns the accelerometer stream into a throw.',
  '**diagnostics** (`accel_display`): button synchroniser and debouncer (the 7-segment readout was removed in rev12 to save area).',
  '**clk_wiz** and **mb_block_i**: the clocking wizard (25.2 MHz and 126 MHz) and the MicroBlaze block design.',
  '**vga** (`vga_controller`): scan counters and sync pulses.',
  '**audio** (`bowling_audio`): sound effects and music, PWM out.',
  '**vga_to_hdmi** (`hdmi_tx_0`): HDMI encoder IP.',
], { maxH: 470 }));
C.push(...figSingle(`${FIG}/v_schematic_top_raw.png`, 'Elaborated design schematic of bowling_top (49 cells including I/O buffers and glue logic)',
  'For completeness, Figure 2 is the full elaborated schematic Vivado opens for the top level, including the I/O buffers, the reset and button glue logic and the HDMI output buffers around the twelve blocks.'));

// 3 Modules
C.push(H1('3  Module descriptions'));
C.push(P('This section describes each module of the final design: its inputs and outputs and what it does. Signal widths are given where they matter. Positions are fixed point with 16 fractional bits, in inches (1 unit = 1/65536 in), unless stated otherwise.'));
const mods = [
  ['bowling_top', 'Board pins: `Clk` (100 MHz), `reset_rtl_0`, `bowl_button[2:0]`, Nunchuk SCL/SDA, USB SPI and interrupt, UART, audio `spkl`/`spkr`; outputs HDMI TMDS pairs, 7-segment pins (kept dark).',
    'Top level. Instantiates the clocking wizard, the MicroBlaze block design, the VGA controller and HDMI encoder, and the game blocks, and connects them. Makes the one-per-frame `game_ce` pulse from the scan position.'],
  ['nunchuk_reader', 'In: `clk`, `rst`, open-drain SCL/SDA. Out: `valid`, `sample_tick`, `c_down`, `z_down`, `joy_x[7:0]`, `joy_y[7:0]`, `accel_x/y/z[9:0]`, `packet_errors[15:0]`.',
    'I\u00b2C master. Initialises the Nunchuk (unencrypted mode: writes F0\u219255 and FB\u219200), then repeatedly writes register 00 and reads 6 bytes at about 200 Hz. Decodes the 10-bit accelerometer values and buttons, rejects bad packets, counts NACKs and starts over after an error. SCL is about 100 kHz, made by a clock-enable counter.'],
  ['nunchuk_swing', 'In: `enable`, `valid`, `sample_tick`, `z_down`, `joy_x`, `accel_x/y/z`. Out: `throw_pulse`, `drop_pulse`, `cancel_pulse`, `speed[16:0]`, `spin[7:0]`, `pull[7:0]`, `quality[1:0]`, `power[5:0]`, `swing_state[1:0]`, live meters for the HUD.',
    'Swing detector. State 0 idle, 1 grip (Z held, back swing), 2 forward swing. Computes |a| with a square-root-free magnitude estimate, keeps the peak during the forward swing and maps it to 12\u201322 mph. Wrist roll at release, measured from the X/Z tilt, gives the spin; sideways acceleration gives a small aim pull. Matches the Python model in `models/`.'],
  ['bowling_game', 'In: `game_ce`, play buttons, Nunchuk buttons and joystick, the throw from `nunchuk_swing`, physics status (`busy`, `done`, standing mask, ball position, events). Out: physics commands (`ph_start`, `ph_step`, start x, angle, speed, spin, seed, standing pins, oil, Chaos hazards), `stage[3:0]`, camera, aim, score card, Chaos state.',
    'Game controller. Stage FSM: MENU 0, SETUP 1, ROLL 2, RESULT 3, REPLAY 4, DROP 5, SWEEP 6, OVER 7, THINK 8, LINTRO 9 and LEND 10 (Chaos level intro and end). Ten-frame scoring with strikes and spares, two bowlers, CPU opponent (THINK runs headless dry runs and keeps the best candidate), Chaos levels with goals, lives, stars and tools. Sends four physics substeps per frame.'],
  ['bowling_physics', 'In: `start`, `step`, throw parameters (`x0`, `angle`, `speed`, `spin_in`, `seed`), `standing_in`, oil length, Chaos controls (jump, iron pins, narrow lane, hazards, wind, wall, power-up). Out: `busy`, `done`, ball position/height/spin, all ten pin positions, states, tilts and fall directions, `standing_mask[9:0]`, `ev_ball_hit`, `ev_pin_fall`, `ev_wall`.',
    'Physics engine. A multi-cycle FSM does one substep in about 180\u2013190 clocks: ST_P0 updates the pins, the Q states compute pair geometry (with a 29-step restoring divider for normalisation), ST_PP loops over every pin pair and ST_BP handles ball\u2013pin contact. Uses one DSP-based multiplier, shared. With Chaos off it is bit-exact against `models/physics_model.py`.'],
  ['bowling_renderer', 'In: scan position `draw_x/y`, `frame_ce`, the physics state, `stage`, camera, aim, Chaos state, `hud_mode`, `hud_rgb`. Out: `red/green/blue[3:0]`, `standing_view`.',
    'Racing-the-beam pseudo-3D renderer. In vertical blank a small FSM projects the ball, pins, bowler and Chaos objects to the screen, sharing one divider and one square root. During the visible lines, per-row and per-pixel units compute the lane (perspective-correct wood texture), gutters, the ball (shaded ellipse with spin marks), the ten pins (standing or tilted capsules), the bowler sprite and hazards, and pick the front-most colour. No frame buffer is used.'],
  ['bowling_hud', 'In: scan position, `stage`, mode, score card marks and totals, last throw stats, swing meters, Chaos state. Out: `hud_mode[1:0]`, `hud_rgb[11:0]`.',
    'Heads-up display. Text from a glyph ROM and a text ROM at 1\u00d7, 2\u00d7 and 4\u00d7 scale (one shared glyph port), the score card, mode cards with real rendered thumbnails, banners (STRIKE, SPARE, GUTTER, LEVEL CLEAR), the swing power meter and icons. `hud_mode` tells the renderer whether to show the HUD colour opaque, blended or not at all.'],
  ['bowling_audio', 'In: `rolling`, `music_enable`, `result_cue[1:0]`. Out: `pwm`.',
    'Sound. 8-bit samples from block-RAM ROMs, played as PWM: effect clips (packed back to back) at 12 kHz and music at 8 kHz. The result cue starts a clip; the rolling sound loops while the ball is on the lane.'],
  ['accel_display', 'In: `game_ce`, `valid`, `buttons[2:0]`, accelerometer values. Out: `play_buttons[1:0]`, 7-segment outputs.',
    'Synchronises and debounces the board buttons (fallback controls without a Nunchuk). The accelerometer readout on the 7-segment displays was removed in rev12 to save area.'],
  ['vga_controller', 'In: pixel clock, reset. Out: `hs`, `vs`, `active_nblank`, `drawX[9:0]`, `drawY[9:0]`.', 'Course-provided 640\u00d7480 at 60 Hz timing generator (800\u00d7525 total).'],
  ['hdmi_tx_0 (IP)', 'In: `pix_clk`, `pix_clkx5`, `pix_clk_locked`, `rst`, `red/green/blue[3:0]`, `hsync`, `vsync`, `vde`. Out: TMDS clock and data pairs.', 'Course-provided HDMI/DVI encoder: 8b/10b TMDS encoding and 10:1 serialisation using the 126 MHz (5\u00d7) clock.'],
  ['clk_wiz_0 (IP)', 'In: 100 MHz `clk_in1`, `reset`. Out: `clk_out1` 25.2 MHz, `clk_out2` 126 MHz, `locked`.', 'Xilinx clocking wizard (MMCM) for the pixel and serialiser clocks.'],
  ['microblaze (BD)', 'Board clock and reset, USB SPI and GPIO, UART.', 'Lab 6 MicroBlaze system: 100 MHz MicroBlaze with local memory, AXI interconnect, GPIO, timer, Quad SPI for the USB host chip, UART Lite and interrupt controller.'],
];
C.push(table([1700, 3700, 3960], [['Module', 'Inputs / outputs', 'Description'], ...mods.map(m => [`\`${m[0]}\``, m[1], m[2]])]));
C.push(spacer());
C.push(H2('3.1  Fixed-point formats and key constants'));
C.push(P('The physics engine works in inches with 16 fractional bits (Q16). The lane is 41.5 in wide; the head pin sits 60 ft (720 in) from the foul line; the ball radius is 4.25 in (8.5 in ball) and the pin belly radius 4.766 in. Speeds are in Q16 inches per substep: 12 mph is 57,671, 17 mph is 81,701 and 22 mph is 105,731. Unit vectors and pin tilts use Q14. The oil pattern ends at 40 ft (house pattern) with a 5 ft transition, after which the hook strength rises from 5 to 120. These constants are in `rtl/bowling_pkg.sv` and are shared with the Python model.'));

// 4 platform
C.push(H1('4  Hardware platform: block design, IP and I/O'));
C.push(P('Figures 3 to 7 show the parts of the design that come from Vivado IP: the MicroBlaze block design, the two IP cores in the video path and their settings, and the package pins used.'));
C.push(...figPair('v_block_design', 'MicroBlaze block design (IP Integrator)', 'The processor system is the Lab 6 block design. It runs on its own 100 MHz clock from `clk_wiz_1` and connects to the rest of the design only through the board pins it owns (USB SPI and GPIO, UART). The game logic does not use it, but it is kept so the USB keyboard path and the UART still work.', [
  '**MicroBlaze CPU**, 100 MHz, with debug module.',
  '**Local memory** (LMB BRAM) for the program.',
  '**AXI interconnect**: connects the CPU to the peripherals.',
  '**Interrupt controller** for the timer, SPI, UART and USB interrupt.',
  '**clk_wiz_1**: the block design\u2019s own clock wizard (100 MHz).',
  '**Processor reset** block.',
  '**MDM** debug module.',
  '**AXI GPIO** blocks for the USB keycodes and the USB chip reset and interrupt.',
  '**AXI timer**.',
  '**Quad SPI** to the MAX3421E USB host chip.',
  '**UART Lite** to the host PC.',
], { maxH: 330 }));
C.push(...figSingle(`${FIG}/v_ip_symbols_raw.png`, 'Clocking wizard and HDMI encoder IP symbols',
  'Figure 4 shows the symbols of the two IP cores on the video path, placed in a scratch block design so the IP can be shown and re-customised. `clk_wiz_0` makes the pixel clock (`clk_out1`) and the 5\u00d7 serialiser clock (`clk_out2`); `hdmi_tx_0` takes the 4-bit colour channels and syncs and drives the TMDS output (`hdmi_tx`).'));
C.push(...figPair('v_ip_clkwiz', 'Clocking wizard configuration (Output Clocks page)', 'The Re-customize IP dialog of `clk_wiz_0`. The pixel clock for 640\u00d7480 at 60 Hz needs 25.175 MHz; the MMCM gives 25.2 MHz exactly from the 100 MHz input, which monitors accept. TMDS sends 10 bits per pixel clock, and the encoder uses DDR output, so it needs 5\u00d7 the pixel clock.', [
  '`clk_out1` requested 25.200 MHz, actual 25.20000 MHz (pixel clock, all game logic). `clk_out2` requested 126.000 MHz, actual 126.00000 MHz (5\u00d7, for the TMDS serialiser).',
], { maxH: 400 }));
C.push(...figPair('v_ip_hdmi', 'HDMI/DVI encoder configuration', 'The Re-customize IP dialog of `hdmi_tx_0`.', [
  'Red, green and blue channel widths are 4 bits each (12-bit colour, matching the renderer output), and the mode is HDMI.',
], { maxH: 400 }));
C.push(...figPair('v_io_package', 'I/O planning: package view and I/O ports', 'The I/O Planning layout of the elaborated design. The package view marks the pins the design uses on the 324-ball package; the I/O Ports table lists each port with its bank and I/O standard from the constraint files (`constraints/`).', [
  'Used package pins. The coloured squares near the middle are the HDMI TMDS pairs and the clock-capable inputs.',
  'I/O ports: the board clock, USB and button pins are LVCMOS33 in bank 14, the reset is LVCMOS25 in bank 35, and the HDMI pairs use TMDS_33.',
], { maxH: 470 }));

// 5 verification
C.push(H1('5  Simulation and verification'));
C.push(P('Every major block has a self-checking testbench. The tests below were run in the Vivado 2022.2 simulator (xsim); the waveforms are screenshots of the xsim waveform viewer. The same testbenches also run under Icarus Verilog in `sim/run_regressions.ps1`.'));
C.push(table([2600, 3200, 3560], [
  ['Testbench', 'Unit under test', 'Result'],
  ['`physics_xcheck_tb`', '`bowling_physics`', '200 random throws bit-exact against the Python golden model (Chaos off)'],
  ['`nunchuk_reader_tb`', '`nunchuk_reader` + Nunchuk I\u00b2C model', 'PASS: init, reads, decode and NACK recovery'],
  ['`swing_replay_tb`', '`nunchuk_swing`', 'Speeds match the model; 12 spin mismatches from a stale model file (Section 7.3)'],
  ['`game_flow_tb`', '`bowling_game` + physics', 'VS CPU game finishes; P1 15, CPU 17 (expected)'],
  ['`cpu_think_tb`', '`bowling_game` THINK', 'CPU dry runs finish and pick a line (rev10 hang fixed)'],
  ['`chaos_flow_tb`', 'Chaos mode', 'Scripted throws clear levels 1\u20135, including the jump; 6 and 7 need tools the script does not aim for'],
  ['`renderer_frame_tb`', '`bowling_renderer` + HUD', 'Writes full frames as images; compared against the previous revision'],
  ['`audio_equiv_tb`', '`bowling_audio`', '0 PWM and 0 sample mismatches between the packed ROM and the rev9 ROM'],
]));
C.push(spacer());

C.push(H2('5.1  Physics engine against the golden model'));
C.push(P('`physics_xcheck_tb` reads throw vectors produced by `models/gen_vectors.py`, starts the engine, steps it substep by substep like the game does, and compares the ball and every pin with the Python model after each substep. Any difference fails the test. Figures 8 to 10 zoom in from two whole throws to a single substep.'));
C.push(...figPair('w_phys_A', 'Physics: two throws (0 to 1,010 \u00b5s)', 'The first 1,010 \u00b5s of the run. Throw 1 ends at about 700 on the time axis and throw 2 starts; throw 2 is a strike.', [
  '`done` marks the end of throw 1, and `start` launches throw 2 one cycle later with new inputs (`x0`, `spin`, `speed`).',
  '`ball_x` and `ball_y` in analog view: `ball_y` (distance down the lane) climbs almost linearly, while `ball_x` stays flat on the oil and then curves once the ball reaches the dry back end: that is the hook.',
  '`ev_ball_hit` and `ev_pin_fall` pulse at each contact once the ball reaches the pins.',
  '`standing_mask` goes from 1111111111 to 0000000000: all ten pins down, a strike.',
  'The `step` pulses are evenly spaced while only the ball moves. After impact each substep takes longer because the pair loop has pins to process.',
]));
C.push(...figPair('w_phys_B', 'Physics: impact of throw 2', 'Zoom on throw 2 around the moment the ball reaches the pins.', [
  'One `step` request and one `busy` period per 240 Hz substep. After the first contact `busy` gets longer.',
  'First ball\u2013pin contact (`ev_ball_hit`).',
  'Pins leave `standing_mask` one at a time as they fall.',
  'The pin-pair loop counters `pi` and `pj` start sweeping once pins are moving.',
  '`spin_q` decays from 15,168 to 14,466 as friction removes spin.',
]));
C.push(...figPair('w_phys_C', 'Physics: one substep at clock level', 'Zoom on one substep while pins are moving. Each label in `st` is one state of the engine FSM.', [
  'One substep: a single-cycle `step` pulse, then `busy` for 182 clocks (1.82 \u00b5s at the 100 MHz testbench clock; 7.2 \u00b5s at the 25.2 MHz pixel clock, far below the 4.17 ms substep period).',
  '`ST_P0` updates each pin, then the pair-geometry states (`Q11`, `Q12A`/`Q12B`) normalise the contact direction with a 29-step restoring divider.',
  'The ball hits the head pin; the pin starts to fall.',
  'Bit 0 of `standing_mask` clears.',
  '`ST_PP` loops over every (pi, pj) pin pair to resolve pin\u2013pin collisions.',
]));

C.push(H2('5.2  Nunchuk I\u00b2C reader'));
C.push(P('`nunchuk_reader_tb` connects the reader to a behavioural Nunchuk: an I\u00b2C slave that ACKs its address, accepts register writes and returns a known 6-byte report. The testbench checks the decoded values, then makes the slave NACK once to check error recovery. SCL timing is scaled down for simulation.'));
C.push(...figPair('w_i2c_A', 'I\u00b2C: initialisation, one read and a NACK', 'The whole test.', [
  'Initialisation: three write transactions, address A4 (0x52 write) followed by F0 55, FB 00 and 00.',
  'A read: address A5 (0x52 read) and 6 data bytes from the Nunchuk model.',
  'The decoded report: `joy_x` 200, accelerometer 73 / 210 / 347, C pressed.',
  'NACK test: the slave refuses its address, `packet_errors` counts it and the reader starts over.',
]));
C.push(...figPair('w_i2c_B', 'I\u00b2C: the 6-byte read', 'Zoom on the read transaction.', [
  'Byte 0: address A5 sent by the FPGA.',
  'The ACK bit after each byte (SDA held low by the receiver).',
  'The six data bytes, driven by the Nunchuk model (`slave_low` pulls SDA low).',
  'After the last byte `valid` rises and the outputs update.',
]));
C.push(...figPair('w_i2c_C', 'I\u00b2C: one data byte bit by bit', 'Zoom on the first data byte.', [
  'SDA reads 1 1 0 0 1 0 0 0 = 0xC8 = 200, the joystick X value.',
  '`bit_index` counts 7 down to 0: MSB first, sampled on SCL rising edges.',
  'The FPGA ACKs (drives SDA low) because more bytes follow; after byte 6 it NACKs to end the read.',
  'SCL period (scaled down in simulation; about 100 kHz on the board).',
]));

C.push(H2('5.3  Swing detection'));
C.push(P('`swing_replay_tb` replays a real swing recorded from the team\u2019s Nunchuk (200 Hz accelerometer samples from the UART log) into `nunchuk_swing` and compares each throw with the Python model\u2019s output in `swing_expect.txt`.'));
C.push(...figPair('w_swing', 'Swing detector on a recorded swing', 'One recorded swing, from grip to release.', [
  'Z is held: the swing is armed.',
  'The raw accelerometer X, Y and Z at 200 Hz, shown as analog traces.',
  '`swing_state` goes 0 idle \u2192 1 grip \u2192 2 forward swing \u2192 0.',
  'The peak of |a| during the forward swing sets the speed.',
  'At release `throw_pulse` fires with speed 87,368 (about 18 mph), spin \u2212127 (full hook), pull \u22122 and quality 2. This throw matches the model exactly.',
]));

C.push(H2('5.4  Game flow and scoring'));
C.push(P('`game_flow_tb` connects `bowling_game` to the real physics engine and plays a VS CPU game with scripted throws. To keep the run short, `game_ce` (one tick per video frame) is shortened to 40 \u00b5s. The testbench checks the final scores: P1 15 and CPU 17.'));
C.push(...figPair('w_game_A', 'Game flow: several balls of a VS CPU game', 'About 80 ms of simulated time, several frames of play.', [
  '`stage` for each ball: 2 ROLL \u2192 3 RESULT \u2192 6 SWEEP \u2192 1 SETUP. For the CPU, stage 8 THINK comes first.',
  'After P1 bowls two balls the turn passes to the CPU.',
  'The standing pins left for ball 2.',
  'Running totals: P1 7, CPU 8 at this point.',
  '`ball_y` rolls down the lane and `cam_y` follows it; both reset for the next ball.',
]));
C.push(...figPair('w_game_B', 'Game flow: starting a throw', 'Zoom on the start of one throw.', [
  '`game_ce`: one tick per (shortened) video frame.',
  'A board-button press (the fallback when no Nunchuk is connected).',
  '`ph_start` launches the physics engine and `stage` goes 1 \u2192 2.',
  'After each tick the game requests four physics substeps (`ph_step`).',
]));

C.push(H2('5.5  CPU opponent'));
C.push(P('`cpu_think_tb` plays until the CPU\u2019s turn and watches the THINK stage. The CPU picks candidate throws, runs each one through the physics engine without drawing it (a headless dry run), keeps the best and then bowls it for real. This test was added in rev10 after a bug where queued substeps after a finished dry run left THINK waiting forever.'));
C.push(...figPair('w_cpu_A', 'CPU opponent: P1 throws, then THINK', 'The whole test.', [
  'P1 bowls two real throws.',
  '`stage` 8: THINK.',
  'The candidate counter steps through the candidates.',
  'The physics engine runs each candidate as a headless dry run.',
]));
C.push(...figPair('w_cpu_B', 'CPU opponent: dry runs', 'Zoom on THINK.', [
  'The candidate throws are dry-run one after another.',
  'Best so far: candidate 4, 10 pins.',
  '`display_hold` freezes the picture while the engine is busy with dry runs, so the screen does not show them.',
  'The real throw on the chosen line.',
]));

C.push(H2('5.6  Chaos mode'));
C.push(P('`chaos_flow_tb` plays Chaos mode from level 1 with scripted throws, through the level cards, the shots and the clear/fail cards. Scripted throws clear levels 1 to 5, including the jump over the wall on level 3.'));
C.push(...figPair('w_chaos_A', 'Chaos mode: levels 1 to 3', 'About 180 ms of simulated time.', [
  'Three levels in a row (`clevel` 0, 1, 2).',
  'Progress against the goal: 20 of 15, 23 of 18 and 19 of 18, each level cleared.',
  '`lend_ok`: the level-end card shows LEVEL CLEAR.',
  'On level 3 (Hop Over) `jump_en` enables the jump.',
  '`ball_z` rises on each jump.',
]));
C.push(...figPair('w_chaos_B', 'Chaos mode: a jump over the wall', 'Zoom on one shot of level 3.', [
  'The jump button is pressed while the ball rolls.',
  '`ph_jump` pulses to the physics engine.',
  '`ph_jumped` stays set for the rest of the shot (the HUD shows JUMP USED).',
  '`ball_z` goes up and comes back down under gravity, clearing the wall.',
  'The shot is counted: 7 pins, progress 7 of 18.',
]));

C.push(H2('5.7  Renderer'));
C.push(P('`renderer_frame_tb` drives the renderer and HUD with a scan counter and a game state, and writes each frame as an image. Because the frame is computed while the beam scans, the waveform shows the colour outputs changing every pixel. The run was recorded in batch mode (`log_wave`, then `run`) and opened in the waveform viewer.'));
C.push(...figPair('w_render_A', 'Renderer: one frame', 'One frame (about 4.2 ms at 640\u00d7480 timing).', [
  'During the visible lines `red`, `green` and `blue` change every pixel clock.',
  '`frame_ce` at line 480, the start of vertical blank.',
  'The per-frame setup FSM (`fst`) runs in vertical blank, using the shared divider (`div_go`/`div_done`) and square root (`sq_go`/`sq_done`).',
  'Where `hud_mode` is not 0 the HUD colour is mixed in.',
]));
C.push(...figPair('w_render_B', 'Renderer: vertical blank', 'Zoom on lines 462 to 500.', [
  'The line counter `dy`.',
  '`frame_ce` at `dy` = 480.',
  'The setup FSM takes about 8 lines, well inside the 45-line vertical blank.',
  'The last visible lines of the frame.',
]));
C.push(...figPair('w_render_C', 'Renderer: one scanline', 'Zoom on a few scanlines.', [
  'One scanline is 800 clocks (640 visible plus horizontal blank).',
  'Lane texture: the colour changes from pixel to pixel.',
  'Flat regions such as the gutter: no change.',
  'No setup work happens inside a line: every pixel comes from per-pixel units, with no frame buffer.',
]));

C.push(H2('5.8  Audio'));
C.push(P('In rev10 the effect clips were packed back to back into smaller ROMs to save block RAM. `audio_equiv_tb` runs the rev9 audio block and the packed version side by side with the same cues and compares their PWM outputs every clock.'));
C.push(...figPair('w_audio_A', 'Audio: packed ROM against the rev9 ROM', 'The cue sequence.', [
  'The rolling clip plays.',
  '`result_cue` pulses 1, 2 and 3 start the strike, spare and gutter clips.',
  '`pwm_new` (packed ROM) and `pwm_ref` (rev9 ROM) are identical: 0 mismatches.',
], { maxH: 240 }));
C.push(...figPair('w_audio_B', 'Audio: PWM detail', 'Zoom on a few samples.', [
  'The two PWM pulse trains are identical.',
  'The pulse width is the 8-bit sample value.',
], { maxH: 240 }));

// 6 statistics
C.push(H1('6  Design statistics'));
C.push(P('Figures 26 to 29 are the Vivado reports of the routed design. Results of the final build (rev12, `build_rev12.tcl`: `AreaOptimized_high` synthesis, `ExploreArea` optimisation, default place and route) on the `xc7s50csga324-1`.'));
C.push(table([4680, 4680], [
  ['Statistic', 'Value'],
  ['LUTs', '29,773 of 32,600 (91.3%)'],
  ['Flip-flops (DFF)', '22,521 of 65,200 (34.5%)'],
  ['Latches', '0'],
  ['Block RAM', '57.5 of 75 tiles (76.7%)'],
  ['DSP48E1', '27 of 120'],
  ['Pixel clock', '25.2 MHz (39.683 ns period)'],
  ['Setup worst negative slack', '+0.711 ns (timing met)'],
  ['Maximum frequency, pixel-clock domain', 'about 26.2 MHz (1 / (39.683 \u2212 0.711) ns)'],
  ['Maximum frequency, MicroBlaze domain', 'about 107.7 MHz'],
  ['Total on-chip power', '0.550 W'],
  ['Dynamic power', '0.475 W'],
  ['Device static power', '0.076 W'],
]));
C.push(spacer());
C.push(P('LUTs per block (rev12): renderer 12,791, physics 7,908, game 2,638, HUD 498. Almost a third of the chip is the physics engine and almost half is the renderer. The renderer is large because it has no frame buffer: every object has its own per-pixel unit (17 ellipse units and 11 pin units).'));
C.push(...figPair('v_util', 'Utilization report of the routed design (by hierarchy)', 'The Utilization report of the routed rev12 checkpoint, on its Hierarchy page: one row per top-level block.', [
  'The whole design: 29,773 LUTs (91% of 32,600), 22,521 flip-flops, 57.5 block RAM tiles and 27 DSPs.',
  'The renderer is the largest block at 12,791 LUTs.',
  'The physics engine uses 7,908 LUTs and 5 DSPs.',
  'Most of the block RAM (36 tiles) holds the audio samples.',
], { maxH: 300 }));
C.push(...figPair('v_timing', 'Timing summary of the routed design', 'The Design Timing Summary of the routed checkpoint.', [
  'Worst setup slack is +0.711 ns, with 0 failing endpoints.',
  'Worst hold slack is +0.028 ns.',
  'All user-specified timing constraints are met.',
], { maxH: 300 }));
C.push(...figPair('v_power', 'Power report of the routed design', 'The vectorless power estimate of the routed checkpoint.', [
  'Total on-chip power is 0.55 W.',
  'Dynamic power is 0.475 W, 86% of the total.',
  'The largest dynamic part is the MMCMs (0.202 W): two clock wizards, including the 126 MHz serialiser clock.',
  'Device static power is 0.076 W.',
], { maxH: 400 }));
C.push(...figPair('v_device', 'Device view of the routed design, by module', 'The Device view of the routed checkpoint. Each block’s cells were coloured with Vivado’s `highlight_objects` command so the placement of each module is visible.', [
  'The renderer (red) fills most of the top half of the chip.',
  'The physics engine (yellow) sits in the middle right.',
  'The game controller (green) sits below the physics engine.',
  'The HUD (magenta) and VGA controller (blue) are at the bottom left.',
  'The MicroBlaze system (cyan) is at the bottom right.',
  'The swing detector (orange) is next to the MicroBlaze system.',
], { maxH: 520 }));

// 7 history and problems
C.push(H1('7  Development history and problems'));
C.push(H2('7.1  Revisions'));
C.push(table([1300, 8060], [
  ['Revision', 'Main changes'],
  ['rev1\u2013rev4', 'Nunchuk I\u00b2C reader, swing detector with UART telemetry (SwingLab tool to record and label swings), first physics engine and lane renderer.'],
  ['rev5\u2013rev8', 'Full pin physics with pin\u2013pin collisions, the Python golden model and bit-exact cross-check, ten-frame scoring, HUD, audio, CPU opponent, replay.'],
  ['rev9', 'Feel tuning: hook strength, more sensitive wrist roll, speed range 12\u201322 mph.'],
  ['rev10', 'CPU THINK hang fixed; wood texture and shaded bowler; new banners and score card; area cut by packing the audio ROMs and sharing the glyph port.'],
  ['rev11', 'Mode cards with real rendered thumbnails; first Chaos mode (8 levels, power-up spinner, hazards).'],
  ['rev12', 'Chaos rebuilt around tools (7 levels: jump, guardrails, heavy ball, super spin, big ball). Fit the chip again after the first build needed 34,055 LUTs.'],
]));
C.push(spacer());
C.push(H2('7.2  Problems we hit'));
C.push(bullet('**Area.** The first rev12 build needed 34,055 LUTs, more than the 32,600 on the chip. We removed three levels and the hardware only they used (ramp, split ball, a second wall, moving wall, sand), hazards no level used, the UART telemetry logger and the 7-segment readout, and made the coin a plain tinted coin. The result is 29,773 LUTs.'));
C.push(bullet('**Timing.** Slack shrank as the renderer grew (+1.614 ns in rev9, +0.854 ns in rev10, +0.711 ns in rev12). In rev10 several multipliers were moved from LUTs into DSP blocks (21 to 25 DSPs), and synthesis uses the area-optimised strategy so the router has room.'));
C.push(bullet('**CPU hang.** A dry run could finish with physics substeps still queued, and THINK waited for a count that never reached zero. Queued steps are now dropped when a run finishes (rev10, `cpu_think_tb`).'));
C.push(bullet('**No gyro.** The Nunchuk has only an accelerometer, so spin comes from the wrist-roll angle at release, estimated from gravity, and speed from the peak acceleration.'));
C.push(H2('7.3  Known issues'));
C.push(bullet('`swing_replay_tb` reports 12 mismatches, all in spin. In rev9 `ROLL_FULL` changed from 32 to 24 in `bowling_pkg.sv` to make the wrist roll more sensitive, but the Python swing model still uses the old value, so `swing_expect.txt` is out of date. Speeds still match, and so does the throw in Figure 14. The fix is to update the model and regenerate the file.'));
C.push(bullet('`accel_display_tb` fails since the 7-segment readout was removed in rev12; the test should be reduced to the button path.'));
C.push(bullet('Rev12 has been verified in simulation but not yet tested on the board.'));

// 8 conclusion
C.push(H1('8  Conclusion'));
C.push(P('Strike Urbana turns a Wii Nunchuk swing into a bowling throw, simulates the ball and pins with a physics engine that matches a Python model bit for bit, and draws the lane with a racing-the-beam renderer, all in hardware on a Spartan-7. The final build uses 91% of the LUTs and meets timing at 25.2 MHz with 0.711 ns to spare. The physics model, the swing detector and the CPU opponent were the hardest parts; the cross-check against the golden model made it possible to change the physics many times without breaking it.'));

// 9 AI
C.push(H1('9  Use of AI assistance'));
C.push(P('As the course AI policy requires: an AI assistant (Claude, by Anthropic) helped with parts of this project. Each source file it helped with says so in a header comment. For this report it wrote the scripts that compile the testbenches and open them in the Vivado simulator (`sim/wave_gui.sh`, `sim/waves/`), captured the Vivado and xsim windows as screenshots, drew the numbered boxes on copies of those screenshots (`docs/report_figs/annotate.py`) and drafted the text. The team reviewed the figures and text. [Team: edit this section to describe your own use accurately.]'));

const doc = new Document({
  creator: 'Strike Urbana team', title: 'Strike Urbana: ECE 385 Final Project Report',
  styles: {
    default: { document: { run: { font: 'Arial', size: 22 } } },
    paragraphStyles: [
      { id: 'Heading1', name: 'Heading 1', basedOn: 'Normal', next: 'Normal', quickFormat: true,
        run: { font: 'Arial', size: 32, bold: true, color: '1F3864' }, paragraph: { spacing: { before: 360, after: 160 }, keepNext: true, outlineLevel: 0 } },
      { id: 'Heading2', name: 'Heading 2', basedOn: 'Normal', next: 'Normal', quickFormat: true,
        run: { font: 'Arial', size: 26, bold: true, color: '2F5496' }, paragraph: { spacing: { before: 240, after: 120 }, keepNext: true, outlineLevel: 1 } },
      { id: 'Heading3', name: 'Heading 3', basedOn: 'Normal', next: 'Normal', quickFormat: true,
        run: { font: 'Arial', size: 22, bold: true, color: '333333' }, paragraph: { spacing: { before: 240, after: 80 }, keepNext: true, outlineLevel: 2 } },
    ],
  },
  numbering: { config: numberingConfigs },
  sections: [{
    properties: { page: { size: { width: 12240, height: 15840 }, margin: { top: 1440, bottom: 1440, left: 1440, right: 1440 } } },
    footers: { default: new Footer({ children: [new Paragraph({ alignment: AlignmentType.CENTER, children: [new TextRun({ children: [PageNumber.CURRENT], size: 18 })] })] }) },
    children: C,
  }],
});
Packer.toBuffer(doc).then(b => { fs.writeFileSync(OUT, b); console.log('wrote', OUT, b.length, 'bytes,', figNo, 'figures'); });
