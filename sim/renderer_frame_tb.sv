// AI-assisted. Renders frames from bowling_renderer + bowling_hud and writes PPM images:
//   frame_setup.ppm  : setup camera, full rack, held ball, aim line, scoreboard
//   frame_pins.ppm   : low pin camera, ball near the pocket, some pins toppling/lying
//   rev11: chaos frames (hazards, rails, big ball, gold pin, spinner, level cards), the four
//   thumb_*.ppm screenshots for the menu cards (assets/make_mode_cards.py), the card menu
module renderer_frame_tb;
    import bowling_pkg::*;
    logic clk = 0, rst = 1;
    always #5 clk = ~clk;
    logic [9:0] dx = 0, dy = 0;
    always @(posedge clk) begin
        if (dx == 799) begin dx <= 0; dy <= dy == 524 ? 10'd0 : dy + 1'b1; end
        else dx <= dx + 1'b1;
    end
    wire frame_ce = dx == 0 && dy == 480;

    logic signed [31:0] ball_x, ball_y, cam_y, bowler_x;
    logic ball_active;
    logic [3:0] stage;
    logic [3:0] bnr = 4'd1;
    logic [15:0] cam_h;
    logic signed [31:0] pin_x [0:9], pin_y [0:9];
    logic [2:0] pin_state [0:9];
    logic [11:0] pin_tilt [0:9];
    logic signed [15:0] pin_ux [0:9], pin_uy [0:9];
    logic [3:0]  marks [0:1][0:29];
    logic [11:0] tot_bcd [0:1][0:9];
    logic [9:0]  tot_ok [0:1];
    logic [9:0] standing_view;
    logic [1:0] hud_mode;
    logic [11:0] hud_rgb;
    logic [3:0] red, green, blue;
    logic [1:0] swv = 0;
    logic [1:0] mode = 2'd2, lives = 2'd3, stars = 2'd0, gk = 2'd0;
    logic chaos = 0, big = 0, rails = 0, lend_ok = 0;
    logic [2:0] pu = 0, lvl = 0, ta = 0, tb = 0;
    logic [3:0] tgt = 4'd15, cshot = 0, shots = 4'd3;
    logic [5:0] a0 = 0, a1 = 0, b0 = 0, b1 = 0;
    logic [6:0] cprog = 0, spin_t = 7'd127, goal = 7'd30;
    logic [7:0] anim = 8'd20;
    logic signed [2:0] wind = 0;
    logic [1:0] ball_color = 0;
    localparam int PX [0:9] = '{PIN_X0, PIN_X1, PIN_X2, PIN_X3, PIN_X4, PIN_X5, PIN_X6, PIN_X7, PIN_X8, PIN_X9};
    localparam int PY [0:9] = '{PIN_Y0, PIN_Y1, PIN_Y2, PIN_Y3, PIN_Y4, PIN_Y5, PIN_Y6, PIN_Y7, PIN_Y8, PIN_Y9};

    bowling_hud hud (.clk, .draw_x(dx), .draw_y(dy), .stage, .mode, .cpu_level(2'd1),
        .menu_row(2'd0), .card_dir(1'b1), .player(1'b0), .cpu_turn(1'b0), .frame(4'd3), .ball_no(2'd1), .banner(bnr),
        .last_mph10(8'd172), .last_spin(8'sd45), .last_quality(2'd0), .pins_this_ball(4'd7), .anim,
        .marks, .tot_bcd, .tot_ok, .sw_state(2'd1), .power_live(6'd40), .roll_live(8'sd30),
        .nunchuk_valid(1'b1), .standing(standing_view),
        .chaos, .clevel(lvl), .chaos_start(3'd2), .lives, .cshot, .cprog, .last_pts(7'd20), .pu, .spin_t,
        .lend_ok, .chaos_win(1'b0), .stars, .goal_kind(gk), .goal, .shots, .wind,
        .hud_mode, .hud_rgb);
    bowling_renderer dut (.clk, .rst, .draw_x(dx), .draw_y(dy), .frame_ce, .hold(1'b0),
        .ball_x, .ball_y, .ball_active, .gutter(1'b0), .spin_q(16'sd11520), .pin_x, .pin_y, .pin_state,
        .pin_tilt, .pin_ux, .pin_uy, .stage, .cam_y, .cam_h, .bowler_x, .aim(7'sd6),
        .oil_end(32'(OIL_END_HOUSE)), .aim_show(stage == 1), .ball_color, .sw_state(swv),
        .anim(8'd0), .chaos, .big, .rails, .pu, .target_pin(tgt), .hz_ta(ta), .hz_tb(tb), .hz_a0(a0), .hz_a1(a1),
        .hz_b0(b0), .hz_b1(b1), .standing_view, .hud_mode, .hud_rgb, .red, .green, .blue);

    // pixel x appears LAT = 5 clocks after draw_x == x
    logic [9:0] px_d [0:4], py_d [0:4];
    always @(posedge clk) begin
        px_d[0] <= dx; py_d[0] <= dy;
        for (int i = 1; i < 5; i++) begin px_d[i] <= px_d[i-1]; py_d[i] <= py_d[i-1]; end
    end

    task automatic dump(input string name);
        integer fd;
        // wait for the start of a frame, then one complete frame
        wait (dx == 0 && dy == 0); @(posedge clk);
        fd = $fopen(name, "w");
        $fwrite(fd, "P3\n640 480\n15\n");
        while (!(px_d[4] == 639 && py_d[4] == 479)) begin
            @(negedge clk);
            if (px_d[4] < 640 && py_d[4] < 480) $fwrite(fd, "%0d %0d %0d\n", red, green, blue);
        end
        @(negedge clk);
        $fwrite(fd, "%0d %0d %0d\n", red, green, blue);
        $fclose(fd);
        $display("wrote %s", name);
    endtask

    initial begin
        for (int p = 0; p < 2; p++) begin
            tot_ok[p] = 10'b0000000011;
            for (int i = 0; i < 30; i++) marks[p][i] = 0;
            for (int i = 0; i < 10; i++) tot_bcd[p][i] = 0;
        end
        marks[0][1] = 1; marks[0][3] = 4'd10; marks[0][4] = 2; tot_bcd[0][0] = 12'h020; tot_bcd[0][1] = 12'h035;
        marks[1][0] = 4'd11; marks[1][1] = 3; marks[1][3] = 4'd12; marks[1][4] = 2; tot_bcd[1][0] = 12'h008; tot_bcd[1][1] = 12'h024;
        // ---------------- setup view
        stage = 1; cam_y = -32'sd12582912; cam_h = 16'd15360; bowler_x = 0;
        ball_x = 0; ball_y = 0; ball_active = 1;
        for (int i = 0; i < 10; i++) begin
            pin_x[i] = PX[i]; pin_y[i] = PY[i]; pin_state[i] = 0; pin_tilt[i] = 0; pin_ux[i] = 0; pin_uy[i] = 16384;
        end
        repeat (10) @(posedge clk); rst = 0;
        wait (dy == 481); wait (dy == 520);
        dump("frame_setup.ppm");
        swv = 1; ball_y = 0; wait (dy == 481); wait (dy == 520); dump("frame_backswing.ppm");
        swv = 2; wait (dy == 481); wait (dy == 520); dump("frame_release.ppm");
        // just after release: camera starting to follow, follow-through pose
        swv = 0; stage = 2; cam_y = -32'sd7864320; ball_x = 32'sd131072; ball_y = 32'sd1572864;
        wait (dy == 481); wait (dy == 520); dump("frame_follow.ppm");
        // aiming with bowler moved left
        stage = 1; cam_y = -32'sd12582912; bowler_x = -32'sd786432; ball_y = 0;
        wait (dy == 481); wait (dy == 520); dump("frame_aimleft.ppm");
        bowler_x = 0;
        // zoomed pin view while aiming (stick up)
        cam_y = PIN_Y0 - 32'sd13107200; cam_h = 16'd10240;
        wait (dy == 481); wait (dy == 520); dump("frame_zoom.ppm");
        // ---------------- pin camera, action
        stage = 2; cam_y = PIN_Y0 - 32'sd9437184; cam_h = 16'd7680;
        ball_x = 32'sd196608; ball_y = PIN_Y0 - 32'sd393216; ball_active = 1;
        pin_state[0] = 2; pin_tilt[0] = 12'd500; pin_ux[0] = -16'sd6000; pin_uy[0] = 16'sd15240;
        pin_state[2] = 3; pin_tilt[2] = 12'd1023; pin_ux[2] = 16'sd16384; pin_uy[2] = 0;
        pin_x[2] = PIN_X2 + 32'sd131072;
        pin_state[5] = 3; pin_tilt[5] = 12'd1023; pin_ux[5] = 16'sd8000; pin_uy[5] = 16'sd14300;
        pin_state[9] = 4;
        wait (dy == 481); wait (dy == 520);
        dump("frame_pins.ppm");
        dump("thumb_cpu.ppm");
        // ---------------- result banners (pin camera) and menu
        stage = 3; bnr = 4'd1; wait (dy == 481); wait (dy == 520); dump("frame_strike.ppm");
        mode = 1; wait (dy == 481); wait (dy == 520); dump("thumb_2p.ppm"); mode = 2;
        bnr = 4'd2; wait (dy == 481); wait (dy == 520); dump("frame_spare.ppm");
        bnr = 4'd3; wait (dy == 481); wait (dy == 520); dump("frame_gutter.ppm");
        // ---------------- mode card screenshots
        for (int i = 0; i < 10; i++) begin
            pin_x[i] = PX[i]; pin_y[i] = PY[i]; pin_state[i] = 0; pin_tilt[i] = 0; pin_ux[i] = 0; pin_uy[i] = 16384;
        end
        stage = 1; bnr = 0; cam_y = -32'sd12582912; cam_h = 16'd15360; bowler_x = 0; ball_x = 0; ball_y = 0;
        mode = 0; wait (dy == 481); wait (dy == 520); dump("thumb_practice.ppm");
        // ---------------- chaos: TURBO LANE, rails, big glowing ball rolling over the boost arrows
        bowler_x = 0; ball_color = 3;
        chaos = 1; mode = 3; lvl = 6; gk = 0; goal = 50; shots = 3; cshot = 1; cprog = 20; wind = -1;
        ta = 3'd4; a0 = 6'd5; a1 = 6'd8; tb = 3'd2; b0 = 6'd30; b1 = 6'd40;
        pu = 3'd1; big = 1; rails = 1; spin_t = 7'd127;
        stage = 2; cam_y = -32'sd7864320; cam_h = 16'd15360; ball_x = -32'sd262144; ball_y = 32'sd2621440;
        wait (dy == 481); wait (dy == 520); dump("thumb_chaos.ppm");
        // slick and pins further down
        pu = 3'd2; big = 0; cam_y = 32'sd18874368; ball_y = 32'sd26214400; ball_x = 32'sd393216;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_slick.ppm");
        // ice rink, spinner landing on GUARDRAILS at the setup camera
        lvl = 1; ta = 3'd1; a0 = 6'd12; a1 = 6'd30; tb = 0; wind = 0; gk = 0; goal = 40; cshot = 0; cprog = 0;
        stage = 1; cam_y = -32'sd12582912; ball_y = 0; ball_x = 0; spin_t = 7'd44; pu = 3'd2; rails = 1;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_spinner.ppm");
        // sand + wind, mid lane
        lvl = 4; ta = 3'd3; a0 = 6'd18; a1 = 6'd28; wind = 2; pu = 3'd5; rails = 0; spin_t = 7'd127;
        stage = 2; cam_y = 32'sd9437184; ball_y = 32'sd18874368; ball_x = 32'sd131072;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_sand.ppm");
        // bullseye: gold pin, pin camera
        lvl = 5; ta = 0; wind = -1; gk = 2; goal = 3; shots = 5; cshot = 2; cprog = 1; tgt = 4'd8; pu = 0;
        stage = 1; cam_y = PIN_Y0 - 32'sd13107200; cam_h = 16'd10240;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_target.ppm");
        // level cards
        tgt = 15; cam_y = -32'sd12582912; cam_h = 16'd15360; lvl = 2; gk = 0; goal = 40; shots = 3; wind = 0;
        stage = 9; anim = 8'd60; lives = 2; wait (dy == 481); wait (dy == 520); dump("frame_level_intro.ppm");
        stage = 10; lend_ok = 1; stars = 2; anim = 8'd90; cshot = 2; cprog = 44;
        wait (dy == 481); wait (dy == 520); dump("frame_level_clear.ppm");
        // ---------------- menu: mode cards
        chaos = 0; mode = 3; stage = 0; anim = 8'd60; lives = 3;
        wait (dy == 481); wait (dy == 520); dump("frame_menu.ppm");
        mode = 2; anim = 8'd4; wait (dy == 481); wait (dy == 520); dump("frame_menu_slide.ppm");
        $finish;
    end
endmodule
