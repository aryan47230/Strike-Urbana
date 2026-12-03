`timescale 1ns / 1ps
module bowling_motion_tb;
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, game_ce = 0;
    logic [2:0] buttons = '0;
    logic [4:0] switches = 5'b10001;
    logic signed [9:0] lane_x;
    logic [8:0] depth;
    logic rolling;
    logic [4:0] shot_settings;

    bowling_motion dut (.*);

    task automatic frame;
        repeat (4) @(negedge clk);
        game_ce = 1;
        @(negedge clk);
        game_ce = 0;
    endtask

    task automatic launch(input logic [4:0] settings);
        switches = settings;
        buttons[2] = 1;
        repeat (4) frame();
        if (!rolling || shot_settings != settings) $fatal(1, "launch/payload mismatch");
    endtask

    initial begin
        frame();
        rst = 0;
        repeat (4) frame();
        buttons[0] = 1;
        repeat (6) frame();
        buttons[0] = 0;
        repeat (3) frame();
        if (lane_x >= 0) $fatal(1, "left aim did not move");

        launch(5'b10000);
        if (depth != 4 || lane_x >= 0) $fatal(1, "neutral low-power roll mismatch");
        switches = 5'b11111;
        repeat (100) frame();
        if (rolling) $fatal(1, "held throw relaunched");
        buttons[2] = 0;
        repeat (4) frame();

        launch(5'b11111);
        if (depth != 10) $fatal(1, "high-power step mismatch");
        begin
            logic signed [9:0] start_x;
            start_x = lane_x;
            repeat (8) frame();
            if (lane_x <= start_x) $fatal(1, "right spin did not steer right");
        end
        rst = 1;
        buttons = '0;
        frame();
        if (rolling || lane_x != 0 || depth != 0) $fatal(1, "reset mismatch");
        $display("PASS: aim, launch, speed, spin, held throw, reset");
        $finish;
    end
endmodule
