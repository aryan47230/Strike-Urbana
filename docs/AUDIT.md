# Strike-Urbana v2 audit

Audited 2026-12-02 against STRIKE_URBANA_WII_BOWLING_SPEC.md and the actual Rev5 files.
The user reports that Rev5 swing detection and release failed on hardware. Its successful
bitstream build is timing evidence, while its controller behavior requires correction.

## Agreed architecture

Keep the project and existing module names. Extend bowling_motion.sv and bowling_renderer.sv,
keep nunchuk_reader.sv as the combined I2C/decode unit, and extend nunchuk_swing.sv in place.
Add bowling_pkg.sv for shared geometry and a bowling-specific AXI endpoint with CDC mailboxes.
The user explicitly selected MicroBlaze C for ten-frame scoring and CPU decisions.
Audio, HDMI infrastructure, XDC pin assignments, and HEX diagnostics are reuse points.

## Corrections to the supplied spec's baseline assumptions

* Perspective, depth-scaled ball frames, directional falling pins, side hooks, dry-backend
  behavior, PvP, PvCPU, and three CPU levels already exist. The renderer has no following
  camera or world-projected lane. CPU decisions currently run in SV.
* One hit does not blindly clear the rack. Arcade hitboxes, limited pin dynamics and
  simplified delayed pin contacts need replacement with the requested true geometry.
* No bowling-specific AXI endpoint, bowling C application, software frame scoring, or
  hardware/software sequence handshake exists. The block design contains inherited USB,
  UART and timer peripherals. Local MicroBlaze memory is 32 KiB.
* Lab7_385/sdk/lab71redo/src/helloworld.c exercises the Lab 7 text controller; it is not
  bowling software. The final project contains no authored .c/.h bowling sources.
* Game logic updates once per display frame. The 240 Hz model needs an independent
  enable and a complete render snapshot published during vblank.
* Board buttons currently choose modes; human positioning/aim/release depend on Nunchuk.
  A reliable button-only gameplay fallback is still missing.
* Historical capture showed 97 simultaneous all-1023 X/Y/Z samples among 10,769 rows;
  all had C/Z reported released, and a launch followed one. Packet integrity must be
  corrected before tuning motion or classifying intended gestures.
* Every one of seven recorded launches hit power 60. Phase, duration and saturation
  scaling need tuning after packet correction. The trace has no intended-gesture labels.
* The stated hard-AI dry-run arithmetic is incorrect. 1500*65*20 = 1,950,000 clocks,
  which is 39 ms at 50 MHz, not 2 ms. Two hundred runs take 7.8 seconds; four noise
  draws per candidate increase this further. Measure throughput before sizing search.
* Accelerometer-only roll is uncertain during strong motion. Weight near-gravity samples,
  hold the last trusted roll through saturation, and keep the specified accessibility bias.
* Current source and AI-assisted code need course attribution. Existing audio_credits.md
  identifies samples. The team still needs to supply its Bensound license/credit receipt.

## Baseline evidence and resource budget

Rev5 routed reports show 16,242/32,600 LUTs (49.82%), 56/75 BRAM tiles (74.67%),
4/120 DSP48s, setup WNS +2.302 ns and hold WHS +0.026 ns.
The pixel clock is 25.2 MHz, yielding 640x480 active and 800x525 total timing at 60 Hz.
Only 7.75 extra BRAM tiles fit below an 85% budget. Replacing the 76,800-byte background
with the proposed 16,384-byte lane texture can reclaim roughly 15 tiles before new sprites
and line buffers. Measure mapped memory after each change.

## Work sequence and verification gates

M0 imports the source baseline, records this audit and establishes geometry/model scaffolding.
The first integration checkpoint repairs the unreliable packet/release path because Rev5
failed on hardware. This is a deliberate prerequisite repair ahead of the M1 physics rewrite.
M1 then upgrades physics within bowling_motion using the existing renderer through a world
projection adapter. M2 completes the swing/roll front end, M3 tunes oil/hook, M4 connects AXI
and C rules/CPU, M5 upgrades camera/rendering, and M6/M7 add measured search and polish.
No hardware feature milestone is complete until the team tests it on the Urbana.
A software test or successful bitstream alone does not count as board verification.

