// AI-assisted Strike-Urbana v2 physics engine, rewritten by the team with AI assistance. Cite per course policy.
module bowling_physics
    import bowling_pkg::*;
(
    input  logic clk, rst,
    input  logic start,
    input  logic step,
    input  logic signed [31:0] x0,
    input  logic signed [6:0]  angle,
    input  logic [16:0] speed,
    input  logic signed [7:0]  spin_in,
    input  logic [15:0] seed,
    input  logic [9:0]  standing_in,
    input  logic signed [31:0] oil_end,

    input  logic tick,
    input  logic replay,
    input  logic jump,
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
    output logic ev_ball_hit, ev_pin_fall, ev_wall,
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

    typedef struct packed {
        logic signed [31:0] x;
        logic signed [31:0] y;
        logic signed [23:0] vx;
        logic signed [23:0] vy;
        logic [2:0] pst;
        logic [11:0] tilt;
        logic [11:0] trate;
        logic signed [15:0] ux;
        logic signed [15:0] uy;
        logic [7:0] timer;
        logic [7:0] chance;
    } body_t;
    body_t body [0:10];

    logic signed [23:0] bz, bvz;
    logic replaying, jrec;
    logic [11:0] jstep;
    logic signed [31:0] blk_lim;
    logic [15:0] lfsr;
    logic signed [22:0] fall_limit, wobble_limit;
    logic [16:0] slow_amount;
    always_comb begin
        if (speed >= 17'(SPEED_REF)) slow_amount = 0;
        else if (speed <= 17'(SPEED_MIN)) slow_amount = 17'(SPEED_REF - SPEED_MIN);
        else slow_amount = 17'(SPEED_REF) - speed;
    end
    logic [11:0] steps;
    logic [7:0]  quiet;
    logic loaded;
    logic [3:0] pi, pj;

    logic [3:0] a_idx, b_idx, s_idx, p_idx, k_idx;
    logic a_ball, b_ball, s_ball, p_ball, k_ball, s_caps, p_caps;
    typedef struct packed {
        logic signed [25:0] segment_origin;
        logic signed [25:0] point;
        logic signed [25:0] closest;
        logic signed [25:0] delta;
        logic signed [15:0] normal;
    } contact_axis_t;
    contact_axis_t contact [0:1];
    logic signed [25:0] tt, seg;
    logic axis_y, source_is_segment;
    logic signed [15:0] projection_heading;
    logic signed [23:0] point_velocity, segment_velocity;
    always_comb begin
        case (st)
            Q3, Q5B, Q6B, Q9, Q14, Q22: axis_y = 1;
            default: axis_y = 0;
        endcase
        source_is_segment = st != Q2 && st != Q3;
        case ({source_is_segment, axis_y})
            2'b00: projection_heading = body[p_idx].ux;
            2'b01: projection_heading = body[p_idx].uy;
            2'b10: projection_heading = body[s_idx].ux;
            default: projection_heading = body[s_idx].uy;
        endcase
        point_velocity = axis_y ? body[p_idx].vy : body[p_idx].vx;
        segment_velocity = axis_y ? body[s_idx].vy : body[s_idx].vx;
    end
    logic [13:0] rS, rP, R, dist_r;
    logic [31:0] separation_squared;
    logic signed [33:0] contact_margin;
    logic signed [15:0] k_nx, k_ny, kux, kuy, jit;
    logic signed [21:0] vn;
    logic signed [22:0] iP, iS, k_imp;
    logic signed [31:0] kdvx, kdvy;
    logic signed [47:0] acc;
    logic signed [42:0] tmp;

    logic [27:0] root_input;
    logic [15:0] root_remainder;
    logic [13:0] root_value;
    logic [3:0] root_digits;
    logic [28:0] dv_num;
    logic [14:0] dv_rem;
    logic [14:0] dv_q;
    logic [4:0]  dv_i;
    logic dv_neg;

    function automatic logic caps(input logic [2:0] s);
        return s == TOPPLING || s == DOWN;
    endfunction
    function automatic logic signed [23:0] sat24(input logic signed [31:0] v);
        return v > 32'sd8388607 ? 24'sd8388607 : v < -32'sd8388608 ? -24'sd8388608 : 24'(v);
    endfunction
    function automatic logic signed [31:0] absl(input logic signed [31:0] v);
        logic [31:0] mask;
        mask = {32{v[31]}};
        return $signed((32'(v) ^ mask) + 32'(v[31]));
    endfunction
    function automatic logic outside_pair_window(input logic signed [25:0] offset);
        logic [25:0] shifted;
        shifted = 26'(offset + 26'sd16383);
        return shifted >= 26'd32767;
    endfunction

    function automatic logic velocity_is_quiet(
        input logic signed [23:0] velocity, input logic signed [23:0] limit
    );
        return velocity >= -limit && velocity <= limit;
    endfunction

    function automatic logic signed [23:0] pin_drag(
        input logic signed [23:0] velocity, input logic [3:0] shift_count
    );
        logic signed [23:0] reduced;
        reduced = velocity - (velocity >>> shift_count);
        if (velocity_is_quiet(reduced, 24'(V_STOP - 1))) return 0;
        return reduced;
    endfunction

    typedef enum logic [1:0] {KICK_IGNORE, KICK_WOBBLE, KICK_TOPPLE} kick_effect_t;
    function automatic kick_effect_t classify_kick(
        input logic signed [22:0] impulse, input logic locked,
        input logic signed [22:0] fall_at, wobble_at
    );
        if (impulse >= wobble_at) begin
            if (impulse >= fall_at && !locked) return KICK_TOPPLE;
            return KICK_WOBBLE;
        end
        return KICK_IGNORE;
    endfunction

    function automatic logic [15:0] lfsr_next(input logic [15:0] s);
        return (s >> 1) ^ ({16{s[0]}} & 16'hB400);
    endfunction
    function automatic logic signed [15:0] sin_tilt(input logic [11:0] t);
        return 16'(SIN_TILT[t[9:6]]);
    endfunction

    logic signed [24:0] ma;
    logic signed [17:0] mb;
    logic signed [42:0] mp;
    assign mp = ma * mb;
    assign contact_margin = $signed({2'b00, separation_squared}) - $signed({1'b0, 33'(mp)});

    logic air;
    assign air = bz != 0 || bvz != 0;

    logic signed [8:0] z_hook;
    logic [7:0] z_dec;
    logic signed [14:0] z_drag;
    logic signed [17:0] vfac;
    logic [2:0] hz;
    logic [5:0] yu;
    typedef struct packed {
        logic [8:0] hook;
        logic [14:0] drag;
        logic [7:0] spin_decay;
    } lane_coefficients_t;
    localparam lane_coefficients_t OILED = {9'(HOOK_OIL), 15'(DRAG_OIL), 8'd0};
    localparam lane_coefficients_t MIDLANE = {9'(HOOK_MID), 15'(DRAG_DRY), 8'(SPIN_DECAY_MID)};
    localparam lane_coefficients_t DRY_LANE = {9'(HOOK_DRY), 15'(DRAG_DRY), 8'(SPIN_DECAY_DRY)};
    localparam lane_coefficients_t ICE = {9'd0, 15'(DRAG_ICE), 8'd0};
    lane_coefficients_t lane_coefficients;

    always_comb begin
        yu = body[BALL].y[25:20];
        hz = 3'(HZ_NONE);
        if (body[BALL].y[31:26] == 0 && hz_ta != 0 && yu >= hz_a0 && yu < hz_a1)
            hz = hz_ta;

        if (air) lane_coefficients = '0;
        else if (hz == 3'(HZ_ICE)) lane_coefficients = ICE;
        else if (body[BALL].y < oil_end) lane_coefficients = OILED;
        else if (body[BALL].y < oil_end + OIL_RAMP) lane_coefficients = MIDLANE;
        else lane_coefficients = DRY_LANE;
        {z_hook, z_drag, z_dec} = lane_coefficients;
        vfac = 18'((32'sd2 * SPEED_REF - 32'(body[BALL].vy)) >>> 8);
    end
    wire pu_big   = picked && pk == 3'(PK_BIG);

    wire pu_rails = picked && pk == 3'(PK_RAILS);
    wire pu_heavy = picked && pk == 3'(PK_HEAVY);
    wire pu_spin  = picked && pk == 3'(PK_SPIN);
    wire iron_lock = iron && !pu_heavy;
    wire [13:0] ball_r = pu_big ? 14'(BALL_R_BIG) : 14'(BALL_R);
    wire signed [31:0] ball_rq = pu_big ? 32'(BALL_RQ_BIG) : 32'sd278528;
    wire signed [31:0] rail_x = narrow ? 32'(RAIL_XN) : pu_big ? 32'(RAIL_X_BIG) : 32'(RAIL_X);
    wire signed [31:0] lane_h = narrow ? 32'(NARROW_HALF) : 32'(LANE_HALF);
    wire signed [31:0] gut_x  = narrow ? 32'(GUTTER_XN) : 32'(GUTTER_X);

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
            ST_B3: begin ma = 25'(body[BALL].vy); mb = 18'(z_drag); end
            ST_P1: begin ma = 25'(body[pi].vx); mb = 18'(WALL_E); end
            Q1, Q4: begin
                ma = 25'(PIN_SEG);
                mb = 18'(sin_tilt(st == Q1 ? body[p_idx].tilt : body[s_idx].tilt));
            end
            Q2, Q3, Q5, Q5B, Q6, Q6B: begin
                mb = 18'(projection_heading);
                case (st)
                    Q2, Q3: ma = 25'(seg);
                    Q5, Q5B: ma = 25'(contact[axis_y].point - contact[axis_y].segment_origin);
                    default: ma = 25'(tt);
                endcase
            end
            Q8, Q9: begin
                ma = 25'(contact[axis_y].delta);
                mb = 18'(contact[axis_y].delta);
            end
            Q10: begin ma = 25'(R); mb = 18'(R); end
            Q13, Q14: begin
                ma = 25'((32'(point_velocity) - 32'(segment_velocity)) >>> 4);
                mb = 18'(contact[axis_y].normal);
            end
            Q15:   begin ma = 25'(-vn); mb = 18'(f_p); end
            Q16:   begin ma = 25'(-vn); mb = 18'(f_s); end
            K0:    begin ma = 25'(k_imp); mb = 18'(k_nx); end
            K1:    begin ma = 25'(k_imp); mb = 18'(k_ny); end
            K2:    begin ma = 25'($signed({1'b0, lfsr[7:0]}) - 25'sd128); mb = 18'(JITTER); end
            K3:    begin ma = 25'(k_ny); mb = 18'(jit); end
            K4:    begin ma = 25'(k_nx); mb = 18'(jit); end
            K6:    begin ma = 25'(k_imp); mb = 18'(WOBBLE_K); end
            default: ;
        endcase
    end

    always_comb begin
        ball_x = body[BALL].x; ball_y = body[BALL].y; ball_z = bz;
        ball2_x = 0; ball2_y = 0; ball2_active = 0;
        for (int i = 0; i < 10; i++) begin
            pin_x[i] = body[i].x; pin_y[i] = body[i].y; pin_state[i] = body[i].pst; pin_tilt[i] = body[i].tilt;
            pin_ux[i] = body[i].ux; pin_uy[i] = body[i].uy;
            standing_mask[i] = body[i].pst == STANDING || body[i].pst == WOBBLE;
        end
        busy = st != ST_IDLE || !loaded;
    end

    logic p_mov, s_mov;
    logic signed [14:0] ov;
    always_comb begin
        p_mov = !p_ball && caps(body[p_idx].pst);
        s_mov = !s_ball && caps(body[s_idx].pst);
        ov = 15'($signed({1'b0, R}) - $signed({1'b0, dist_r}));
        if (p_mov && s_mov) ov = ov >>> 1;
    end

    always_ff @(posedge clk) begin
        ev_ball_hit <= 0; ev_pin_fall <= 0; ev_wall <= 0; ev_impact <= 0;
        if (rst) begin
            impact_strength<=0;
            st <= ST_IDLE; loaded <= 0; done <= 1; ball_active <= 0; gutter <= 0;
            entry_valid <= 0; entry_x <= 0; spin_q <= 0; lfsr <= 16'hACE1; steps <= 0; quiet <= 0;
            fall_limit <= 23'(J_FALL); wobble_limit <= 23'(J_WOBBLE);
            bz <= 0; bvz <= 0; picked <= 0; blocked <= 0; jumped <= 0;
            replaying <= 0; jrec <= 0; jstep <= 0; blk_lim <= 0;
            for (int i = 0; i <= 10; i++) begin
                body[i].x <= i < 10 ? PX[i] : 0; body[i].y <= i < 10 ? PY[i] : 0; body[i].vx <= 0; body[i].vy <= 0;
                body[i].pst <= i < 10 ? STANDING : OFF; body[i].tilt <= 0; body[i].trate <= 0;
                body[i].ux <= 0; body[i].uy <= 16'sd16384; body[i].timer <= 0; body[i].chance <= 0;
            end
        end else begin
            case (st)

            ST_IDLE: begin
                if (start) begin
                    for (int i = 0; i < 10; i++) begin
                        body[i].x <= PX[i]; body[i].y <= PY[i]; body[i].vx <= 0; body[i].vy <= 0;
                        body[i].pst <= standing_in[i] ? STANDING : OFF;
                        body[i].tilt <= 0; body[i].trate <= 0; body[i].ux <= 0; body[i].uy <= 16'sd16384;
                        body[i].timer <= 0; body[i].chance <= 0;
                    end
                    body[BALL].x <= x0; body[BALL].y <= 32'(RELEASE_Y); body[BALL].vy <= 24'(speed);
                    spin_q <= 16'(spin_in) <<< 8;
                    ball_active <= 1; gutter <= 0; done <= 0; entry_valid <= 0;
                    lfsr <= seed != 0 ? seed : 16'hACE1;
                    fall_limit <= 23'(J_FALL) + 23'((32'(slow_amount) * 32'(J_SLOW_K)) >> 16);
                    wobble_limit <= 23'(J_WOBBLE) + 23'((32'(slow_amount) * 32'(J_SLOW_K)) >> 17);
                    steps <= 0; quiet <= 0; loaded <= 0;
                    bz <= 0; bvz <= 0; picked <= 0; blocked <= 0; jumped <= 0;
                    replaying <= replay;
                    if (!replay) jrec <= 0;
                    st <= ST_L0;
                end else if (step && loaded && !done) st <= ST_B0;
            end
            ST_L0: begin tmp <= mp; st <= ST_L1; end
            ST_L1: begin body[BALL].vx <= 24'(mp >>> 16); loaded <= 1; st <= ST_IDLE; end

            ST_B0: begin
                if (!ball_active) begin pi <= 0; st <= ST_P0; end
                else if (gutter) st <= ST_B3;
                else begin tmp <= mp; st <= ST_B1; end
            end
            ST_B1: begin body[BALL].vx <= body[BALL].vx - 24'(mp >>> HOOK_SHIFT) + (24'(wind) <<< WIND_SHIFT); st <= ST_B2; end
            ST_B2: begin spin_q <= spin_q - 16'(mp >>> 12); st <= ST_B3; end
            ST_B3: begin
                body_t advanced_ball;
                chaos_wall_t wall;
                logic signed [23:0] height, rise;
                logic signed [31:0] free_y, face_y, radius;
                logic signed [15:0] spin;
                logic grounded;
                advanced_ball = body[BALL];
                spin = spin_q;
                radius = ball_rq;

                advanced_ball.vy = body[BALL].vy - 24'(mp >>> 20);
                if (advanced_ball.vy > 24'(VY_CAP)) advanced_ball.vy = 24'(VY_CAP);
                advanced_ball.x = body[BALL].x + 32'(body[BALL].vx);
                free_y = body[BALL].y + 32'(advanced_ball.vy);
                advanced_ball.y = free_y;

                grounded = !air;
                height = bz + bvz;
                rise = bvz - 24'(GRAV);
                if (grounded || height <= 0) {height, rise} = '0;
                if (grounded && !jumped && (replaying ? (jrec && steps == jstep) : jump)) begin
                    rise = hz == 3'(HZ_PAD) ? 24'(RAMP_VZ) : 24'(JUMP_VZ);
                    {jumped,jrec} <= 2'b11;
                    jstep <= steps;
                end

                if (!gutter) begin
                    if (pu_rails && absl(advanced_ball.x) > rail_x) begin
                        logic signed [31:0] edge_x;
                        edge_x = advanced_ball.x < 0 ? -(rail_x <<< 1) : rail_x <<< 1;
                        advanced_ball.x = edge_x - advanced_ball.x;
                        advanced_ball.vx = -body[BALL].vx;
                        spin = spin_q >>> 1;
                        ev_wall <= 1;
                    end else if (absl(advanced_ball.x) > lane_h) begin
                        gutter <= 1;
                        advanced_ball.x = advanced_ball.x < 0 ? -gut_x : gut_x;
                        advanced_ball.vx = 0;
                        spin = 0;
                    end
                end

                for (int slot = 0; slot < 2; slot++) begin
                    wall = slot == 0 ? wall0 : wall1;
                    face_y = 32'(wall.y) <<< 20;
                    if (!blocked && wall.y != 0 && advanced_ball.vy > 0 &&
                        body[BALL].y + radius < face_y && advanced_ball.y + radius >= face_y &&
                        absl(advanced_ball.x - wall_x[slot]) < (32'(wall.hw) <<< 16) + radius &&
                        32'(bz) < (wall.tall ? 32'(WALL_TALL) : 32'(WALL_LOW))) begin
                        advanced_ball.y = face_y - radius;
                        advanced_ball.vy = -(advanced_ball.vy >>> 2);
                        advanced_ball.vx = advanced_ball.vx >>> 1;
                        spin = 0;
                        blocked <= 1;
                        blk_lim <= face_y - BLOCK_BACK;
                        ev_wall <= 1;
                    end
                end

                if (pk != 0 && !picked && body[BALL].y < (32'(pk_y) <<< 20) &&
                    free_y >= (32'(pk_y) <<< 20) &&
                    absl(advanced_ball.x - (32'(pk_x) <<< 17)) < PK_R) picked <= 1;

                body[BALL] <= advanced_ball;
                {spin_q,bz,bvz} <= {spin,height,rise};
                if (!entry_valid && free_y >= PIN_Y0) begin
                    entry_valid <= 1;
                    entry_x <= advanced_ball.x;
                end
                if (free_y > DECK_END || (blocked && free_y < blk_lim)) ball_active <= 0;
                {pi,st} <= {4'd0,ST_P0};
            end

            ST_P0: begin
                body_t current_pin, next_pin;
                logic moving, hit_side;
                logic [3:0] drag_shift;
                logic [15:0] random_sample;
                current_pin = body[pi];
                next_pin = current_pin;
                moving = caps(current_pin.pst);
                hit_side = (current_pin.x + 32'(current_pin.vx) > WALL_X) ||
                           (current_pin.x + 32'(current_pin.vx) < -WALL_X);
                st <= ST_P0;

                case (current_pin.pst)
                    WOBBLE: begin
                        next_pin.timer = current_pin.timer - 1'b1;
                        if (current_pin.timer <= 1) begin
                            random_sample = lfsr_next(lfsr);
                            lfsr <= random_sample;
                            if (random_sample[7:0] < current_pin.chance && !iron_lock) begin
                                next_pin.pst = TOPPLING;
                                next_pin.tilt = 0;
                                next_pin.trate = 12'(TILT_RATE0);
                                ev_pin_fall <= 1;
                            end else next_pin.pst = STANDING;
                        end
                    end
                    TOPPLING, DOWN: begin
                        next_pin.x = current_pin.x + 32'(current_pin.vx);
                        next_pin.y = current_pin.y + 32'(current_pin.vy);
                        drag_shift = current_pin.pst == TOPPLING ? 4'(FRIC_TOPPLE) : 4'(FRIC_DOWN);
                        next_pin.vx = pin_drag(current_pin.vx, drag_shift);
                        next_pin.vy = pin_drag(current_pin.vy, drag_shift);
                        if (current_pin.pst == TOPPLING) begin
                            logic [11:0] tilt_next;
                            next_pin.trate = current_pin.trate + 12'(TILT_ACC);
                            tilt_next = current_pin.tilt + next_pin.trate;
                            next_pin.tilt = tilt_next >= 1023 ? 12'd1023 : tilt_next;
                            if (tilt_next >= 1023) next_pin.pst = DOWN;
                        end
                        if (hit_side) begin
                            next_pin.x = next_pin.x > WALL_X ? 32'(WALL_X) : -32'(WALL_X);
                            st <= ST_P1;
                        end else if (next_pin.y > DECK_END) begin
                            next_pin.pst = OFF;
                            {next_pin.vx,next_pin.vy} = '0;
                        end
                    end
                    default: ;
                endcase
                body[pi] <= next_pin;
                if (!(moving && hit_side)) begin
                    if (pi == 9) begin
                        pi <= 0;
                        pj <= 1;
                        st <= ST_BP;
                    end else pi <= pi + 1'b1;
                end
            end
            ST_P1: begin
                body[pi].vx <= -24'(mp >>> 8);
                if (body[pi].x != 0 && body[pi].ux != 0 && ((body[pi].x < 0) == (body[pi].ux < 0)))
                    body[pi].ux <= -body[pi].ux;
                ev_wall <= 1;
                if (body[pi].y > DECK_END) begin body[pi].pst <= OFF; body[pi].vx <= 0; body[pi].vy <= 0; end
                if (pi == 9) begin
                    pi <= 0;
                    st <= ST_BP;
                    pj <= 1;
                end else begin pi <= pi + 1'b1; st <= ST_P0; end
            end

            ST_BP: begin
                if (pi == 10 || !(ball_active && !gutter && 32'(bz) < PIN_TOP)) begin
                    pi <= 0; pj <= 1; st <= ST_PP;
                end else if (body[pi].pst != OFF) begin
                    a_idx <= BALL; a_ball <= 1; b_idx <= pi; b_ball <= 0;
                    ret_pair <= ST_BP; pi <= pi + 1'b1; st <= Q0;
                end else pi <= pi + 1'b1;
            end
            ST_PP: begin
                if (pi == 9) st <= ST_SETTLE;
                else begin
                    if (pj == 9) begin pi <= pi + 1'b1; pj <= pi + 4'd2; end
                    else pj <= pj + 1'b1;
                    if (body[pi].pst != OFF && body[pj].pst != OFF && (caps(body[pi].pst) || caps(body[pj].pst))) begin
                        a_idx <= pi; a_ball <= 0; b_idx <= pj; b_ball <= 0;
                        ret_pair <= ST_PP; st <= Q0;
                    end
                end
            end
            ST_SETTLE: begin
                logic bsy;
                bsy = ball_active;
                for (int i = 0; i < 10; i++) begin
                    if (body[i].pst == WOBBLE || body[i].pst == TOPPLING) bsy = 1;
                    else if (body[i].pst == DOWN &&
                             (!velocity_is_quiet(body[i].vx, 24'(V_QUIET)) ||
                              !velocity_is_quiet(body[i].vy, 24'(V_QUIET)))) bsy = 1;
                end
                steps <= steps + 1'b1;
                quiet <= bsy ? 8'd0 : (quiet == 8'hFF ? quiet : quiet + 1'b1);
                if ((!bsy && quiet >= SETTLE_STEPS - 1) || steps >= MAX_STEPS - 1) done <= 1;
                st <= ST_IDLE;
            end

            Q0: begin
                logic cb, ca;
                logic [3:0] si, pix;
                logic sb, pb;
                cb = !b_ball && caps(body[b_idx].pst);
                ca = !a_ball && caps(body[a_idx].pst);
                if (cb && !ca) begin si = b_idx; sb = b_ball; pix = a_idx; pb = a_ball; end
                else begin si = a_idx; sb = a_ball; pix = b_idx; pb = b_ball; end
                s_idx <= si; s_ball <= sb; p_idx <= pix; p_ball <= pb;
                s_caps <= !sb && caps(body[si].pst);
                p_caps <= !pb && caps(body[pix].pst);
                contact[0].segment_origin <= 26'(body[si].x >>> 6); contact[1].segment_origin <= 26'(body[si].y >>> 6);
                contact[0].point <= 26'(body[pix].x >>> 6); contact[1].point <= 26'(body[pix].y >>> 6);
                contact[0].closest <= 26'(body[si].x >>> 6); contact[1].closest <= 26'(body[si].y >>> 6);
                rS <= sb ? ball_r : (caps(body[si].pst) && body[si].tilt >= 512) ? 14'(CAPS_R) : 14'(PIN_R);
                rP <= pb ? ball_r : (caps(body[pix].pst) && body[pix].tilt >= 512) ? 14'(CAPS_R) : 14'(PIN_R);
                if (!pb && caps(body[pix].pst)) st <= Q1;
                else if (!sb && caps(body[si].pst)) st <= Q4;
                else st <= Q7;
            end
            Q1, Q4: begin
                if (st == Q1) begin
                    seg <= 26'(mp >>> 14) >>> 1;
                    st <= Q2;
                end else begin
                    seg <= 26'(mp >>> 14);
                    st <= Q5;
                end
            end
            Q2, Q3: begin
                contact[axis_y].point <= contact[axis_y].point + 26'(mp >>> 14);
                st <= axis_y ? (s_caps ? Q4 : Q7) : Q3;
            end
            Q5, Q5B: begin
                if (!axis_y) begin
                    acc <= 48'(mp);
                    st <= Q5B;
                end else begin
                    logic signed [47:0] projected;
                    projected = (acc + 48'(mp)) >>> 14;
                    tt <= projected < 0 ? 26'sd0 :
                          projected > 48'(seg) ? seg : 26'(projected);
                    st <= Q6;
                end
            end
            Q6, Q6B: begin
                contact[axis_y].closest <= contact[axis_y].segment_origin + 26'(mp >>> 14);
                st <= axis_y ? Q7 : Q6B;
            end
            Q7: begin
                logic signed [25:0] ddx, ddy;
                ddx = contact[0].point - contact[0].closest; ddy = contact[1].point - contact[1].closest;
                contact[0].delta <= ddx; contact[1].delta <= ddy;
                R <= rS + rP;
                if (outside_pair_window(ddx) || outside_pair_window(ddy)) st <= ret_pair;
                else st <= Q8;
            end
            Q8, Q9: begin
                separation_squared <= (axis_y ? separation_squared : 32'd0) + 32'(mp);
                st <= axis_y ? Q10 : Q9;
            end
            Q10: begin
                if (contact_margin >= 34'sd0) st <= ret_pair;
                else begin
                    case (^separation_squared[27:0])
                        1'b0, 1'b1: root_input <= 28'(separation_squared);
                        default: root_input <= 'x;
                    endcase
                    root_remainder <= 0; root_value <= 0;
                    root_digits <= 4'd14; st <= Q11;
                end
            end
            Q11: begin
                if (root_digits == 0) begin
                    if (root_value == 0) begin
                        contact[0].normal <= 0; contact[1].normal <= 16'sd16384; dist_r <= 1; st <= Q13;
                    end else begin
                        dist_r <= root_value;
                        dv_num <= 29'((contact[0].delta < 0 ? -contact[0].delta : contact[0].delta) <<< 14); dv_neg <= contact[0].delta < 0;
                        dv_rem <= 0; dv_q <= 0; dv_i <= 5'd28; st <= Q12A;
                    end
                end else begin
                    logic [15:0] next_remainder, trial;
                    next_remainder = {root_remainder[13:0], root_input[27:26]};
                    trial = {root_value, 2'b01};
                    root_value <= {root_value[12:0], 1'b0};
                    root_remainder <= next_remainder;
                    if (next_remainder >= trial) begin
                        root_value[0] <= 1'b1;
                        root_remainder <= next_remainder - trial;
                    end
                    root_input <= {root_input[25:0], 2'b00};
                    root_digits <= root_digits - 1'b1;
                end
            end
            Q12A, Q12B: begin
                logic [15:0] r2;
                logic quotient_bit;
                r2 = {dv_rem, dv_num[28]};
                quotient_bit = r2 >= {2'b0, dist_r};
                if (quotient_bit) dv_rem <= 15'(r2 - {2'b0, dist_r});
                else dv_rem <= 15'(r2);

                if (dv_i == 0) begin
                    logic [15:0] qf;
                    qf = {dv_q, quotient_bit};
                    if (st == Q12A) begin
                        contact[0].normal <= dv_neg ? -$signed(qf) : $signed(qf);
                        dv_num <= 29'((contact[1].delta < 0 ? -contact[1].delta : contact[1].delta) <<< 14); dv_neg <= contact[1].delta < 0;
                        dv_rem <= 0; dv_q <= 0; dv_i <= 5'd28; st <= Q12B;
                    end else begin
                        contact[1].normal <= dv_neg ? -$signed(qf) : $signed(qf);
                        st <= Q13;
                    end
                end else begin
                    dv_num <= {dv_num[27:0], 1'b0};
                    dv_q <= {dv_q[13:0], (quotient_bit === 1'b1)};
                    dv_i <= dv_i - 1'b1;
                end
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
                k_idx <= p_idx; k_ball <= p_ball; k_imp <= iP; k_nx <= contact[0].normal; k_ny <= contact[1].normal;
                ret_kick <= Q17; st <= K0;
            end
            Q17: begin
                k_idx <= s_idx; k_ball <= s_ball; k_imp <= iS; k_nx <= -contact[0].normal; k_ny <= -contact[1].normal;
                ret_kick <= Q20; st <= K0;
            end
            Q20: begin
                if (p_mov || s_mov) st <= Q21;
                else st <= ret_pair;
            end
            Q21, Q22: begin
                logic signed [42:0] correction;
                logic signed [31:0] displacement;
                correction = 43'(ov) * 43'(contact[axis_y].normal);
                displacement = 32'(correction >>> 8);
                if (axis_y) begin
                    if (p_mov) body[p_idx].y <= body[p_idx].y + displacement;
                    if (s_mov) body[s_idx].y <= body[s_idx].y - displacement;
                end else begin
                    if (p_mov) body[p_idx].x <= body[p_idx].x + displacement;
                    if (s_mov) body[s_idx].x <= body[s_idx].x - displacement;
                end
                st <= axis_y ? ret_pair : Q22;
            end

            K0: begin kdvx <= 32'(mp >>> 10); st <= K1; end
            K1: begin
                logic signed [31:0] dvy_;
                dvy_ = 32'(mp >>> 10);
                kdvy <= dvy_;
                if (k_ball || caps(body[k_idx].pst)) begin
                    body[k_idx].vx <= sat24(32'(body[k_idx].vx) + kdvx);
                    body[k_idx].vy <= sat24(32'(body[k_idx].vy) + dvy_);
                    st <= ret_kick;
                end else if (body[k_idx].pst == STANDING || body[k_idx].pst == WOBBLE) begin
                    lfsr <= lfsr_next(lfsr);
                    st <= K2;
                end else st <= ret_kick;
            end
            K2: begin jit <= 16'(mp >>> 7); st <= K3; end
            K3: begin kux <= k_nx - 16'(mp >>> 14); st <= K4; end
            K4: begin kuy <= k_ny + 16'(mp >>> 14); st <= K5; end
            K5: begin
                st <= ret_kick;
                case (classify_kick(k_imp, iron_lock, fall_limit, wobble_limit))
                    KICK_TOPPLE: begin
                        body[k_idx].pst <= TOPPLING;
                        body[k_idx].tilt <= 0;
                        body[k_idx].trate <= 12'(TILT_RATE0) + 12'(k_imp >>> TILT_IMP_SHIFT);
                        body[k_idx].ux <= kux;
                        body[k_idx].uy <= kuy;
                        body[k_idx].vx <= sat24(kdvx);
                        body[k_idx].vy <= sat24(kdvy);
                        ev_pin_fall <= 1;
                    end
                    KICK_WOBBLE: begin
                        body[k_idx].ux <= kux;
                        body[k_idx].uy <= kuy;
                        st <= K6;
                    end
                    default: ;
                endcase
            end
            K6: begin
                logic [31:0] c;
                c = 32'(mp >>> 8);
                if (body[k_idx].pst == STANDING) begin
                    body[k_idx].pst <= WOBBLE;
                    body[k_idx].timer <= 8'(WOBBLE_T) + {1'b0, lfsr[14:8]};
                    body[k_idx].chance <= c > 255 ? 8'd255 : 8'(c);
                end else begin
                    body[k_idx].chance <= ({24'd0, body[k_idx].chance} + c) > 255 ? 8'd255 : 8'({24'd0, body[k_idx].chance} + c);
                end
                st <= ret_kick;
            end
            default: st <= ST_IDLE;
            endcase
        end
    end
endmodule
