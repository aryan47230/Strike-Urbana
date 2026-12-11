// AI-assisted integration and structural refactoring; original course starter credits retained below.
//-------------------------------------------------------------------------
//    mb_usb_hdmi_top.sv                                                 --
//    Zuofu Cheng                                                        --
//    2-29-24                                                            --
//    10-14-25                                                           --
//                                                                       --
//    Fall 2025 Distribution                                           --
//                                                                       --
//    For use with ECE 385 USB + HDMI                                    --
//    University of Illinois ECE Department                              --
//-------------------------------------------------------------------------


module bowling_top
    import bowling_pkg::*;
#(
    parameter MUSIC_TRACK = 0
) (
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

    // Clock and reset domain
    logic pix_clk, pix_clk_5x;
    logic clk, clk_100MHz;
    logic locked, reset_ah;

    // Raster coordinates and timing
    logic [9:0] drawX, drawY;
    logic hsync, vsync, vde;
    logic hsync_rgb, vsync_rgb, vde_rgb;

    // Renderer output and brightness-adjusted HDMI channels
    logic [3:0] red_r, green_r, blue_r;
    logic [3:0] red, green, blue;

    wire board_clk;
    IBUF board_clk_buffer (.I(Clk), .O(board_clk));
    assign reset_ah = reset_rtl_0;


    // Rev15: MicroBlaze block design removed (its only job was the USB mouse firmware).
    // Ports stay so the board constraints are unchanged; drive the USB chip and UART idle.
    assign gpio_usb_rst_tri_o = 1'b0;   // hold the MAX3421E in reset
    assign usb_spi_ss = 1'b1; assign usb_spi_sclk = 1'b0; assign usb_spi_mosi = 1'b0;

    //clock wizard configured with a 1x and 5x clock for HDMI
    clk_wiz_0 clk_wiz (
        .clk_out1(pix_clk),
        .clk_out2(pix_clk_5x),
        .reset(reset_ah),
        .locked(locked),
        .clk_in1(board_clk)
    );

    //VGA Sync signal generator
    vga_controller vga (
        .pixel_clk(pix_clk),
        .reset(reset_ah),
        .hs(hsync),
        .vs(vsync),
        .active_nblank(vde),
        .drawX(drawX),
        .drawY(drawY)
    );

    //Real Digital VGA to HDMI converter
    hdmi_tx_0 vga_to_hdmi (
        //Clocking and Reset
        .pix_clk(pix_clk),
        .pix_clkx5(pix_clk_5x),
        .pix_clk_locked(locked),
        .rst(reset_ah),
        //Color and Sync Signals
        .red(red),
        .green(green),
        .blue(blue),
        .hsync(hsync_rgb),
        .vsync(vsync_rgb),
        .vde(vde_rgb),

        //aux Data (unused)
        .aux0_din(4'b0),
        .aux1_din(4'b0),
        .aux2_din(4'b0),
        .ade(1'b0),

        //Differential outputs
        .TMDS_CLK_P(hdmi_tmds_clk_p),
        .TMDS_CLK_N(hdmi_tmds_clk_n),
        .TMDS_DATA_P(hdmi_tmds_data_p),
        .TMDS_DATA_N(hdmi_tmds_data_n)
    );


    // Hold the game in reset until the pixel clock is stable.
    logic [1:0] game_reset_pipe = '1;
    wire game_reset_async = reset_ah | ~locked;
    always_ff @(posedge pix_clk or posedge game_reset_async) begin
        if (game_reset_async) game_reset_pipe <= '1;
        else game_reset_pipe <= {game_reset_pipe[0], 1'b0};
    end

    wire game_ce = (drawX == 10'd0) && (drawY == 10'd480);
    logic nunchuk_valid, sample_tick, c_down, z_down;
    logic [7:0] joy_x, joy_y;
    logic [15:0] packet_errors;
    logic [9:0] accel_x, accel_y, accel_z;
    nunchuk_reader controller (
        .clk              (pix_clk),
        .rst              (game_reset_pipe[1]),
        .accel_x          (accel_x),
        .accel_y          (accel_y),
        .accel_z          (accel_z),
        .c_down           (c_down),
        .joy_x            (joy_x),
        .joy_y            (joy_y),
        .packet_errors    (packet_errors),
        .sample_tick      (sample_tick),
        .scl              (nunchuk_scl),
        .sda              (nunchuk_sda),
        .valid            (nunchuk_valid),
        .z_down           (z_down)
    );

    wire [1:0] play_buttons;
    accel_display diagnostics (
        .clk              (pix_clk),
        .rst              (game_reset_pipe[1]),
        .accel_x          (accel_x),
        .accel_y          (accel_y),
        .accel_z          (accel_z),
        .buttons          (bowl_button),
        .debug_switch     (accel_debug),
        .game_ce          (game_ce),
        .left_grid        (hex_gridA),
        .left_segments    (hex_segA),
        .play_buttons     (play_buttons),
        .right_grid       (hex_gridB),
        .right_segments   (hex_segB),
        .valid            (nunchuk_valid)
    );

    // ------------------------------------------------------------ swing detector
    logic swing_enable, throw_pulse, drop_pulse, cancel_pulse;
    logic [16:0] sw_speed;
    logic signed [7:0] sw_spin, sw_pull, roll_live;
    logic [1:0] sw_quality, sw_state;
    logic [5:0] sw_power, power_live;
    logic [9:0] mag_live, g_mag;
    nunchuk_swing swing (
        .clk              (pix_clk),
        .rst              (game_reset_pipe[1]),
        .accel_x          (accel_x),
        .accel_y          (accel_y),
        .accel_z          (accel_z),
        .cancel_pulse     (cancel_pulse),
        .drop_pulse       (drop_pulse),
        .enable           (swing_enable),
        .g_mag            (g_mag),
        .joy_x            (joy_x),
        .mag_live         (mag_live),
        .power            (sw_power),
        .power_live       (power_live),
        .pull             (sw_pull),
        .quality          (sw_quality),
        .roll_live        (roll_live),
        .sample_tick      (sample_tick),
        .speed            (sw_speed),
        .spin             (sw_spin),
        .swing_state      (sw_state),
        .throw_pulse      (throw_pulse),
        .valid            (nunchuk_valid),
        .z_down           (z_down)
    );

    // ------------------------------------------------------------ physics engine
    logic ph_start, ph_step, ph_busy, ph_done, ph_ball_active, ph_gutter, ph_entry_valid;
    logic ev_ball_hit, ev_pin_fall, ev_wall,ev_impact;
    logic [7:0] impact_strength;
    logic signed [31:0] ph_x0, ph_oil, ph_ball_x, ph_ball_y, ph_entry_x;
    logic signed [6:0] ph_angle;
    logic [16:0] ph_speed;
    logic signed [7:0] ph_spin;
    logic [15:0] ph_seed;
    logic [9:0] ph_standing, ph_mask;
    logic signed [15:0] ph_spin_q;
    logic signed [31:0] pin_x [0:9], pin_y [0:9];
    logic [2:0] pin_state [0:9];
    logic [11:0] pin_tilt [0:9];
    logic signed [15:0] pin_ux [0:9], pin_uy [0:9];
    // chaos level features (rev12)
    logic ph_replay, ph_jump, ph_iron, ph_narrow, ph_picked, ph_blocked, ph_jumped, ph_ball2_active;
    chaos_wall_t ph_wall0, ph_wall1;
    logic [5:0] ph_ramp_y, ph_pk_y;
    logic signed [5:0] ph_ramp_x, ph_pk_x;
    logic [2:0] ph_pk;
    logic signed [23:0] ph_ball_z;
    logic signed [31:0] ph_ball2_x, ph_ball2_y, ph_wall_x [0:1];
    logic [2:0] hz_ta, hz_tb;
    logic [5:0] hz_a0, hz_a1, hz_b0, hz_b1;
    logic signed [2:0] ph_wind;
    bowling_physics physics (
        .clk              (pix_clk),
        .rst              (game_reset_pipe[1]),
        .angle            (ph_angle),
        .ball2_active     (ph_ball2_active),
        .ball2_x          (ph_ball2_x),
        .ball2_y          (ph_ball2_y),
        .ball_active      (ph_ball_active),
        .ball_x           (ph_ball_x),
        .ball_y           (ph_ball_y),
        .ball_z           (ph_ball_z),
        .blocked          (ph_blocked),
        .busy             (ph_busy),
        .done             (ph_done),
        .entry_valid      (ph_entry_valid),
        .entry_x          (ph_entry_x),
        .ev_ball_hit      (ev_ball_hit),
        .ev_impact        (ev_impact),
        .ev_pin_fall      (ev_pin_fall),
        .ev_wall          (ev_wall),
        .gutter           (ph_gutter),
        .hz_a0            (hz_a0),
        .hz_a1            (hz_a1),
        .hz_b0            (hz_b0),
        .hz_b1            (hz_b1),
        .hz_ta            (hz_ta),
        .hz_tb            (hz_tb),
        .impact_strength  (impact_strength),
        .iron             (ph_iron),
        .jump             (ph_jump),
        .jumped           (ph_jumped),
        .narrow           (ph_narrow),
        .oil_end          (ph_oil),
        .picked           (ph_picked),
        .pin_state        (pin_state),
        .pin_tilt         (pin_tilt),
        .pin_ux           (pin_ux),
        .pin_uy           (pin_uy),
        .pin_x            (pin_x),
        .pin_y            (pin_y),
        .pk               (ph_pk),
        .pk_x             (ph_pk_x),
        .pk_y             (ph_pk_y),
        .ramp_x           (ph_ramp_x),
        .ramp_y           (ph_ramp_y),
        .replay           (ph_replay),
        .seed             (ph_seed),
        .speed            (ph_speed),
        .spin_in          (ph_spin),
        .spin_q           (ph_spin_q),
        .standing_in      (ph_standing),
        .standing_mask    (ph_mask),
        .start            (ph_start),
        .step             (ph_step),
        .tick             (game_ce),
        .wall0            (ph_wall0),
        .wall1            (ph_wall1),
        .wall_x           (ph_wall_x),
        .wind             (ph_wind),
        .x0               (ph_x0)
    );

    // ------------------------------------------------------------ game
    logic [3:0] stage, frame, banner, pins_this_ball;
    logic display_hold, player, cpu_turn, rolling_audio, audio_pwm;
    logic signed [31:0] cam_y, bowler_x;
    logic [15:0] cam_h;
    logic signed [6:0] aim;
    logic [1:0] mode, cpu_level, menu_row, ball_no, last_quality, result_cue;
    logic card_dir, chaos, lend_ok, chaos_win, jump_en;
    logic [3:0] clevel, chaos_start;
    logic [5:0] pk_t;
    logic [1:0] lives, stars, goal_kind;
    logic [3:0] cshot, shots;
    logic [6:0] cprog, last_pts, goal;
    logic [7:0] last_mph10, anim;
    logic signed [7:0] last_spin;
    logic [11:0] level_stars;
    logic quit_open, quit_sel, music_on, sfx_on;
    logic [1:0] set_row, bright;
    logic [2:0] volume;
    logic [9:0] rack;
    logic [3:0]  marks [0:1][0:29];
    logic [11:0] tot_bcd [0:1][0:9];
    logic [9:0]  tot_ok [0:1];
    logic [8:0]  total [0:1];
    bowling_game game (
        .clk              (pix_clk),
        .rst              (game_reset_pipe[1]),
        .aim              (aim),
        .anim             (anim),
        .ball_no          (ball_no),
        .banner           (banner),
        .bowler_x         (bowler_x),
        .bright           (bright),
        .buttons          (play_buttons),
        .c_down           (c_down),
        .cam_h            (cam_h),
        .cam_y            (cam_y),
        .cancel_pulse     (cancel_pulse),
        .card_dir         (card_dir),
        .chaos            (chaos),
        .chaos_start      (chaos_start),
        .chaos_win        (chaos_win),
        .clevel           (clevel),
        .cprog            (cprog),
        .cpu_level        (cpu_level),
        .cpu_turn         (cpu_turn),
        .cshot            (cshot),
        .display_hold     (display_hold),
        .drop_pulse       (drop_pulse),
        .ev_ball_hit      (ev_ball_hit),
        .frame            (frame),
        .game_ce          (game_ce),
        .goal             (goal),
        .goal_kind        (goal_kind),
        .hz_a0            (hz_a0),
        .hz_a1            (hz_a1),
        .hz_b0            (hz_b0),
        .hz_b1            (hz_b1),
        .hz_ta            (hz_ta),
        .hz_tb            (hz_tb),
        .joy_x            (joy_x),
        .joy_y            (joy_y),
        .jump_en          (jump_en),
        .last_mph10       (last_mph10),
        .last_pts         (last_pts),
        .last_quality     (last_quality),
        .last_spin        (last_spin),
        .lend_ok          (lend_ok),
        .level_stars      (level_stars),
        .lives            (lives),
        .marks            (marks),
        .menu_row         (menu_row),
        .mode             (mode),
        .music_on         (music_on),
        .nunchuk_valid    (nunchuk_valid),
        .ph_angle         (ph_angle),
        .ph_ball_active   (ph_ball_active),
        .ph_ball_y        (ph_ball_y),
        .ph_blocked       (ph_blocked),
        .ph_busy          (ph_busy),
        .ph_done          (ph_done),
        .ph_entry_valid   (ph_entry_valid),
        .ph_entry_x       (ph_entry_x),
        .ph_gutter        (ph_gutter),
        .ph_iron          (ph_iron),
        .ph_jump          (ph_jump),
        .ph_jumped        (ph_jumped),
        .ph_mask          (ph_mask),
        .ph_narrow        (ph_narrow),
        .ph_oil           (ph_oil),
        .ph_picked        (ph_picked),
        .ph_pk            (ph_pk),
        .ph_pk_x          (ph_pk_x),
        .ph_pk_y          (ph_pk_y),
        .ph_ramp_x        (ph_ramp_x),
        .ph_ramp_y        (ph_ramp_y),
        .ph_replay        (ph_replay),
        .ph_seed          (ph_seed),
        .ph_speed         (ph_speed),
        .ph_spin          (ph_spin),
        .ph_standing      (ph_standing),
        .ph_start         (ph_start),
        .ph_step          (ph_step),
        .ph_wall0         (ph_wall0),
        .ph_wall1         (ph_wall1),
        .ph_wind          (ph_wind),
        .ph_x0            (ph_x0),
        .pins_this_ball   (pins_this_ball),
        .pk_t             (pk_t),
        .player           (player),
        .quit_open        (quit_open),
        .quit_sel         (quit_sel),
        .rack             (rack),
        .result_cue       (result_cue),
        .rolling_audio    (rolling_audio),
        .set_row          (set_row),
        .sfx_on           (sfx_on),
        .shots            (shots),
        .stage            (stage),
        .stars            (stars),
        .sw_pull          (sw_pull),
        .sw_quality       (sw_quality),
        .sw_speed         (sw_speed),
        .sw_spin          (sw_spin),
        .sw_state         (sw_state),
        .swing_enable     (swing_enable),
        .throw_pulse      (throw_pulse),
        .tot_bcd          (tot_bcd),
        .tot_ok           (tot_ok),
        .total            (total),
        .volume           (volume),
        .z_down           (z_down)
    );

    // rev12: the SwingLab telemetry logger (SW0) is removed to free LUTs; the UART is MicroBlaze only
    assign uart_rtl_0_txd = 1'b1;   // UART idle
    assign {spkl, spkr} = {2{audio_pwm}};
    dynamic_audio #(.MUSIC_TRACK(MUSIC_TRACK)) audio (
        .clk              (pix_clk),
        .rst              (game_reset_pipe[1]),
        .hit              (ev_impact && (stage==2 || stage==4)),
        .impact           (impact_strength),
        .music_enable     (stage != 4'd7 && stage != 4'd10),
        .music_on         (music_on),
        .pwm              (audio_pwm),
        .result_cue       (result_cue),
        .rolling          (rolling_audio),
        .sfx_on           (sfx_on),
        .speed            (ph_speed),
        .volume           (volume)
    );

    // ------------------------------------------------------------ video
    localparam int LAT = 5;
    logic [2:0] sync_pipe [0:LAT-1];
    always_ff @(posedge pix_clk) begin
        sync_pipe[0] <= {hsync, vsync, vde};
        for (int i = 1; i < LAT; i++) sync_pipe[i] <= sync_pipe[i-1];
    end
    assign {hsync_rgb, vsync_rgb, vde_rgb} = sync_pipe[LAT-1];

    logic [9:0] standing_view;
    logic [1:0] hud_mode;
    logic [11:0] hud_rgb;
    wire [1:0] normal_ball_color = (mode == 2 && player) ? 2'd2 : {1'b0, player};
    wire [1:0] ball_color = chaos ? 2'd3 : normal_ball_color;
    bowling_hud hud (
        .clk              (pix_clk),
        .anim             (anim),
        .ball_no          (ball_no),
        .banner           (banner),
        .bright           (bright),
        .card_dir         (card_dir),
        .chaos            (chaos),
        .chaos_start      (chaos_start),
        .chaos_win        (chaos_win),
        .clevel           (clevel),
        .cprog            (cprog),
        .cpu_level        (cpu_level),
        .cpu_turn         (cpu_turn),
        .cshot            (cshot),
        .draw_x           (drawX),
        .draw_y           (drawY),
        .frame            (frame),
        .goal             (goal),
        .goal_kind        (goal_kind),
        .hud_mode         (hud_mode),
        .hud_rgb          (hud_rgb),
        .jump_en          (jump_en),
        .jumped           (ph_jumped),
        .last_mph10       (last_mph10),
        .last_pts         (last_pts),
        .last_quality     (last_quality),
        .last_spin        (last_spin),
        .lend_ok          (lend_ok),
        .level_stars      (level_stars),
        .lives            (lives),
        .marks            (marks),
        .menu_row         (menu_row),
        .mode             (mode),
        .music_on         (music_on),
        .nunchuk_valid    (nunchuk_valid),
        .picked           (ph_picked),
        .pins_this_ball   (pins_this_ball),
        .pk               (ph_pk),
        .pk_t             (pk_t),
        .player           (player),
        .power_live       (power_live),
        .quit_open        (quit_open),
        .quit_sel         (quit_sel),
        .roll_live        (roll_live),
        .set_row          (set_row),
        .sfx_on           (sfx_on),
        .shots            (shots),
        .stage            (stage),
        .standing         (standing_view),
        .stars            (stars),
        .sw_state         (sw_state),
        .tot_bcd          (tot_bcd),
        .tot_ok           (tot_ok),
        .volume           (volume),
        .wind             (ph_wind)
    );
    bowling_renderer renderer (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .draw_x(drawX), .draw_y(drawY), .frame_ce(game_ce),
        .hold(display_hold), .ball_x(ph_ball_x), .ball_y(ph_ball_y), .ball_active(ph_ball_active),
        .gutter(ph_gutter), .spin_q(ph_spin_q), .pin_x(pin_x), .pin_y(pin_y), .pin_state(pin_state),
        .pin_tilt(pin_tilt), .pin_ux(pin_ux), .pin_uy(pin_uy), .stage(stage == 4'd11 ? 4'd0 : stage), .cam_y(cam_y), .cam_h(cam_h),
        .bowler_x(bowler_x), .aim(aim), .oil_end(ph_oil), .aim_show(stage == 4'd1 && !cpu_turn),
        .ball_color(ball_color), .sw_state(sw_state), .anim(anim),
        .chaos(chaos), .narrow(ph_narrow), .iron(ph_iron), .ball_z(ph_ball_z), .ball2_x(ph_ball2_x), .ball2_y(ph_ball2_y),
        .ball2_active(ph_ball2_active), .picked(ph_picked), .pk(ph_pk), .pk_y(ph_pk_y), .pk_x(ph_pk_x),
        .wall0(ph_wall0), .wall1(ph_wall1), .wall_x(ph_wall_x), .ramp_y(ph_ramp_y), .ramp_x(ph_ramp_x),
        .hz_ta(hz_ta), .hz_tb(hz_tb), .hz_a0(hz_a0), .hz_a1(hz_a1), .hz_b0(hz_b0), .hz_b1(hz_b1),
        .standing_view(standing_view),
        .hud_mode(hud_mode), .hud_rgb(hud_rgb), .red(red_r), .green(green_r), .blue(blue_r)
    );
    // Brightness adjustment shared by all three color channels.
    function automatic logic [3:0] scale_channel(
        input logic [3:0] channel,
        input logic [1:0] level
    );
        logic [7:0] product;
        product = 8'(channel) * (8'd5 + 8'(level));
        scale_channel = (level == 2'd3) ? channel : product[6:3];
    endfunction

    always_comb begin
        {red, green, blue} = {
            scale_channel(red_r, bright),
            scale_channel(green_r, bright),
            scale_channel(blue_r, bright)
        };
    end
endmodule
