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
    
    logic pix_clk, pix_clk_5x, clk, clk_100MHz;
    logic locked;
    logic [9:0] drawX, drawY;

    logic hsync, vsync, vde, hsync_rgb, vsync_rgb, vde_rgb;
    logic [3:0] red, green, blue;
    logic reset_ah;
    
    wire mb_uart_txd, telemetry_txd;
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
    logic nunchuk_valid, sample_tick, c_down, z_down, z_armed;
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

    logic [2:0] swing_phase;
    logic [1:0] forward_axis;
    logic forward_negative;
    logic signed [10:0] forward_accel;
    logic signed [15:0] forward_velocity;
    logic [15:0] telemetry_frame;
    always_ff @(posedge pix_clk) begin
        if (game_reset_pipe[1]) telemetry_frame<=0;
        else if (game_ce) telemetry_frame<=telemetry_frame+1'b1;
    end
    logic swing_ready, swing_ok;
    logic [5:0] swing_power;
    logic [2:0] swing_spin;
    logic [1:0] swing_strength;
    logic [2:0] stage, spin_mode;
    logic [4:0] angle;
    logic [5:0] power, score;
    logic [1:0] frame_no, ball_pose;
    logic second_ball, gutter;
    logic signed [9:0] lane_x;
    logic [8:0] depth;
    logic [9:0] standing;
    logic [19:0] pin_poses;
    logic [69:0] pin_slide_x, pin_slide_z;
    logic [9:0] pin_mirror;
    logic [2:0] gutter_drop;
    logic cpu_mode, player_two;
    logic [1:0] cpu_level;
    logic [5:0] score_two;
    logic [3:0] shot_pins;
    logic [1:0] result_cue;
    logic rolling_audio, audio_pwm;
    nunchuk_swing swing (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .game_ce(game_ce),
        .enable(stage == 3'd3 && !(cpu_mode && player_two)),
        .valid(nunchuk_valid), .sample_tick(sample_tick), .z_down(z_down), .c_down(c_down),
        .accel_x(accel_x), .accel_y(accel_y), .accel_z(accel_z),
        .ready(swing_ready), .shot_ok(swing_ok), .power(swing_power),
        .spin_mode(swing_spin), .spin_strength(swing_strength),
        .phase(swing_phase), .forward_axis(forward_axis), .forward_negative(forward_negative),
        .forward_accel(forward_accel), .forward_velocity(forward_velocity)
    );
    (* ASYNC_REG="TRUE" *) logic [1:0] telemetry_switch;
    always_ff @(posedge pix_clk) begin
        if (game_reset_pipe[1]) telemetry_switch<=0;
        else telemetry_switch<={telemetry_switch[0],accel_debug};
    end
    assign uart_rtl_0_txd=telemetry_switch[1] ? telemetry_txd : mb_uart_txd;
    swing_telemetry telemetry (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .frame_ce(game_ce),
        .values({telemetry_frame, 6'd0,accel_x, 6'd0,accel_y, 6'd0,accel_z,
                 14'd0,c_down,z_down, 13'd0,stage, 13'd0,swing_phase,
                 13'd0,nunchuk_valid,swing_ready,swing_ok,
                 14'd0,forward_axis, 15'd0,forward_negative,
                 {{5{forward_accel[10]}},forward_accel}, forward_velocity,
                 10'd0,swing_power, 13'd0,swing_spin, 14'd0,swing_strength,
                 packet_errors[13:0],1'b0,z_armed}), .tx(telemetry_txd)
    );
    assign spkl = audio_pwm;
    assign spkr = audio_pwm;
    bowling_audio audio (
        .clk(pix_clk), .rst(game_reset_pipe[1]), .rolling(rolling_audio),
        .music_enable(stage != 3'd7), .result_cue(result_cue), .pwm(audio_pwm)
    );

    // Match the one-cycle latency of the three sprite/background ROM reads.
    always_ff @(posedge pix_clk) begin
        {hsync_rgb,vsync_rgb,vde_rgb} <= {hsync,vsync,vde};
    end

    bowling_motion motion (
        .swing_ready(swing_ready), .swing_ok(swing_ok), .swing_power(swing_power),
        .swing_spin(swing_spin), .swing_strength(swing_strength),
        .clk(pix_clk), .rst(game_reset_pipe[1]), .game_ce(game_ce), .buttons(play_buttons),
        .nunchuk_valid(nunchuk_valid), .joy_x(joy_x), .c_down(c_down), .z_down(z_down), .z_armed(z_armed),
        .stage(stage), .spin_mode(spin_mode), .angle(angle), .power(power), .score(score),
        .frame_no(frame_no), .second_ball(second_ball), .gutter(gutter), .lane_x(lane_x),
        .depth(depth), .ball_pose(ball_pose), .standing(standing), .pin_poses(pin_poses),
        .pin_slide_x(pin_slide_x), .pin_slide_z(pin_slide_z), .pin_mirror(pin_mirror), .gutter_drop(gutter_drop),
        .cpu_mode(cpu_mode), .player_two(player_two), .cpu_level(cpu_level), .score_two(score_two),
        .shot_pins(shot_pins), .rolling_audio(rolling_audio), .result_cue(result_cue)
    );
    bowling_renderer renderer (
        .swing_ready(swing_ready), .swing_ok(swing_ok), .swing_phase(swing_phase),
        .clk(pix_clk), .draw_x(drawX), .draw_y(drawY), .nunchuk_valid(nunchuk_valid), .z_armed(z_armed),
        .stage(stage), .spin_mode(spin_mode), .angle(angle), .power(power), .score(score),
        .frame_no(frame_no), .second_ball(second_ball), .gutter(gutter), .lane_x(lane_x),
        .depth(depth), .ball_pose(ball_pose), .standing(standing), .pin_poses(pin_poses),
        .pin_slide_x(pin_slide_x), .pin_slide_z(pin_slide_z), .pin_mirror(pin_mirror), .gutter_drop(gutter_drop),
        .cpu_mode(cpu_mode), .player_two(player_two), .cpu_level(cpu_level), .score_two(score_two),
        .shot_pins(shot_pins), .red(red), .green(green), .blue(blue)
    );
endmodule



