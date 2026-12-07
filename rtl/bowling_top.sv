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
(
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
    
    logic pix_clk, pix_clk_5x, clk, clk_100MHz;
    logic locked;
    logic [9:0] drawX, drawY;

    logic hsync, vsync, vde, hsync_rgb, vsync_rgb, vde_rgb;
    logic [3:0] red, green, blue;
    logic reset_ah;
    
    wire mb_uart_txd;
    wire board_clk;
    IBUF board_clk_buffer (.I(Clk), .O(board_clk));
    assign reset_ah = reset_rtl_0;
    
    
    microblaze mb_block_i (
        .clk_100MHz(board_clk),
        .gpio_usb_int_tri_i(gpio_usb_int_tri_i),
        .gpio_usb_keycode_0_tri_o(),
        .gpio_usb_keycode_1_tri_o(),
        .gpio_usb_rst_tri_o(gpio_usb_rst_tri_o),
        .reset_rtl_0(~reset_ah), //Block designs expect active low reset, all other modules are active high
        .uart_rtl_0_rxd(uart_rtl_0_rxd),
        .uart_rtl_0_txd(mb_uart_txd),
        .usb_spi_miso(usb_spi_miso),
        .usb_spi_mosi(usb_spi_mosi),
        .usb_spi_sclk(usb_spi_sclk),
        .usb_spi_ss(usb_spi_ss)
    );
        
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

    wire game_ce = drawX == 10'd0 && drawY == 10'd480;
    logic nunchuk_valid, sample_tick, c_down, z_down;
    logic [7:0] joy_x, joy_y;
    logic [15:0] packet_errors;
    logic [9:0] accel_x, accel_y, accel_z;
    nunchuk_reader controller (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .sda(nunchuk_sda), .scl(nunchuk_scl),
        .valid(nunchuk_valid), .sample_tick(sample_tick), .joy_x(joy_x),
        .joy_y(joy_y), .packet_errors(packet_errors), .c_down(c_down), .z_down(z_down),
        .accel_x(accel_x), .accel_y(accel_y), .accel_z(accel_z)
    );

    wire [1:0] play_buttons;
    accel_display diagnostics (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .game_ce(game_ce), .valid(nunchuk_valid),
        .debug_switch(accel_debug), .buttons(bowl_button), .play_buttons(play_buttons),
        .accel_x(accel_x), .accel_y(accel_y), .accel_z(accel_z),
        .left_segments(hex_segA), .left_grid(hex_gridA),
        .right_segments(hex_segB), .right_grid(hex_gridB)
    );

    // ------------------------------------------------------------ swing detector
    logic swing_enable, throw_pulse, drop_pulse, cancel_pulse;
    logic [16:0] sw_speed;
    logic signed [7:0] sw_spin, sw_pull, roll_live;
    logic [1:0] sw_quality, sw_state;
    logic [5:0] sw_power, power_live;
    logic [9:0] mag_live, g_mag;
    nunchuk_swing swing (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .enable(swing_enable),
        .valid(nunchuk_valid), .sample_tick(sample_tick), .z_down(z_down), .joy_x(joy_x),
        .accel_x(accel_x), .accel_y(accel_y), .accel_z(accel_z),
        .throw_pulse(throw_pulse), .drop_pulse(drop_pulse), .cancel_pulse(cancel_pulse),
        .speed(sw_speed), .spin(sw_spin), .pull(sw_pull), .quality(sw_quality), .power(sw_power),
        .swing_state(sw_state), .power_live(power_live), .mag_live(mag_live), .roll_live(roll_live),
        .g_mag(g_mag)
    );

    // ------------------------------------------------------------ physics engine
    logic ph_start, ph_step, ph_busy, ph_done, ph_ball_active, ph_gutter, ph_entry_valid;
    logic ev_ball_hit, ev_pin_fall, ev_wall;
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
        .clk(pix_clk), .rst(game_reset_pipe[1]), .start(ph_start), .step(ph_step),
        .x0(ph_x0), .angle(ph_angle), .speed(ph_speed), .spin_in(ph_spin), .seed(ph_seed),
        .standing_in(ph_standing), .oil_end(ph_oil),
        .tick(game_ce), .replay(ph_replay), .jump(ph_jump), .iron(ph_iron), .narrow(ph_narrow),
        .hz_ta(hz_ta), .hz_tb(hz_tb), .hz_a0(hz_a0), .hz_a1(hz_a1), .hz_b0(hz_b0), .hz_b1(hz_b1), .wind(ph_wind),
        .wall0(ph_wall0), .wall1(ph_wall1), .ramp_y(ph_ramp_y), .ramp_x(ph_ramp_x),
        .pk(ph_pk), .pk_y(ph_pk_y), .pk_x(ph_pk_x),
        .busy(ph_busy), .done(ph_done), .ball_z(ph_ball_z), .ball2_x(ph_ball2_x), .ball2_y(ph_ball2_y),
        .ball2_active(ph_ball2_active), .wall_x(ph_wall_x), .picked(ph_picked), .blocked(ph_blocked), .jumped(ph_jumped),
        .ball_x(ph_ball_x), .ball_y(ph_ball_y), .ball_active(ph_ball_active), .gutter(ph_gutter),
        .spin_q(ph_spin_q), .pin_x(pin_x), .pin_y(pin_y), .pin_state(pin_state), .pin_tilt(pin_tilt),
        .pin_ux(pin_ux), .pin_uy(pin_uy), .standing_mask(ph_mask), .entry_x(ph_entry_x),
        .entry_valid(ph_entry_valid), .ev_ball_hit(ev_ball_hit), .ev_pin_fall(ev_pin_fall), .ev_wall(ev_wall)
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
    logic [9:0] rack;
    logic [3:0]  marks [0:1][0:29];
    logic [11:0] tot_bcd [0:1][0:9];
    logic [9:0]  tot_ok [0:1];
    logic [8:0]  total [0:1];
    bowling_game game (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .game_ce(game_ce), .buttons(play_buttons),
        .nunchuk_valid(nunchuk_valid), .c_down(c_down), .z_down(z_down), .joy_x(joy_x), .joy_y(joy_y),
        .swing_enable(swing_enable), .throw_pulse(throw_pulse), .drop_pulse(drop_pulse),
        .cancel_pulse(cancel_pulse), .sw_speed(sw_speed), .sw_spin(sw_spin), .sw_pull(sw_pull),
        .sw_quality(sw_quality), .sw_state(sw_state),
        .ph_start(ph_start), .ph_step(ph_step), .ph_x0(ph_x0), .ph_angle(ph_angle), .ph_speed(ph_speed),
        .ph_spin(ph_spin), .ph_seed(ph_seed), .ph_standing(ph_standing), .ph_oil(ph_oil),
        .ph_replay(ph_replay), .ph_jump(ph_jump), .ph_iron(ph_iron), .ph_narrow(ph_narrow),
        .ph_wall0(ph_wall0), .ph_wall1(ph_wall1), .ph_ramp_y(ph_ramp_y), .ph_ramp_x(ph_ramp_x),
        .ph_pk(ph_pk), .ph_pk_y(ph_pk_y), .ph_pk_x(ph_pk_x),
        .ph_picked(ph_picked), .ph_blocked(ph_blocked), .ph_jumped(ph_jumped),
        .hz_ta(hz_ta), .hz_tb(hz_tb), .hz_a0(hz_a0), .hz_a1(hz_a1), .hz_b0(hz_b0), .hz_b1(hz_b1), .ph_wind(ph_wind),
        .ph_busy(ph_busy), .ph_done(ph_done), .ph_mask(ph_mask), .ph_ball_active(ph_ball_active),
        .ph_gutter(ph_gutter), .ph_ball_y(ph_ball_y), .ph_entry_x(ph_entry_x),
        .ph_entry_valid(ph_entry_valid), .ev_ball_hit(ev_ball_hit),
        .stage(stage), .display_hold(display_hold), .cam_y(cam_y), .cam_h(cam_h), .bowler_x(bowler_x),
        .aim(aim), .mode(mode), .cpu_level(cpu_level), .menu_row(menu_row), .card_dir(card_dir),
        .chaos(chaos), .clevel(clevel), .chaos_start(chaos_start), .lives(lives), .cshot(cshot),
        .cprog(cprog), .last_pts(last_pts), .jump_en(jump_en), .pk_t(pk_t),
        .lend_ok(lend_ok), .chaos_win(chaos_win), .stars(stars), .goal_kind(goal_kind), .goal(goal), .shots(shots),
        .player(player), .cpu_turn(cpu_turn), .frame(frame), .ball_no(ball_no), .banner(banner),
        .last_mph10(last_mph10), .last_spin(last_spin), .last_quality(last_quality),
        .pins_this_ball(pins_this_ball), .rack(rack), .anim(anim), .marks(marks), .tot_bcd(tot_bcd),
        .tot_ok(tot_ok), .total(total), .rolling_audio(rolling_audio), .result_cue(result_cue)
    );

    // rev12: the SwingLab telemetry logger (SW0) is removed to free LUTs; the UART is MicroBlaze only
    assign uart_rtl_0_txd = mb_uart_txd;
    assign spkl = audio_pwm;
    assign spkr = audio_pwm;
    bowling_audio audio (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .rolling(rolling_audio),
        .music_enable(stage != 4'd7 && stage != 4'd2 && stage != 4'd4 && stage != 4'd10), .result_cue(result_cue), .pwm(audio_pwm)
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
    wire [1:0] ball_color = chaos ? 2'd3 : (mode == 2 && player) ? 2'd2 : {1'b0, player};
    bowling_hud hud (
        .clk(pix_clk), .draw_x(drawX), .draw_y(drawY), .stage(stage), .mode(mode), .cpu_level(cpu_level),
        .menu_row(menu_row), .card_dir(card_dir), .player(player), .cpu_turn(cpu_turn), .frame(frame),
        .ball_no(ball_no), .banner(banner), .last_mph10(last_mph10), .last_spin(last_spin),
        .last_quality(last_quality), .pins_this_ball(pins_this_ball), .anim(anim), .marks(marks),
        .tot_bcd(tot_bcd), .tot_ok(tot_ok), .sw_state(sw_state), .power_live(power_live),
        .roll_live(roll_live), .nunchuk_valid(nunchuk_valid), .standing(standing_view),
        .chaos(chaos), .clevel(clevel), .chaos_start(chaos_start), .lives(lives), .cshot(cshot),
        .cprog(cprog), .last_pts(last_pts), .pk(ph_pk), .picked(ph_picked), .pk_t(pk_t), .jump_en(jump_en),
        .jumped(ph_jumped), .lend_ok(lend_ok), .chaos_win(chaos_win),
        .stars(stars), .goal_kind(goal_kind), .goal(goal), .shots(shots), .wind(ph_wind),
        .hud_mode(hud_mode), .hud_rgb(hud_rgb)
    );
    bowling_renderer renderer (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .draw_x(drawX), .draw_y(drawY), .frame_ce(game_ce),
        .hold(display_hold), .ball_x(ph_ball_x), .ball_y(ph_ball_y), .ball_active(ph_ball_active),
        .gutter(ph_gutter), .spin_q(ph_spin_q), .pin_x(pin_x), .pin_y(pin_y), .pin_state(pin_state),
        .pin_tilt(pin_tilt), .pin_ux(pin_ux), .pin_uy(pin_uy), .stage(stage), .cam_y(cam_y), .cam_h(cam_h),
        .bowler_x(bowler_x), .aim(aim), .oil_end(ph_oil), .aim_show(stage == 4'd1 && !cpu_turn),
        .ball_color(ball_color), .sw_state(sw_state), .anim(anim),
        .chaos(chaos), .narrow(ph_narrow), .iron(ph_iron), .ball_z(ph_ball_z), .ball2_x(ph_ball2_x), .ball2_y(ph_ball2_y),
        .ball2_active(ph_ball2_active), .picked(ph_picked), .pk(ph_pk), .pk_y(ph_pk_y), .pk_x(ph_pk_x),
        .wall0(ph_wall0), .wall1(ph_wall1), .wall_x(ph_wall_x), .ramp_y(ph_ramp_y), .ramp_x(ph_ramp_x),
        .hz_ta(hz_ta), .hz_tb(hz_tb), .hz_a0(hz_a0), .hz_a1(hz_a1), .hz_b0(hz_b0), .hz_b1(hz_b1),
        .standing_view(standing_view),
        .hud_mode(hud_mode), .hud_rgb(hud_rgb), .red(red), .green(green), .blue(blue)
    );
endmodule
