// AI-assisted OpenAI Codex, 2026-12-02. Compact accepted-sample telemetry.
// ASCII hex: H,t_ms,ax,ay,az,jx,jy,c,z,status,packet_errors CR LF (48 bytes).
// 200 Hz = 96,000 line bits/s at 8N1, within 115,200 baud.
module nunchuk_uart_logger #(
    parameter integer CLK_HZ=25_200_000,
    parameter integer BAUD=115_200
)(
    input wire clk, rst, sample_valid,
    input wire [9:0] ax,ay,az,
    input wire [7:0] jx,jy,
    input wire c_btn,z_btn,
    input wire [31:0] status,
    input wire [15:0] packet_errors,
    output logic uart_txd
);
    localparam integer BIT_CYCLES=(CLK_HZ+BAUD/2)/BAUD;
    localparam integer MS_CYCLES=CLK_HZ/1000;
    logic [$clog2(MS_CYCLES+1)-1:0] ms_div;
    logic [31:0] ms_counter;
    // One pending latest-sample slot absorbs sample/serializer phase differences.
    // If input exceeds UART capacity, pending samples coalesce, never tear a line.
    logic pending, message_busy, tx_busy;
    logic [5:0] char_index;
    logic [9:0] tx_shift;
    logic [3:0] bit_index;
    logic [$clog2(BIT_CYCLES+1)-1:0] bit_timer;
    function automatic [7:0] hex_ascii(input logic [3:0] n);
        hex_ascii=n<10 ? 8'd48+{4'b0,n} : 8'd55+{4'b0,n};
    endfunction
    // Packet layout: timestamp32, three axes12 each, joystick8 each,
    // two buttons4 each, status32, errors16 = 140 bits (below use 140).
    logic [139:0] pending_packet, active_packet;
    function automatic [7:0] character(input logic [5:0] i,input logic [139:0] p);
        integer nib;
        begin
            character=8'h2c;
            if(i==0) character="H";
            else if(i>=2 && i<=9) begin nib=34-(i-2); character=hex_ascii(p[nib*4+:4]); end
            else if(i>=11 && i<=13) begin nib=26-(i-11); character=hex_ascii(p[nib*4+:4]); end
            else if(i>=15 && i<=17) begin nib=23-(i-15); character=hex_ascii(p[nib*4+:4]); end
            else if(i>=19 && i<=21) begin nib=20-(i-19); character=hex_ascii(p[nib*4+:4]); end
            else if(i>=23 && i<=24) begin nib=17-(i-23); character=hex_ascii(p[nib*4+:4]); end
            else if(i>=26 && i<=27) begin nib=15-(i-26); character=hex_ascii(p[nib*4+:4]); end
            else if(i==29) character=hex_ascii(p[55:52]);
            else if(i==31) character=hex_ascii(p[51:48]);
            else if(i>=33 && i<=40) begin nib=11-(i-33); character=hex_ascii(p[nib*4+:4]); end
            else if(i>=42 && i<=45) begin nib=3-(i-42); character=hex_ascii(p[nib*4+:4]); end
            else if(i==46) character=8'h0d;
            else if(i==47) character=8'h0a;
        end
    endfunction
    always_ff @(posedge clk) begin
        if(rst) begin
            ms_div<=0; ms_counter<=0; pending<=0; message_busy<=0;
            tx_busy<=0; uart_txd<=1; bit_timer<=0; bit_index<=0;
            char_index<=0; tx_shift<='1; pending_packet<=0; active_packet<=0;
        end else begin
            if(ms_div==MS_CYCLES-1) begin ms_div<=0; ms_counter<=ms_counter+1'b1; end
            else ms_div<=ms_div+1'b1;
            if(sample_valid) begin
                pending_packet<={ms_counter,2'b0,ax,2'b0,ay,2'b0,az,jx,jy,3'b0,c_btn,3'b0,z_btn,status,packet_errors};
                pending<=1;
            end
            if(!message_busy && pending) begin
                active_packet<=pending_packet; message_busy<=1; char_index<=0;
                if(!sample_valid) pending<=0;
            end
            if(message_busy && !tx_busy) begin
                tx_shift<={1'b1,character(char_index,active_packet),1'b0};
                uart_txd<=0; tx_busy<=1; bit_index<=0; bit_timer<=BIT_CYCLES-1;
            end else if(tx_busy) begin
                if(bit_timer!=0) bit_timer<=bit_timer-1'b1;
                else if(bit_index==9) begin
                    tx_busy<=0; uart_txd<=1;
                    if(char_index==47) message_busy<=0;
                    else char_index<=char_index+1'b1;
                end else begin
                    tx_shift<={1'b1,tx_shift[9:1]}; uart_txd<=tx_shift[1];
                    bit_index<=bit_index+1'b1; bit_timer<=BIT_CYCLES-1;
                end
            end
        end
    end
endmodule
