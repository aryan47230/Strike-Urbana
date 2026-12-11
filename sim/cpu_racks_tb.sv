// AI-assisted. CPU THINK regression (rev10): human throws with the button fallback, then the
// CPU at level CL (0 easy, 1 medium, 2 hard) bowls frame 1. Traces every Hard dry-run candidate.
// rev9 bug: a dry run could finish with substeps still queued and Hard waited forever in THINK.
// game_ce every CE clocks (20000 keeps the sim fast; the board period is 420000).
module cpu_racks_tb;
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
    logic [9:0] test_rack;
    integer trials;
    always @(posedge clk) if(stage==8 && ph_start) trials++;
    initial begin
        for(int test=0;test<4;test++) begin
            rst=1;repeat(10) @(negedge clk);rst=0;trials=0;
            case(test)
                0:test_rack=10'b0000000001;
                1:test_rack=10'b0001000000;
                2:test_rack=10'b1000000000;
                3:test_rack=10'b1001000000;
            endcase
            force game.cpu_level=2;force game.player_cpu=2'b01;force game.rack=test_rack;
            repeat(5) @(posedge game_ce);press(2'b10);
            wait(stage==2);
            if(trials!=66 || game.best_pins<1) $fatal(1,"FAIL search rack %b trials %0d worst %0d",test_rack,trials,game.best_pins);
            $display("PLAN rack %b trials %0d worst %0d sum %0d x %0d aim %0d speed %0d spin %0d",test_rack,trials,game.best_pins,game.best_sum,ph_x0,ph_angle,ph_speed,ph_spin);
            wait(stage==3);
            // rev16: Hard now throws the searched line with a small human error (about +-0.25 in,
            // +-1 aim step), so a converted dry run no longer guarantees the live ball. Check that
            // the live throw stays within that error of the chosen line; a miss is reported, not fatal.
            if(ph_angle>game.best_angle+7'sd1 || ph_angle<game.best_angle-7'sd1 ||
               ph_x0>game.best_x0+32'sd32768 || ph_x0<game.best_x0-32'sd32768)
                $fatal(1,"FAIL live throw strayed from the searched line, rack %b",test_rack);
            $display("%s rack %b knocked %0d (searched line aim %0d x %0d)",pins_this_ball>=1 ? "PASS":"INFO miss",
                     test_rack,pins_this_ball,game.best_angle,game.best_x0);
            release game.cpu_level;release game.player_cpu;release game.rack;
        end
        $display("PASS CPU searches full parameter set and converts distinct sparse racks");$finish;
    end
    initial begin repeat(30000) @(posedge game_ce);$fatal(1,"FAIL CPU rack search timeout");end
endmodule
