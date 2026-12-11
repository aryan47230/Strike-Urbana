// AI-assisted Strike-Urbana RTL. Cite per course policy.
module bowling_motion (
    input logic clk, rst, game_ce,
    input logic [1:0] buttons,
    input logic nunchuk_valid, c_down, z_down,
    output logic z_armed,
    input logic [7:0] joy_x,
    input logic swing_ready, swing_ok,
    input logic [5:0] swing_power,
    input logic [2:0] swing_spin,
    input logic [1:0] swing_strength,
    output logic [2:0] stage, spin_mode,
    output logic [4:0] angle,
    output logic [5:0] power, score,
    output logic [1:0] frame_no,
    output logic second_ball, gutter,
    output logic signed [9:0] lane_x,
    output logic [8:0] depth,
    output logic [1:0] ball_pose,
    output logic [9:0] standing,
    output logic [19:0] pin_poses,
    output logic [69:0] pin_slide_x, pin_slide_z,
    output logic [9:0] pin_mirror,
    output logic [2:0] gutter_drop,
    output logic cpu_mode, player_two,
    output logic [1:0] cpu_level,
    output logic [5:0] score_two,
    output logic [3:0] shot_pins,
    output logic rolling_audio,
    output logic [1:0] result_cue
);
    localparam POSITION=0, ANGLE=1, SPIN=2, POWER=3, ROLL=4, RESULT=5, FINISHED=6, MENU=7;
    (* ASYNC_REG="TRUE" *) logic [1:0] meta, sync;
    logic [1:0] previous, stable, held;
    wire [1:0] pressed = stable & ~held;
    logic c_previous, z_previous, valid_previous, controller_lost;
    // A short I2C recovery can start and finish between two game ticks.
    always_ff @(posedge clk) begin
        if (rst || !nunchuk_valid) controller_lost <= 1;
        else if (game_ce) controller_lost <= 0;
    end
    wire c_pressed = nunchuk_valid && valid_previous && !controller_lost && c_down && !c_previous;
    wire z_pressed = nunchuk_valid && valid_previous && !controller_lost && z_down && !z_previous;
    wire z_released = nunchuk_valid && valid_previous && !controller_lost && !z_down && z_previous;
    logic [1:0] spin_strength;
    wire [8:0] swing_speed = 9'd56 + ({3'b0,swing_power} << 1);
    logic [5:0] flight_age;
    logic [4:0] settle, gutter_age;
    // Pin displacement and velocity are quarter lane units, updated on game_ce.
    logic [3:0] fall_age [0:9];
    logic signed [6:0] pin_dx [0:9], pin_dz [0:9];
    logic signed [5:0] pin_vx [0:9], pin_vz [0:9];
    logic signed [5:0] impact_x [0:9], impact_z [0:9];
    logic signed [15:0] x_fp, vx, next_x, next_vx;
    logic [12:0] z_fp, next_z;
    logic [8:0] vz, next_vz;
    logic signed [15:0] heading, hook, sweep_min_x, sweep_max_x, deflection;
    logic signed [15:0] gutter_center;
    wire [8:0] launch_speed = 9'd56 + ({3'b0,power} << 1);
    wire signed [15:0] launch_lateral = (heading * $signed({1'b0,launch_speed})) >>> 5;
    wire signed [15:0] swing_lateral = (heading * $signed({1'b0,swing_speed})) >>> 5;
    localparam signed [15:0] LANE_EDGE = 16'sd1248; // 78 lane units in Q4.
    localparam signed [15:0] GUTTER_CENTER = 16'sd1472; // 92 lane units in Q4.
    logic [9:0] direct_hits, chain_hits, new_hits;
    logic [3:0] pinfall;
    logic finish_roll, next_gutter;
    logic [5:0] turn_timer;
    logic [7:0] random_state;
    logic [5:0] human_frame_start;
    wire cpu_turn = cpu_mode && player_two;
    wire frame_done = second_ball || standing == 0;
    wire [5:0] human_frame_pins = score - human_frame_start;
    logic signed [15:0] cpu_start;
    logic [5:0] cpu_power;
    // Center window absorbs idle stick noise. Full aim range needs only 60 counts.
    wire signed [8:0] stick = $signed({1'b0,joy_x}) - 9'sd128;
    wire stick_active = nunchuk_valid && (stick < -9'sd12 || stick > 9'sd12);
    wire [4:0] joystick_angle = stick < -9'sd60 ? 5'd0 : stick > 9'sd60 ? 5'd30 :
        5'(9'sd15 + (stick >>> 2));

    // Each pin row is ten depth units farther down the lane. Bit zero is the head pin.
    function automatic integer pin_x(input integer i);
        case (i)
            0,4: return 0;
            1: return -9;
            2: return 9;
            3: return -18;
            5: return 18;
            6: return -27;
            7: return -9;
            8: return 9;
            default: return 27;
        endcase
    endfunction

    bowling_cpu opponent (
        .standing(standing), .difficulty(cpu_level), .random_state(random_state),
        .release_fp(cpu_start), .power(cpu_power)
    );
    function automatic integer pin_z(input integer i);
        if (i == 0) return 332;
        if (i < 3) return 342;
        if (i < 6) return 352;
        return 362;
    endfunction

    assign lane_x = 10'(x_fp >>> 4);
    assign depth = z_fp[12:4];
    assign heading = $signed({11'b0,angle}) - 16'sd15;
    assign ball_pose = flight_age[3:2];
    assign gutter_drop = gutter_age >= 4 ? 3'd4 : gutter_age[2:0];
    assign rolling_audio = stage == ROLL && !gutter && shot_pins == 0 && settle == 0;
    function automatic logic signed [5:0] damp(input logic signed [5:0] velocity);
        if (velocity > 0) return velocity - 6'sd1;
        if (velocity < 0) return velocity + 6'sd1;
        return 0;
    endfunction

    always_comb begin
        // The front is slick; stronger back-end friction progressively bends side spin.
        hook = 0;
        if (spin_mode == 3 || spin_mode == 4) begin
            if (depth >= 218) hook = spin_mode == 3 ? -$signed({14'b0,spin_strength}) : $signed({14'b0,spin_strength});
            else if (flight_age[2:0] == 0) hook = spin_mode == 3 ? -16'sd1 : 16'sd1;
        end
        next_vx = vx + hook;
        if (next_vx > 16'sd104) next_vx = 16'sd104;
        if (next_vx < -16'sd104) next_vx = -16'sd104;
        next_x = x_fp + next_vx;
        next_vz = vz;
        if (vz > 9'd40 &&
            ((spin_mode == 2 && flight_age[0] == 0) ||
             (spin_mode != 1 && depth >= 218 && flight_age[1:0] == 0) ||
             (spin_mode != 1 && &flight_age[2:0])))
            next_vz = vz - 1'b1;
        next_gutter = gutter || next_x <= -LANE_EDGE || next_x >= LANE_EDGE;
        gutter_center = (gutter ? x_fp < 0 : next_x < 0) ? -GUTTER_CENTER : GUTTER_CENTER;
        if (next_gutter) begin
            if (next_x < gutter_center-16'sd56) next_x = next_x + 16'sd56;
            else if (next_x > gutter_center+16'sd56) next_x = next_x - 16'sd56;
            else next_x = gutter_center;
            next_vx = 0;
            if (gutter && vz > 9'd24) next_vz = vz - (vz >> 3);
        end
        next_z = z_fp + {4'b0,next_vz};
        sweep_min_x = next_x < x_fp ? next_x : x_fp;
        sweep_max_x = next_x > x_fp ? next_x : x_fp;
        // Coast briefly in the trough, then hide the ball at its actual exit depth.
        finish_roll = next_z >= 13'd5968 || (gutter && gutter_age == 18);

        direct_hits = '0;
        chain_hits = '0;
        new_hits = '0;
        deflection = 0;
        pinfall = 0;
        for (int i=9; i>=0; i--) begin
            direct_hits[i] = settle == 0 && !next_gutter && standing[i] &&
                next_z >= 13'((pin_z(i)-5)*16) && z_fp <= 13'((pin_z(i)+5)*16) &&
                sweep_max_x >= 16'((pin_x(i)-12)*16) && sweep_min_x <= 16'((pin_x(i)+12)*16);

            impact_x[i] = 0;
            impact_z[i] = 0;
            for (int j=0; j<10; j++) begin
                // Only geometrically adjacent pairs can collide. Test the moving pin's
                // actual center against the target and require motion toward the target.
                if (i != j && pin_z(i)-pin_z(j) >= -10 && pin_z(i)-pin_z(j) <= 10 &&
                    pin_x(i)-pin_x(j) >= -18 && pin_x(i)-pin_x(j) <= 18) begin
                    if (standing[i] && !standing[j] && fall_age[j] < 12 &&
                        (pin_vx[j] >= 6'sd6 || pin_vx[j] <= -6'sd6 ||
                         pin_vz[j] >= 6'sd6 || pin_vz[j] <= -6'sd6) &&
                        pin_dx[j] >= 8'((pin_x(i)-pin_x(j))*4-16) &&
                        pin_dx[j] <= 8'((pin_x(i)-pin_x(j))*4+16) &&
                        pin_dz[j] >= 8'((pin_z(i)-pin_z(j))*4-16) &&
                        pin_dz[j] <= 8'((pin_z(i)-pin_z(j))*4+16) &&
                        (pin_x(i) == pin_x(j) || (pin_x(i) > pin_x(j) ? pin_vx[j] > 0 : pin_vx[j] < 0)) &&
                        (pin_z(i) == pin_z(j) || (pin_z(i) > pin_z(j) ? pin_vz[j] > 0 : pin_vz[j] < 0))) begin
                        chain_hits[i] = 1;
                        impact_x[i] = damp(pin_vx[j]);
                        impact_z[i] = damp(pin_vz[j]);
                    end
                end
            end
            if (direct_hits[i]) begin
                impact_z[i] = 6'sd3 + $signed({2'b00,next_vz[7:4]});
                if (next_x < 16'((pin_x(i)-2)*16)) begin
                    deflection = -16'sd9;
                    impact_x[i] = impact_z[i];
                end else if (next_x > 16'((pin_x(i)+2)*16)) begin
                    deflection = 16'sd9;
                    impact_x[i] = -impact_z[i];
                end else begin
                    deflection = 0;
                    // A square hit sends the pin forward; slight handedness makes the
                    // fall pose predictable when there is no lateral momentum.
                    impact_x[i] = next_vx < 0 ? -6'sd2 : 6'sd2;
                end
            end
            new_hits[i] = direct_hits[i] || chain_hits[i];
            pinfall = pinfall + {3'b0,new_hits[i]};
            pin_poses[2*i +: 2] = standing[i] ? 2'd0 :
                fall_age[i] < 3 ? 2'd1 : fall_age[i] < 7 ? 2'd2 : 2'd3;
            pin_slide_x[7*i +: 7] = pin_dx[i];
            pin_slide_z[7*i +: 7] = pin_dz[i];
        end
    end

    // Keep the on-deck coordinates on screen even after a hard hit.
    function automatic logic signed [6:0] slide(
        input logic signed [6:0] position,
        input logic signed [5:0] velocity
    );
        logic signed [7:0] moved;
        moved = position + velocity;
        if (moved > 8'sd60) return 7'sd60;
        if (moved < -8'sd60) return -7'sd60;
        return 7'(moved);
    endfunction

    always_ff @(posedge clk) begin
        result_cue <= 0;
        if (!rst && game_ce && stage == ROLL) begin
            if (!gutter && next_gutter && shot_pins == 0 && settle == 0) result_cue <= 3;
            else if (settle == 20 && (shot_pins != 0 || pinfall != 0)) begin
                if (!second_ball && shot_pins + pinfall == 10) result_cue <= 1;
                else result_cue <= 2;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin meta <= 0; sync <= 0; end
        else begin meta <= buttons; sync <= meta; end
    end
    always_ff @(posedge clk) begin
        if (rst || (game_ce && stage == FINISHED && c_pressed)) begin
            previous <= 0; stable <= 0; held <= '1;
            c_previous <= 0; z_previous <= 0; valid_previous <= 0; z_armed <= 0;
            stage <= MENU; spin_mode <= 0; angle <= 15; power <= 0;
            spin_strength <= 0; frame_no <= 1; second_ball <= 0;
            score <= 0; x_fp <= 0; vx <= 0; z_fp <= 0; vz <= 0;
            standing <= '1; gutter <= 0; flight_age <= 0; settle <= 0; shot_pins <= 0;
            cpu_mode <= 0; player_two <= 0; cpu_level <= 1; score_two <= 0;
            human_frame_start <= 0; turn_timer <= 0; random_state <= 8'hA9;
            gutter_age <= 0;
            pin_mirror <= 0;
            for (int i=0; i<10; i++) begin
                fall_age[i] <= 0;
                pin_dx[i] <= 0; pin_dz[i] <= 0;
                pin_vx[i] <= 0; pin_vz[i] <= 0;
            end
        end else if (game_ce) begin
            previous <= sync;
            stable <= (stable & (previous ^ sync)) | (previous & sync);
            held <= stable;
            c_previous <= c_down;
            z_previous <= z_down;
            valid_previous <= nunchuk_valid;
            if (!nunchuk_valid || controller_lost) z_armed <= 0;
            random_state <= {random_state[6:0],random_state[7]^random_state[5]^random_state[4]^random_state[3]};
            if (stage == ROLL) begin
                for (int i=0; i<10; i++) begin
                    if (new_hits[i]) begin
                        fall_age[i] <= 0;
                        pin_vx[i] <= impact_x[i]; pin_vz[i] <= impact_z[i];
                        pin_mirror[i] <= impact_x[i] < 0;
                    end else if (!standing[i] && fall_age[i] < 12) begin
                        fall_age[i] <= fall_age[i]+1'b1;
                        pin_dx[i] <= slide(pin_dx[i],pin_vx[i]);
                        pin_dz[i] <= slide(pin_dz[i],pin_vz[i]);
                        if (fall_age[i][0]) begin
                            pin_vx[i] <= damp(pin_vx[i]);
                            pin_vz[i] <= damp(pin_vz[i]);
                        end
                    end
                end
            end

            case (stage)
                MENU: begin
                    if (c_pressed) stage <= POSITION;
                    else if (pressed[0] && !pressed[1]) begin
                        if (cpu_mode && cpu_level != 0) cpu_level <= cpu_level-1'b1;
                        else if (cpu_mode) cpu_mode <= 0;
                        else begin cpu_mode <= 1; cpu_level <= 2; end
                    end else if (pressed[1] && !pressed[0]) begin
                        if (!cpu_mode) begin cpu_mode <= 1; cpu_level <= 0; end
                        else if (cpu_level != 2) cpu_level <= cpu_level+1'b1;
                        else cpu_mode <= 0;
                    end
                end
                POSITION: begin
                    if (cpu_turn) begin
                        if (turn_timer == 0) begin x_fp <= cpu_start; power <= cpu_power; end
                        if (turn_timer == 30) begin
                            stage <= ROLL; vx <= 0; vz <= launch_speed;
                            flight_age <= 0; turn_timer <= 0;
                        end else turn_timer <= turn_timer+1'b1;
                    end else if (c_pressed && nunchuk_valid) begin
                        stage <= ANGLE;
                        angle <= 15;
                    end else if (stick_active && stick < 0 && x_fp > -16'sd960)
                        x_fp <= x_fp-16'sd32;
                    else if (stick_active && stick > 0 && x_fp < 16'sd960)
                        x_fp <= x_fp+16'sd32;
                end
                ANGLE: begin
                    if (nunchuk_valid) begin
                        angle <= stick_active ? joystick_angle : 5'd15;
                        if (c_pressed) begin stage <= POWER; power <= 0; spin_mode <= 0; end
                    end
                end
                SPIN: stage <= POWER;
                POWER: begin
                    power <= swing_power;
                    spin_mode <= swing_spin;
                    if (z_armed && z_released) begin
                        z_armed <= 0;
                        if (swing_ok) begin
                            power <= swing_power;
                            spin_mode <= swing_spin;
                            spin_strength <= swing_strength;
                            stage <= ROLL; vx <= swing_lateral; vz <= swing_speed;
                            flight_age <= 0;
                        end
                    end else if (z_pressed && swing_ready) z_armed <= 1;
                    else if (!swing_ready) z_armed <= 0;
                end
                ROLL: begin
                    standing <= standing & ~new_hits;
                    shot_pins <= shot_pins + pinfall;
                    if (player_two) score_two <= score_two + {2'b0,pinfall};
                    else score <= score + {2'b0,pinfall};
                    if (settle != 0) begin
                        if (settle == (gutter && shot_pins == 0 ? 5'd1 : 5'd20)) begin
                            stage <= RESULT; turn_timer <= 0;
                        end
                        else settle <= settle+1'b1;
                    end else begin
                        if (finish_roll) settle <= 1;
                        x_fp <= next_x; z_fp <= next_z; vx <= next_vx + deflection;
                        vz <= direct_hits != 0 && next_vz > 9'd42 ? next_vz - (next_vz >> 3) : next_vz;
                        gutter <= next_gutter;
                        if (next_gutter) gutter_age <= gutter_age+1'b1;
                        flight_age <= flight_age+1'b1;
                    end
                end
                RESULT: begin
                    if (cpu_turn && turn_timer != 40) turn_timer <= turn_timer+1'b1;
                    if ((cpu_turn && turn_timer == 40) || (!cpu_turn && c_pressed)) begin
                        if (player_two && frame_no == 3 && frame_done) stage <= FINISHED;
                        else begin
                            if (frame_done) begin
                                player_two <= !player_two;
                                if (player_two) frame_no <= frame_no+1'b1;
                                if (!player_two && cpu_mode) begin
                                    human_frame_start <= score;
                                    if (human_frame_pins >= 8 && cpu_level < 2) cpu_level <= cpu_level+1'b1;
                                    else if (human_frame_pins <= 3 && cpu_level > 0) cpu_level <= cpu_level-1'b1;
                                end
                                second_ball <= 0; standing <= '1;
                                pin_mirror <= 0;
                                for (int i=0; i<10; i++) begin
                                    fall_age[i] <= 0;
                                    pin_dx[i] <= 0; pin_dz[i] <= 0;
                                    pin_vx[i] <= 0; pin_vz[i] <= 0;
                                end
                            end else second_ball <= 1;
                            stage <= POSITION; spin_mode <= 0; angle <= 15; power <= 0;
                            x_fp <= 0; z_fp <= 0; flight_age <= 0; gutter <= 0; gutter_age <= 0; settle <= 0; turn_timer <= 0;
                            shot_pins <= 0;
                        end
                    end
                end
                default: stage <= FINISHED;
            endcase
        end
    end
endmodule

// A straight shot hits any standing pin within the same lateral interval used by the
// game. Count candidates by column, then add tier-dependent aim error and power.
module bowling_cpu (
    input logic [9:0] standing,
    input logic [1:0] difficulty,
    input logic [7:0] random_state,
    output logic signed [15:0] release_fp,
    output logic [5:0] power
);
    logic [9:0] hits [0:6];
    logic [3:0] hit_count, best_count;
    logic signed [7:0] target, miss, release_x;
    always_comb begin
        // Candidate order prefers the center when two paths cover equally many pins.
        hits[0] = 10'b0110010111; // x =   0: pins 1, 2, 3, 5, 8, 9
        hits[1] = 10'b0010011011; // x =  -9: pins 1, 2, 4, 5, 8
        hits[2] = 10'b0100110101; // x =   9: pins 1, 3, 5, 6, 9
        hits[3] = 10'b0011001010; // x = -18: pins 2, 4, 7, 8
        hits[4] = 10'b1100100100; // x =  18: pins 3, 6, 9, 10
        hits[5] = 10'b0001001000; // x = -27: pins 4, 7
        hits[6] = 10'b1000100000; // x =  27: pins 6, 10
        best_count = 0;
        target = 0;
        for (int candidate=0; candidate<7; candidate++) begin
            hit_count = 0;
            for (int i=0; i<10; i++)
                hit_count = hit_count + {3'b0,(standing[i] & hits[candidate][i])};
            if (hit_count > best_count) begin
                best_count = hit_count;
                case (candidate)
                    1: target = -8'sd9;
                    2: target = 8'sd9;
                    3: target = -8'sd18;
                    4: target = 8'sd18;
                    5: target = -8'sd27;
                    6: target = 8'sd27;
                    default: target = 0;
                endcase
            end
        end
        case (difficulty)
            0: begin
                miss = $signed({3'b0,random_state[4:0]}) - 8'sd16;
                // The weakest CPU makes obvious placement mistakes on some shots.
                if (random_state[5]) miss = random_state[6] ? 8'sd28 : -8'sd28;
                power = 6'd12 + {3'b0,random_state[7:5]};
            end
            1: begin
                miss = $signed({4'b0,random_state[3:0]}) - 8'sd8;
                power = 6'd25 + {3'b0,random_state[7:5]};
            end
            default: begin
                miss = 0;
                power = 6'd49 + {3'b0,random_state[7:5]};
            end
        endcase
        release_x = target + miss;
        release_fp = $signed({{4{release_x[7]}},release_x,4'b0});
    end
endmodule



