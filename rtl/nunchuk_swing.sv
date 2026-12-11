// AI-assisted Strike-Urbana v2 swing detector (rewrite). Cite per course policy.
// Rewritten by hand by the team: absv, the stick decode, the multiplier select, speed_of, power_of,
// roll_live_next, the speed and spin mapping, the saturating counters, clamp_spin and the release step
// (E_REL_DONE). Everything else in this file is AI-assisted.
//
// Wii-style control: hold Z (grip), swing back, swing forward, let go of Z.
// No C button and no "learn the forward axis" calibration.
//
// Everything is axis-independent, so it does not matter how the Nunchuk is held:
//  * |a| = sqrt(ax^2+ay^2+az^2) about the 512 zero. At rest |a| = 1 g (about 207
//    counts in the team's logs). At the bottom of a pendulum swing the along-arm
//    reading is g + v^2/r, so the peak excess (|a| - g) measures hand speed^2.
//    Ball speed = isqrt(excess) mapped to 12..22 mph, plus a bonus for samples
//    that hit the ADC rail (the Nunchuk clips near 2 g per axis).
//  * Spin is the wrist roll angle atan2(ax, az) of the vector measured while the
//    arm is loaded (excess > 0.3 g), averaged over the last 8 such samples. It is
//    compared with a straight-release centre and with the roll at the start of the
//    forward swing (the "doorknob" twist).
//  * Releasing Z with no forward swing cancels (no throw). Releasing after the grip
//    orientation changed (backswing) but before the forward surge drops the ball.
// Each accepted 200 Hz sample runs a short sequential datapath (one multiplier,
// bit-serial sqrt and CORDIC); it takes about 60 clocks.
module nunchuk_swing
    import bowling_pkg::*;
