# STRIKE-Urbana: what each SystemVerilog file does, and the demo script

Diagram: `docs/diagrams/strike_urbana_final_diagram.png` (made by `make_final_diagram.py` in the same folder).

For each file:
- **a)** what it adds to the game;
- **b)** the main design choices;
- **c)** what it connects to on the diagram.

## Aryan

### `bowling_top.sv`: top level
- **a)** Puts the whole system together on the board.
- **b)** All the game logic runs on one 25.2 MHz pixel clock, so the modules don't have to pass signals between clock domains. A short reset pipeline starts every module together.
- **c)** Contains every box in the dashed FPGA region. Connects to the board pins: Nunchuk I²C, buttons, HDMI, audio jack.

### `bowling_pkg.sv`: shared constants
- **a)** One place for the lane size, pin spots, physics constants and the Chaos level table.
- **b)** The Python golden model reads the same numbers. This lets us check the hardware physics against Python bit for bit.
- **c)** Not a box. The game, physics, renderer and HUD all import it.

### `nunchuk_reader.sv`: Nunchuk reader
- **a)** Lets you play with a real Wii Nunchuk.
- **b)**
  - It's an I²C master. It runs the Nunchuk's start-up handshake, then reads 6 bytes about 200 times a second: 3-axis acceleration, joystick, and the C and Z buttons.
  - A "valid" flag tells the game when no Nunchuk is plugged in, so the board buttons take over.
- **c)** Wii Nunchuk → **Nunchuk Reader** → Swing Detector (acceleration) and Game Controller (stick, C/Z).

### `nunchuk_swing.sv`: swing detector
- **a)** Turns a real arm swing into a throw.
- **b)**
  - Hold Z and swing; letting go of Z throws.
  - The peak of total acceleration sets ball speed, 12–22 mph.
  - The wrist-roll angle at release sets the hook (spin).
  - Letting go too early or too late pulls the aim slightly.
  - Letting go without a real swing counts as a dropped ball.
- **c)** Nunchuk Reader → **Swing Detector** → Game Controller (throw pulse, speed, spin, pull).

### `accel_display.sv`: button sync
- **a)** The board buttons work as backup controls: BTN1 throws straight, BTN2 throws a hook.
- **b)** Two flip-flops bring the raw button signals safely onto the clock, then a debounce filter cleans them up. Its old 7-segment readout was removed.
- **c)** Board buttons → **Button Sync** → Game Controller.

### `bowling_game.sv`: game controller and CPU opponent
- **a)** The game itself: modes, turns, scoring, camera, Chaos levels, settings, and the CPU player.
- **b)**
  - **Stage machine:** menu → setup → roll → result → replay (strikes only) → sweep → next ball, plus game over, level intro and level end screens.
  - **Scoring:** done in hardware, including strike and spare bonuses and the 10th frame with up to 3 balls. A small engine re-scores the player's rolls after every ball and outputs digits for the scoreboard.
  - **Camera:** moves 1/8 of the way to its target each frame, so it glides smoothly. It follows the ball, dips low past 40 ft, and cuts to a low pin camera for replays.
  - **Impact shake (Chaos):** when the ball first hits the pins, the camera height jumps up and down for 19 frames. That's 31 frames if a power-up was picked up.
  - **Chaos mode:**
    - 6 levels, each a fixed challenge: walls, ice, wind, the jump, pickups or iron pins;
    - a points or clear-the-split goal and a shot limit;
    - 3 lives, and 1–3 stars for how many shots are left.
  - **Settings:** brightness, volume, music on/off, sound effects on/off. A quick C tap opens the quit popup.
  - **CPU opponent:**
    - *Easy and Medium:* a fixed plan plus random error. Spares aim at the front standing pins.
    - *Hard:* while the screen is frozen, it test-throws 33 candidate shots in the real physics engine, two random seeds each (66 runs). It keeps the shot with the best worst-case pinfall, and after each first ball it nudges its line toward the pocket.
- **c)**
  - Gets the throw from the Swing Detector, and stick and buttons from the Nunchuk Reader and Button Sync.
  - Sends start/step and throw settings to the Physics Engine, and gets back which pins are standing and the events.
  - Sends score, stage and menu state to the HUD, the camera to the Renderer, and sound cues to the Audio Mixer.

