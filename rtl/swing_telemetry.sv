// AI-assisted 115200 baud, 8N1 telemetry. One 16-word hexadecimal CSV row per
// display frame; snapshot once, then shift it out without stalling game logic.
module swing_telemetry #(
    parameter integer BIT_CYCLES = 219
) (
    input logic clk, rst, frame_ce,
    input logic [255:0] values,
    output logic tx
);
    logic [255:0] snapshot;
    logic [6:0] character_index;
    logic [3:0] bit_index;
    logic [$clog2(BIT_CYCLES+1)-1:0] divider;
    logic [9:0] serial_word;
    logic busy;
    logic [7:0] character;
    logic [3:0] nibble;
    logic [3:0] word_index;
    logic [2:0] within_word;
    always_comb begin
        word_index=4'(character_index/5);
        within_word=3'(character_index%5);
        nibble=0;
        character=8'h2c;
        if (character_index==79) character=8'h0d;
        else if (character_index==80) character=8'h0a;
        else if (within_word<4) begin
            nibble=snapshot[255-16*word_index-4*within_word -: 4];
            character=nibble<10 ? 8'd48+{4'b0,nibble} : 8'd65+{4'b0,nibble}-8'd10;
        end
    end
    assign tx=busy ? serial_word[0] : 1'b1;
    always_ff @(posedge clk) begin
        if (rst) begin
            busy<=0; snapshot<=0; character_index<=0; bit_index<=0;
            divider<=0; serial_word<='1;
        end else if (!busy) begin
            if (frame_ce) begin
                snapshot<=values; character_index<=0; bit_index<=0;
                divider<=0;
                // First nibble comes from the incoming snapshot.
                serial_word<={1'b1,
                    (values[255:252]<10 ? 8'd48+{4'b0,values[255:252]} :
                     8'd65+{4'b0,values[255:252]}-8'd10),1'b0};
                busy<=1;
            end
        end else if (divider==BIT_CYCLES-1) begin
            divider<=0;
            if (bit_index==9) begin
                bit_index<=0;
                if (character_index==80) busy<=0;
                else begin
                    character_index<=character_index+1'b1;
                    // Spend one extra idle bit between characters, so the
                    // combinational character reflects the incremented index.
                    serial_word<='1;
                    bit_index<=10;
                end
            end else if (bit_index==10) begin
                serial_word<={1'b1,character,1'b0};
                bit_index<=0;
            end else begin
                serial_word<={1'b1,serial_word[9:1]};
                bit_index<=bit_index+1'b1;
            end
        end else divider<=divider+1'b1;
    end
endmodule
