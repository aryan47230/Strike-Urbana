// AI-assisted. Renders frames from bowling_renderer + bowling_hud and writes PPM images:
//   frame_setup.ppm  : setup camera, full rack, held ball, aim line, scoreboard
//   frame_pins.ppm   : low pin camera, ball near the pocket, some pins toppling/lying
//   rev12: chaos frames (walls, ramp, flying ball, pickup coin, split ball, narrow lane, level
//   cards), the four thumb_*.ppm screenshots for the menu cards (assets/make_mode_cards.py), the menu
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
    logic chaos = 0, lend_ok = 0, narrow = 0, iron = 0, picked = 0, b2act = 0, jump_en = 0, jumped = 0;
    logic [2:0] pk = 0, ta = 0, tb = 0;
    logic [3:0] lvl = 0, cshot = 0, shots = 4'd3;
    logic [5:0] a0 = 0, a1 = 0, b0 = 0, b1 = 0, pky = 0, ry = 0, pk_t = 6'd63;
    logic signed [5:0] pkx = 0, rx = 0;
    logic signed [23:0] bz = 0;
    logic signed [31:0] b2x = 0, b2y = 0, wx [0:1];
    chaos_wall_t w0 = '0, w1 = '0;
    chaos_lvl_t lv;
    logic [6:0] cprog = 0, goal = 7'd30;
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
        .chaos, .clevel(lvl), .chaos_start(4'd9), .lives, .cshot, .cprog, .last_pts(7'd20), .pk, .picked, .pk_t,
        .jump_en, .jumped,
        .lend_ok, .chaos_win(1'b0), .stars, .goal_kind(gk), .goal, .shots, .wind,
        .hud_mode, .hud_rgb);
    bowling_renderer dut (.clk, .rst, .draw_x(dx), .draw_y(dy), .frame_ce, .hold(1'b0),
        .ball_x, .ball_y, .ball_active, .gutter(1'b0), .spin_q(16'sd11520), .pin_x, .pin_y, .pin_state,
        .pin_tilt, .pin_ux, .pin_uy, .stage, .cam_y, .cam_h, .bowler_x, .aim(7'sd6),
        .oil_end(32'(OIL_END_HOUSE)), .aim_show(stage == 1), .ball_color, .sw_state(swv),
        .anim(8'd0), .chaos, .narrow, .iron, .ball_z(bz), .ball2_x(b2x), .ball2_y(b2y), .ball2_active(b2act), .picked,
        .pk, .pk_y(pky), .pk_x(pkx), .wall0(w0), .wall1(w1), .wall_x(wx), .ramp_y(ry), .ramp_x(rx),
        .hz_ta(ta), .hz_tb(tb), .hz_a0(a0), .hz_a1(a1),
        .hz_b0(b0), .hz_b1(b1), .standing_view, .hud_mode, .hud_rgb, .red, .green, .blue);

    // pixel x appears LAT = 5 clocks after draw_x == x
    logic [9:0] px_d [0:4], py_d [0:4];
    always @(posedge clk) begin
        px_d[0] <= dx; py_d[0] <= dy;
        for (int i = 1; i < 5; i++) begin px_d[i] <= px_d[i-1]; py_d[i] <= py_d[i-1]; end
    end

    task automatic set_level(input int n);
        lv = chaos_level(4'(n)); lvl = 4'(n);
        ta = lv.ta; a0 = lv.a0; a1 = lv.a1; tb = lv.tb; b0 = lv.b0; b1 = lv.b1; wind = lv.wind;
        gk = {1'b0, lv.kind}; goal = {2'b0, lv.goal}; shots = lv.shots; narrow = lv.narrow; iron = lv.iron; jump_en = lv.jump;
        w0 = lv.w0; w1 = lv.w1; wx[0] = 32'(lv.w0.x) <<< 17; wx[1] = 32'(lv.w1.x) <<< 17;
        ry = lv.ry; rx = lv.rx; pk = lv.pk; pky = lv.py; pkx = lv.px; picked = 0; b2act = 0; bz = 0; jumped = 0;
    endtask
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
        if ($test$plusargs("quick")) begin $display("PASS renderer setup, swing, follow, aim, zoom, tilted pins"); $finish; end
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
        // ---------------- chaos: HOP OVER, ball in the air over the low wall (menu card)
        bowler_x = 0; ball_color = 3; chaos = 1; mode = 3;
        set_level(2); cshot = 1; cprog = 7; cam_h = 16'd15360;
        stage = 2; bz = 24'sd1048576; jumped = 1; ball_x = 0; ball_y = 32'sd20447232; cam_y = 32'sd11010048;
        wait (dy == 481); wait (dy == 520); dump("thumb_chaos.ppm");
        // HOP OVER: rolling toward the low wall, jump ready
        set_level(2); cshot = 0; cprog = 0; bz = 0;
        cam_y = 32'sd6291456; ball_x = 0; ball_y = 32'sd15728640;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_hop.ppm");
        // ... and in the air over it
        bz = 24'sd1048576; jumped = 1; ball_y = 32'sd20447232; cam_y = 32'sd11010048;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_jump.ppm");
        // GUTTER ALLEY: narrow lane, the guardrail coin floating ahead (setup camera)
        set_level(3); stage = 1; cam_y = -32'sd12582912; ball_x = 0; ball_y = 0;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_alley.ppm");
        // ... grabbed: lit rails, glowing ball, power-up pop
        picked = 1; pk_t = 6'd10; stage = 2; cam_y = 32'sd3145728; ball_y = 32'sd12582912; ball_x = -32'sd262144;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_rails.ppm");
        pk_t = 6'd63;
        // TWIN PINS: big-ball coin ahead of the 2-3 split
        set_level(6); stage = 1; picked = 0; cam_y = -32'sd12582912; ball_x = 0; ball_y = 0;
        for (int i = 0; i < 10; i++) pin_state[i] = i == 1 || i == 2 ? 3'd0 : 3'd4;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_twin.ppm");
        for (int i = 0; i < 10; i++) pin_state[i] = 0;
        // HOOK AROUND: spin coin and the wall guarding the head pin (pin view)
        set_level(5); stage = 1; cam_y = PIN_Y0 - 32'sd23592960; cam_h = 16'd12288; ball_x = 0; ball_y = 0;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_hook.ppm");
        // IRON PINS: the heavy-ball coin spinning above the lane, ball rolling toward it
        set_level(4); stage = 2; cam_y = -32'sd3145728; cam_h = 16'd15360; ball_x = -32'sd524288; ball_y = 32'sd2621440;
        wait (dy == 481); wait (dy == 520); dump("frame_chaos_coin.ppm");
        wait (dy == 481); wait (dy == 520); wait (dy == 481); wait (dy == 520); dump("frame_chaos_coin2.ppm");
        // level cards
        set_level(2); stage = 9; anim = 8'd60; lives = 2;
        wait (dy == 481); wait (dy == 520); dump("frame_level_intro.ppm");
        set_level(6); stage = 10; lend_ok = 1; stars = 2; anim = 8'd90; cshot = 2; cprog = 24;
        wait (dy == 481); wait (dy == 520); dump("frame_level_clear.ppm");
        // ---------------- menu: mode cards
        chaos = 0; mode = 3; stage = 0; anim = 8'd60; lives = 3;
        wait (dy == 481); wait (dy == 520); dump("frame_menu.ppm");
        mode = 2; anim = 8'd4; wait (dy == 481); wait (dy == 520); dump("frame_menu_slide.ppm");
        $finish;
    end
endmodule