(
    input  logic clk, rst,
    input  logic enable,              // a human player may throw now
    input  logic valid, sample_tick, z_down,
    input  logic [7:0] joy_x,
    input  logic [9:0] accel_x, accel_y, accel_z,
    // throw result (one-cycle pulses; parameters held until the next result)
    output logic throw_pulse, drop_pulse, cancel_pulse,
    output logic [16:0] speed,        // Q16 inches per 240 Hz substep
    output logic signed [7:0] spin,   // + hooks left (toward -x)
    output logic signed [7:0] pull,   // late-release angle offset, aim steps
    output logic [1:0] quality,       // 0 perfect, 1 early (lofted), 2 late
    output logic [5:0] power,         // 0..63 display of the last throw speed
    // live feedback for the HUD / telemetry
    output logic [1:0] swing_state,   // 0 idle, 1 grip, 2 forward swing
    output logic [5:0] power_live,    // 0..63 from the peak so far
    output logic [9:0] mag_live,      // |a| in counts
    output logic signed [7:0] roll_live,
    output logic [9:0] g_mag          // learned 1 g magnitude
);
    localparam logic [1:0] S_IDLE = 2'd0, S_GRIP = 2'd1, S_FWD = 2'd2;
    localparam logic signed [12:0] CORDIC_ATAN [0:9] = '{13'sd512, 13'sd302, 13'sd160, 13'sd81, 13'sd41,
                                                         13'sd20, 13'sd10, 13'sd5, 13'sd3, 13'sd1};
    typedef enum logic [4:0] {
        E_IDLE, E_SQ0, E_SQ1, E_SQ2, E_SQRT, E_CH0, E_CH1, E_CH2, E_ROLL_INIT, E_ROLL,
        E_PK_INIT, E_PK_SQRT, E_UPDATE, E_REL_INIT, E_REL_ROLL, E_REL_SPEED_INIT,
        E_REL_SPEED, E_REL_DONE
    } eng_t;
    eng_t eng;

    // ------------------------------------------------------------ sample registers
    logic signed [10:0] cx, cy, cz, gx0, gy0, gz0;
    logic signed [10:0] wx [0:7], wz [0:7];
    logic signed [14:0] sum_x, sum_z;
    logic [3:0] win_n;
    logic [20:0] m2, chord2, sq_v, sq_r, sq_bit;
    logic [3:0] it;
    logic signed [10:0] ex, ex_prev, ex_last, peak_ex;
    logic signed [10:0] px_, py_, pz_;
    logic still;
    logic [9:0] mag;
    logic [7:0] t_grip, since_peak;
    logic [3:0] sat_cnt;
    logic [1:0] fwd_cnt;
    logic moved, z_prev, first_sample, z_now;
    logic signed [7:0] roll_fwd, roll_rel, stick_bias;
    logic signed [7:0] stick;
    // CORDIC
    logic signed [17:0] cr_x, cr_y;
    logic signed [12:0] cr_ang;
    logic cr_for_release;
    // shared multiplier (squares)
    logic signed [10:0] mul_a, mul_b;
    logic signed [21:0] mul_p;
    assign mul_p = mul_a * mul_b;

    function automatic logic [10:0] absv(
        input logic signed [10:0] v
    );
        logic [10:0] mask;

        mask = {11{v[10]}};

        return (11'(v) ^ mask) + 11'(v[10]);
    endfunction


    assign stick = $signed(joy_x ^ 8'h80);


    always_comb begin
        mul_a = cx;

        case (eng)
            E_SQ1: mul_a = cy;
            E_SQ2: mul_a = cz;
            E_CH0: mul_a = cx - gx0;
            E_CH1: mul_a = cy - gy0;
            E_CH2: mul_a = cz - gz0;
            default: ;
        endcase

        mul_b = mul_a;
    end


    function automatic logic [7:0] increment8(
        input logic [7:0] value
    );
        return value + 8'(!(&value));
    endfunction


    function automatic logic [3:0] increment4(
        input logic [3:0] value
    );
        return value + 4'(!(&value));
    endfunction


    function automatic logic [1:0] increment2(
        input logic [1:0] value
    );
        return value + 2'(!(&value));
    endfunction


    function automatic logic signed [7:0] clamp_spin(
        input logic signed [9:0] value
    );
        if (value > 127)
            return 8'sd127;

        if (value < -127)
            return -8'sd127;

        return value[7:0];
    endfunction

    // speed mapping helpers (combinational, used in E_REL_DONE)
    logic [16:0] spd_base;
    logic [20:0] spd_calc;
    logic signed [10:0] spin_ang;
    logic [10:0] spin_mag;
    logic [17:0] spin_scaled;
    logic signed [9:0] spin_sum;
    logic [7:0] late_n;
    always_comb begin
        logic signed [7:0] absolute_roll;
        logic signed [7:0] relative_roll;
        logic signed [9:0] signed_spin;
        logic [17:0] roll_excess;

        spd_base = speed_of(sq_r, sat_cnt);
        spd_calc = 21'(spd_base);

        late_n = 0;

        if (since_peak > 8'(PERFECT_WIN))
            late_n = since_peak - 8'(PERFECT_WIN);

        if (late_n > 64)
            late_n = 64;

        absolute_roll = 8'(roll_rel - 8'(ROLL_CENTER));
        relative_roll = 8'(roll_rel - roll_fwd);

        spin_ang = 11'(absolute_roll >>> ROLL_ABS_SHIFT)
                 + 11'(relative_roll);

        if (ROLL_SIGN < 0)
            spin_ang = -spin_ang;

        spin_mag = absv(spin_ang);

        roll_excess = 0;

        if (spin_mag > 11'(ROLL_DEAD))
            roll_excess = 18'(spin_mag - 11'(ROLL_DEAD));

        spin_scaled = (
              (roll_excess << 7)
            + (roll_excess << 5)
            + (roll_excess << 3)
            + roll_excess
        ) >> 5;

        if (spin_scaled > 127)
            spin_scaled = 127;

        signed_spin = 10'(spin_scaled);

        if (spin_ang < 0)
            signed_spin = -signed_spin;

        spin_sum = signed_spin + 10'(stick_bias);
    end

    always_ff @(posedge clk) begin
        throw_pulse <= 0; drop_pulse <= 0; cancel_pulse <= 0;
        if (rst) begin
            eng <= E_IDLE; swing_state <= S_IDLE; g_mag <= 10'(G_NOMINAL);
            z_prev <= 0; speed <= 17'(SPEED_MIN); spin <= 0; pull <= 0; quality <= 0; power <= 0;
            power_live <= 0; mag_live <= 0; roll_live <= 0; first_sample <= 1;
            moved <= 0; t_grip <= 0; since_peak <= 0; sat_cnt <= 0; fwd_cnt <= 0;
            peak_ex <= 0; ex <= 0; ex_prev <= 0; win_n <= 0; sum_x <= 0; sum_z <= 0;
            roll_fwd <= 0; roll_rel <= 0; stick_bias <= 0;
            for (int i = 0; i < 8; i++) begin wx[i] <= 0; wz[i] <= 0; end
        end else begin
            if (!valid || !enable) begin
                swing_state <= S_IDLE;
                z_prev <= z_down && valid;   // a Z already held when enabled is not a grip
            end
            case (eng)
            E_IDLE: if (valid && sample_tick) begin
                cx <= $signed({1'b0, accel_x}) - 11'sd512;
                cy <= $signed({1'b0, accel_y}) - 11'sd512;
                cz <= $signed({1'b0, accel_z}) - 11'sd512;
                z_now <= z_down;
                eng <= E_SQ0;
            end
            E_SQ0: begin m2 <= 21'(mul_p); eng <= E_SQ1; end
            E_SQ1: begin m2 <= m2 + 21'(mul_p); eng <= E_SQ2; end
            E_SQ2: begin
                sq_v <= m2 + 21'(mul_p); sq_r <= 0; sq_bit <= 21'd1 << 18; eng <= E_SQRT;
            end
            E_SQRT: begin                             // bit-serial floor sqrt
                if (sq_bit == 0) begin
                    mag <= 10'(sq_r > 1023 ? 1023 : sq_r);
                    eng <= E_CH0;
                end else begin
                    if (sq_v >= sq_r + sq_bit) begin
                        sq_v <= sq_v - (sq_r + sq_bit);
                        sq_r <= (sq_r >> 1) + sq_bit;
                    end else sq_r <= sq_r >> 1;
                    sq_bit <= sq_bit >> 2;
                end
            end
            E_CH0: begin
                chord2 <= 21'(mul_p); ex <= $signed({1'b0, mag}) - $signed({1'b0, g_mag});
                still <= !first_sample && absv(cx - px_) <= 6 && absv(cy - py_) <= 6 && absv(cz - pz_) <= 6;
                eng <= E_CH1;
            end
            E_CH1: begin chord2 <= chord2 + 21'(mul_p); eng <= E_CH2; end
            E_CH2: begin chord2 <= chord2 + 21'(mul_p); cr_for_release <= 0; eng <= E_ROLL_INIT; end
            E_ROLL_INIT, E_REL_INIT: begin            // CORDIC vectoring: atan2(x=sin, z=cos)
                logic signed [17:0] vx, vz;
                // live roll: averaged over the loaded window once it holds 2 samples
                vx = (eng == E_REL_INIT || (swing_state != S_IDLE && win_n >= 2)) ? 18'(sum_x) : 18'(cx);
                vz = (eng == E_REL_INIT || (swing_state != S_IDLE && win_n >= 2)) ? 18'(sum_z) : 18'(cz);
                if (vz < 0) begin cr_x <= -vz; cr_y <= -vx; cr_ang <= vx < 0 ? -13'sd2048 : 13'sd2048; end
                else begin cr_x <= vz; cr_y <= vx; cr_ang <= 0; end
                it <= 0;
                eng <= eng == E_REL_INIT ? E_REL_ROLL : E_ROLL;
            end
            E_ROLL, E_REL_ROLL: begin
                if (it == 10) begin
                    if (eng == E_ROLL) begin
                        roll_live <= 8'(cr_ang >>> 4);
                        eng <= E_UPDATE;
                    end else begin
                        roll_rel <= 8'(cr_ang >>> 4);
                        eng <= E_REL_SPEED_INIT;
                    end
                end else begin
                    if (cr_y > 0) begin
                        cr_x <= cr_x + (cr_y >>> it); cr_y <= cr_y - (cr_x >>> it); cr_ang <= cr_ang + CORDIC_ATAN[it];
                    end else begin
                        cr_x <= cr_x - (cr_y >>> it); cr_y <= cr_y + (cr_x >>> it); cr_ang <= cr_ang - CORDIC_ATAN[it];
                    end
                    it <= it + 1'b1;
                end
            end
            E_UPDATE: begin
                mag_live <= mag;
                ex_last <= ex_prev;
                ex_prev <= ex;
                px_ <= cx; py_ <= cy; pz_ <= cz;
                z_prev <= z_now;
                eng <= E_PK_INIT;
                if (!enable) begin
                    swing_state <= S_IDLE;
                end else case (swing_state)
                S_IDLE: begin
                    // learn the 1 g magnitude while quiet and not gripping
                    if (!z_now && still && absv(ex) < 20 && first_sample == 0) begin
                        logic signed [11:0] g_new;
                        g_new = $signed({2'b0, g_mag}) + 12'(ex >>> 3);
                        g_mag <= g_new < G_NOMINAL - 30 ? 10'(G_NOMINAL - 30) :
                                 g_new > G_NOMINAL + 30 ? 10'(G_NOMINAL + 30) : 10'(g_new);
                    end
                    first_sample <= 0;
                    if (z_now && !z_prev) begin
                        swing_state <= S_GRIP;
                        gx0 <= cx; gy0 <= cy; gz0 <= cz;
                        moved <= 0; t_grip <= 0; since_peak <= 0; sat_cnt <= 0; fwd_cnt <= 0;
                        peak_ex <= 0; win_n <= 0; sum_x <= 0; sum_z <= 0;
                        for (int i = 0; i < 8; i++) begin wx[i] <= 0; wz[i] <= 0; end
                        stick_bias <= 0;
                    end
                end
                S_GRIP, S_FWD: begin
                    t_grip <= increment8(t_grip);
                    if (ex > $signed(11'(MOVE_EX)) ||
                        (chord2 > 21'(MOVE_CHORD2) && absv(ex) < 62)) moved <= 1;
                    if (swing_state == S_GRIP) begin
                        // optional accessibility spin bias: stick left/right while gripping
                        if (stick < -8'(STICK_SPIN_ON)) stick_bias <= 8'(STICK_SPIN);
                        else if (stick > 8'(STICK_SPIN_ON)) stick_bias <= -8'(STICK_SPIN);
                    end
                    // forward surge (the bottom of the arc)
                    if (ex >= $signed(11'(FWD_ON))) begin
                        fwd_cnt <= increment2(fwd_cnt);
                    end else fwd_cnt <= 0;
                    if (swing_state == S_GRIP && ex >= $signed(11'(FWD_ON)) && fwd_cnt >= 2'(FWD_SAMPLES - 1)) begin
                        swing_state <= S_FWD;
                        roll_fwd <= roll_live_next(cr_ang);
                        moved <= 1;
                    end
                    if (swing_state == S_FWD || (ex >= $signed(11'(FWD_ON)))) begin
                        if (ex > peak_ex) begin peak_ex <= ex; since_peak <= 0; end
                        else since_peak <= increment8(since_peak);
                        if (absv(cx) >= SAT_LEVEL || absv(cy) >= SAT_LEVEL || absv(cz) >= SAT_LEVEL)
                            sat_cnt <= increment4(sat_cnt);
                    end
                    // roll window: last 8 loaded samples
                    if (ex >= $signed(11'(ROLL_GATE))) begin
                        sum_x <= sum_x - 15'(wx[7]) + 15'(cx);
                        sum_z <= sum_z - 15'(wz[7]) + 15'(cz);
                        wx[0] <= cx; wz[0] <= cz;
                        for (int i = 1; i < 8; i++) begin wx[i] <= wx[i-1]; wz[i] <= wz[i-1]; end
                        if (win_n != 8) win_n <= win_n + 1'b1;
                    end
                    if (!z_now) begin
                        if (swing_state == S_FWD) begin
                            eng <= E_REL_INIT;           // compute the throw
                        end else begin
                            if (moved && t_grip >= 8'(DROP_MIN_T)) drop_pulse <= 1;
                            else cancel_pulse <= 1;
                        end
                        swing_state <= S_IDLE;
                    end else if (swing_state == S_FWD && since_peak >= 8'(LATE_LIMIT)) begin
                        // swung without letting go: re-arm like holding the ball again
                        swing_state <= S_GRIP; fwd_cnt <= 0; peak_ex <= 0; since_peak <= 0;
                        sat_cnt <= 0; win_n <= 0; sum_x <= 0; sum_z <= 0;
                        for (int i = 0; i < 8; i++) begin wx[i] <= 0; wz[i] <= 0; end
                    end
                end
                default: swing_state <= S_IDLE;
                endcase
            end
            E_PK_INIT: begin   // live power meter from the peak so far (or 0)
                sq_v <= peak_ex > 0 ? 21'(peak_ex) << 8 : 21'd0;
                sq_r <= 0; sq_bit <= 21'd1 << 18;
                eng <= E_PK_SQRT;
            end
            E_PK_SQRT: begin
                if (sq_bit == 0) begin
                    power_live <= power_of(speed_of(sq_r, sat_cnt));
                    eng <= E_IDLE;
                end else begin
                    if (sq_v >= sq_r + sq_bit) begin sq_v <= sq_v - (sq_r + sq_bit); sq_r <= (sq_r >> 1) + sq_bit; end
                    else sq_r <= sq_r >> 1;
                    sq_bit <= sq_bit >> 2;
                end
            end
            E_REL_SPEED_INIT: begin
                sq_v <= peak_ex > 0 ? 21'(peak_ex) << 8 : 21'd0;
                sq_r <= 0; sq_bit <= 21'd1 << 18;
                eng <= E_REL_SPEED;
            end
            E_REL_SPEED: begin
                if (sq_bit == 0) eng <= E_REL_DONE;
                else begin
                    if (sq_v >= sq_r + sq_bit) begin sq_v <= sq_v - (sq_r + sq_bit); sq_r <= (sq_r >> 1) + sq_bit; end
                    else sq_r <= sq_r >> 1;
                    sq_bit <= sq_bit >> 2;
                end
            end
            E_REL_DONE: begin
                logic [16:0] final_speed;
                logic [16:0] reduction;
                logic [7:0] pull_amount;
                logic early_release;
                logic late_release;

                early_release =
                    since_peak == 0 &&
                    ex > ex_last + 11'sd8;

                late_release =
                    !early_release && late_n != 0;

                reduction = 0;
                pull_amount = 0;

                quality <= 0;
                pull <= 0;

                case ({early_release, late_release})
                    2'b10: begin
                        reduction = spd_base >> 4;
                        quality <= 1;
                    end

                    2'b01: begin
                        reduction = 17'((spd_base >> 8) * late_n);
                        quality <= 2;

                        pull_amount = late_n >> 3;

                        if (pull_amount > PULL_MAX)
                            pull_amount = 8'(PULL_MAX);

                        pull <= -8'(pull_amount);
                    end

                    default: ;
                endcase

                final_speed = spd_base - reduction;

                if (final_speed < 17'(SPEED_MIN))
                    final_speed = 17'(SPEED_MIN);

                speed <= final_speed;
                power <= power_of(final_speed);

                spin <= win_n == 0
                      ? stick_bias
                      : clamp_spin(spin_sum);

                throw_pulse <= 1;
                eng <= E_IDLE;
            end
            default: eng <= E_IDLE;
            endcase
        end
    end

    // The live roll register updates in the same cycle the forward state is entered.
    function automatic logic signed [7:0] roll_live_next(
        input logic signed [12:0] a
    );
        return a[11:4];
    endfunction


    function automatic logic [16:0] speed_of(
        input logic [20:0] r,
        input logic [3:0] sat
    );
        logic [20:0] excess;
        logic [3:0] clipped_sat;
        logic [20:0] velocity;

        excess = 0;
        clipped_sat = sat;

        if (r > 21'(SPEED_S_LO))
            excess = r - 21'(SPEED_S_LO);

        if (sat > 10)
            clipped_sat = 10;

        velocity = 21'(SPEED_MIN)
                 + 21'(excess * SPEED_K)
                 + 21'(clipped_sat * SAT_BONUS);

        return velocity > 21'(SPEED_MAX)
             ? 17'(SPEED_MAX)
             : 17'(velocity);
    endfunction


    function automatic logic [5:0] power_of(
        input logic [16:0] s
    );
        logic [21:0] offset;
        logic [21:0] scaled;

        offset = 22'(s - 17'(SPEED_MIN));

        scaled = (offset << 4)
               + (offset << 2)
               + offset;

        scaled = scaled >> 14;

        if (scaled > 63)
            return 6'd63;

        return scaled[5:0];
    endfunction
endmodule
