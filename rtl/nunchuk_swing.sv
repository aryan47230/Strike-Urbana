// AI-assisted Strike-Urbana. Raw ADC-count features, evaluated at the 60 Hz game tick.
// Calibration learns gravity and the first sustained forward surge (hold C, push
// forward from rest, release C). Short signed integration rejects a backswing's
// positive braking pulse; this is an effort/gesture estimate rather than tracking.
module nunchuk_swing #(
    parameter integer FORWARD_THRESHOLD = 24,
    parameter integer VELOCITY_THRESHOLD = 120,
    parameter integer RELEASE_FRAMES = 15
) (
    input logic clk, rst, game_ce, enable, valid, sample_tick, z_down, c_down,
    input logic [9:0] accel_x, accel_y, accel_z,
    output logic ready, shot_ok,
    output logic [5:0] power,
    output logic [2:0] spin_mode,
    output logic [1:0] spin_strength,
    output logic [2:0] phase,
    output logic [1:0] forward_axis,
    output logic forward_negative,
    output logic signed [10:0] forward_accel,
    output logic signed [15:0] forward_velocity
);
    logic fresh, lost;
    logic [2:0] stale;
    logic gravity_ready, direction_ready, learning, learned_candidate;
    logic [4:0] calibration;
    logic [13:0] sum [0:2];
    logic [9:0] previous [0:2], baseline [0:2], raw [0:2];
    logic signed [10:0] filtered [0:2], delta [0:2], next_filter [0:2];
    logic [10:0] absolute [0:2];
    logic stable_sample, held;
    logic [7:0] hold_age;
    logic [3:0] release_age;
    logic [1:0] forward_count, learning_count, candidate_axis;
    logic candidate_negative;
    logic forward_confirmed, velocity_overflow;
    logic [10:0] peak_forward;
    logic [15:0] forward_effort;
    logic signed [13:0] lateral_history [0:3];
    logic signed [13:0] lateral_sum, next_lateral_sum;
    logic signed [10:0] lateral_value, lateral_average;
    logic [10:0] lateral_size;
    logic signed [16:0] velocity_sum;
    logic signed [15:0] next_velocity;
    logic [15:0] mapped_power;
    logic [1:0] dominant_axis;
    wire usable = valid && !lost && stale < 3;

    function automatic logic [10:0] abs_value(input logic signed [10:0] value);
        return value < 0 ? 11'(-value) : 11'(value);
    endfunction

    assign ready = gravity_ready && direction_ready && usable;
    assign shot_ok = ready && held && hold_age < 180 && forward_confirmed && !velocity_overflow &&
                     release_age < RELEASE_FRAMES && forward_velocity >= 16'sd64;

    always_comb begin
        raw[0]=accel_x; raw[1]=accel_y; raw[2]=accel_z;
        stable_sample=1;
        for (int i=0; i<3; i++) begin
            delta[i]=$signed({1'b0,raw[i]})-$signed({1'b0,baseline[i]});
            next_filter[i]=11'((12'(filtered[i])+12'(delta[i])) >>> 1);
            absolute[i]=abs_value(next_filter[i]);
            if (abs_value($signed({1'b0,raw[i]})-$signed({1'b0,previous[i]})) > 12)
                stable_sample=0;
        end
        dominant_axis=0;
        if (absolute[1] > absolute[dominant_axis]) dominant_axis=1;
        if (absolute[2] > absolute[dominant_axis]) dominant_axis=2;
        forward_accel=forward_negative ? -next_filter[forward_axis] : next_filter[forward_axis];
        lateral_value=forward_axis==0 ? next_filter[1] : next_filter[0];
        velocity_sum=17'(forward_velocity)+17'(forward_accel);
        next_velocity=velocity_sum > 8192 ? 16'sd8192 :
                      velocity_sum < -8192 ? -16'sd8192 : 16'(velocity_sum);
        // Four-frame trailing average (about 67 ms); include the newest sample
        // only while the forward phase is in progress.
        next_lateral_sum=lateral_sum-lateral_history[3]+14'(lateral_value);
        lateral_average=11'(lateral_sum >>> 2);
        lateral_size=abs_value(lateral_average);
        // Peak + accumulated forward acceleration, both taken after qualification.
        mapped_power=16'd8+({5'b0,peak_forward} >> 3)+(forward_effort >> 7);
        power=!shot_ok ? 0 : mapped_power > 60 ? 6'd60 : 6'(mapped_power);
        spin_mode=0; spin_strength=0;
        if (shot_ok && lateral_size>=18) begin
            spin_mode=lateral_average<0 ? 3'd3 : 3'd4;
            spin_strength=lateral_size>=80 ? 2'd3 : lateral_size>=40 ? 2'd2 : 2'd1;
        end
        if (!gravity_ready) phase=0;
        else if (!direction_ready) phase=learning && learned_candidate ? 3'd7 : 3'd1;
        else if (!held) phase=2;
        else if (shot_ok) phase=5;
        else if (forward_confirmed && release_age>=RELEASE_FRAMES) phase=6;
        else if (forward_velocity < -16'sd64) phase=3;
        else phase=4;
    end

    always_ff @(posedge clk) begin
        if (rst || !valid) begin fresh<=0; lost<=1; end
        else if (sample_tick) begin fresh<=1; lost<=0; end
        else if (game_ce) fresh<=0;
    end

    always_ff @(posedge clk) begin
        if (rst || !usable) begin
            gravity_ready<=0; direction_ready<=0; calibration<=0;
            learning<=0; learned_candidate<=0; learning_count<=0;
            forward_axis<=1; forward_negative<=0;
            candidate_axis<=1; candidate_negative<=0;
            held<=0; hold_age<=0; forward_count<=0; forward_confirmed<=0;
            release_age<=15; forward_velocity<=0; velocity_overflow<=0;
            peak_forward<=0; forward_effort<=0; lateral_sum<=0;
            for (int i=0;i<4;i++) lateral_history[i]<=0;
            for (int i=0;i<3;i++) begin
                previous[i]<=raw[i]; baseline[i]<=raw[i];
                filtered[i]<=0; sum[i]<=0;
            end
        end else if (!enable) begin
            // Learn direction once per connection; recalibrate resting gravity per shot.
            gravity_ready<=0; calibration<=0; learning<=0;
            learned_candidate<=0; learning_count<=0;
            held<=0; hold_age<=0; forward_count<=0; forward_confirmed<=0;
            release_age<=15; forward_velocity<=0; velocity_overflow<=0;
            peak_forward<=0; forward_effort<=0; lateral_sum<=0;
            for (int i=0;i<4;i++) lateral_history[i]<=0;
            for (int i=0;i<3;i++) begin
                previous[i]<=raw[i]; baseline[i]<=raw[i];
                filtered[i]<=0; sum[i]<=0;
            end
        end else if (game_ce && fresh) begin
            for (int i=0;i<3;i++) previous[i]<=raw[i];
            if (!gravity_ready) begin
                if (z_down || c_down || !stable_sample) begin
                    calibration<=0;
                    for (int i=0;i<3;i++) sum[i]<=0;
                end else begin
                    for (int i=0;i<3;i++) begin
                        sum[i]<=sum[i]+{4'b0,raw[i]};
                        if (calibration==15)
                            baseline[i]<=10'((sum[i]+{4'b0,raw[i]}) >> 4);
                    end
                    if (calibration==15) gravity_ready<=1;
                    else calibration<=calibration+1'b1;
                end
            end else if (!direction_ready || (c_down && !z_down)) begin
                held<=0; forward_confirmed<=0; forward_velocity<=0;
                if (c_down && !z_down) begin
                    direction_ready<=0;
                    if (!learning) begin
                        learning<=1; learned_candidate<=0; learning_count<=0;
                        for (int i=0;i<3;i++) filtered[i]<=0;
                    end else begin
                        for (int i=0;i<3;i++) filtered[i]<=next_filter[i];
                        if (!learned_candidate) begin
                            if (absolute[dominant_axis]>=FORWARD_THRESHOLD) begin
                                if (learning_count!=0 && candidate_axis==dominant_axis &&
                                    candidate_negative==next_filter[dominant_axis][10]) begin
                                    learned_candidate<=1;
                                    forward_axis<=dominant_axis;
                                    forward_negative<=next_filter[dominant_axis][10];
                                end else begin
                                    learning_count<=1;
                                    candidate_axis<=dominant_axis;
                                    candidate_negative<=next_filter[dominant_axis][10];
                                end
                            end else learning_count<=0;
                        end
                    end
                end else if (learning) begin
                    learning<=0;
                    if (learned_candidate && !z_down) direction_ready<=1;
                    for (int i=0;i<3;i++) filtered[i]<=0;
                end
            end else if (!z_down) begin
                held<=0; hold_age<=0; forward_count<=0; forward_confirmed<=0;
                release_age<=15; forward_velocity<=0; velocity_overflow<=0;
                peak_forward<=0; forward_effort<=0; lateral_sum<=0;
                for (int i=0;i<4;i++) lateral_history[i]<=0;
                if (stable_sample && !held) begin
                    for (int i=0;i<3;i++)
                        baseline[i]<=10'($signed({1'b0,baseline[i]})+(delta[i] >>> 3));
                end
                for (int i=0;i<3;i++) filtered[i]<=0;
            end else if (!held) begin
                held<=1; hold_age<=0; forward_count<=0; forward_confirmed<=0;
                release_age<=15; forward_velocity<=0; velocity_overflow<=0;
                peak_forward<=0; forward_effort<=0; lateral_sum<=0;
                for (int i=0;i<4;i++) lateral_history[i]<=0;
                for (int i=0;i<3;i++) filtered[i]<=0;
            end else begin
                if (hold_age!=255) hold_age<=hold_age+1'b1;
                for (int i=0;i<3;i++) filtered[i]<=next_filter[i];
                forward_velocity<=next_velocity;
                if (velocity_sum>8192 || velocity_sum < -8192) velocity_overflow<=1;
                if (forward_accel>=FORWARD_THRESHOLD) begin
                    if (forward_count!=3) forward_count<=forward_count+1'b1;
                end else forward_count<=0;
                if (!forward_confirmed) begin
                    if (forward_count>=2 && forward_accel>=FORWARD_THRESHOLD &&
                        next_velocity>=VELOCITY_THRESHOLD) begin
                        forward_confirmed<=1; release_age<=0;
                        peak_forward<=11'(forward_accel);
                        forward_effort<={5'b0,forward_accel};
                        // Seed the history with the qualifying lateral sample.
                        lateral_sum<=14'(lateral_value) <<< 2;
                        for (int i=0;i<4;i++) lateral_history[i]<=14'(lateral_value);
                    end
                end else begin
                    lateral_sum<=next_lateral_sum;
                    lateral_history[0]<=14'(lateral_value);
                    for (int i=1;i<4;i++) lateral_history[i]<=lateral_history[i-1];
                    if (forward_accel>=FORWARD_THRESHOLD && next_velocity>=64) begin
                        release_age<=0;
                        if (11'(forward_accel)>peak_forward) peak_forward<=11'(forward_accel);
                        if (forward_effort<16'd30000)
                            forward_effort<=forward_effort+{5'b0,forward_accel};
                    end else if (release_age!=15) release_age<=release_age+1'b1;
                    // A reverse stroke must qualify again and starts a new power history.
                    if (next_velocity < -16'sd64) begin
                        forward_confirmed<=0; forward_count<=0; release_age<=15;
                        peak_forward<=0; forward_effort<=0; lateral_sum<=0;
                        for (int i=0;i<4;i++) lateral_history[i]<=0;
                    end
                end
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst || !enable || !valid) stale<=0;
        else if (game_ce) begin
            if (fresh) stale<=0;
            else if (stale!=7) stale<=stale+1'b1;
        end
    end
endmodule