The project initially has no Git repository. Import the existing sources on main before
edits, then work on v2 with checkpoint commits clearly marked as awaiting board testing.

## Module decisions

| Existing module | Decision | Role | Spec sections | Planned extension |
|---|---|---|---|---|
| rtl/bowling_top.sv | modify | Clock/reset, integration, UART telemetry, HDMI and audio wiring | 3,6,8 | Add 240 Hz physics enable, vblank snapshot, joystick Y and bowling AXI mailboxes. |
| rtl/bowling_motion.sv | modify | Three-frame match, ball/pin logic and the bowling_cpu module | 2,5,7,8 | Replace arcade physics in this file; move scoring and CPU planning into MicroBlaze C. |
| rtl/bowling_renderer.sv | modify | Perspective alley bitmap, four ball size bands, pin sprites and HUD | 6 | Reuse overlays and font; add projected lane, following camera, shadows and full scoreboard. |
| rtl/nunchuk_reader.sv | modify | Open-drain I2C and combined packet decode | 4.1 | Validate reports, debounce C/Z, expose joystick Y and link status, poll at 200 Hz. |
| rtl/nunchuk_swing.sv | modify | Rest/direction calibration, signed accumulation, release and hook detection | 4.2-4.4 | Use fresh packets, stable grip reference and gravity confidence for roll spin. |
| rtl/swing_telemetry.sv | modify | 60 Hz CSV UART serialization selected by SW0 | 4,11 | Retain logger and expose packet/release diagnostics. |
| rtl/accel_display.sv | keep | 5 Hz raw decimal X/Y/Z display and board button selection | 4,11 | Preserve working diagnostic behavior. |
| rtl/bowling_audio.sv | keep | BRAM music/effects, real-time mixing, ducking and PWM stereo | 9 | Add new event hooks when the physics event bus is available. |
| lab6_baseline/rtl/VGA_controller.sv | keep | Video timing | 6 | Preserve timing and use vblank for snapshots. |
| lab5/hex_driver.sv | keep | Common-anode HEX driver | 4 | Preserve display scan and pin wiring. |
| ip_repo/hdmi_tx_1.0 | keep | Provided TMDS encoder | 6 | Preserve source notices and interfaces. |
| microblaze.bd | modify | Inherited CPU and peripherals | 3,7,8 | Add bowling endpoint and export its AXI interface. |
| Other lab6_baseline example tops, ball, Color_Mapper, hex_driver | archive | Starter examples | 0 | Not the active game sources. |
| sim/*.sv | modify | Historical regressions | 11 | Preserve current tests and identify obsolete interfaces. |
| Generated sources and headers in .gen/.runs | regenerate | Vendor dependencies | 0 | Review as dependencies; change through Vivado/IP tools. |
| Bowling .c/.h | add | No current bowling software | 7,8 | Add scoring, planner, tuning and AXI event driver. |

## Active module ports

These declarations document the audited baseline. They are copied from the actual source.

### bowling_top

```systemverilog
module bowling_top(
    input logic Clk,
    input logic reset_rtl_0,
    input logic [2:0] bowl_button,
    input logic accel_debug,
    output wire spkl, spkr,
    inout wire nunchuk_sda, nunchuk_scl,
    
    //USB signals
    input logic [0:0] gpio_usb_int_tri_i,
    output logic gpio_usb_rst_tri_o,
    input logic usb_spi_miso,
    output logic usb_spi_mosi,
    output logic usb_spi_sclk,
    output logic usb_spi_ss,
    
    //UART
    input logic uart_rtl_0_rxd,
    output logic uart_rtl_0_txd,
    
    //HDMI
    output logic hdmi_tmds_clk_n,
    output logic hdmi_tmds_clk_p,
    output logic [2:0]hdmi_tmds_data_n,
    output logic [2:0]hdmi_tmds_data_p,
        
    //HEX displays
    output logic [7:0] hex_segA,
    output logic [3:0] hex_gridA,
    output logic [7:0] hex_segB,
    output logic [3:0] hex_gridB
);
```

### bowling_motion

```systemverilog
module bowling_motion (
    input logic clk, rst, game_ce,
    input logic [1:0] buttons,
    input logic nunchuk_valid, c_down, z_down,
    output logic z_armed,
    input logic [7:0] joy_x,
    input logic swing_ready, swing_ok,
    input logic [5:0] swing_power,
    input logic [2:0] swing_spin,
    input logic [1:0] swing_strength,
    output logic [2:0] stage, spin_mode,
    output logic [4:0] angle,
    output logic [5:0] power, score,
    output logic [1:0] frame_no,
    output logic second_ball, gutter,
    output logic signed [9:0] lane_x,
    output logic [8:0] depth,
    output logic [1:0] ball_pose,
    output logic [9:0] standing,
    output logic [19:0] pin_poses,
    output logic [69:0] pin_slide_x, pin_slide_z,
    output logic [9:0] pin_mirror,
    output logic [2:0] gutter_drop,
    output logic cpu_mode, player_two,
    output logic [1:0] cpu_level,
    output logic [5:0] score_two,
    output logic [3:0] shot_pins,
    output logic rolling_audio,
    output logic [1:0] result_cue
);
```

### bowling_renderer

```systemverilog
module bowling_renderer #(
    parameter ASSET_DIR = "C:/Users/aryan/ECE385Final/assets/"
) (
    input logic clk, nunchuk_valid, z_armed, swing_ready, swing_ok,
    input logic [9:0] draw_x, draw_y,
    input logic [2:0] stage, spin_mode, swing_phase,
    input logic [4:0] angle,
    input logic [5:0] power, score, score_two,
    input logic cpu_mode, player_two,
    input logic [1:0] cpu_level,
    input logic [1:0] frame_no,
    input logic second_ball, gutter,
    input logic [3:0] shot_pins,
    input logic signed [9:0] lane_x,
    input logic [8:0] depth,
    input logic [1:0] ball_pose,
    input logic [9:0] standing,
    input logic [19:0] pin_poses,
    input logic [69:0] pin_slide_x, pin_slide_z,
    input logic [9:0] pin_mirror,
    input logic [2:0] gutter_drop,
    output logic [3:0] red, green, blue
);
```

### nunchuk_reader

```systemverilog
module nunchuk_reader #(
    parameter integer QUARTER_CYCLES = 63,
    parameter integer DELAY_TICKS = 800,
    parameter integer TIMEOUT_TICKS = 800
) (
    input logic clk, rst,
    inout wire sda, scl,
    output logic valid, sample_tick,
    output logic c_down, z_down,
    output logic [7:0] joy_x,
    output logic [9:0] accel_x, accel_y, accel_z
);
```

### nunchuk_swing

```systemverilog
module nunchuk_swing #(
    parameter integer FORWARD_THRESHOLD = 24,
    parameter integer VELOCITY_THRESHOLD = 120,
    parameter integer RELEASE_FRAMES = 9
) (
    input logic clk, rst, game_ce, enable, valid, sample_tick, z_down, c_down,
    input logic [9:0] accel_x, accel_y, accel_z,
    output logic ready, shot_ok,
    output logic [5:0] power,
    output logic [2:0] spin_mode,
    output logic [1:0] spin_strength,
    output logic [2:0] phase,
    output logic [1:0] forward_axis,
    output logic forward_negative,
    output logic signed [10:0] forward_accel,
    output logic signed [15:0] forward_velocity
);
```

### swing_telemetry

```systemverilog
module swing_telemetry #(
    parameter integer BIT_CYCLES = 219
) (
    input logic clk, rst, frame_ce,
    input logic [255:0] values,
    output logic tx
);
```

### accel_display

```systemverilog
module accel_display #(
    parameter integer SAMPLE_CYCLES = 315000
) (
    input logic clk, rst, game_ce, valid,
    input logic debug_switch,
    input logic [2:0] buttons,
    input logic [9:0] accel_x, accel_y, accel_z,
    output wire [1:0] play_buttons,
    output wire [7:0] left_segments, right_segments,
    output wire [3:0] left_grid, right_grid
);
```

### bowling_audio

```systemverilog
module bowling_audio #(
    parameter integer SAMPLE_CYCLES = 2100,
    parameter integer MUSIC_CYCLES = 3150,
    parameter integer MUSIC_LENGTH = 98304,
    parameter PCM_FILE = "C:/Users/aryan/ECE385Final/assets/bowling_audio.mem",
    parameter MUSIC_FILE = "C:/Users/aryan/ECE385Final/assets/bowling_music.mem"
) (
    input logic clk, rst,
    input logic rolling, music_enable,
    input logic [1:0] result_cue,
    output logic pwm
);
```

## Block design address map

| Segment | Offset | Range |
|---|---|---|
| SEG_axi_uartlite_0_Reg | 0x40600000 | 64K |
| SEG_dlmb_bram_if_cntlr_Mem | 0x00000000 | 32K |
| SEG_gpio_usb_int_Reg | 0x40000000 | 64K |
| SEG_gpio_usb_keycode_Reg | 0x40010000 | 64K |
| SEG_gpio_usb_rst_Reg | 0x40020000 | 64K |
| SEG_microblaze_0_axi_intc_Reg | 0x41200000 | 64K |
| SEG_spi_usb_Reg | 0x44A00000 | 64K |
| SEG_timer_usb_axi_Reg | 0x41C00000 | 64K |

## Source inventory

All project .sv/.c/.h/.bd/.xdc files were inventoried and hashed. Source review covers active/custom modules and reused infrastructure. Generated files are catalogued as dependencies.

| Path | Bytes | SHA-256 | Class |
|---|---:|---|---|
| Strike-Urbana.srcs/sources_1/bd/microblaze/microblaze.bd | 51096 | daf1a4bd53d8657688850e148c6dd57afbd4ae1468ff4a3e08a9a53c8c9372c5 | source |
| constraints/nunchuk.xdc | 277 | 7ec9d27b06c1fbc912650b8e467d0106c878cdb3703c25e795823bf37998d4e7 | source |
| constraints/bowling_controls.xdc | 387 | 1a663bc9c08426a30fab93d7a999a9efcd98f2dc71337b8b007629a0f9dd9917 | source |
| constraints/bowling_audio.xdc | 266 | a3a548d9ae656d4075ff70a497a57bc3cc150190b6e6f83d836933bb904bf45d | source |
| sim/swing_telemetry_tb.sv | 1564 | 18b393d7baa980dd84aa7e89a7411b6a761ef3f3fd12682e040df65c3766e81e | source |
| sim/nunchuk_swing_tb.sv | 6938 | 9c0af6d2af13c61175b0f4f620844627490f51be57bb51f3a9379ec66a622385 | source |
| sim/nunchuk_reader_tb.sv | 2453 | f422d4741ef002acb77ee6ec6d1ca5de56da6ae6d6ef7858a6ada6d4a6dea54a | source |
| sim/bowling_motion_tb.sv | 1769 | d1d52a75f3757400c666ca46ab0a5b9afc75ed12887f1ee4213d48b2dfd75332 | source |
| sim/bowling_match_tb.sv | 7987 | 6f8151d161150f716d4a6e3549c2b5aa131bce9acf3d2c7176ff882a0e2eaba3 | source |
| sim/bowling_arcade_tb.sv | 2374 | 1c6ad15e35e974230d50103863e0374e1134609a00cceca49500db902dbc2a9c | source |
| sim/accel_display_tb.sv | 1907 | 3201f96981fde909f71782d74002275eabb60d4f27f076d1b498866492c81b89 | source |
| lab6_baseline/rtl/VGA_controller.sv | 4829 | 92d0e45676956f99d690cd55169a89e0c416c8cf628b101a2388e2b4dc538d4e | source |
| lab6_baseline/rtl/mb_usb_hdmi_top.sv | 4827 | f42b7d4921d410f16416563c6c0e42ff8b2cb029d88b5362b829c932facd2519 | source |
| lab6_baseline/rtl/mb_intro_top.sv | 832 | 9f868ac82c279bf07fe18a85a6d696aea7c2e35c0cbcc65ea0a8d3d454774404 | source |
| lab6_baseline/rtl/hex_driver.sv | 2347 | 0aac999b779862a4dc0c0219d5d50344354e178a24b50bf8ae49ad8e4678bdc1 | source |
| lab6_baseline/rtl/Color_Mapper.sv | 2722 | 359f168fcb3d0cbd9adba4af1d1334ec80ee66f9ab0eeea94343f4924eca3f56 | source |
| lab6_baseline/rtl/ball.sv | 4514 | 6c8a30cc000a3fedfddfbd26f6d0d262300b1b4d317ebe3b889df305e6e08067 | source |
| lab5/hex_driver.sv | 2347 | 0aac999b779862a4dc0c0219d5d50344354e178a24b50bf8ae49ad8e4678bdc1 | source |
| rtl/accel_display.sv | 4337 | ebdbde4c902f73117fc6b7f21fcb39127db41d47e64ac73fc0589a5cb85030bb | source |
| rtl/bowling_audio.sv | 4135 | fbd17a649b00e077cbc1274e305e4f99482aa58363b05564670faddf18c315d7 | source |
| rtl/swing_telemetry.sv | 2571 | be41b3a2e097d01315e398a91500842bf9f43e79b2ee1d46a4d569ee15ca7bee | source |
| rtl/nunchuk_swing.sv | 12074 | 88b7f0357690a0cad2a269204bad2f65f37afe0cacd0e9c448ec4bcb7f532a3f | source |
| rtl/nunchuk_reader.sv | 6354 | 335948eb618a3de213c613c5acf2a22091a17230aacbfa6d6e16594fb6cd37eb | source |
| rtl/bowling_top.sv | 10066 | 795ad5a0346165e4785322d5cc7589ce8aa6559ab063d61de758d886de16c87a | source |
| rtl/bowling_renderer.sv | 13681 | a582f66721a0bec9c087566ada5d9e17b1da0b5c7cb9095e0e0f80f03b37a8ca | source |
| rtl/bowling_motion.sv | 21048 | 4228c3748b3ac9f9d2e50419e9e6bad03c2ceb550a5a93ca86869d88d3000bb5 | source |
| Strike-Urbana.runs/synth_1/dont_touch.xdc | 15259 | feae569162c16937bb639c8275e064e5fc11e2e0dedcc8890949ec16a011bc85 | generated |
| lab6_baseline/constraints/mb_usb_hdmi_top.xdc | 4847 | e44fd9c1b1365e9b2483bc5d73e788bac1806feb0126eb33785f9ae453b1c734 | source |
| lab6_baseline/bd/microblaze/microblaze.bd | 51118 | ec4ee06acc7a48ef9b578257f3f2f61ae8d8240f70c3e4aff187787131b12a98 | source |
| ip_repo/hdmi_tx_1.0/example_designs/blackboardRevA/blackboard_video.xdc | 2784 | 170065e4d2c3668be043eed97995f4ff13b05864406e16fa012a89dbbcd05c93 | source |
| Strike-Urbana.gen/sources_1/ip/clk_wiz_0/clk_wiz_0_ooc.xdc | 2544 | 7c3f4dd5266c380519e67bb1c7639ba8602063fbf8384cb18991497c0de0e155 | generated |
| Strike-Urbana.gen/sources_1/ip/clk_wiz_0/clk_wiz_0_late.xdc | 2211 | bb022a00a606c39044c976e32b87b7da74ea01e0cef7d4802e06352888d8af23 | generated |
| Strike-Urbana.gen/sources_1/ip/clk_wiz_0/clk_wiz_0_board.xdc | 60 | 7ad209b673e69e5dc7667668407b509d8ac03974abdb527313a511db77cf15bd | generated |
| Strike-Urbana.gen/sources_1/ip/clk_wiz_0/clk_wiz_0.xdc | 2648 | 66954937ff71aa462292ef58ed74158af95a97a1d50404e8d91d027a84d5be06 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/microblaze_ooc.xdc | 614 | 1455d66f0163a99e16ce96ddf7fbc247f2ecf0cae880810e2de1610ad7d419ce | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_xbar_0/src/axi_crossbar.h | 6432 | 836d71d52b7c8cd0ed978814fe2eae418b5887c18d073611c012e038c92b3100 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_xbar_0/sim/microblaze_xbar_0_stub.sv | 6225 | c6daade482f9ce617c17067ac0c0e2975f8920cbf3e7de4be7e2b70292c33ab3 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_xbar_0/sim/microblaze_xbar_0_sc.h | 4036 | 462ab06a8750b5f3783d5fb71744f7c6967915e0a8492cb61f1544443c348340 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_xbar_0/sim/microblaze_xbar_0.h | 156927 | 695df2508fccf3968c7f08f9a551c44dd9211b154f8902ff476dcc5a01ea6876 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_rst_clk_wiz_1_100M_0/microblaze_rst_clk_wiz_1_100M_0_board.xdc | 60 | 7ad209b673e69e5dc7667668407b509d8ac03974abdb527313a511db77cf15bd | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_rst_clk_wiz_1_100M_0/microblaze_rst_clk_wiz_1_100M_0.xdc | 2266 | bcb86e4cc2f918cbd13b4391c40a1ee6142720c7944bcdfa397d23a3d731da17 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_microblaze_0_axi_intc_0/microblaze_microblaze_0_axi_intc_0_ooc.xdc | 2776 | 4769810ef4680fa31680ce69802678df55e88694d4c3773db45db16584e777aa | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_microblaze_0_axi_intc_0/microblaze_microblaze_0_axi_intc_0_clocks.xdc | 2216 | ab75f964df913231911083d6110f6863dff80f909efb6f2482afdfbdf4bb7538 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_microblaze_0_axi_intc_0/microblaze_microblaze_0_axi_intc_0.xdc | 2312 | 206a66d705b347e2b9c61807b1d3f131fbf06eeb3a1bb5d87f3c4466cd5bdfc9 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_uartlite_0_0/microblaze_axi_uartlite_0_0_ooc.xdc | 2998 | a682acbc7d6db662833a09938de11d52a1f5852db07d29982e7721192235adc4 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_uartlite_0_0/microblaze_axi_uartlite_0_0_board.xdc | 60 | 7ad209b673e69e5dc7667668407b509d8ac03974abdb527313a511db77cf15bd | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_uartlite_0_0/microblaze_axi_uartlite_0_0.xdc | 2224 | df95f46db7658be864af6280c71302dd45503235a4f26bb0f52348b1da61cc99 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_microblaze_0_0/microblaze_microblaze_0_0_ooc_debug.xdc | 757 | dca96ad626d775b23a4eb6817491b261a0d98aa0584004522a4c749fcecd6cf2 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_microblaze_0_0/microblaze_microblaze_0_0.xdc | 25588 | 3cad529f9ef3678b2af3fc98c4f4c49220ed9b21456bd0308669f56a8f848d95 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_quad_spi_0_1/microblaze_axi_quad_spi_0_1_ooc.xdc | 6243 | e71bb6b7dcccc8178ab9b7beb8cdbc32aae3ae0f10e7b2610cb11ddce08f19a0 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_quad_spi_0_1/microblaze_axi_quad_spi_0_1_clocks.xdc | 2459 | 028454d6a12848f0d08c429fdc82ab72d857ccd1b58fdb1c49b49992f06925e2 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_quad_spi_0_1/microblaze_axi_quad_spi_0_1_board.xdc | 60 | 7ad209b673e69e5dc7667668407b509d8ac03974abdb527313a511db77cf15bd | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_quad_spi_0_1/microblaze_axi_quad_spi_0_1.xdc | 5395 | 7c5afdce1276909e6b8de551f40c28420619901bf29196139d77c53c688a258d | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_timer_0_1/microblaze_axi_timer_0_1_ooc.xdc | 2439 | 40668a58f0a8b69b86144adb3a9be3b24a47a41f2ceb68136073aa5f7b9f135d | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_timer_0_1/microblaze_axi_timer_0_1.xdc | 2224 | df95f46db7658be864af6280c71302dd45503235a4f26bb0f52348b1da61cc99 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_microblaze_0_0/data/mb_bootloop_le.elf | 643 | 16073fe6e1d271505124f6d828fca1159961a959df0896130ea62f83be147db4 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_3/microblaze_axi_gpio_0_3_ooc.xdc | 2930 | 22577815af541fb4463e41938cf718167d3aa4dd010e986faccd5634d847120f | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_3/microblaze_axi_gpio_0_3_board.xdc | 60 | 7ad209b673e69e5dc7667668407b509d8ac03974abdb527313a511db77cf15bd | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_3/microblaze_axi_gpio_0_3.xdc | 2222 | 9da85b293ae13d94e4b2ec263b7d95ec7c610f86e5de3f757971530d4e7adb27 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_2/microblaze_axi_gpio_0_2_board.xdc | 60 | 7ad209b673e69e5dc7667668407b509d8ac03974abdb527313a511db77cf15bd | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_2/microblaze_axi_gpio_0_2.xdc | 2222 | 9da85b293ae13d94e4b2ec263b7d95ec7c610f86e5de3f757971530d4e7adb27 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_2/microblaze_axi_gpio_0_2_ooc.xdc | 2930 | 22577815af541fb4463e41938cf718167d3aa4dd010e986faccd5634d847120f | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_mdm_1_0/microblaze_mdm_1_0.xdc | 15880 | d96f17532ae9466894a14621c295c2b8886914245b7e8a06f9b7fda33a0bded9 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_mdm_1_0/microblaze_mdm_1_0_ooc_trace.xdc | 336 | ba710d77de3569bb4d4e903cbb5ae8c9c8d42c5ffbd4568330e5c3a8b827e609 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_clk_wiz_1_0/microblaze_clk_wiz_1_0_ooc.xdc | 2557 | c89016cc8b3e4622d9c07c3ea8a1e24da26eeb70ed7c11720023399276b7bafd | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_clk_wiz_1_0/microblaze_clk_wiz_1_0_late.xdc | 2224 | 596106202198886045a205d86fa95f2339285171908b6a08d7440a4fc27aa32c | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_clk_wiz_1_0/microblaze_clk_wiz_1_0_board.xdc | 60 | 7ad209b673e69e5dc7667668407b509d8ac03974abdb527313a511db77cf15bd | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_clk_wiz_1_0/microblaze_clk_wiz_1_0.xdc | 2661 | fd78a8249ba5e4f1d1909b934d7cbad3990beca89835d958a417c3ded44a5e45 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_lmb_bram_0/microblaze_lmb_bram_0_ooc.xdc | 2786 | 5830a19f4e6425965985f9abd279d17183291269166022f2f20ec8144a83160e | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_1/microblaze_axi_gpio_0_1_board.xdc | 60 | 7ad209b673e69e5dc7667668407b509d8ac03974abdb527313a511db77cf15bd | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_1/microblaze_axi_gpio_0_1.xdc | 2175 | 5e9e5e5d75c51eb01dbaf828dc3b69301dde27a6b52468577434bf57fcfdb281 | generated |
| Strike-Urbana.gen/sources_1/bd/microblaze/ip/microblaze_axi_gpio_0_1/microblaze_axi_gpio_0_1_ooc.xdc | 2930 | 22577815af541fb4463e41938cf718167d3aa4dd010e986faccd5634d847120f | generated |


## Subsequent Rev6 checkpoint

Controller integrity/release repair was implemented after this baseline audit.
See PROGRESS.md for the exact changes and passed software regressions. Rev6 builds
with setup WNS +1.858 ns and hold WHS +0.024 ns. It requires team hardware testing.
Shared world geometry is scaffolded, and portable C scoring is tested independently;
neither is yet integrated as the new full game.

For transient all-ones reports, the implementation deliberately preserves the last
published buttons rather than immediately dropping valid on the first report.
Three consecutive invalid reports force reinitialization. This departs from the spec's
single-error reinit trigger to avoid repeatedly resetting calibration on isolated spikes,
while a stale-stream timeout still cancels a genuinely lost controller.
