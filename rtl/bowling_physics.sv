// AI-assisted Strike-Urbana v2 physics engine. Cite per course policy.
//
// Ball + 10 pins, true scale (bowling_pkg.sv), 240 Hz substeps. Bit-exact twin of
// models/physics_model.py: same operations, same order, same widths and rounding.
//   * one shared signed 25x18 multiplier (a single DSP48E1), bit-serial sqrt and divide
//   * ball: oil-pattern hook (skid -> hook -> roll), drag, gutter, pit
//   * pins: STANDING / WOBBLE / TOPPLING / DOWN / OFF; a falling pin is a capsule
//     along its fall direction, so lying pins sweep neighbours (messenger pins)
//   * impulse collisions ball-pin and pin-pin with mass ratio and restitution,
//     kickback walls, fall/wobble thresholds with LFSR jitter, settle detection
// A substep takes a few thousand clocks at most, so four substeps finish inside
// the vertical blanking interval. The renderer only samples state during active video.
module bowling_physics
    import bowling_pkg::*;
(
    input  logic clk, rst,
    input  logic start,                       // load rack + throw (pulse)
    input  logic step,                        // run one substep (pulse)
    input  logic signed [31:0] x0,
    input  logic signed [6:0]  angle,
    input  logic [16:0] speed,
    input  logic signed [7:0]  spin_in,
    input  logic [15:0] seed,
    input  logic [9:0]  standing_in,
    input  logic signed [31:0] oil_end,
    // chaos level features (all 0 outside Chaos mode: the bit-exact model still applies)
    input  logic tick,                        // once per frame: moving walls advance while idle
    input  logic replay,                      // with start: same wall phase and jump as the last throw
    input  logic jump,                        // level: jump as soon as the ball is on the lane (once a shot)
    input  logic iron, narrow,
    input  logic [2:0] hz_ta, hz_tb,
    input  logic [5:0] hz_a0, hz_a1, hz_b0, hz_b1,
    input  logic signed [2:0] wind,
    input  chaos_wall_t wall0, wall1,
    input  logic [5:0] ramp_y,
    input  logic signed [5:0] ramp_x,
    input  logic [2:0] pk,
    input  logic [5:0] pk_y,
    input  logic signed [5:0] pk_x,
    output logic busy, done,
    output logic signed [23:0] ball_z,
    output logic signed [31:0] ball2_x, ball2_y,
    output logic ball2_active,
    output logic signed [31:0] wall_x [0:1],
    output logic picked, blocked, jumped,
    output logic signed [31:0] ball_x, ball_y,
    output logic ball_active, gutter,
    output logic signed [15:0] spin_q,
    output logic signed [31:0] pin_x [0:9], pin_y [0:9],
    output logic [2:0]  pin_state [0:9],
    output logic [11:0] pin_tilt [0:9],
    output logic signed [15:0] pin_ux [0:9], pin_uy [0:9],
    output logic [9:0]  standing_mask,
    output logic signed [31:0] entry_x,
    output logic entry_valid,
    output logic ev_ball_hit, ev_pin_fall, ev_wall,     // one-cycle event pulses
    output logic ev_impact,
    output logic [7:0] impact_strength
);
    localparam logic [2:0] STANDING = 3'd0, WOBBLE = 3'd1, TOPPLING = 3'd2, DOWN = 3'd3, OFF = 3'd4;
    localparam logic [3:0] BALL = 4'd10;
    localparam logic signed [31:0] PX [0:9] = '{PIN_X0, PIN_X1, PIN_X2, PIN_X3, PIN_X4, PIN_X5, PIN_X6, PIN_X7, PIN_X8, PIN_X9};
    localparam logic signed [31:0] PY [0:9] = '{PIN_Y0, PIN_Y1, PIN_Y2, PIN_Y3, PIN_Y4, PIN_Y5, PIN_Y6, PIN_Y7, PIN_Y8, PIN_Y9};

    typedef enum logic [5:0] {
        ST_IDLE, ST_L0, ST_L1,
        ST_B0, ST_B1, ST_B2, ST_B3,
        ST_P0, ST_P1,
        ST_BP, ST_PP, ST_SETTLE,
        Q0, Q1, Q2, Q3, Q4, Q5, Q5B, Q6, Q6B, Q7, Q8, Q9, Q10, Q11, Q12A, Q12B, Q13, Q14,
        Q15, Q16, Q17, Q20, Q21, Q22,
        K0, K1, K2, K3, K4, K5, K6
    } st_t;
    st_t st, ret_pair, ret_kick;

    // ---------------------------------------------------------------- state
    logic signed [31:0] x [0:10], y [0:10];
    logic signed [23:0] vx [0:10], vy [0:10];
    logic [2:0]  pst [0:10];
    logic [11:0] tilt [0:10], trate [0:10];
    logic signed [15:0] ux [0:10], uy [0:10];
    logic [7:0]  timer [0:10], chance [0:10];
    // chaos: flight, second ball, walls
    logic signed [23:0] bz, bvz;
    logic replaying, jrec;
    logic [11:0] jstep;
    logic signed [31:0] blk_lim;
    logic [15:0] lfsr;
    logic [11:0] steps;
    logic [7:0]  quiet;
    logic loaded;
    logic [3:0] pi, pj;

    // pair / kick registers
    logic [3:0] a_idx, b_idx, s_idx, p_idx, k_idx;
    logic a_ball, b_ball, s_ball, p_ball, k_ball, s_caps, p_caps;
    logic signed [25:0] sx, sy, px, py, qx, qy, dx, dy, tt, seg;
    logic [13:0] rS, rP, R, dist_r;
    logic [31:0] d2;
    logic signed [15:0] nx, ny, k_nx, k_ny, kux, kuy, jit;
    logic signed [21:0] vn;
    logic signed [22:0] iP, iS, k_imp;
    logic signed [31:0] kdvx, kdvy;
    logic signed [47:0] acc;
    logic signed [42:0] tmp;
    // sqrt / divide
    logic [27:0] sq_v, sq_r, sq_bit;
    logic [28:0] dv_num;
    logic [14:0] dv_rem;
    logic [28:0] dv_q;
    logic [4:0]  dv_i;
    logic dv_neg;

    // ---------------------------------------------------------------- helpers
    function automatic logic caps(input logic [2:0] s);
        return s == TOPPLING || s == DOWN;
    endfunction
    function automatic logic signed [23:0] sat24(input logic signed [31:0] v);
        return v > 32'sd8388607 ? 24'sd8388607 : v < -32'sd8388608 ? -24'sd8388608 : 24'(v);
    endfunction
    function automatic logic signed [31:0] absl(input logic signed [31:0] v);
        return v < 0 ? -v : v;
    endfunction
    function automatic logic [15:0] lfsr_next(input logic [15:0] s);
        return s[0] ? ((s >> 1) ^ 16'hB400) : (s >> 1);
    endfunction
    function automatic logic signed [15:0] sin_tilt(input logic [11:0] t);
        return 16'(SIN_TILT[t[9:6]]);
    endfunction

    // ---------------------------------------------------------------- shared multiplier
    logic signed [24:0] ma;
    logic signed [17:0] mb;
    logic signed [42:0] mp;
    assign mp = ma * mb;

    logic air;
    assign air = bz != 0 || bvz != 0;
    // zone parameters of the ball (combinational on the current ball y)
    logic signed [8:0] z_hook;
    logic [7:0] z_dec;
    logic signed [14:0] z_drag;
    logic signed [17:0] vfac;
    logic [2:0] hz;
    logic [5:0] yu;
    always_comb begin
        if (y[BALL] < oil_end) begin z_hook = 9'(HOOK_OIL); z_drag = 15'(DRAG_OIL); z_dec = 0; end
        else if (y[BALL] < oil_end + OIL_RAMP) begin z_hook = 9'(HOOK_MID); z_drag = 15'(DRAG_DRY); z_dec = 8'(SPIN_DECAY_MID); end
        else begin z_hook = 9'(HOOK_DRY); z_drag = 15'(DRAG_DRY); z_dec = 8'(SPIN_DECAY_DRY); end
        // chaos hazard zones (16 in units) override the oil pattern
        yu = y[BALL][25:20];
        hz = 3'(HZ_NONE);
        if (y[BALL][31:26] == 0) begin
            if (hz_ta != 0 && yu >= hz_a0 && yu < hz_a1) hz = hz_ta;
        end
        case (hz)
            3'(HZ_ICE):   begin z_hook = 0; z_drag = 15'(DRAG_ICE); z_dec = 0; end
            default: ;
        endcase
        if (air) begin z_hook = 0; z_drag = 0; z_dec = 0; end     // in flight: no lane contact
        vfac = 18'((32'sd2 * SPEED_REF - 32'(vy[BALL])) >>> 8);
    end
    wire pu_big   = picked && pk == 3'(PK_BIG);
    wire pu_rails = picked && pk == 3'(PK_RAILS);
    wire pu_heavy = picked && pk == 3'(PK_HEAVY);
    wire pu_spin  = picked && pk == 3'(PK_SPIN);
    wire iron_lock = iron && !pu_heavy;        // iron pins only fall to the heavy ball
    wire [13:0] ball_r = pu_big ? 14'(BALL_R_BIG) : 14'(BALL_R);
    wire signed [31:0] ball_rq = pu_big ? 32'(BALL_RQ_BIG) : 32'sd278528;      // radius, Q16
    wire signed [31:0] rail_x = narrow ? 32'(RAIL_XN) : pu_big ? 32'(RAIL_X_BIG) : 32'(RAIL_X);
    wire signed [31:0] lane_h = narrow ? 32'(NARROW_HALF) : 32'(LANE_HALF);
    wire signed [31:0] gut_x  = narrow ? 32'(GUTTER_XN) : 32'(GUTTER_X);
    // fixed walls (rev16: both slots are live again for the Bank Shot level)
    always_comb begin
        wall_x[0] = 32'(wall0.x) <<< 17;
        wall_x[1] = 32'(wall1.x) <<< 17;
    end

    logic signed [15:0] f_p, f_s;
    always_comb begin
        f_p = s_ball ? (pu_heavy ? 16'(K_HEAVY_BALL) : 16'(K_FROM_BALL)) :
              p_ball ? (pu_heavy ? 16'(K_HEAVY_BACK) : 16'(K_FROM_PIN_TO_BALL)) : 16'(K_PIN_PIN);
        f_s = p_ball ? (pu_heavy ? 16'(K_HEAVY_BALL) : 16'(K_FROM_BALL)) :
              s_ball ? (pu_heavy ? 16'(K_HEAVY_BACK) : 16'(K_FROM_PIN_TO_BALL)) : 16'(K_PIN_PIN);
    end

    always_comb begin
        ma = '0; mb = '0;
        case (st)
            ST_L0: begin ma = 25'(speed); mb = 18'(angle); end
            ST_L1: begin ma = 25'(tmp); mb = 18'(TAN_STEP); end
            ST_B0: begin ma = pu_spin ? 25'(spin_q) <<< 2 : 25'(spin_q); mb = 18'(z_hook); end
            ST_B1: begin ma = 25'(tmp); mb = vfac; end
            ST_B2: begin ma = 25'(spin_q); mb = 18'(z_dec); end
            ST_B3: begin ma = 25'(vy[BALL]); mb = 18'(z_drag); end
            ST_P1: begin ma = 25'(vx[pi]); mb = 18'(WALL_E); end
            Q1:    begin ma = 25'(PIN_SEG); mb = 18'(sin_tilt(tilt[p_idx])); end
            Q2:    begin ma = 25'(seg); mb = 18'(ux[p_idx]); end
            Q3:    begin ma = 25'(seg); mb = 18'(uy[p_idx]); end
            Q4:    begin ma = 25'(PIN_SEG); mb = 18'(sin_tilt(tilt[s_idx])); end
            Q5:    begin ma = 25'(px - sx); mb = 18'(ux[s_idx]); end
            Q5B:   begin ma = 25'(py - sy); mb = 18'(uy[s_idx]); end
            Q6:    begin ma = 25'(tt); mb = 18'(ux[s_idx]); end
            Q6B:   begin ma = 25'(tt); mb = 18'(uy[s_idx]); end
            Q8:    begin ma = 25'(dx); mb = 18'(dx); end
            Q9:    begin ma = 25'(dy); mb = 18'(dy); end
            Q10:   begin ma = 25'(R); mb = 18'(R); end
            Q13:   begin ma = 25'((32'(vx[p_idx]) - 32'(vx[s_idx])) >>> 4); mb = 18'(nx); end
            Q14:   begin ma = 25'((32'(vy[p_idx]) - 32'(vy[s_idx])) >>> 4); mb = 18'(ny); end
            Q15:   begin ma = 25'(-vn); mb = 18'(f_p); end
            Q16:   begin ma = 25'(-vn); mb = 18'(f_s); end
            Q21:   begin ma = 25'(R - dist_r); mb = 18'(nx); end    // ov is re-derived below
            Q22:   begin ma = 25'(R - dist_r); mb = 18'(ny); end
            K0:    begin ma = 25'(k_imp); mb = 18'(k_nx); end
            K1:    begin ma = 25'(k_imp); mb = 18'(k_ny); end
            K2:    begin ma = 25'($signed({1'b0, lfsr[7:0]}) - 25'sd128); mb = 18'(JITTER); end
            K3:    begin ma = 25'(k_ny); mb = 18'(jit); end
            K4:    begin ma = 25'(k_nx); mb = 18'(jit); end
            K6:    begin ma = 25'(k_imp); mb = 18'(WOBBLE_K); end
            default: ;
        endcase
    end

    // ---------------------------------------------------------------- outputs
    always_comb begin
        ball_x = x[BALL]; ball_y = y[BALL]; ball_z = bz;
        ball2_x = 0; ball2_y = 0; ball2_active = 0;     // split ball cut
        for (int i = 0; i < 10; i++) begin
            pin_x[i] = x[i]; pin_y[i] = y[i]; pin_state[i] = pst[i]; pin_tilt[i] = tilt[i];
            pin_ux[i] = ux[i]; pin_uy[i] = uy[i];
            standing_mask[i] = pst[i] == STANDING || pst[i] == WOBBLE;
        end
        busy = st != ST_IDLE || !loaded;
    end

    // positional push-apart amount (overlap), halved when both bodies move
    logic p_mov, s_mov;
    logic signed [14:0] ov;
    always_comb begin
        p_mov = !p_ball && caps(pst[p_idx]);
        s_mov = !s_ball && caps(pst[s_idx]);
        ov = 15'($signed({1'b0, R}) - $signed({1'b0, dist_r}));
        if (p_mov && s_mov) ov = ov >>> 1;
    end

    always_ff @(posedge clk) begin
        ev_ball_hit <= 0; ev_pin_fall <= 0; ev_wall <= 0; ev_impact <= 0;
        if (rst) begin
            impact_strength<=0;
            st <= ST_IDLE; loaded <= 0; done <= 1; ball_active <= 0; gutter <= 0;
            entry_valid <= 0; entry_x <= 0; spin_q <= 0; lfsr <= 16'hACE1; steps <= 0; quiet <= 0;
            bz <= 0; bvz <= 0; picked <= 0; blocked <= 0; jumped <= 0;
            replaying <= 0; jrec <= 0; jstep <= 0; blk_lim <= 0;
            for (int i = 0; i <= 10; i++) begin
                x[i] <= i < 10 ? PX[i] : 0; y[i] <= i < 10 ? PY[i] : 0; vx[i] <= 0; vy[i] <= 0;
                pst[i] <= i < 10 ? STANDING : OFF; tilt[i] <= 0; trate[i] <= 0;
                ux[i] <= 0; uy[i] <= 16'sd16384; timer[i] <= 0; chance[i] <= 0;
            end
        end else begin
            case (st)
            // ---------------------------------------------------------- load / idle
            ST_IDLE: begin
                if (start) begin
                    for (int i = 0; i < 10; i++) begin
                        x[i] <= PX[i]; y[i] <= PY[i]; vx[i] <= 0; vy[i] <= 0;
                        pst[i] <= standing_in[i] ? STANDING : OFF;
                        tilt[i] <= 0; trate[i] <= 0; ux[i] <= 0; uy[i] <= 16'sd16384;
                        timer[i] <= 0; chance[i] <= 0;
                    end
                    x[BALL] <= x0; y[BALL] <= 32'(RELEASE_Y); vy[BALL] <= 24'(speed);
                    spin_q <= 16'(spin_in) <<< 8;
                    ball_active <= 1; gutter <= 0; done <= 0; entry_valid <= 0;
                    lfsr <= seed != 0 ? seed : 16'hACE1;
                    steps <= 0; quiet <= 0; loaded <= 0;
                    bz <= 0; bvz <= 0; picked <= 0; blocked <= 0; jumped <= 0;
                    replaying <= replay;
                    if (!replay) jrec <= 0;
                    st <= ST_L0;
                end else if (step && loaded && !done) st <= ST_B0;
            end
            ST_L0: begin tmp <= mp; st <= ST_L1; end
            ST_L1: begin vx[BALL] <= 24'(mp >>> 16); loaded <= 1; st <= ST_IDLE; end

            // ---------------------------------------------------------- ball
            ST_B0: begin
                if (!ball_active) begin pi <= 0; st <= ST_P0; end
                else if (gutter) st <= ST_B3;
                else begin tmp <= mp; st <= ST_B1; end
            end
            ST_B1: begin vx[BALL] <= vx[BALL] - 24'(mp >>> HOOK_SHIFT) + (24'(wind) <<< WIND_SHIFT); st <= ST_B2; end
            ST_B2: begin spin_q <= spin_q - 16'(mp >>> 12); st <= ST_B3; end
            ST_B3: begin
                logic signed [23:0] nvy, nvx, nz, nvz;
                logic signed [31:0] nbx, nby, nby0, wy, rq;
                logic signed [15:0] nsp;
                logic gnd;
                nvy = vy[BALL] - 24'(mp >>> 20);
                if (nvy > 24'(VY_CAP)) nvy = 24'(VY_CAP);
                nvx = vx[BALL]; nsp = spin_q;
                nbx = x[BALL] + 32'(vx[BALL]);
                nby = y[BALL] + 32'(nvy);
                nby0 = nby;     // rev16 timing: end-of-lane tests use y before any wall push-back
                rq = ball_rq;
                if (pu_rails && !gutter && absl(nbx) > rail_x) begin
                    // guardrail: reflect off the rail (rev16: elastic bumper), halve the spin
                    nbx = nbx < 0 ? -(rail_x <<< 1) - nbx : (rail_x <<< 1) - nbx;
                    nvx = -vx[BALL];
                    nsp = spin_q >>> 1;
                    ev_wall <= 1;
                end else if (!gutter && absl(nbx) > lane_h) begin
                    gutter <= 1; nvx = 0; nsp = 0;
                    nbx = nbx < 0 ? -gut_x : gut_x;
                end
                // flight: gravity, landing, jump (C)
                gnd = !air;
                nz = bz + bvz; nvz = bvz - 24'(GRAV);
                if (gnd || nz <= 0) begin nz = 0; nvz = 0; end
                if (gnd && !jumped && (replaying ? (jrec && steps == jstep) : jump)) begin
                    // rev16: a jump taken on the launch pad is a super jump (clears a tall wall)
                    nvz = hz == 3'(HZ_PAD) ? 24'(RAMP_VZ) : 24'(JUMP_VZ); jumped <= 1; jrec <= 1; jstep <= steps;
                end
                // wall: a ball lower than the wall bounces back and the shot is over
                wy = 32'(wall0.y) <<< 20;
                if (wall0.y != 0 && !blocked && nvy > 0 && y[BALL] + rq < wy && nby + rq >= wy &&
                    absl(nbx - wall_x[0]) < (32'(wall0.hw) <<< 16) + rq &&
                    32'(bz) < (wall0.tall ? 32'(WALL_TALL) : 32'(WALL_LOW))) begin
                    blocked <= 1; blk_lim <= wy - BLOCK_BACK;
                    nby = wy - rq; nvy = -(nvy >>> 2); nvx = nvx >>> 1; nsp = 0;
                    ev_wall <= 1;
                end
                wy = 32'(wall1.y) <<< 20;
                if (wall1.y != 0 && !blocked && nvy > 0 && y[BALL] + rq < wy && nby + rq >= wy &&
                    absl(nbx - wall_x[1]) < (32'(wall1.hw) <<< 16) + rq &&
                    32'(bz) < (wall1.tall ? 32'(WALL_TALL) : 32'(WALL_LOW))) begin
                    blocked <= 1; blk_lim <= wy - BLOCK_BACK;
                    nby = wy - rq; nvy = -(nvy >>> 2); nvx = nvx >>> 1; nsp = 0;
                    ev_wall <= 1;
                end
                // power-up pickup
                if (pk != 0 && !picked && y[BALL] < (32'(pk_y) <<< 20) && nby0 >= (32'(pk_y) <<< 20) &&
                    absl(nbx - (32'(pk_x) <<< 17)) < PK_R) begin
                    picked <= 1;
                end
                vy[BALL] <= nvy; vx[BALL] <= nvx; spin_q <= nsp; bz <= nz; bvz <= nvz;
                x[BALL] <= nbx; y[BALL] <= nby;
                // a wall hit leaves the ball short of the pins and only happens while !blocked,
                // so testing nby0 gives the same result as the pushed-back y (shorter path)
                if (!entry_valid && nby0 >= PIN_Y0) begin entry_valid <= 1; entry_x <= nbx; end
                if (nby0 > DECK_END) ball_active <= 0;
                if (blocked && nby0 < blk_lim) ball_active <= 0;
                pi <= 0; st <= ST_P0;
            end

            // ---------------------------------------------------------- pins
            ST_P0: begin
                logic signed [31:0] npx, npy;
                logic signed [23:0] fvx, fvy;
                logic [11:0] ntr, nti;
                logic [3:0] fs;
                logic [7:0] tmr;
                logic [15:0] ln;
                st <= ST_P0;
                if (pst[pi] == WOBBLE) begin
                    tmr = timer[pi] - 1'b1;
                    timer[pi] <= tmr;
                    if (timer[pi] <= 1) begin
                        ln = lfsr_next(lfsr); lfsr <= ln;
                        if ({8'd0, ln[7:0]} < {8'd0, chance[pi]} && !iron_lock) begin
                            pst[pi] <= TOPPLING; tilt[pi] <= 0; trate[pi] <= 12'(TILT_RATE0); ev_pin_fall <= 1;
                        end else pst[pi] <= STANDING;
                    end
                end else if (caps(pst[pi])) begin
                    npx = x[pi] + 32'(vx[pi]);
                    npy = y[pi] + 32'(vy[pi]);
                    fs = pst[pi] == TOPPLING ? 4'(FRIC_TOPPLE) : 4'(FRIC_DOWN);
                    fvx = vx[pi] - (vx[pi] >>> fs);
                    fvy = vy[pi] - (vy[pi] >>> fs);
                    if (absl(32'(fvx)) < V_STOP) fvx = 0;
                    if (absl(32'(fvy)) < V_STOP) fvy = 0;
                    if (pst[pi] == TOPPLING) begin
                        ntr = trate[pi] + 12'(TILT_ACC);
                        nti = tilt[pi] + ntr;
                        trate[pi] <= ntr;
                        if (nti >= 1023) begin tilt[pi] <= 1023; pst[pi] <= DOWN; end
                        else tilt[pi] <= nti;
                    end
                    x[pi] <= npx; y[pi] <= npy; vx[pi] <= fvx; vy[pi] <= fvy;
                    if (npx > WALL_X || npx < -WALL_X) begin
                        x[pi] <= npx > WALL_X ? 32'(WALL_X) : -32'(WALL_X);
                        st <= ST_P1;                     // reflect using the multiplier
                    end else if (npy > DECK_END) begin
                        pst[pi] <= OFF; vx[pi] <= 0; vy[pi] <= 0;
                    end
                end
                if (!(caps(pst[pi]) && (x[pi] + 32'(vx[pi]) > WALL_X || x[pi] + 32'(vx[pi]) < -WALL_X))) begin
                    if (pi == 9) begin
                        pi <= 0;
                        st <= ST_BP;
                        pj <= 1;
                    end else pi <= pi + 1'b1;
                end
            end
            ST_P1: begin
                vx[pi] <= -24'(mp >>> 8);
                if (x[pi] > 0 && ux[pi] > 0) ux[pi] <= -ux[pi];
                if (x[pi] < 0 && ux[pi] < 0) ux[pi] <= -ux[pi];
                ev_wall <= 1;
                if (y[pi] > DECK_END) begin pst[pi] <= OFF; vx[pi] <= 0; vy[pi] <= 0; end
                if (pi == 9) begin
                    pi <= 0;
                    st <= ST_BP;
                    pj <= 1;
                end else begin pi <= pi + 1'b1; st <= ST_P0; end
            end

            // ---------------------------------------------------------- pair loops
            ST_BP: begin
                if (pi == 10 || !(ball_active && !gutter && 32'(bz) < PIN_TOP)) begin
                    pi <= 0; pj <= 1; st <= ST_PP;
                end else if (pst[pi] != OFF) begin
                    a_idx <= BALL; a_ball <= 1; b_idx <= pi; b_ball <= 0;
                    ret_pair <= ST_BP; pi <= pi + 1'b1; st <= Q0;
                end else pi <= pi + 1'b1;
            end
            ST_PP: begin
                if (pi == 9) st <= ST_SETTLE;
                else begin
                    if (pj == 9) begin pi <= pi + 1'b1; pj <= pi + 4'd2; end
                    else pj <= pj + 1'b1;
                    if (pst[pi] != OFF && pst[pj] != OFF && (caps(pst[pi]) || caps(pst[pj]))) begin
                        a_idx <= pi; a_ball <= 0; b_idx <= pj; b_ball <= 0;
                        ret_pair <= ST_PP; st <= Q0;
                    end
                end
            end
            ST_SETTLE: begin
                logic bsy;
                bsy = ball_active;
                for (int i = 0; i < 10; i++) begin
                    if (pst[i] == WOBBLE || pst[i] == TOPPLING) bsy = 1;
                    else if (pst[i] == DOWN && (absl(32'(vx[i])) > V_QUIET || absl(32'(vy[i])) > V_QUIET)) bsy = 1;
                end
                steps <= steps + 1'b1;
                quiet <= bsy ? 8'd0 : (quiet == 8'hFF ? quiet : quiet + 1'b1);
                if ((!bsy && quiet + 1 >= SETTLE_STEPS) || steps + 1 >= MAX_STEPS) done <= 1;
                st <= ST_IDLE;
            end

            // ---------------------------------------------------------- pair: geometry
            Q0: begin
                logic cb, ca;
                logic [3:0] si, pix;
                logic sb, pb;
                cb = !b_ball && caps(pst[b_idx]);
                ca = !a_ball && caps(pst[a_idx]);
                if (cb && !ca) begin si = b_idx; sb = b_ball; pix = a_idx; pb = a_ball; end
                else begin si = a_idx; sb = a_ball; pix = b_idx; pb = b_ball; end
                s_idx <= si; s_ball <= sb; p_idx <= pix; p_ball <= pb;
                s_caps <= !sb && caps(pst[si]);
                p_caps <= !pb && caps(pst[pix]);
                sx <= 26'(x[si] >>> 6); sy <= 26'(y[si] >>> 6);
                px <= 26'(x[pix] >>> 6); py <= 26'(y[pix] >>> 6);
                qx <= 26'(x[si] >>> 6); qy <= 26'(y[si] >>> 6);
                rS <= sb ? ball_r : (caps(pst[si]) && tilt[si] >= 512) ? 14'(CAPS_R) : 14'(PIN_R);
                rP <= pb ? ball_r : (caps(pst[pix]) && tilt[pix] >= 512) ? 14'(CAPS_R) : 14'(PIN_R);
                if (!pb && caps(pst[pix])) st <= Q1;
                else if (!sb && caps(pst[si])) st <= Q4;
                else st <= Q7;
            end
            Q1: begin seg <= 26'(mp >>> 14) >>> 1; st <= Q2; end
            Q2: begin px <= px + 26'(mp >>> 14); st <= Q3; end
            Q3: begin py <= py + 26'(mp >>> 14); st <= s_caps ? Q4 : Q7; end
            Q4: begin seg <= 26'(mp >>> 14); st <= Q5; end
            Q5: begin acc <= 48'(mp); st <= Q5B; end
            Q5B: begin
                logic signed [47:0] t;
                t = (acc + 48'(mp)) >>> 14;
                tt <= t < 0 ? 26'sd0 : t > 48'(seg) ? seg : 26'(t);
                st <= Q6;
            end
            Q6: begin qx <= sx + 26'(mp >>> 14); st <= Q6B; end
            Q6B: begin qy <= sy + 26'(mp >>> 14); st <= Q7; end
            Q7: begin
                logic signed [25:0] ddx, ddy;
                ddx = px - qx; ddy = py - qy;
                dx <= ddx; dy <= ddy;
                R <= rS + rP;
                if (ddx >= 16384 || ddx <= -16384 || ddy >= 16384 || ddy <= -16384) st <= ret_pair;
                else st <= Q8;
            end
            Q8: begin d2 <= 32'(mp); st <= Q9; end
            Q9: begin d2 <= d2 + 32'(mp); st <= Q10; end
            Q10: begin
                if ({1'b0, d2} >= 33'(mp)) st <= ret_pair;
                else begin
                    sq_v <= 28'(d2); sq_r <= 0; sq_bit <= 28'd1 << 26; st <= Q11;
                end
            end
            Q11: begin
                if (sq_bit == 0) begin
                    if (sq_r == 0) begin
                        nx <= 0; ny <= 16'sd16384; dist_r <= 1; st <= Q13;
                    end else begin
                        dist_r <= 14'(sq_r);
                        dv_num <= 29'((dx < 0 ? -dx : dx) <<< 14); dv_neg <= dx < 0;
                        dv_rem <= 0; dv_q <= 0; dv_i <= 5'd28; st <= Q12A;
                    end
                end else begin
                    if (sq_v >= sq_r + sq_bit) begin sq_v <= sq_v - (sq_r + sq_bit); sq_r <= (sq_r >> 1) + sq_bit; end
                    else sq_r <= sq_r >> 1;
                    sq_bit <= sq_bit >> 2;
                end
            end
            Q12A, Q12B: begin                                // restoring divide, 29 steps
                logic [15:0] r2;
                r2 = {dv_rem[14:0], dv_num[dv_i]};
                if (r2 >= {2'b0, dist_r}) begin dv_rem <= 15'(r2 - {2'b0, dist_r}); dv_q[dv_i] <= 1'b1; end
                else dv_rem <= 15'(r2);
                if (dv_i == 0) begin
                    logic [28:0] qf;
                    qf = dv_q; qf[0] = r2 >= {2'b0, dist_r};
                    if (st == Q12A) begin
                        nx <= dv_neg ? -16'(qf) : 16'(qf);
                        dv_num <= 29'((dy < 0 ? -dy : dy) <<< 14); dv_neg <= dy < 0;
                        dv_rem <= 0; dv_q <= 0; dv_i <= 5'd28; st <= Q12B;
                    end else begin
                        ny <= dv_neg ? -16'(qf) : 16'(qf);
                        st <= Q13;
                    end
                end else dv_i <= dv_i - 1'b1;
            end
            Q13: begin
                acc <= 48'(mp);
                if (s_ball || p_ball) ev_ball_hit <= 1;
                st <= Q14;
            end
            Q14: begin
                logic signed [47:0] v;
                v = (acc + 48'(mp)) >>> 14;
                vn <= 22'(v);
                if(v < -48'sd128) begin
                    ev_impact<=1;
                    impact_strength<=v < -48'sd8160 ? 8'd255 : 8'((-v)>>>5);
                end
                st <= v < 0 ? Q15 : Q20;
            end
            Q15: begin iP <= 23'(mp >>> 8); st <= Q16; end
            Q16: begin
                iS <= 23'(mp >>> 8);
                k_idx <= p_idx; k_ball <= p_ball; k_imp <= iP; k_nx <= nx; k_ny <= ny;
                ret_kick <= Q17; st <= K0;
            end
            Q17: begin
                k_idx <= s_idx; k_ball <= s_ball; k_imp <= iS; k_nx <= -nx; k_ny <= -ny;
                ret_kick <= Q20; st <= K0;
            end
            Q20: begin
                if (p_mov || s_mov) st <= Q21;
                else st <= ret_pair;
            end
            Q21: begin
                logic signed [42:0] m;
                m = 43'(ov) * 43'(nx);
                if (p_mov) x[p_idx] <= x[p_idx] + 32'(m >>> 8);
                if (s_mov) x[s_idx] <= x[s_idx] - 32'(m >>> 8);
                st <= Q22;
            end
            Q22: begin
                logic signed [42:0] m;
                m = 43'(ov) * 43'(ny);
                if (p_mov) y[p_idx] <= y[p_idx] + 32'(m >>> 8);
                if (s_mov) y[s_idx] <= y[s_idx] - 32'(m >>> 8);
                st <= ret_pair;
            end

            // ---------------------------------------------------------- kick (impulse to one body)
            K0: begin kdvx <= 32'(mp >>> 10); st <= K1; end
            K1: begin
                logic signed [31:0] dvy_;
                dvy_ = 32'(mp >>> 10);
                kdvy <= dvy_;
                if (k_ball || caps(pst[k_idx])) begin
                    vx[k_idx] <= sat24(32'(vx[k_idx]) + kdvx);
                    vy[k_idx] <= sat24(32'(vy[k_idx]) + dvy_);
                    st <= ret_kick;
                end else if (pst[k_idx] == STANDING || pst[k_idx] == WOBBLE) begin
                    lfsr <= lfsr_next(lfsr);
                    st <= K2;
                end else st <= ret_kick;
            end
            K2: begin jit <= 16'(mp >>> 7); st <= K3; end
            K3: begin kux <= k_nx - 16'(mp >>> 14); st <= K4; end
            K4: begin kuy <= k_ny + 16'(mp >>> 14); st <= K5; end
            K5: begin
                if (k_imp >= J_FALL && !iron_lock) begin
                    pst[k_idx] <= TOPPLING; tilt[k_idx] <= 0;
                    trate[k_idx] <= 12'(TILT_RATE0) + 12'(k_imp >>> TILT_IMP_SHIFT);
                    ux[k_idx] <= kux; uy[k_idx] <= kuy;
                    vx[k_idx] <= sat24(kdvx); vy[k_idx] <= sat24(kdvy);
                    ev_pin_fall <= 1;
                    st <= ret_kick;
                end else if (k_imp >= J_WOBBLE) begin
                    ux[k_idx] <= kux; uy[k_idx] <= kuy;
                    st <= K6;
                end else st <= ret_kick;
            end
            K6: begin
                logic [31:0] c;
                c = 32'(mp >>> 8);
                if (pst[k_idx] == STANDING) begin
                    pst[k_idx] <= WOBBLE;
                    timer[k_idx] <= 8'(WOBBLE_T) + {1'b0, lfsr[14:8]};
                    chance[k_idx] <= c > 255 ? 8'd255 : 8'(c);
                end else begin
                    chance[k_idx] <= ({24'd0, chance[k_idx]} + c) > 255 ? 8'd255 : 8'({24'd0, chance[k_idx]} + c);
                end
                st <= ret_kick;
            end
            default: st <= ST_IDLE;
            endcase
        end
    end
endmodule
