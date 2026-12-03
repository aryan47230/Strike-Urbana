`timescale 1ns/1ps
module nunchuk_link_tb;
    logic clk=0,rst=1;
    always #5 clk=~clk;
    tri1 sda,scl;
    logic slave_low=0;
    assign sda=slave_low ? 1'b0 : 1'bz;
    wire valid,sample_tick,c_down,z_down;
    wire [7:0] joy_x,joy_y;
    wire [9:0] accel_x,accel_y,accel_z;
    wire [15:0] packet_errors;
    integer samples=0;
    nunchuk_reader #(.QUARTER_CYCLES(8),.DELAY_TICKS(4),.TIMEOUT_TICKS(8),
        .POLL_TICKS(900),.REQUEST_TICKS(80),.BUTTON_REPORTS(3)) dut(.*);
    always @(posedge clk) if(sample_tick) samples<=samples+1;
    task automatic start_transaction;
        do @(negedge sda); while(scl!==1'b1);
    endtask
    task automatic expect_write(input logic [7:0] expected,input bit ack=1);
        logic [7:0] received;
        for(int i=7;i>=0;i--) begin @(posedge scl);received[i]=sda;end
        if(received!==expected) $fatal(1,"write %h expected %h",received,expected);
        @(negedge scl);slave_low=ack;
        @(posedge scl);@(negedge scl);slave_low=0;
    endtask
    task automatic send_read(input logic [7:0] value,input bit last=0);
        for(int i=7;i>=0;i--) begin
            slave_low=!value[i];@(posedge scl);@(negedge scl);
        end
        slave_low=0;@(posedge scl);
        if(sda!==last) $fatal(1,"host ACK/NACK");
        @(negedge scl);
    endtask
    task automatic init_controller;
        start_transaction();expect_write(8'ha4);expect_write(8'hf0);expect_write(8'h55);
        start_transaction();expect_write(8'ha4);expect_write(8'hfb);expect_write(8'h00);
    endtask
    task automatic report(input bit z,input bit c,input bit bad=0);
        int old_samples;
        old_samples=samples;
        start_transaction();expect_write(8'ha4);expect_write(8'h00);
        start_transaction();expect_write(8'ha5);
        send_read(bad ? 8'hff : 8'h81);
        send_read(bad ? 8'hff : 8'h79);
        send_read(bad ? 8'hff : 8'h80);
        send_read(bad ? 8'hff : 8'h90);
        send_read(bad ? 8'hff : 8'h70);
        send_read(bad ? 8'hff : {6'b0,!c,!z},1);
        wait(dut.state==dut.STOP_DONE);
        wait(dut.state==dut.WAIT_BUS);
        repeat(3) @(negedge clk);
        if(bad && samples!=old_samples) $fatal(1,"bad packet published a sample");
        if(!bad && samples!=old_samples+1) $fatal(1,"good packet missing");
    endtask
    initial begin
        repeat(4) @(negedge clk);rst=0;
        init_controller();
        report(0,0);
        if(!valid || joy_y!=8'h79 || accel_x!=512) $fatal(1,"good decode");
        report(1,0);report(1,0);
        if(z_down) $fatal(1,"Z changed before three reports");
        report(1,0);
        if(!z_down) $fatal(1,"Z press missing");
        report(0,0,1);
        if(!valid || !z_down || accel_x!=512 || packet_errors!=1)
            $fatal(1,"all-ones packet caused release or calibration reset");
        report(1,0);report(1,0);report(1,0);
        if(!z_down) $fatal(1,"held Z was lost");
        report(0,0);report(1,0);report(0,0);report(0,0);
        if(!z_down) $fatal(1,"button bounce caused early release");
        report(0,0);
        if(z_down) $fatal(1,"real release locked up");
        report(0,1);report(0,1);
        if(c_down) $fatal(1,"C debounce");
        report(0,1);
        if(!c_down) $fatal(1,"C press missing");
        report(0,0,1);report(0,0,1);report(0,0,1);
        if(valid || packet_errors!=4) $fatal(1,"persistent bad link stayed valid");
        init_controller();
        report(0,0);report(0,0);report(0,0);
        if(!valid || c_down || z_down) $fatal(1,"link recovery");
        start_transaction();expect_write(8'ha4,0);
        @(negedge valid);
        init_controller();
        $display("PASS clean packets, Y decode, debounced C/Z, false-release rejection, real release, reinit and NACK");
        $finish;
    end
    initial begin #10000000;$fatal(1,"I2C regression timeout");end
endmodule
