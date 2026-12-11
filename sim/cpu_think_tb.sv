// AI-assisted. CPU THINK regression (rev10): human throws with the button fallback, then the
// CPU at level CL (0 easy, 1 medium, 2 hard) bowls frame 1. Traces every Hard dry-run candidate.
// rev9 bug: a dry run could finish with substeps still queued and Hard waited forever in THINK.
// game_ce every CE clocks (20000 keeps the sim fast; the board period is 420000).
module cpu_think_tb;
    parameter int CL = 2, CE = 20000;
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

    logic card_dir, chaos, lend_ok, chaos_win, jump_en;
    logic ph_replay, ph_jump, ph_iron, ph_narrow, ph_picked, ph_blocked, ph_jumped, ph_ball2_active;
    chaos_wall_t ph_wall0, ph_wall1;
    logic [5:0] ph_ramp_y, ph_pk_y, pk_t;
    logic signed [5:0] ph_ramp_x, ph_pk_x;
    logic [2:0] ph_pk;
    logic signed [23:0] ph_ball_z;
    logic signed [31:0] ph_ball2_x, ph_ball2_y, ph_wall_x [0:1];
    logic [2:0] hz_ta, hz_tb;
    logic [3:0] clevel, chaos_start;
    logic [5:0] hz_a0, hz_a1, hz_b0, hz_b1;
    logic signed [2:0] ph_wind;
    logic [1:0] lives, stars, goal_kind;
    logic [3:0] cshot, shots;
    logic [6:0] cprog, last_pts, goal;
    bowling_physics physics (.clk, .rst, .start(ph_start), .step(ph_step), .x0(ph_x0), .angle(ph_angle),
        .speed(ph_speed), .spin_in(ph_spin), .seed(ph_seed), .standing_in(ph_standing), .oil_end(ph_oil),
        .tick(game_ce), .replay(ph_replay), .jump(ph_jump), .iron(ph_iron), .narrow(ph_narrow),
        .wall0(ph_wall0), .wall1(ph_wall1), .ramp_y(ph_ramp_y), .ramp_x(ph_ramp_x), .pk(ph_pk), .pk_y(ph_pk_y), .pk_x(ph_pk_x),
        .ball_z(ph_ball_z), .ball2_x(ph_ball2_x), .ball2_y(ph_ball2_y), .ball2_active(ph_ball2_active), .wall_x(ph_wall_x),
        .picked(ph_picked), .blocked(ph_blocked), .jumped(ph_jumped),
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
        .cprog, .last_pts, .jump_en, .pk_t, .lend_ok, .chaos_win, .stars, .goal_kind, .goal, .shots,
        .ph_replay, .ph_jump, .ph_iron, .ph_narrow, .ph_wall0, .ph_wall1, .ph_ramp_y, .ph_ramp_x, .ph_pk, .ph_pk_y, .ph_pk_x,
        .ph_picked, .ph_blocked, .ph_jumped, .hz_ta, .hz_tb, .hz_a0, .hz_a1, .hz_b0, .hz_b1, .ph_wind, .player, .cpu_turn, .frame, .ball_no, .banner,
        .last_mph10, .last_spin, .last_quality, .pins_this_ball, .rack, .anim, .marks, .tot_bcd, .tot_ok,
        .total, .rolling_audio, .result_cue);

    integer frames = 0;
    always begin
        repeat (CE) @(posedge clk);
        game_ce <= 1; @(posedge clk); game_ce <= 0; frames++;
    end
    logic [3:0] last_stage = 15;
    always @(posedge clk) if (stage != last_stage) begin
        last_stage <= stage;
        $display("[f%0d] stage %0d frame %0d ball %0d player %0d cpu %0d banner %0d pins %0d mask %b totals %0d/%0d",
                 frames, stage, frame, ball_no, player, cpu_turn, banner, pins_this_ball, rack, total[0], total[1]);
    end
    // dry-run trace
    logic [6:0] pc = 0; logic pd = 1; int nstep = 0;
    always @(posedge clk) begin
        if (ph_step) nstep++;
        if (stage == 8 && (game.cand != pc || ph_done != pd))
            $display("  t=%0t f%0d cand %0d done %0d dry %0d steps %0d busy %0d", $time, frames, game.cand, ph_done, game.dry, nstep, ph_busy);
        pc <= game.cand; pd <= ph_done;
    end
    // press a button for a few frames
    task automatic press(input logic [1:0] b);
        buttons = b; repeat (4) @(posedge game_ce); buttons = 0; repeat (4) @(posedge game_ce);
    endtask
    initial begin
        repeat (10) @(posedge clk); rst = 0;
        repeat (3) @(posedge game_ce);
        force game.cpu_level = CL;
        repeat (5) @(posedge game_ce);
        $display("menu: mode %0d (2 = vs CPU)", mode);
        press(2'b10);                                    // BTN2 starts
        for (int k = 0; k < 4000 && !(stage == 7) && !(frame == 2 && stage == 1); k++) begin
            @(posedge game_ce);
            if (stage == 1 && !cpu_turn && anim > 10) press(k[0] ? 2'b10 : 2'b01);
        end
        $display("END after %0d video frames: stage %0d totals P1 %0d CPU %0d", frames, stage, total[0], total[1]);
        $finish;
    end
endmodule
