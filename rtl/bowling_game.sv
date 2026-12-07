// AI-assisted Strike-Urbana v2 game controller (replaces bowling_motion). Cite per course policy.
//
// Wii-style flow on the Nunchuk:
//   SETUP  stick X moves the bowler, C + stick X turns the aim arrow, stick Y up = pin view.
//          Hold Z, swing, let go of Z (nunchuk_swing). No C press is needed to throw.
//   ROLL   the camera follows the ball down the full 60 ft lane (4 physics substeps/frame)
//   RESULT STRIKE / SPARE / GUTTER / count banner; the ten-frame scoreboard updates
//   REPLAY strikes replay in slow motion from a low camera near the pins (deterministic
//          physics: the same throw parameters and seed reproduce the same pin action)
//   SWEEP  fallen pins are cleared, the camera dollies back to the foul line
// Modes: 1P practice, 2P alternating, 1P vs CPU, Chaos (rev11). (rev9: CPU demo removed;
// rev11: the oil-pattern menu option is removed, every mode bowls on the house pattern.)
// Chaos: 8 levels, each with a goal (score / clear splits / gold pin / strike streak), a shot
// limit, lane hazards (ice, reverse-oil slick, sand, boost arrows), crosswind and a power-up
// spinner before every shot; 3 lives for the whole run.
// CPU: Easy aims straight at the head pin with large error; Medium plays the pocket
// with a hook and a spare plan; Hard also searches candidate throws with headless
// physics dry runs and adapts its line from the measured entry point.
module bowling_game
    import bowling_pkg::*;