### `bowling_physics.sv`: physics engine
- **a)** Makes the ball roll and hook and the pins scatter and fall like real bowling.
- **b)**
  - **Timing:** runs 240 small time steps per second, 4 per video frame. They all finish during the blank time between frames.
  - **Hardware:** uses one shared multiplier and one-bit-per-clock square root and divide to save logic.
  - **Ball:**
    - The first 40 ft is oiled, so the ball skids. On the dry part, spin turns into hook.
    - Drag slows the ball.
    - Leaving the lane edge drops it into the gutter.
  - **What makes a pin fall:**
    - When the ball or another pin hits it, the hit strength (impulse) decides.
    - Hit hard (about 2 mph or more): it topples at once, falling in the direction it was hit plus a little random jitter.
    - Hit softly: it wobbles. After 0.5–1 s it falls by chance, and harder hits give a higher chance.
    - Very soft hits do nothing.
    - Iron pins (Chaos) only fall to the heavy ball pickup.
  - **Falling pins:**
    - A falling pin tips faster and faster until it lies flat.
    - A lying pin acts like a capsule that sweeps into its neighbours, so one pin can knock over others (a "messenger" pin).
    - Pins slide with friction and bounce off the side walls.
  - **Chaos features:**
    - walls the ball bounces off;
    - ice with no hook;
    - wind;
    - a jump with gravity;
    - pickups: big ball, rails, heavy ball, extra spin.
  - **End of the shot:** the shot is over once nothing has moved for 0.75 s.
- **c)**
  - Gets start/step and throw settings from the Game Controller and CPU Opponent.
  - Sends ball and pin positions to the Renderer.
  - Sends standing pins and events (ball hit, pin fall, wall) to the Game Controller.
  - Sends impact strength to the Audio Mixer.

### `bowling_hud.sv`: HUD overlay
- **a)** Everything drawn on top of the lane:
  - the scoreboard;
  - STRIKE / SPARE / GUTTER banners;
  - mode cards with thumbnails;
  - settings and quit screens;
  - the power and spin meters;
  - the pin map;
  - the Chaos panel with stars.
- **b)** Letters come from a font ROM and fixed text from a text ROM, both in block RAM, so nothing is stored as a full picture. Its output is delayed 2 clocks so it lines up with the renderer's pixels.
- **c)** Gets x and y from VGA Timing and score, stage and menu state from the Game Controller. Sends the overlay to the Renderer, which mixes it into the final colour.

## Partner

### `bowling_renderer.sv`: 3-D lane renderer
- **a)** Draws the 3-D-looking lane, pins, ball, bowler and Chaos objects.
- **b)**
  - "Racing the beam": it works out each pixel's colour as the screen is drawn, with no frame buffer.
  - Perspective projection turns world positions into screen positions.
  - Each pixel shows the nearest object, using a depth rank.
  - Floor details:
    - the lane uses a wood texture from block RAM, with arrows and board markers;
    - distant parts fade into fog.
  - Objects:
    - the bowler is an 8-pose sprite;
    - the aim guide line bounces off the rails;
    - falling pins are drawn tilted.
- **c)**
  - Gets ball and pin positions from the Physics Engine, the camera from the Game Controller, and x and y from VGA Timing.
  - Uses the Math Units.
  - Mixes in the HUD and sends RGB to the HDMI Encoder.

### `render_units.sv`: math units
- **a)** The maths the renderer needs to draw round shapes and perspective.
- **b)** `ell_unit` and `pin_unit` test whether a pixel is inside a ball or pin outline. `seq_div` and `seq_isqrt` divide and take square roots one step per clock, so they save logic.
- **c)** Used only by the Renderer.

### `dynamic_audio.sv`: audio mixer
- **a)** All the sound you hear, mixed into one speaker output.
- **b)**
  - Mixes the effects, FM music and recorded song at 12 kHz.
  - The music ducks (gets quieter) while a pin crash or result sound plays.
  - Adds a 170 ms echo.
  - Applies the volume setting (0–7) and the music and effects on/off settings.
  - Outputs to the speaker as PWM.
  - Music stops on the game over and level end screens.
- **c)** Gets impacts and ball speed from the Physics Engine and the rolling and result cues from the Game Controller. Takes samples from Sound Effects, FM Music and Recorded Song, and sends PWM to the Speakers.

