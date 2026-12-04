STRIKE-URBANA SWINGLAB / REV7 — 2026-12-02

GET STARTED
1. Program C:\Users\aryan\ECE385Final\Strike-Urbana-rev7.bit in Vivado Hardware Manager.
2. Leave the board USB serial cable attached and Nunchuk connected as before.
3. Turn SW0 ON. UART uses the existing FPGA TX A16; no new pin wiring.
4. Close PuTTY, Vitis serial monitor, capture_swing.ps1 or other COM-port users.
5. Open this folder's SwingLab.html in Chrome or Edge. All JavaScript is bundled locally.
   If direct-file Web Serial is unavailable, run:
   powershell -ExecutionPolicy Bypass -File C:\Users\aryan\ECE385Final\swinglab\Start-SwingLab.ps1
   Then open http://localhost:8765/SwingLab.html in Chrome or Edge.
6. Leave baud at 115200, click Connect FPGA and select the board's COM port.
   Expect approximately 200 Hz with a healthy controller; verify raw X/Y/Z and joystick.
   A serial connection without fresh packets shows NO FRESH DATA: check SW0 and Nunchuk.
7. Browser calibration: hold arm down, click A and hold still for one second.
   Extend the arm forward about 90 degrees, click B and hold still for one second.
   Keep the Nunchuk grip consistent; no C button is required to log or analyze a swing.
8. Select the correct label BEFORE each swing. Hold Z, swing, release Z, then allow
   at least half a second of follow-through. Use Disconnect before switching programs.
9. Export Raw CSV AND JSON. Raw CSV includes idle/canceled swings and FPGA metadata;
   JSON also includes browser calibration and tuning. Record soft/medium/hard straight
   swings, left/right attempts, backwards releases and held/released Z without motion.
   These labels support relative power tuning; they do not establish measured mph.

WHAT CHANGED
Rev7 replaces only the debug UART serializer with nunchuk_uart_logger.sv.
Clock: actual pixel clock 25.2 MHz. Rounded UART divider: 219 clocks/bit.
Sample source: accepted nunchuk_reader.sample_tick (~200 Hz), not display frame_ce.
Current C/Z are the reader's debounced pressed levels (1=pressed), not pulses.
Existing input/graphics/audio/gameplay algorithms and pin constraints are retained.
The browser is a one-way observation tool. It does not send calibration/tuning to FPGA.
The existing game still has its separate C-button direction-learning behavior.
Rev6 remains available as rollback; its 60 Hz CSV works in this page, without joystick.

PROTOCOL
48 bytes per message, all fields uppercase hex; CR LF ends each line:
H,TTTTTTTT,AAA,BBB,CCC,JJ,KK,C,Z,SSSSSSSS,EEEE
T: milliseconds since FPGA reset (32-bit wrap); ABC: raw 10-bit acceleration counts.
J/K: joystick raw bytes. C/Z: 1=pressed. E: reader's 16-bit error counter.
S bits: [31:29] stage, [28:26] swing phase, [25] valid, [24] ready,
[23] shot_ok, [22] Z armed, [21:20] learned axis, [19] axis negative,
[18:13] power, [12:10] spin mode, [9:8] spin strength, [7:0] reserved.
Status is sampled, not a complete event trace; a one-clock shot_ok pulse may be missed.
48*10*200 = 96,000 UART bits/s. No additional BRAM or DSP is needed for logging.
A single latest-sample pending slot absorbs phase differences; over-capacity samples
coalesce, preserving coherent messages. Invalid reader reports are not transmitted.
Browser supports the 8-field H variant, decimal N variant, and old 16-word Rev6 CSV.
Raw sessions retain up to 200,000 rows; the UI reports any older rows discarded.

INTERPRETATION
Raw counts are not calibrated physical g. The browser starts with zero=512 and
205 counts/g; two still poses estimate a frame/gain while retaining the assumed zero.
A six-pose calibration would be needed to estimate all per-axis offsets and gains.
A three-axis accelerometer cannot uniquely separate gravity and dynamic acceleration
or measure angular velocity. Arm, wrist, hook and mph remain heuristic host estimates.
The 3D ball/pin motion is the supplied browser demonstration, not FPGA physics replay.
Original HTML was preserved in Downloads. Three.js r128 is bundled with its MIT license.
User-supplied SwingLab UI; protocol, UART, integration and tests AI-assisted by OpenAI
Codex on 2026-12-02. Cite these contributions according to the course AI policy.

VALIDATION
Production-timing RTL UART test: 12 coherent full packets at 200 Hz, no dropped packets;
checks timestamps, axes, both joystick bytes, C/Z, status, errors, CR/LF and stop bits.
Protocol unit tests: bounds, malformed lines, H/N/Rev6, chunk framing, timestamp wraps
and resets, CSV quoting and HTML syntax. Headless Chrome exercises WebGL rendering,
200 Hz mocked serial, calibration, Z release/cancel, CSV export, disconnect/reconnect,
Rev6 compatibility and simulator. Mocked serial is not a physical board test.
Vivado rev7: WNS +1.905 ns, WHS +0.055 ns; all user timing constraints met.
16,454 LUTs / 32,600 (50.47%); BRAM 56/75 (74.67%); DSP 4/120.
Physical USB/Nunchuk testing is still required. Existing DRC warnings remain in build log.
