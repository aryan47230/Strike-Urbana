`timescale 1ns/1ps
module accel_display_tb;
    logic clk=0, rst=1, game_ce=1, valid=0, debug_switch=0;
    logic [2:0] buttons=0;
    logic [9:0] accel_x=512, accel_y=1023, accel_z=0;
    wire [1:0] play_buttons;
    wire [7:0] left_segments, right_segments;
    wire [3:0] left_grid, right_grid;
    always #5 clk = ~clk;
    accel_display #(.SAMPLE_CYCLES(4)) dut (.*);

    task automatic frames(input int n);
        repeat(n) @(negedge clk);
    endtask

    task automatic push(input int index);
        buttons[index]=1; frames(7);
        buttons[index]=0; frames(7);
    endtask

    initial begin
        frames(3); rst=0; valid=1;
        frames(63);
        if (dut.average_ready) $fatal(1,"Displayed an incomplete window");
        frames(1);
        if (!dut.average_ready || dut.bcd!==16'h0512) $fatal(1,"Initial X display");
        push(1);
        if (dut.axis!==0) $fatal(1,"Axis changed in gameplay mode");
        debug_switch=1; frames(4); push(1);
        if (play_buttons!==0 || dut.bcd!==16'h1023 || dut.left_digit[0]!==4'hB)
            $fatal(1,"Debug Y display");
        push(2);
        if (dut.bcd!==16'h0000 || dut.left_digit[0]!==4'hC) $fatal(1,"Debug Z display");
        push(0);
        if (dut.bcd!==16'h0512 || dut.left_digit[0]!==4'hA) $fatal(1,"Debug X display");
        // Restart a fresh window and give each half a distinct constant value.
        valid=0; frames(2); valid=1; accel_x=400;
        frames(32); accel_x=600;
        frames(31);
        if (dut.average_ready) $fatal(1,"Preview leaked an incomplete window");
        frames(1);
        if (dut.bcd!==16'h0500) $fatal(1,"Averaging or decimal conversion mismatch");
        valid=0; frames(2);
        if (right_grid!==4'b1111 || dut.left_digit[0]!==4'hE) $fatal(1,"Disconnect status");
        $display("PASS: display window, axis selection, BCD and disconnect");
        $finish;
    end
endmodule
