`timescale 1ns/1ps
module bowling_match_tb;
    logic clk=0, rst=1, game_ce=1;
    always #5 clk=~clk;
    logic [1:0] buttons=0;
    logic [2:0] stage, spin_mode;
    logic [4:0] angle;
    logic [5:0] power, score;
    logic [1:0] frame_no, ball_pose;
    logic second_ball, gutter;
    logic signed [9:0] lane_x;
    logic [8:0] depth;
    logic [9:0] standing;
    logic [19:0] pin_poses;
    logic [69:0] pin_slide_x, pin_slide_z;
    logic [9:0] pin_mirror;
    logic [2:0] gutter_drop;
    int seen_gutter, seen_chain, seen_strike, seen_pin_cue;
    logic cpu_mode, player_two;
    logic nunchuk_valid=1, c_down=0, z_down=0, z_armed;
    logic [7:0] joy_x=128;
    logic [1:0] cpu_level;
    logic [5:0] score_two;
    logic [3:0] shot_pins;
    logic swing_ready=1, swing_ok=1;
    logic [5:0] swing_power=40;
    logic [2:0] swing_spin=0;
    logic [1:0] swing_strength=0;
    logic rolling_audio;
    logic [1:0] result_cue;
    bowling_motion dut (.*);

    always @(posedge clk) begin
        if (rst) begin
            seen_gutter <= 0; seen_chain <= 0; seen_strike <= 0; seen_pin_cue <= 0;
        end else begin
            if (result_cue == 3) seen_gutter <= seen_gutter+1;
            if (result_cue == 1) seen_strike <= seen_strike+1;
            if (result_cue == 2) seen_pin_cue <= seen_pin_cue+1;
            if (stage == 4 && |(dut.chain_hits & ~dut.direct_hits)) seen_chain <= seen_chain+1;
        end
    end

    task automatic frames(input int n);
        repeat(n) @(negedge clk);
    endtask

    task automatic push(input int key);
        if (key==2) c_down=1; else buttons[key]=1;
        frames(8);
        if (key==2) c_down=0; else buttons[key]=0;
        frames(8);
    endtask

    task automatic lock_angle(input int target);
        joy_x=8'(128 + 4*(target-15));
        frames(2);
        if (int'(angle)!=target) $fatal(1,"joystick angle mismatch");
        push(2);
        if (stage!=3 || int'(angle)!=target) $fatal(1,"angle lock failed");
        joy_x=128;
    endtask

    task automatic wait_result;
        int elapsed;
        elapsed=0;
        while (stage == 4 && elapsed < 240) begin frames(1); elapsed++; end
        if (stage != 5) $fatal(1,"roll did not settle");
        // Let the registered result cue reach the audio/event observer.
        frames(1);
    endtask

    task automatic new_match;
        rst=1; frames(3); rst=0; frames(8);
        joy_x=128;
        push(2);
        if (stage!=0) $fatal(1,"could not start new match");
    endtask

    task automatic shoot(input int target, input int spin, input int power_frames);
        push(2);
        lock_angle(target);
        swing_spin=3'(spin);
        swing_strength=spin==0 ? 0 : 3;
        swing_power=power_frames>45 ? 6'd53 : 6'd41;
        frames(power_frames);
        z_down=1; frames(4);
        z_down=0; frames(2);
        if (stage!=4) $fatal(1,"failed to launch test shot");
    endtask

    initial begin
        frames(4); rst=0; frames(8);
        if (stage!=7 || standing!='1 || score!=0 || cpu_mode) $fatal(1,"reset state");
        push(1);
        if (!cpu_mode || cpu_level!=0) $fatal(1,"easy selection");
        push(1);
        if (cpu_level!=1) $fatal(1,"medium selection");
        push(1);
        if (cpu_level!=2) $fatal(1,"hard selection");
        push(1);
        if (cpu_mode) $fatal(1,"PvP selection");
        push(2);
        push(0);
        if (lane_x!=0) $fatal(1,"button moved the ball in position stage");
        nunchuk_valid=0;
        joy_x=64; frames(5);
        push(2);
        if (lane_x!=0 || stage!=0) $fatal(1,"disconnected controller can aim");
        nunchuk_valid=1;
        frames(5); joy_x=128; frames(2);
        if (lane_x>=0) $fatal(1,"position button did not move the ball");
        rst=1; frames(3); rst=0; frames(8);
        push(2);
        push(2);
        joy_x=200; frames(2);
        if (angle!=30) $fatal(1,"right aim saturation");
        joy_x=40; frames(2);
        if (angle!=0) $fatal(1,"left aim saturation");
        lock_angle(15);
        if (stage!=3) $fatal(1,"power stage missing");
        frames(30);
        z_down=1; frames(7);
        if (!z_armed || stage!=3) $fatal(1,"Z press must arm without launching");
        begin
            logic [5:0] locked_power;
            locked_power=power;
            frames(4);
            if (power!=locked_power) $fatal(1,"stable swing estimate changed unexpectedly");
        end
        z_down=0; frames(8);
        if (stage!=4 || power==0) $fatal(1,"power did not lock");
        wait_result();
        if (gutter || score==0 || score>10 || standing=='1) $fatal(1,"center hit missing");
        begin
            logic [9:0] old_rack;
            old_rack=standing;
            push(2);
            if (old_rack!=0 && (!second_ball || standing!=old_rack)) $fatal(1,"rack not preserved");
        end
        if (score_two!=0) $fatal(1,"P1 roll changed P2 score");

        // Drive completed-frame fixtures to isolate match progression from aim timing.
        rst=1; frames(3); rst=0; frames(8);
        push(1); push(1); push(2);
        force dut.stage=5; force dut.standing=0; force dut.score=9;
        #1; release dut.stage; release dut.standing; release dut.score;
        push(2);
        if (!player_two || cpu_level!=2 || frame_no!=1 || standing!='1) $fatal(1,"strong frame adaptation");
        frames(38);
        if (stage!=4 || power<49) $fatal(1,"CPU did not launch on its own");
        frames(180);
        if (score_two==0 || score!=9) $fatal(1,"CPU score was not isolated");
        if (player_two || frame_no!=2 || stage!=0) $fatal(1,"CPU turn did not finish automatically");
        force dut.stage=5; force dut.second_ball=1; force dut.score=11;
        #1; release dut.stage; release dut.second_ball; release dut.score;
        push(2);
        if (!player_two || cpu_level!=1) $fatal(1,"weak frame adaptation");
        // A bad shot from the edge must visibly enter and stop in the foreground.
        new_match();
        joy_x=200; frames(40); joy_x=128;
        shoot(30,0,50);
        while (!gutter && stage==4) frames(1);
        if (!gutter || depth>=80 || rolling_audio) $fatal(1,"early gutter entry/audio");
        frames(4);
        if (gutter_drop!=4 || lane_x<89) $fatal(1,"gutter projection did not settle");
        wait_result();
        if (depth>=140 || score!=0 || seen_gutter!=1 || standing!='1)
            $fatal(1,"gutter must finish early without hitting any pins");

        // A straight ball with no pins in its path stays on the lane and misses.
        new_match();
        joy_x=200; frames(40); joy_x=128;
        shoot(15,0,34);
        wait_result();
        if (gutter || depth<360 || score!=0 || seen_gutter!=0)
            $fatal(1,"clean miss was confused with a gutter");

        // A hard pocket shot must move a pin and hit a neighbor outside the ball's path.
        new_match();
        joy_x=200; frames(4); joy_x=128;
        shoot(15,0,46);
        wait_result();
        if (gutter || seen_chain==0 || pin_slide_x==0 || pin_slide_z==0 ||
            score==0 || score!=shot_pins || seen_strike+seen_pin_cue!=1)
            $fatal(1,"pocket shot did not produce a scored directional chain");
        // The same preset used in the demo should stay to the left early and hook late.
        new_match();
        joy_x=40; frames(19); joy_x=128;
        shoot(15,4,34);
        while (stage==4 && depth<100) frames(1);
        if (gutter || lane_x>-31) $fatal(1,"side spin bent too early");
        while (stage==4 && depth<330) frames(1);
        if (gutter || lane_x < -19) $fatal(1,"side spin did not hook downlane");
        wait_result();
        if (score<7) $fatal(1,"late hook did not reach the pocket");
        $display("PASS controls, early gutter, miss, side spin, moving pin chains, and CPU adaptation");
        $finish;
    end
endmodule