### `rice_audio.sv`: sound effects
- **a)** The recorded sound effects.
- **b)**
  - It plays 3 voices at once, stored compressed (Rice coding, lossless) in block RAM.
  - What triggers each sound:

    | Event | Sound |
    |---|---|
    | Ball rolling down the lane, before it reaches the pins and not in the gutter | Rolling loop. Its pitch follows ball speed. |
    | Ball first hits the pins, and later hard pin hits | Pin crash. Its volume follows hit strength, with a short cooldown so it doesn't stutter. |
    | Strike, or the pins are cleared in Chaos | Strike result clip |
    | Gutter ball, blocked by a wall or a miss with 0 pins | Gutter result clip |
- **c)** Gets triggers from the Audio Mixer and sends samples back to it.

### `fm_music.sv`: FM music
- **a)** The team's original background score.
- **b)** It's an FM synth: one wave changes the pitch of another, which gives a richer sound than a plain beep. It has a bass line and plays a four-bar loop from a note ROM.
- **c)** Sends samples to the Audio Mixer.

### `adpcm_music.sv`: recorded song
- **a)** Plays the 22.9 s recorded song in the build that uses it.
- **b)** The song is stored in block RAM as IMA ADPCM, which is about 4 bits per sample. It's decoded one sample per 12 kHz tick, and the decoder restarts cleanly at each loop point.
- **c)** Sends samples to the Audio Mixer.

### `VGA_controller.sv`: VGA timing
- **a)** Screen timing.
- **b)** Course starter code, used unchanged. It makes the 640×480 @ 60 Hz sync signals and the current pixel's x and y.
- **c)** Sends x and y to the HUD and Renderer, and sync to the HDMI Encoder.

## Vendor IP (not written by us)
- **`hdmi_tx_0`** (Real Digital): turns RGB and sync into HDMI.
- **`clk_wiz_0`** (Xilinx): makes the 25.2 MHz pixel clock and the 126 MHz HDMI clock from the 100 MHz oscillator.

---

# Demo script (about 6 minutes)

**Aryan:** We built STRIKE-Urbana, a bowling game that runs entirely in SystemVerilog on the Urbana board. There's no processor. You throw by swinging a Wii Nunchuk, and the picture goes out over HDMI. Here's the system diagram: inputs on the left, the game and physics on top, video in the middle and audio at the bottom.

**Aryan (inputs):** The Nunchuk Reader talks to the Nunchuk over I²C about 200 times a second. The Swing Detector watches the acceleration while you hold Z. The peak sets the ball speed, from 12 to 22 mph, and how your wrist is rolled when you let go sets the hook. If no Nunchuk is plugged in, the board buttons work as backup.

**Aryan (game):** The Game Controller runs the menus, the turns and full ten-frame scoring in hardware, including the 10th frame. It also moves the camera: it follows the ball down the lane, then cuts to a low camera for strike replays. Chaos mode has six challenge levels with walls, ice, wind, a jump and pickups. You get three lives and earn stars.

**Aryan (CPU):** The CPU has three levels. On Hard, it quietly tries 33 different throws in the real physics engine, twice each, while the screen is frozen. Then it bowls the safest one, so it plays on the same physics you do.

**Aryan (physics):** The Physics Engine runs 240 steps a second. The ball skids on the oil and hooks once it reaches the dry part. A pin falls depending on how hard it's hit. A hard hit topples it straight away. A soft hit makes it wobble, and it may still fall a moment later; harder hits mean a better chance. A lying pin can sweep into its neighbours, which is how messenger pins happen. In Chaos, the camera shakes when the ball hits the pins. We checked the physics bit for bit against a Python model.

**Aryan (HUD):** I also did the HUD: the scoreboard, banners, mode cards, power and spin meters and the pin map. Letters come from font and text ROMs, so it uses very little memory.

**Partner (graphics):** The renderer draws the 3-D lane without a frame buffer. It works out every pixel's colour just as the screen draws it, 60 times a second. It projects the pins, ball and walls into perspective, shows whichever object is nearest, adds the wood texture, arrows and fog, and draws the bowler from an 8-pose sprite. Small math units handle the division, square roots and the round shapes.

**Partner (audio):** For sound, the mixer combines three things:
- recorded effects;
- our own FM music;
- a recorded song.

You hear a rolling sound whose pitch rises with ball speed, then a pin crash whose loudness depends on how hard the pins were hit. After that comes a strike sound, or a gutter sound if you missed. The music dips under those effects, and there's a short echo. Volume and mute are in the settings menu.

**Partner (wrap-up):** The video timing is the course starter code, and the HDMI encoder and clock generator are vendor IP. Everything else on this diagram is our SystemVerilog. Now we'll play a frame.
