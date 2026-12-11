`timescale 1ns/1ps
module bowling_arcade_tb;
    logic clk=0, rst=1, game_ce=1;
    always #5 clk=~clk;
    logic [2:0] buttons=0, stage, spin_mode;
    logic [4:0] angle;
    logic [5:0] power, score;
    logic [1:0] frame_no, ball_pose;
    logic second_ball, gutter;
    logic signed [9:0] lane_x;
    logic [8:0] depth;
    logic [9:0] standing;
    logic [19:0] pin_poses;
    bowling_motion dut (.*);

    task automatic frames(input int n);
        repeat(n) @(negedge clk);
    endtask

    task automatic push(input int key);
        buttons[key]=1;
        frames(8);
        buttons[key]=0;
        frames(8);
    endtask

    // With the synchronizer and debounce pipeline, a press is consumed four frames later.
    task automatic lock_angle(input int target);
        int guard;
        guard=0;
        while (stage == 1 && !(int'(angle) == target-4 && dut.angle_up)) begin
            frames(1);
            if (++guard>100) $fatal(1,"angle sweep did not reach target");
        end
        push(2);
        if (stage != 2) $fatal(1,"angle lock failed");
    endtask

    task automatic wait_result;
        int elapsed;
        elapsed=0;
        while (stage == 4 && elapsed < 240) begin frames(1); elapsed++; end
        if (stage != 5) $fatal(1,"roll did not settle");
    endtask

    initial begin
        frames(4); rst=0; frames(8);
        if (stage!=0 || standing!='1 || score!=0) $fatal(1,"reset state");
        push(0);
        if (lane_x>=0) $fatal(1,"position button did not move the ball");
        rst=1; frames(3); rst=0; frames(8);
        push(2);
        lock_angle(15);
        for (int i=1;i<=5;i++) begin
            push(1);
            if (spin_mode!=i%5) $fatal(1,"spin selection/wrap failed");
        end
        push(2);
        if (stage!=3) $fatal(1,"power stage missing");
        frames(30);
        push(2);
        if (stage!=4 || power==0) $fatal(1,"power did not lock");
        wait_result();
        if (gutter || score==0 || score>10 || standing=='1) $fatal(1,"center hit missing");
        begin
            logic [9:0] old_rack;
            old_rack=standing;
            push(2);
            if (old_rack!=0 && (!second_ball || standing!=old_rack)) $fatal(1,"rack not preserved");
        end
        $display("PASS arcade shot setup, center hit, scoring and rack progression");
        $finish;
    end
endmodule