(
    input  logic clk, rst, game_ce,
    input  logic [1:0] buttons,                 // BTN1, BTN2 (raw, synchronised here)
    input  logic nunchuk_valid, c_down, z_down,
    input  logic [7:0] joy_x, joy_y,
    // swing detector
    output logic swing_enable,
    input  logic throw_pulse, drop_pulse, cancel_pulse,
    input  logic [16:0] sw_speed,
    input  logic signed [7:0] sw_spin, sw_pull,
    input  logic [1:0] sw_quality, sw_state,
    // physics engine
    output logic ph_start, ph_step,
    output logic signed [31:0] ph_x0,
    output logic signed [6:0]  ph_angle,
    output logic [16:0] ph_speed,
    output logic signed [7:0]  ph_spin,
    output logic [15:0] ph_seed,
    output logic [9:0]  ph_standing,
    output logic signed [31:0] ph_oil,
    output logic ph_big, ph_heavy, ph_rails, ph_spin2,
    output logic [2:0] hz_ta, hz_tb,
    output logic [5:0] hz_a0, hz_a1, hz_b0, hz_b1,
    output logic signed [2:0] ph_wind,
    input  logic ph_busy, ph_done,
    input  logic [9:0] ph_mask,
    input  logic ph_ball_active, ph_gutter,
    input  logic signed [31:0] ph_ball_y, ph_entry_x,
    input  logic ph_entry_valid, ev_ball_hit,
    // view / HUD
    output logic [3:0] stage,
    output logic display_hold,                  // headless dry runs: freeze the picture
    output logic signed [31:0] cam_y,           // Q16 inches
    output logic [15:0] cam_h,                  // Q8 inches
    output logic signed [31:0] bowler_x,        // Q16 inches
    output logic signed [6:0]  aim,
    output logic [1:0] mode, cpu_level, menu_row,
    output logic card_dir,                      // last menu card move: 1 = to the right
    // chaos
    output logic chaos,
    output logic [2:0] clevel, chaos_start,
    output logic [1:0] lives,
    output logic [3:0] cshot, target_pin,
    output logic [6:0] cprog, last_pts,
    output logic [2:0] pu,
    output logic [6:0] spin_t,                  // power-up spinner clock (frames since the shot began)
    output logic lend_ok, chaos_win,
    output logic [1:0] stars,
    output logic [1:0] goal_kind,
    output logic [6:0] goal,
    output logic [3:0] shots,
    output logic player, cpu_turn,
    output logic [3:0] frame,                   // 1..10
    output logic [1:0] ball_no,                 // 1..3
    output logic [3:0] banner,
    output logic [7:0] last_mph10,              // mph * 10 (display)
    output logic signed [7:0] last_spin,
    output logic [1:0] last_quality,
    output logic [3:0] pins_this_ball,
    output logic [9:0] rack,                    // pins standing before this ball
    output logic [7:0] anim,                    // frames in the current stage
    // scoreboard: mark codes 0 blank, 1 X, 2 /, 3 -, 4..12 digit 1..9
    output logic [3:0]  marks [0:1][0:29],
    output logic [11:0] tot_bcd [0:1][0:9],
    output logic [9:0]  tot_ok [0:1],
    output logic [8:0]  total [0:1],
    // audio
    output logic rolling_audio,
    output logic [1:0] result_cue
);
    localparam logic [3:0] MENU = 0, SETUP = 1, ROLL = 2, RESULT = 3, REPLAY = 4, DROP = 5,
                           SWEEP = 6, OVER = 7, THINK = 8, LINTRO = 9, LEND = 10;
    localparam logic [3:0] B_NONE = 0, B_STRIKE = 1, B_SPARE = 2, B_GUTTER = 3, B_COUNT = 4,
                           B_DROP = 5, B_TURKEY = 6, B_SPLIT = 7, B_DOUBLE = 8, B_MISS = 9,
                           B_CLEARED = 10, B_TARGET = 11;
    localparam logic signed [31:0] CAM_SETUP_Y = -32'sd12582912;  // 192 in behind the foul line (whole bowler in view)
    localparam logic signed [31:0] CAM_STOP_Y  = PIN_Y0 - 32'sd14155776;  // 216 in before the head pin
    localparam logic signed [31:0] CAM_PINVIEW = PIN_Y0 - 32'sd13107200;  // 200 in
    localparam logic signed [31:0] BOWLER_MAX  = 32'sd1048576;    // 16 in

    // ------------------------------------------------------------ inputs
    (* ASYNC_REG = "TRUE" *) logic [1:0] b_meta, b_sync;
    logic [1:0] b_prev;
    always_ff @(posedge clk) begin b_meta <= buttons; b_sync <= b_meta; end
    wire signed [8:0] sx = $signed({1'b0, joy_x}) - 9'sd128;
    wire signed [8:0] sy = $signed({1'b0, joy_y}) - 9'sd128;
    logic c_prev, z_prev, sx_prev_r, sx_prev_l, sy_prev_u, sy_prev_d;
    wire stick_r = nunchuk_valid && sx > 9'sd50, stick_l = nunchuk_valid && sx < -9'sd50;
    wire stick_u = nunchuk_valid && sy > 9'sd50, stick_d = nunchuk_valid && sy < -9'sd50;

    // ------------------------------------------------------------ game state
    logic [1:0] player_cpu;
    logic [31:0] rng;
    logic [4:0]  nrolls [0:1];
    logic [3:0]  rolls [0:1][0:20];
    logic [1:0]  streak [0:1];
    logic signed [31:0] t_x0;
    logic signed [6:0]  t_angle;
    logic [16:0] t_speed;
    logic signed [7:0]  t_spin;
    logic [15:0] t_seed;
    logic [9:0]  t_rack;
    logic replayed, replay_end, hit_seen, last_was_strike;
    logic [9:0] rack_next;
    logic [15:0] cam_hr;                        // dolly height; cam_h adds the impact shake
    logic [4:0] shake;
    chaos_lvl_t lv;
    logic [1:0] ball_next;
    logic frame_done;
    logic [2:0]  steps_left;
    logic [1:0]  step_cool;
    logic [7:0]  timer;
    logic signed [31:0] cam_target;
    logic [15:0] cam_h_target;
    logic pin_view;
    logic [3:0] knocked;
    logic signed [31:0] adapt_x;                // Hard: learned line correction (Q16 in)

    assign cpu_turn = player_cpu[player];
    assign ph_oil = 32'(OIL_END_HOUSE);
    assign chaos = mode == 2'd3;
    // the spinner has to land before a swing is armed
    assign swing_enable = stage == SETUP && !cpu_turn && nunchuk_valid && !pin_view && !(chaos && spin_t < 7'd48);
    // level parameters and chaos modifiers (inactive outside Chaos, and during CPU dry runs)
    always_comb begin
        lv = chaos_level(clevel);
        goal_kind = lv.kind; goal = lv.goal; shots = lv.shots;
        hz_ta = chaos ? lv.ta : 3'd0; hz_tb = chaos ? lv.tb : 3'd0;
        hz_a0 = lv.a0; hz_a1 = lv.a1; hz_b0 = lv.b0; hz_b1 = lv.b1;
        ph_wind = chaos ? lv.wind : 3'sd0;
        ph_big = chaos && pu == 3'(PU_BIG);
        ph_heavy = chaos && pu == 3'(PU_HEAVY);
        ph_rails = chaos && pu == 3'(PU_RAILS);
        ph_spin2 = chaos && pu == 3'(PU_SPIN);
        // vertical camera jolt on impact (chaos): +-shake/4 * 1/8 in, alternating every 2 frames
        cam_h = shake == 0 ? cam_hr : shake[1] ? cam_hr + {8'd0, shake[4:2], 5'd0} : cam_hr - {8'd0, shake[4:2], 5'd0};
    end

    function automatic logic [3:0] popc(input logic [9:0] m);
        logic [3:0] c; c = 0;
        for (int i = 0; i < 10; i++) c = c + {3'b0, m[i]};
        return c;
    endfunction

    // ------------------------------------------------------------ CPU planner
    // Front-most standing pins give the "key" target for spares.
    logic signed [31:0] spare_x;
    logic [3:0] front_n;
    always_comb begin
        logic signed [35:0] sum;
        logic [1:0] row;
        sum = 0; front_n = 0; row = 3;
        for (int i = 9; i >= 0; i--) begin
            logic [1:0] r;
            r = i == 0 ? 2'd0 : i < 3 ? 2'd1 : i < 6 ? 2'd2 : 2'd3;
            if (rack[i] && r <= row) begin
                if (r < row) begin sum = 0; front_n = 0; row = r; end
                sum = sum + 36'(PX_OF(i)); front_n = front_n + 1'b1;
            end
        end
        spare_x = front_n == 0 ? 32'sd0 : front_n == 1 ? 32'(sum) : front_n == 2 ? 32'(sum >>> 1) :
                  front_n == 3 ? 32'((sum * 21845) >>> 16) : 32'(sum >>> 2);
    end
    function automatic logic signed [31:0] PX_OF(input int i);
        case (i)
            0: return PIN_X0; 1: return PIN_X1; 2: return PIN_X2; 3: return PIN_X3; 4: return PIN_X4;
            5: return PIN_X5; 6: return PIN_X6; 7: return PIN_X7; 8: return PIN_X8; default: return PIN_X9;
        endcase
    endfunction
    // noise: sum of two uniform bytes, centred (triangular, about Gaussian-shaped)
    wire signed [9:0] n_x = $signed({2'b0, rng[7:0]})   + $signed({2'b0, rng[15:8]})  - 10'sd255;
    wire signed [9:0] n_a = $signed({2'b0, rng[15:8]})  + $signed({2'b0, rng[23:16]}) - 10'sd255;
    wire signed [9:0] n_v = $signed({2'b0, rng[23:16]}) + $signed({2'b0, rng[31:24]}) - 10'sd255;
    wire signed [9:0] n_s = $signed({2'b0, rng[31:24]}) + $signed({2'b0, rng[7:0]})   - 10'sd255;
    wire two_players = mode == 2'd1 || mode == 2'd2;

    logic [3:0] cand;                // Hard dry-run search index (0..8)
    logic [3:0] best_pins, best_cand;
    logic signed [31:0] plan_x0;
    logic signed [6:0]  plan_angle;
    logic [16:0] plan_speed;
    logic signed [7:0]  plan_spin;
    logic dry, plan_done;

    // aim from a start x to a target x at the head pin (straight ball): 1.508 in per step
    function automatic logic signed [6:0] aim_to(input logic signed [31:0] from_x, input logic signed [31:0] to_x);
        logic signed [47:0] a;
        a = (48'(to_x - from_x) * 48'sd43) >>> 22;       // /65536 in, *0.672 steps per in
        return a > 40 ? 7'sd40 : a < -40 ? -7'sd40 : 7'(a);
    endfunction

    // ------------------------------------------------------------ scoring engine
    logic sc_go, sc_busy;
    logic sc_p;
    logic [3:0] sc_f;
    logic [4:0] sc_ri;
    logic [8:0] sc_tot;
    logic sc_stop;
    function automatic logic [3:0] mark_of(input logic [3:0] v);
        return v == 0 ? 4'd3 : v == 10 ? 4'd1 : 4'd3 + v;
    endfunction
    function automatic logic [11:0] bcd(input logic [8:0] v);
        logic [3:0] h, t; logic [8:0] r;
        h = v >= 300 ? 3 : v >= 200 ? 2 : v >= 100 ? 1 : 0;
        r = v - 9'(h) * 9'd100;
        t = r >= 90 ? 9 : r >= 80 ? 8 : r >= 70 ? 7 : r >= 60 ? 6 : r >= 50 ? 5 :
            r >= 40 ? 4 : r >= 30 ? 3 : r >= 20 ? 2 : r >= 10 ? 1 : 0;
        return {h, t, 4'(r - 9'(t) * 9'd10)};
    endfunction
    always_ff @(posedge clk) begin
        if (rst) begin
            sc_busy <= 0;
            for (int p = 0; p < 2; p++) begin
                tot_ok[p] <= 0; total[p] <= 0;
                for (int i = 0; i < 30; i++) marks[p][i] <= 0;
                for (int i = 0; i < 10; i++) tot_bcd[p][i] <= 0;
            end
        end else if (sc_go && !sc_busy) begin
            sc_busy <= 1; sc_f <= 0; sc_ri <= 0; sc_tot <= 0; sc_stop <= 0;
            if (nrolls[sc_p] == 0) begin
                tot_ok[sc_p] <= 0; total[sc_p] <= 0;
                for (int i = 0; i < 30; i++) marks[sc_p][i] <= 0;
            end
        end else if (sc_busy) begin
            logic [4:0] n, ri;
            logic [3:0] r0, r1, r2;
            logic h1, h2;
            logic [8:0] t;
            n = nrolls[sc_p]; ri = sc_ri;
            r0 = rolls[sc_p][ri]; r1 = rolls[sc_p][5'(ri + 1)]; r2 = rolls[sc_p][5'(ri + 2)];
            h1 = 5'(ri + 1) < n; h2 = 5'(ri + 2) < n;
            t = sc_tot;
            if (sc_f == 10) sc_busy <= 0;
            else begin
                marks[sc_p][3*sc_f] <= 0; marks[sc_p][3*sc_f+1] <= 0; marks[sc_p][3*sc_f+2] <= 0;
                tot_ok[sc_p][sc_f] <= 0;
                if (!sc_stop && ri < n) begin
                    if (sc_f != 9) begin
                        if (r0 == 10) begin
                            marks[sc_p][3*sc_f+1] <= 1;
                            if (h2) begin t = t + 10 + r1 + r2; tot_ok[sc_p][sc_f] <= 1; end
                            else sc_stop <= 1;
                            sc_ri <= ri + 1;
                        end else begin
                            marks[sc_p][3*sc_f] <= mark_of(r0);
                            if (h1) begin
                                marks[sc_p][3*sc_f+1] <= r0 + r1 == 10 ? 4'd2 : mark_of(r1);
                                if (r0 + r1 == 10) begin
                                    if (h2) begin t = t + 10 + r2; tot_ok[sc_p][sc_f] <= 1; end
                                    else sc_stop <= 1;
                                end else begin t = t + r0 + r1; tot_ok[sc_p][sc_f] <= 1; end
                            end else sc_stop <= 1;
                            sc_ri <= ri + 2;
                        end
                    end else begin
                        logic need3, have;
                        marks[sc_p][27] <= mark_of(r0);
                        if (h1) marks[sc_p][28] <= (r0 != 10 && r0 + r1 == 10) ? 4'd2 : mark_of(r1);
                        if (h2) marks[sc_p][29] <= (r0 == 10 && r1 != 10 && r1 + r2 == 10) ? 4'd2 : mark_of(r2);
                        need3 = r0 == 10 || (h1 && r0 + r1 == 10);
                        have = need3 ? h2 : h1;
                        if (have) begin
                            t = t + r0 + (h1 ? r1 : 4'd0) + (need3 ? r2 : 4'd0);
                            tot_ok[sc_p][9] <= 1;
                        end
                    end
                end
                if (!sc_stop && ri < n) begin
                    sc_tot <= t; tot_bcd[sc_p][sc_f] <= bcd(t); total[sc_p] <= t;
                end
                sc_f <= sc_f + 1'b1;
            end
        end
    end

    // ------------------------------------------------------------ main FSM
    always_ff @(posedge clk) begin
        ph_start <= 0; ph_step <= 0; result_cue <= 0; sc_go <= 0;
        rng <= {rng[30:0], rng[31] ^ rng[21] ^ rng[1] ^ rng[0]};
        if (rst) begin
            stage <= MENU; mode <= 2; cpu_level <= 1; menu_row <= 0; card_dir <= 1;
            clevel <= 0; chaos_start <= 0; lives <= 3; cshot <= 0; cprog <= 0; last_pts <= 0; pu <= 0;
            spin_t <= 0; lend_ok <= 0; chaos_win <= 0; stars <= 0; target_pin <= 4'd15; shake <= 0;
            player <= 0; player_cpu <= 0; frame <= 1; ball_no <= 1; banner <= B_NONE;
            rack <= 10'h3FF; bowler_x <= 0; aim <= 0; cam_y <= CAM_SETUP_Y; cam_hr <= 16'd15360;
            cam_target <= CAM_SETUP_Y; cam_h_target <= 16'd15360; pin_view <= 0;
            display_hold <= 0; rng <= 32'h1D2B_7A41; timer <= 0; anim <= 0;
            last_quality <= 0; pins_this_ball <= 0;
            step_cool <= 0; steps_left <= 0; dry <= 0; plan_done <= 0; adapt_x <= 0;
            c_prev <= 0; z_prev <= 0; b_prev <= 0; sx_prev_r <= 0; sx_prev_l <= 0; sy_prev_u <= 0; sy_prev_d <= 0;
            rolling_audio <= 0; hit_seen <= 0; replayed <= 0; sc_p <= 0;
            for (int p = 0; p < 2; p++) begin nrolls[p] <= 0; streak[p] <= 0; for (int i = 0; i < 21; i++) rolls[p][i] <= 0; end
        end else begin
            if (step_cool != 0) step_cool <= step_cool - 1'b1;
            // physics stepping: steps_left substeps are issued one at a time
            if (steps_left != 0 && !ph_busy && step_cool == 0 && !ph_done) begin
                ph_step <= 1; step_cool <= 2'd3; steps_left <= steps_left - 1'b1;
            end
            if (ev_ball_hit && !hit_seen && !dry && (stage == ROLL || stage == REPLAY)) begin
                hit_seen <= 1; result_cue <= 2'd2;          // pin crash at the actual impact
                if (chaos && stage == ROLL) shake <= ph_heavy || ph_big ? 5'd31 : 5'd19;
            end
            rolling_audio <= (stage == ROLL || stage == REPLAY) && ph_ball_active && !ph_gutter && !hit_seen && !dry;

            if (game_ce) begin
                c_prev <= c_down; z_prev <= z_down; b_prev <= b_sync;
                sx_prev_r <= stick_r; sx_prev_l <= stick_l; sy_prev_u <= stick_u; sy_prev_d <= stick_d;
                if (anim != 8'hFF) anim <= anim + 1'b1;
                if (timer != 0) timer <= timer - 1'b1;
                if (shake != 0) shake <= shake - 1'b1;
                if (spin_t != 7'h7F) spin_t <= spin_t + 1'b1;
                // smooth camera dolly (the "moving background" between and during throws)
                cam_y <= cam_y + ((cam_target - cam_y) >>> 3);
                cam_hr <= 16'($signed({1'b0, cam_hr}) + (($signed({1'b0, cam_h_target}) - $signed({1'b0, cam_hr})) >>> 3));
            end

            case (stage)
            // ======================================================== menu
            MENU: if (game_ce) begin
                display_hold <= 0;
                cam_target <= CAM_SETUP_Y; cam_h_target <= 16'd15360;
                // row 0: mode card (left/right slides the cards); row 1: CPU level or chaos start level
                if (stick_u && !sy_prev_u) menu_row <= 0;
                if (stick_d && !sy_prev_d && mode[1]) menu_row <= 1;
                if (!mode[1]) menu_row <= 0;
                if ((stick_r && !sx_prev_r) || (b_sync[0] && !b_prev[0])) begin
                    if (menu_row == 0) begin mode <= mode + 1'b1; card_dir <= 1; anim <= 0; end
                    else if (mode == 2) cpu_level <= cpu_level == 2 ? 2'd0 : cpu_level + 1'b1;
                    else chaos_start <= chaos_start + 1'b1;
                end else if (stick_l && !sx_prev_l) begin
                    if (menu_row == 0) begin mode <= mode - 1'b1; card_dir <= 0; anim <= 0; end
                    else if (mode == 2) cpu_level <= cpu_level == 0 ? 2'd2 : cpu_level - 1'b1;
                    else chaos_start <= chaos_start - 1'b1;
                end
                if ((c_down && !c_prev) || (z_down && !z_prev) || (b_sync[1] && !b_prev[1])) begin
                    player_cpu <= mode == 2 ? 2'b10 : 2'b00;
                    player <= 0; frame <= 1; ball_no <= 1; rack <= 10'h3FF; adapt_x <= 0;
                    rack_next <= 10'h3FF; ball_next <= 1; frame_done <= 0; t_rack <= 10'h3FF;
                    for (int p = 0; p < 2; p++) begin nrolls[p] <= 0; streak[p] <= 0; end
                    sc_p <= 0; sc_go <= 1; pu <= 0; chaos_win <= 0;
                    if (mode == 3) begin
                        clevel <= chaos_start; lives <= 3; cshot <= 0; cprog <= 0;
                        stage <= LINTRO; anim <= 0;
                    end else begin
                        stage <= SWEEP; timer <= 8'd20; anim <= 0;
                    end
                end
            end
            // ======================================================== aim and throw
            SETUP: begin
                if (cpu_turn) begin
                    stage <= THINK; plan_done <= 0; cand <= 0; best_pins <= 0; best_cand <= 4; anim <= 0;
                end else begin
                    if (game_ce) begin
                        pin_view <= stick_u && sw_state == 0;
                        cam_target <= stick_u && sw_state == 0 ? CAM_PINVIEW : CAM_SETUP_Y;
                        cam_h_target <= stick_u && sw_state == 0 ? 16'd10240 : 16'd15360;
                        if (sw_state == 0 && nunchuk_valid) begin
                            if (c_down) begin
                                if ((stick_r || stick_l) && anim[1:0] == 0) begin
                                    if (stick_r && aim < 7'sd40) aim <= aim + 1'b1;
                                    if (stick_l && aim > -7'sd40) aim <= aim - 1'b1;
                                end
                            end else if (sx > 9'sd16 || sx < -9'sd16) begin
                                logic signed [31:0] nb;
                                nb = bowler_x + (32'(sx) <<< 10);   // up to ~1.9 in per frame
                                bowler_x <= nb > BOWLER_MAX ? BOWLER_MAX : nb < -BOWLER_MAX ? -BOWLER_MAX : nb;
                            end
                        end
                    end
                    if (throw_pulse) begin
                        logic signed [7:0] a;
                        a = 8'(aim) + sw_pull;
                        t_x0 <= bowler_x; t_angle <= a > 40 ? 7'sd40 : a < -40 ? -7'sd40 : 7'(a);
                        t_speed <= sw_speed; t_spin <= sw_spin; t_seed <= rng[15:0]; t_rack <= rack;
                        last_quality <= sw_quality; replayed <= 0;
                        stage <= ROLL; anim <= 0; hit_seen <= 0; ph_start <= 1;
                    end else if (drop_pulse) begin
                        stage <= DROP; banner <= B_DROP; timer <= 8'd100; anim <= 0;
                    end else if (game_ce && !nunchuk_valid && b_sync != 0 && b_prev == 0 && !(chaos && spin_t < 7'd48)) begin
                        // button-only fallback: BTN1 straight, BTN2 hook (17 mph)
                        t_x0 <= bowler_x; t_angle <= aim; t_speed <= 17'(17 * MPH_Q16);
                        t_spin <= b_sync[1] ? 8'sd45 : 8'sd0; t_seed <= rng[15:0]; t_rack <= rack;
                        last_quality <= 0; replayed <= 0;
                        stage <= ROLL; anim <= 0; hit_seen <= 0; ph_start <= 1;
                    end
                end
            end
            // ======================================================== CPU thinking (+ Hard dry runs)
            THINK: begin
                if (!plan_done) begin
                    // base plan
                    logic signed [31:0] tx;
                    if (rack == 10'h3FF) begin
                        if (cpu_level == 0) begin
                            plan_x0 <= 0; plan_angle <= 0; plan_spin <= 0; plan_speed <= 17'(15 * MPH_Q16);
                        end else begin
                            plan_x0 <= 32'(CPU_X0) + (cpu_level == 2 ? adapt_x : 32'sd0);
                            plan_angle <= 7'(CPU_AIM_HOUSE);
                            plan_spin <= cpu_level == 1 ? 8'sd35 : 8'(CPU_SPIN);
                            plan_speed <= 17'(CPU_SPEED);
                            if (cpu_level == 1) plan_angle <= -7'sd2;   // milder hook needs a tighter line
                        end
                    end else begin
                        tx = spare_x;
                        plan_spin <= 0; plan_speed <= 17'(18 * MPH_Q16);
                        if (cpu_level != 0 && tx > 32'sd393216) begin          // right side: cross lane
                            plan_x0 <= -32'sd524288; plan_angle <= aim_to(-32'sd524288, tx);
                        end else if (cpu_level != 0 && tx < -32'sd393216) begin
                            plan_x0 <= 32'sd524288; plan_angle <= aim_to(32'sd524288, tx);
                        end else begin
                            plan_x0 <= tx > BOWLER_MAX ? BOWLER_MAX : tx < -BOWLER_MAX ? -BOWLER_MAX : tx;
                            plan_angle <= 0;
                        end
                    end
                    plan_done <= 1; dry <= cpu_level == 2; cand <= 0;
                end else if (dry) begin
                    // Hard: evaluate 9 candidates (x0 +-1 in, angle +-1) with headless physics
                    display_hold <= 1;
                    // a run can finish with substeps still queued: drop them (the issuer
                    // above only counts down while !ph_done, so waiting for 0 deadlocked)
                    if (!ph_busy && ph_done && step_cool == 0) begin
                        steps_left <= 0;
                        if (cand != 0) begin
                            logic [3:0] pins;
                            pins = popc(rack & ~ph_mask);
                            if (pins > best_pins || (pins == best_pins && cand - 1 == 4)) begin
                                best_pins <= pins; best_cand <= cand - 1'b1;
                            end
                        end
                        if (cand == 9) dry <= 0;
                        else begin
                            t_x0 <= plan_x0 + (32'(cand / 3) - 32'sd1) * 32'sd65536;
                            t_angle <= plan_angle + 7'(cand % 3) - 7'sd1;
                            t_speed <= plan_speed; t_spin <= plan_spin; t_seed <= 16'h5EED; t_rack <= rack;
                            ph_start <= 1; step_cool <= 2'd3; cand <= cand + 1'b1;
                        end
                    end else if (!ph_busy && !ph_done && step_cool == 0 && steps_left == 0)
                        steps_left <= 3'd7;                          // run headless at full speed
                end else if (game_ce && anim >= 8'd40) begin              // ~0.7 s "thinking" pause
                    // execute with human-like error (difficulty mostly sets the noise)
                    logic signed [31:0] x;
                    logic signed [15:0] a, s;
                    logic signed [23:0] v;
                    logic [2:0] sh;
                    sh = cpu_level == 0 ? 3'd0 : cpu_level == 1 ? 3'd1 : 3'd2;
                    if (cpu_level == 2 && streak[player] >= 3) sh = 3'd1;          // pressure
                    x = plan_x0 + (cpu_level == 2 ? (32'(best_cand / 3) - 32'sd1) * 32'sd65536 : 32'sd0)
                        + ((32'(n_x) <<< 10) >>> sh);                             // up to +-4 in / 2^sh
                    a = 16'(plan_angle) + (cpu_level == 2 ? 16'(best_cand % 3) - 16'sd1 : 16'sd0)
                        + 16'((16'(n_a) >>> 6) >>> sh);
                    v = 24'(plan_speed) + ((24'(n_v) <<< 5) >>> sh);
                    s = 16'(plan_spin) + ((16'(n_s) >>> 3) >>> sh);
                    t_x0 <= x > BOWLER_MAX ? BOWLER_MAX : x < -BOWLER_MAX ? -BOWLER_MAX : x;
                    t_angle <= a > 40 ? 7'sd40 : a < -40 ? -7'sd40 : 7'(a);
                    t_speed <= v < SPEED_MIN ? 17'(SPEED_MIN) : v > SPEED_MAX ? 17'(SPEED_MAX) : 17'(v);
                    t_spin <= s > 127 ? 8'sd127 : s < -127 ? -8'sd127 : 8'(s);
                    t_seed <= rng[15:0]; t_rack <= rack; last_quality <= 0; replayed <= 0;
                    bowler_x <= x > BOWLER_MAX ? BOWLER_MAX : x < -BOWLER_MAX ? -BOWLER_MAX : x;
                    stage <= ROLL; anim <= 0; hit_seen <= 0; ph_start <= 1; display_hold <= 0;
                end else if (game_ce) begin
                    display_hold <= 0;
                    bowler_x <= plan_x0 > BOWLER_MAX ? BOWLER_MAX : plan_x0 < -BOWLER_MAX ? -BOWLER_MAX : plan_x0;
                    aim <= plan_angle;
                end
            end
            // ======================================================== roll / replay
            ROLL, REPLAY: begin
                if (game_ce) begin
                    // slow-mo power-up: quarter speed from 5 ft before the head pin
                    steps_left <= stage == REPLAY ? 3'd2 :
                                  (chaos && pu == 3'(PU_SLOW) && ph_ball_y > PIN_Y0 - 32'sd3932160) ? 3'd1 : 3'd4;
                    if (stage == ROLL) begin
                        logic signed [31:0] ct;
                        ct = ph_ball_y - 32'sd9437184;
                        cam_target <= ct < CAM_SETUP_Y ? CAM_SETUP_Y : ct > CAM_STOP_Y ? CAM_STOP_Y : ct;
                        cam_h_target <= ph_ball_y > 32'sd31457280 ? 16'd9216 : 16'd15360;   // drop low past 40 ft
                    end else begin
                        cam_target <= PIN_Y0 - 32'sd7864320;           // 120 in from the pins, low
                        cam_h_target <= 16'd5120;
                    end
                    if (ph_done && !ph_busy) begin
                        if (stage == REPLAY) begin
                            if (!replay_end) begin replay_end <= 1; timer <= 8'd60; end
                            else if (timer == 0) begin stage <= SWEEP; timer <= 8'd45; anim <= 0; end
                        end else if (chaos) begin
                            // ---------------------------------------- chaos: one ball per shot
                            logic [3:0] k;
                            logic strike, cleared, thit;
                            logic [4:0] base;
                            logic [6:0] pts;
                            logic [7:0] np;
                            logic [2:0] run;
                            k = popc(t_rack & ~ph_mask);
                            strike = t_rack == 10'h3FF && ph_mask == 0;
                            cleared = ph_mask == 0;
                            thit = target_pin < 10 && t_rack[target_pin] && !ph_mask[target_pin];
                            base = 5'(k) + (strike ? 5'd10 : 5'd0);
                            pts = pu == 3'(PU_X3) ? 7'(base) * 7'd3 : pu == 3'(PU_X2) ? {1'b0, base, 1'b0} : {2'b0, base};
                            run = strike ? 3'(streak[0]) + 3'd1 : 3'd0;
                            case (lv.kind)
                                2'(G_SCORE):  np = 8'(cprog) + 8'(pts);
                                2'(G_CLEAR):  np = 8'(cprog) + (cleared ? 8'd1 : 8'd0);
                                2'(G_TARGET): np = 8'(cprog) + (thit ? 8'd1 : 8'd0);
                                default:      np = 8'(run) > 8'(cprog) ? 8'(run) : 8'(cprog);
                            endcase
                            cprog <= np > 8'd127 ? 7'd127 : 7'(np);
                            cshot <= cshot + 1'b1; last_pts <= pts;
                            knocked <= k; pins_this_ball <= k;
                            streak[0] <= strike ? (streak[0] == 3 ? 2'd3 : streak[0] + 1'b1) : 2'd0;
                            banner <= strike ? (streak[0] >= 2 ? B_TURKEY : streak[0] == 1 ? B_DOUBLE : B_STRIKE) :
                                      (lv.kind == 2'(G_CLEAR) && cleared) ? B_CLEARED :
                                      thit ? B_TARGET : (ph_gutter && k == 0) ? B_GUTTER : k == 0 ? B_MISS :
                                      (t_rack == 10'h3FF && !ph_mask[0] && !ph_mask[4] && (ph_mask & 10'b0011001010) != 0 &&
                                       (ph_mask & 10'b1100100100) != 0) ? B_SPLIT : B_COUNT;
                            result_cue <= strike || cleared || thit ? 2'd1 : (ph_gutter && k == 0) ? 2'd3 : 2'd0;
                            rack_next <= 10'h3FF; ball_next <= 1; frame_done <= 1;
                            last_was_strike <= strike;
                            stage <= RESULT; timer <= 8'd150; anim <= 0;
                        end else begin
                            // ---------------------------------------- score this ball
                            logic [3:0] k, prev;
                            logic strike, spare, done_frame;
                            logic [9:0] nrack;
                            logic [1:0] nball;
                            k = popc(t_rack & ~ph_mask);
                            knocked <= k; pins_this_ball <= k;
                            prev = ball_no == 1 ? 4'd0 : rolls[player][5'(nrolls[player] - 1)];
                            strike = t_rack == 10'h3FF && ph_mask == 0;
                            spare = !strike && ball_no != 1 && ph_mask == 0;
                            rolls[player][nrolls[player]] <= k;
                            nrolls[player] <= nrolls[player] + 1'b1;
                            sc_p <= player; sc_go <= 1;
                            streak[player] <= strike ? (streak[player] == 3 ? 2'd3 : streak[player] + 1'b1) : 2'd0;
                            banner <= strike ? (streak[player] >= 2 ? B_TURKEY : streak[player] == 1 ? B_DOUBLE : B_STRIKE) :
                                      spare ? B_SPARE : (ph_gutter && k == 0) ? B_GUTTER : k == 0 ? B_MISS :
                                      (ball_no == 1 && !ph_mask[0] && !ph_mask[4] && (ph_mask & 10'b0011001010) != 0 &&
                                       (ph_mask & 10'b1100100100) != 0) ? B_SPLIT :
                                      B_COUNT;
                            result_cue <= strike ? 2'd1 : (ph_gutter && k == 0) ? 2'd3 : 2'd0;
                            // ---------------------------------------- next ball
                            nrack = 10'h3FF; nball = 1; done_frame = 0;
                            if (frame != 10) begin
                                if (ball_no == 1 && !strike) begin nball = 2; nrack = ph_mask; end
                                else done_frame = 1;
                            end else begin
                                if (ball_no == 1) begin nball = 2; nrack = strike ? 10'h3FF : ph_mask; end
                                else if (ball_no == 2) begin
                                    if (strike || spare || prev == 10) begin
                                        nball = 3; nrack = ph_mask == 0 ? 10'h3FF : ph_mask;
                                    end else done_frame = 1;
                                end else done_frame = 1;
                            end
                            rack_next <= nrack; ball_next <= nball; frame_done <= done_frame;
                            last_was_strike <= strike;
                            stage <= RESULT; timer <= 8'd150; anim <= 0;
                        end
                    end
                end
                if (stage == REPLAY && game_ce && (c_down && !c_prev || z_down && !z_prev)) begin
                    stage <= SWEEP; timer <= 8'd45; anim <= 0;
                end
            end
            RESULT: if (game_ce) begin
                if (cpu_level == 2 && cpu_turn && t_rack == 10'h3FF && ph_entry_valid && !ph_gutter && anim == 1) begin
                    // Hard adapts its line: an LMS step that moves the start toward the pocket entry
                    logic signed [31:0] na;
                    na = adapt_x + ((32'(POCKET_X) - ph_entry_x) >>> 1);
                    adapt_x <= na > 32'sd393216 ? 32'sd393216 : na < -32'sd393216 ? -32'sd393216 : na;
                end
                if (timer == 0 || (!cpu_turn && anim > 8'd40 && ((c_down && !c_prev) || (z_down && !z_prev)))) begin
                    if (last_was_strike && !replayed) begin
                        stage <= REPLAY; replayed <= 1; replay_end <= 0; anim <= 0; timer <= 0; hit_seen <= 0;
                        cam_y <= PIN_Y0 - 32'sd13107200; cam_hr <= 16'd7680;    // cut to the pin camera
                        ph_start <= 1;
                    end else begin
                        stage <= SWEEP; timer <= 8'd45; anim <= 0;
                    end
                end
            end
            DROP: if (game_ce) begin
                if (timer == 0) begin stage <= SETUP; banner <= B_NONE; anim <= 0; end
            end
            // ======================================================== sweep, advance, dolly back
            SWEEP: if (game_ce) begin
                cam_target <= CAM_SETUP_Y; cam_h_target <= 16'd15360;
                if (timer == 0 && chaos) begin
                    // chaos: the level is decided, or the next shot gets its rack and power-up
                    banner <= B_NONE; anim <= 0;
                    if (cshot != 0 && cprog >= lv.goal) begin
                        logic [3:0] left;
                        left = lv.shots - cshot;
                        stage <= LEND; lend_ok <= 1; timer <= 8'd255; result_cue <= 2'd1;
                        stars <= left >= 2 ? 2'd3 : left >= 1 ? 2'd2 : 2'd1;
                    end else if (cshot >= lv.shots) begin
                        stage <= LEND; lend_ok <= 0; timer <= 8'd255; result_cue <= 2'd3; stars <= 0;
                    end else begin
                        logic [9:0] nr;
                        logic [2:0] c;
                        nr = lv.kind == 2'(G_CLEAR) ? chaos_split(cshot[1:0]) : 10'h3FF;
                        c = rng[2:0];
                        if (!lv.pool[c]) c = rng[5:3];
                        if (!lv.pool[c]) c = 3'd0;
                        pu <= c; spin_t <= 0;
                        case (rng[10:8])
                            3'd0: target_pin <= 4'd3; 3'd1: target_pin <= 4'd4; 3'd2: target_pin <= 4'd5;
                            3'd3: target_pin <= 4'd6; 3'd4: target_pin <= 4'd7; 3'd5: target_pin <= 4'd8;
                            3'd6: target_pin <= 4'd9; default: target_pin <= 4'd1;
                        endcase
                        if (lv.kind != 2'(G_TARGET)) target_pin <= 4'd15;
                        stage <= SETUP; ball_no <= 1; frame <= 4'(cshot) + 4'd1;
                        rack <= nr; t_rack <= nr; ph_start <= 1;
                    end
                    frame_done <= 0;
                end else if (timer == 0) begin
                    logic [9:0] nr;
                    logic last_player, over;
                    last_player = !two_players || player == 1;
                    over = frame_done && frame == 10 && last_player;
                    nr = frame_done ? 10'h3FF : rack_next;
                    banner <= B_NONE; anim <= 0;
                    if (over) begin stage <= OVER; timer <= 8'd255; end
                    else begin
                        stage <= SETUP;
                        if (frame_done) begin
                            if (last_player) begin frame <= frame + 1'b1; player <= 0; end
                            else player <= 1;
                            ball_no <= 1;
                        end else ball_no <= ball_next;
                        rack <= nr; t_rack <= nr;
                        ph_start <= 1;                           // respot: shows the new rack
                    end
                    frame_done <= 0;
                end
            end
            OVER: if (game_ce) begin
                if ((c_down && !c_prev) || (z_down && !z_prev) || (b_sync[1] && !b_prev[1]))
                    begin stage <= MENU; anim <= 0; pu <= 0; end
            end
            // ======================================================== chaos: level card in / out
            LINTRO: if (game_ce) begin
                cam_target <= CAM_SETUP_Y; cam_h_target <= 16'd15360;
                if (anim == 8'd240 || (anim > 8'd40 && ((c_down && !c_prev) || (z_down && !z_prev) ||
                                                       (b_sync != 0 && b_prev == 0)))) begin
                    stage <= SWEEP; timer <= 8'd1; anim <= 0; frame_done <= 0;
                end
            end
            LEND: if (game_ce) begin
                if (timer == 0 || (anim > 8'd60 && ((c_down && !c_prev) || (z_down && !z_prev) ||
                                                    (b_sync != 0 && b_prev == 0)))) begin
                    anim <= 0; cshot <= 0; cprog <= 0; streak[0] <= 0; pu <= 0; target_pin <= 4'd15;
                    if (lend_ok) begin
                        if (clevel == 3'd7) begin stage <= OVER; chaos_win <= 1; timer <= 8'd255; end
                        else begin clevel <= clevel + 1'b1; stage <= LINTRO; end
                    end else begin
                        lives <= lives - 1'b1;
                        if (lives <= 1) begin stage <= OVER; chaos_win <= 0; timer <= 8'd255; end
                        else stage <= LINTRO;
                    end
                end
            end
            default: stage <= MENU;
            endcase
        end
    end

    // physics command mux
    always_comb begin
        ph_x0 = t_x0; ph_angle = t_angle; ph_speed = t_speed; ph_spin = t_spin; ph_seed = t_seed;
        ph_standing = t_rack;
    end
    assign last_spin = t_spin;
    always_comb last_mph10 = 8'((32'(t_speed) * 32'd8727) >> 22);
endmodule
