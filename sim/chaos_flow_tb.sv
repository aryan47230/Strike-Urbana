// AI-assisted. Chaos mode flow test (rev11): for every level, start Chaos at that level and
// play one attempt with the button fallback; prints each stage change with the level,
// shots, progress, power-up and lives, then the level outcome.
// (Derived from the game flow smoke test: bowling_game + bowling_physics with the button
// fallback (no Nunchuk). Menu -> start -> several frames of throws; prints every stage
// change, banners and running totals. game_ce is pulsed every 4000 clocks (enough for
// the 4 physics substeps of a frame).
module chaos_flow_tb;
    import bowling_pkg::*;
    logic clk = 0, rst = 1, game_ce = 0;
    always #5 clk = ~clk;
    logic [1:0] buttons = 0;
    logic swing_enable, ph_start, ph_step, ph_busy, ph_done, ph_ball_active, ph_gutter, ph_entry_valid;
    logic ev_ball_hit, ev_pin_fall, ev_wall, display_hold, player, cpu_turn, rolling_audio;
    logic signed [31:0] ph_x0, ph_oil, ph_ball_x, ph_ball_y, ph_entry_x, cam_y, bowler_x;
    logic signed [6:0] ph_angle, aim;
    logic [16:0] ph_speed;
    logic signed [7:0] ph_spin, last_spin;
    logic [15:0] ph_seed, cam_h;
    logic [9:0] ph_standing, ph_mask, rack;
    logic signed [15:0] ph_spin_q;
    logic signed [31:0] pin_x [0:9], pin_y [0:9];
    logic [2:0] pin_state [0:9];
    logic [11:0] pin_tilt [0:9];
    logic signed [15:0] pin_ux [0:9], pin_uy [0:9];
    logic [3:0] stage, frame, banner, pins_this_ball;
    logic [1:0] mode, cpu_level, menu_row, ball_no, last_quality, result_cue;
    logic [7:0] last_mph10, anim;
    logic [3:0]  marks [0:1][0:29];
    logic [11:0] tot_bcd [0:1][0:9];
    logic [9:0]  tot_ok [0:1];
    logic [8:0]  total [0:1];

    logic ph_big, ph_heavy, ph_rails, ph_spin2, card_dir, chaos, lend_ok, chaos_win;
    logic [2:0] hz_ta, hz_tb, clevel, chaos_start, pu;
    logic [5:0] hz_a0, hz_a1, hz_b0, hz_b1;
    logic signed [2:0] ph_wind;
    logic [1:0] lives, stars, goal_kind;
    logic [3:0] cshot, target_pin, shots;
    logic [6:0] cprog, last_pts, spin_t, goal;
    bowling_physics physics (.clk, .rst, .start(ph_start), .step(ph_step), .x0(ph_x0), .angle(ph_angle),
        .speed(ph_speed), .spin_in(ph_spin), .seed(ph_seed), .standing_in(ph_standing), .oil_end(ph_oil), .big_ball(ph_big), .heavy(ph_heavy), .rails(ph_rails), .spin_x2(ph_spin2),
        .hz_ta, .hz_tb, .hz_a0, .hz_a1, .hz_b0, .hz_b1, .wind(ph_wind),
        .busy(ph_busy), .done(ph_done), .ball_x(ph_ball_x), .ball_y(ph_ball_y), .ball_active(ph_ball_active),
        .gutter(ph_gutter), .spin_q(ph_spin_q), .pin_x, .pin_y, .pin_state, .pin_tilt, .pin_ux, .pin_uy,
        .standing_mask(ph_mask), .entry_x(ph_entry_x), .entry_valid(ph_entry_valid), .ev_ball_hit,
        .ev_pin_fall, .ev_wall);
    bowling_game game (.clk, .rst, .game_ce, .buttons, .nunchuk_valid(1'b0), .c_down(1'b0), .z_down(1'b0),
        .joy_x(8'd128), .joy_y(8'd128), .swing_enable, .throw_pulse(1'b0), .drop_pulse(1'b0),
        .cancel_pulse(1'b0), .sw_speed(17'd0), .sw_spin(8'sd0), .sw_pull(8'sd0), .sw_quality(2'd0),
        .sw_state(2'd0), .ph_start, .ph_step, .ph_x0, .ph_angle, .ph_speed, .ph_spin, .ph_seed,
        .ph_standing, .ph_oil, .ph_busy, .ph_done, .ph_mask, .ph_ball_active, .ph_gutter, .ph_ball_y,
        .ph_entry_x, .ph_entry_valid, .ev_ball_hit, .stage, .display_hold, .cam_y, .cam_h, .bowler_x,
        .aim, .mode, .cpu_level, .menu_row, .card_dir, .chaos, .clevel, .chaos_start, .lives, .cshot,
        .target_pin, .cprog, .last_pts, .pu, .spin_t, .lend_ok, .chaos_win, .stars, .goal_kind, .goal, .shots,
        .ph_big, .ph_heavy, .ph_rails, .ph_spin2, .hz_ta, .hz_tb, .hz_a0, .hz_a1, .hz_b0, .hz_b1, .ph_wind, .player, .cpu_turn, .frame, .ball_no, .banner,
        .last_mph10, .last_spin, .last_quality, .pins_this_ball, .rack, .anim, .marks, .tot_bcd, .tot_ok,
        .total, .rolling_audio, .result_cue);

    integer frames = 0;
    always begin
        repeat (4000) @(posedge clk);
        game_ce <= 1; @(posedge clk); game_ce <= 0; frames++;
    end
    logic [3:0] last_stage = 15;
    always @(posedge clk) if (stage != last_stage) begin
        last_stage <= stage;
        $display("[f%0d] stage %0d lvl %0d shot %0d prog %0d/%0d pu %0d tgt %0d lives %0d banner %0d pins %0d rack %b",
                 frames, stage, clevel, cshot, cprog, goal, pu, target_pin, lives, banner, pins_this_ball, rack);
    end
    task automatic press(input logic [1:0] b);
        buttons = b; repeat (4) @(posedge game_ce); buttons = 0; repeat (4) @(posedge game_ce);
    endtask
    integer maxy;
    logic [2:0] lvl_r;
    initial begin
        for (int lvl = 0; lvl < 8; lvl++) begin
            rst = 1; repeat (10) @(posedge clk); rst = 0;
            lvl_r = 3'(lvl); force game.chaos_start = lvl_r;
            repeat (5) @(posedge game_ce);
            press(2'b01);                                // BTN1: mode 2 -> 3 (chaos)
            $display("=== level %0d  mode %0d", lvl + 1, mode);
            press(2'b10);                                // start
            maxy = 0;
            for (int k = 0; k < 6000 && !(stage == 10 && anim > 70); k++) begin
                @(posedge game_ce);
                if ((stage == 9 && anim > 45) || (stage == 1 && spin_t > 50 && anim > 4)) press(k[0] ? 2'b10 : 2'b01);
            end
            $display("=== level %0d result: %s  prog %0d/%0d after %0d shots, stars %0d",
                     lvl + 1, lend_ok ? "CLEAR" : "FAIL", cprog, goal, cshot, stars);
            press(2'b10);
            repeat (3) @(posedge game_ce);
            $display("    next stage %0d level %0d lives %0d", stage, clevel, lives);
            release game.chaos_start;
        end
        $finish;
    end
endmodule
