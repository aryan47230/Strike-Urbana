`timescale 1ns/1ps
module nunchuk_reader_tb;
    logic clk=0, rst=1;
    always #5 clk=~clk;
    tri1 sda, scl;
    logic slave_low=0;
    assign sda=slave_low ? 1'b0 : 1'bz;
    wire valid, sample_tick, c_down, z_down;
    wire [7:0] joy_x,joy_y;
    wire [15:0] packet_errors;
    wire [9:0] accel_x, accel_y, accel_z;

    nunchuk_reader #(.QUARTER_CYCLES(8), .DELAY_TICKS(4), .TIMEOUT_TICKS(8), .BUTTON_REPORTS(1)) dut (.*);

    task automatic start_transaction;
        do @(negedge sda); while (scl !== 1'b1);
    endtask

    task automatic expect_write(input logic [7:0] expected, input logic ack);
        logic [7:0] value;
        for (int bit_no=7; bit_no>=0; bit_no--) begin
            @(posedge scl);
            value[bit_no]=sda;
        end
        if (value !== expected) $fatal(1,"Expected %h, received %h",expected,value);
        @(negedge scl);
        slave_low=ack;
        @(posedge scl);
        @(negedge scl);
        slave_low=0;
    endtask

    task automatic send_read(input logic [7:0] value, input logic last);
        for (int bit_no=7; bit_no>=0; bit_no--) begin
            slave_low=!value[bit_no];
            @(posedge scl);
            @(negedge scl);
        end
        slave_low=0;
        @(posedge scl);
        if (sda !== last) $fatal(1,"Incorrect ACK/NACK in read");
        @(negedge scl);
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst=0;
        start_transaction(); expect_write(8'hA4,1); expect_write(8'hF0,1); expect_write(8'h55,1);
        start_transaction(); expect_write(8'hA4,1); expect_write(8'hFB,1); expect_write(8'h00,1);
        start_transaction(); expect_write(8'hA4,1); expect_write(8'h00,1);
        start_transaction(); expect_write(8'hA5,1);
        send_read(8'hC8,0); send_read(8'h80,0); send_read(8'h12,0);
        send_read(8'h34,0); send_read(8'h56,0); send_read(8'hE5,1);
        @(posedge valid);
        if (!c_down || z_down) $fatal(1,"Active-low C/Z decode mismatch");
        if ({joy_x,accel_x,accel_y,accel_z} !== {8'hC8,10'h049,10'h0D2,10'h15B})
            $fatal(1,"Nunchuk report decode mismatch");
        start_transaction(); expect_write(8'hA4,0);
        @(negedge valid);
        start_transaction(); expect_write(8'hA4,1); expect_write(8'hF0,1);
        $display("PASS Nunchuk init, 6-byte decode, NACK and retry");
        $finish;
    end
    initial begin #1000000; $fatal(1,"Nunchuk test timeout"); end
endmodule

