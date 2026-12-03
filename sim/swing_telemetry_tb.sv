`timescale 1ns/1ps
module swing_telemetry_tb;
    logic clk=0,rst=1,frame_ce=0;
    logic [255:0] values=0;
    wire tx;
    always #5 clk=~clk;
    swing_telemetry #(.BIT_CYCLES(4)) dut(.*);
    task automatic read_byte(output logic [7:0] data);
        @(negedge tx);
        repeat(6) @(posedge clk);
        #1;
        for(int i=0;i<8;i++) begin
            data[i]=tx;
            repeat(4) @(posedge clk);
            #1;
        end
        if(!tx) $fatal(1,"UART stop bit");
    endtask
    initial begin
        string expected;
        logic [7:0] data;
        expected="";
        repeat(3) @(negedge clk);
        rst=0;
        for(int i=0;i<16;i++) begin
            values[255-16*i -:16]=16'(i*17);
            expected={expected,$sformatf("%04h",16'(i*17)),i==15 ? "\r\n" : ","};
        end
        expected=expected.toupper();
        @(negedge clk); frame_ce=1;
        fork
            begin
                @(negedge clk); frame_ce=0; values='1;
            end
            begin
                for(int i=0;i<81;i++) begin
                    read_byte(data);
                    if(data!=expected[i]) $fatal(1,"UART character %0d %h != %h",i,data,expected[i]);
                end
            end
        join
        repeat(8) @(negedge clk);
        if(!tx || dut.busy) $fatal(1,"UART did not return idle");
        $display("PASS UART snapshot, hex CSV formatting, 8N1 waveform, and idle");
        $finish;
    end
    initial begin #100000; $fatal(1,"telemetry timeout"); end
endmodule
