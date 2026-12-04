`timescale 1ns/1ps
module nunchuk_uart_logger_tb;
    localparam integer BIT_CYCLES=219;
    logic clk=0,rst=1,sample_valid=0;
    always #19.84126984 clk=~clk;
    logic [9:0] ax=0,ay=0,az=0;
    logic [7:0] jx=0,jy=0;
    logic c_btn=0,z_btn=0;
    logic [31:0] status=0;
    logic [15:0] packet_errors=0;
    wire uart_txd;
    nunchuk_uart_logger dut(.*);
    integer sent=0,received=0,k,n,byte_index;
    reg [7:0] value;
    string line,expected[0:15];
    initial begin
        repeat(5) @(negedge clk); rst=0;
        for(k=0;k<12;k=k+1) begin
            repeat(126000) @(negedge clk);
            ax=(k*83+7)&1023;ay=(k*73+511)&1023;az=(k*37+700)&1023;
            jx=k*19;jy=255-k*17;c_btn=k%2;z_btn=(k/2)%2;
            status=32'hbe123400+k;packet_errors=16'h1234+k;
            expected[k]=$sformatf("h,%08x,%03x,%03x,%03x,%02x,%02x,%01x,%01x,%08x,%04x",dut.ms_counter,ax,ay,az,jx,jy,c_btn,z_btn,status,packet_errors);
            sample_valid=1;sent=sent+1;@(negedge clk);sample_valid=0;
            // Snapshot must stay coherent while source values immediately change.
            ax=0;ay=0;az=0;jx=0;jy=0;c_btn=0;z_btn=0;status=0;packet_errors=0;
        end
        wait(received==12);
        repeat(100) @(negedge clk);
        if(!uart_txd) $fatal(1,"UART idle must be high");
        $display("PASS: 12 coherent 48-byte packets at 200 Hz, 25.2 MHz, 115200 baud; timestamps, axes, joystick, buttons, status, errors and stop bits");
        $finish;
    end
    initial begin
        line="";byte_index=0;
        wait(!rst);
        forever begin
            @(negedge uart_txd);
            repeat(BIT_CYCLES+BIT_CYCLES/2) @(posedge clk);
            for(n=0;n<8;n=n+1) begin
                value[n]=uart_txd;
                repeat(BIT_CYCLES) @(posedge clk);
            end
            if(uart_txd!==1'b1) $fatal(1,"Missing UART stop bit");
            if(value==8'h0a) begin
                if(byte_index!=47) $fatal(1,"Packet length %0d",byte_index+1);
                if(line!=expected[received]) begin
                    $display("Expected %s",expected[received]);
                    $display("Actual   %s",line);
                    $fatal(1,"UART content mismatch");
                end
                received=received+1;line="";byte_index=0;
            end else begin
                if(value==8'h48) value=8'h68;
                if(value>=8'h41 && value<=8'h46) value=value+8'd32;
                if(value!=8'h0d) line={line,value};
                byte_index=byte_index+1;
            end
        end
    end
    initial begin #80000000; $fatal(1,"Timed out or dropped packet"); end
endmodule
