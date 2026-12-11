// Strike-Urbana IMA ADPCM music player: one sample per 12 kHz tick, two block-ROM banks
// (128 KiB + 8 KiB), predictor and step index restart at each musical loop.
// Rewritten by the team from an AI-assisted draft.
module adpcm_music #(
    parameter ASSET_DIR = "assets/",
    parameter integer SAMPLE_COUNT = 274284
)(
    input logic clk, rst, sample_tick, enable,
    output wire signed [7:0] sample,
    output logic underrun
);

    (* rom_style = "block" *)
    logic [7:0] memory_a [0:131071];

    (* rom_style = "block" *)
    logic [7:0] memory_b [0:8191];

    (* rom_style = "distributed" *)
    logic [15:0] step_table [0:88];

    initial begin
        $readmemh({ASSET_DIR, "feel_heat_lo.mem"}, memory_a);
        $readmemh({ASSET_DIR, "feel_heat_hi.mem"}, memory_b);
        $readmemh({ASSET_DIR, "ima_steps.mem"}, step_table);
    end

    logic [18:0] cursor;
    logic [7:0] bank_data [0:1];
    logic selected_bank;

    always_ff @(posedge clk) begin
        bank_data[0] <= memory_a[cursor[17:1]];
        bank_data[1] <= memory_b[cursor[13:1]];
        selected_bank <= cursor[18];
    end

    wire [7:0] encoded_byte = bank_data[selected_bank];

    logic [3:0] encoded_nibble;

    always_comb begin
        encoded_nibble = 4'(
            encoded_byte >> (cursor[0] ? 0 : 4)
        );
    end

    function automatic logic signed [4:0] index_offset(
        input logic [2:0] magnitude
    );
        case (magnitude)
            3'd0, 3'd1, 3'd2, 3'd3:
                index_offset = -5'sd1;

            3'd4: index_offset = 5'sd2;
            3'd5: index_offset = 5'sd4;
            3'd6: index_offset = 5'sd6;
            3'd7: index_offset = 5'sd8;

            default: index_offset = 5'sbx;
        endcase
    endfunction

    function automatic logic [6:0] adjust_index(
        input logic [6:0] current_index,
        input logic [2:0] magnitude
    );
        logic signed [8:0] adjusted;

        begin
            adjusted =
                $signed({2'b00, current_index}) +
                index_offset(magnitude);

            if (adjusted[8])
                adjust_index = 7'd0;
            else if (adjusted > 9'sd88)
                adjust_index = 7'd88;
            else
                adjust_index = adjusted[6:0];
        end
    endfunction

    function automatic logic [16:0] decode_magnitude(
        input logic [15:0] step_size,
        input logic [2:0] magnitude
    );
        logic [16:0] partial_sum;
        logic [16:0] term;

        begin
            term = {1'b0, step_size};
            partial_sum = term >> 3;

            for (int i = 0; i < 3; i++) begin
                if (magnitude[2-i])
                    partial_sum = partial_sum + (term >> i);
            end

            decode_magnitude = partial_sum;
        end
    endfunction

    function automatic logic signed [15:0] saturate_pcm(
        input logic signed [17:0] value
    );
        begin
            case (value[17:15])

                3'b000, 3'b111:
                    saturate_pcm = value[15:0];

                3'b001, 3'b010, 3'b011:
                    saturate_pcm = 16'sh7FFF;

                3'b100, 3'b101, 3'b110:
                    saturate_pcm = 16'sh8000;

                default:
                    saturate_pcm = 16'sbx;

            endcase
        end
    endfunction

    logic signed [15:0] accumulator;
    logic [6:0] table_index;

    logic [3:0] instruction;
    logic [15:0] quantization_step;

    logic [16:0] difference;
    logic [6:0] updated_index;

    logic signed [17:0] reconstructed;
    logic signed [15:0] bounded_pcm;

    logic signed [7:0] output_register;

    logic [2:0] decode_token;

    wire busy = |decode_token;
    wire request = sample_tick && enable;
    wire launch = request && !busy;
    wire loop_boundary = cursor == SAMPLE_COUNT - 1;

    assign sample = enable ? output_register : 8'sd0;

    assign bounded_pcm = saturate_pcm(reconstructed);

    always_ff @(posedge clk) begin
        if (rst) begin
            decode_token <= 3'b000;
            underrun <= 1'b0;
        end else begin
            decode_token <= {decode_token[1:0], launch};

            if (request && busy)
                underrun <= 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        if (!rst && launch) begin
            instruction <= encoded_nibble;
            quantization_step <= step_table[table_index];
        end
    end

    always_ff @(posedge clk) begin
        if (!rst && decode_token[0]) begin

            difference <= decode_magnitude(
                quantization_step,
                instruction[2:0]
            );

            updated_index <= adjust_index(
                table_index,
                instruction[2:0]
            );

        end
    end

    logic signed [17:0] signed_difference;

    always_comb begin
        signed_difference = $signed({1'b0, difference});

        if (instruction[3])
            signed_difference = -signed_difference;
    end

    always_ff @(posedge clk) begin
        if (!rst && decode_token[1]) begin

            reconstructed <=
                $signed({{2{accumulator[15]}}, accumulator}) +
                signed_difference;

        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin

            cursor          <= 0;
            accumulator     <= 0;
            table_index     <= 0;
            output_register <= 0;

        end else if (decode_token[2]) begin

            output_register <= bounded_pcm[15:8];

            cursor <= loop_boundary
                    ? 19'd0
                    : cursor + 1'b1;

            accumulator <= loop_boundary
                         ? 16'sd0
                         : bounded_pcm;

            table_index <= loop_boundary
                         ? 7'd0
                         : updated_index;

        end
    end

endmodule
