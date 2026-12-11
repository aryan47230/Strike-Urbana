// AI-assisted. Shared lossless Rice decoder for three PCM voices.

module rice_audio #(
    parameter ASSET_DIR = "assets/"
)(
    input logic clk, rst, sample_tick,
    input logic rolling,
    input logic [7:0] roll_rate,
    input logic hit,
    input logic [1:0] cue,
    output logic signed [8:0] pcm [0:2],
    output logic [2:0] active,
    output logic underrun
);

    (* rom_style = "block" *)
    logic [7:0] memory_low [0:16383];

    (* rom_style = "block" *)
    logic [7:0] memory_high [0:4095];

    initial begin
        $readmemh(
            {ASSET_DIR, "effects_rice_lo.mem"},
            memory_low
        );

        $readmemh(
            {ASSET_DIR, "effects_rice_hi.mem"},
            memory_high
        );
    end

    localparam int ROLL = 0;
    localparam int HIT  = 1;
    localparam int CUE  = 2;

    typedef struct packed {
        logic [17:0] address;
        logic [13:0] samples_left;
        logic [7:0] level;
        logic [1:0] order;
    } voice_t;

    voice_t voices [0:2];
    voice_t initial_voice [0:2];

    logic [2:0] requested;
    logic [2:0] restart_voice;
    logic [2:0] stop_voice;

    logic [7:0] fractional_phase;
    logic [8:0] phase_sum;

    logic hit_waiting;
    logic cue_waiting;
    logic saved_gutter;

    wire hit_event = hit || cue == 2;
    wire cue_event = cue == 1 || cue == 3;

    wire select_gutter =
        (cue == 3) || ((cue != 1) && saved_gutter);

    assign phase_sum =
        {1'b0, fractional_phase} +
        {1'b0, roll_rate};

    always_comb begin

        initial_voice[ROLL] = {
            18'd0,
            14'd15359,
            8'd141,
            2'd0
        };

        initial_voice[HIT] = {
            18'(11126 * 8),
            14'd8399,
            8'd128,
            2'd2
        };

        initial_voice[CUE] = {
            select_gutter
                ? 18'(15206 * 8)
                : 18'(4903 * 8),
            14'd11519,
            8'd128,
            select_gutter ? 2'd0 : 2'd2
        };

        restart_voice[ROLL] = rolling && !active[ROLL];
        restart_voice[HIT]  = hit_waiting || hit_event;
        restart_voice[CUE]  = cue_waiting || cue_event;

        stop_voice = 3'b000;
        stop_voice[ROLL] = !rolling;

    end

    always_comb begin
        for (int i = 0; i < 3; i++) begin

            pcm[i] = active[i]
                   ? $signed({1'b0, voices[i].level})
                     - 9'sd128
                   : 9'sd0;

        end
    end

    logic [1:0] selected_voice;

    logic [7:0] rom_data [0:1];
    logic selected_bank;

    wire [17:0] read_address =
        voices[selected_voice].address;

    always_ff @(posedge clk) begin

        rom_data[0] <= memory_low[read_address[16:3]];
        rom_data[1] <= memory_high[read_address[14:3]];

        selected_bank <= read_address[17];

    end

    wire [7:0] selected_byte =
        rom_data[selected_bank];

    wire [7:0] aligned_byte =
        selected_byte << read_address[2:0];

    wire incoming_bit = aligned_byte[7];

    logic prepare_voice;
    logic finish_voice;
    logic [2:0] fetch_pipeline;

    wire decoder_busy =
        prepare_voice ||
        finish_voice ||
        (|fetch_pipeline);

    logic [7:0] unary_count;
    logic [7:0] remainder_value;

    logic reading_remainder;
    logic [1:0] remainder_left;

    logic [7:0] next_unary;
    logic [7:0] next_remainder;
    logic next_remainder_mode;
    logic [1:0] next_remainder_left;

    logic code_finished;
    logic [7:0] reconstructed_code;

    wire [1:0] current_order =
        voices[selected_voice].order;

    always_comb begin

        next_unary = unary_count;
        next_remainder = remainder_value;
        next_remainder_mode = reading_remainder;
        next_remainder_left = remainder_left;

        code_finished = 1'b0;

        if (!reading_remainder) begin

            if (!incoming_bit) begin

                next_unary = unary_count + 1'b1;

            end else if (current_order == 0) begin

                code_finished = 1'b1;

            end else begin

                next_remainder_mode = 1'b1;
                next_remainder_left = current_order;

            end

        end else begin

            next_remainder =
                (remainder_value << 1) |
                8'(incoming_bit);

            next_remainder_left =
                remainder_left - 1'b1;

            code_finished = (remainder_left == 1);

        end

        reconstructed_code =
            (next_unary << current_order) |
            next_remainder;

    end

    function automatic logic [7:0] update_pcm(
        input logic [7:0] previous,
        input logic [7:0] encoded
    );

        logic signed [8:0] magnitude;
        logic signed [8:0] difference;

        begin

            magnitude = $signed({2'b00, encoded[7:1]});

            difference =
                magnitude ^
                $signed({9{encoded[0]}});

            update_pcm =
                8'($signed({1'b0, previous}) + difference);

        end

    endfunction

    always_ff @(posedge clk) begin

        if (rst) begin

            hit_waiting <= 1'b0;
            cue_waiting <= 1'b0;
            saved_gutter <= 1'b0;

        end else begin

            if (hit_event)
                hit_waiting <= 1'b1;

            if (cue_event) begin
                cue_waiting <= 1'b1;
                saved_gutter <= (cue == 3);
            end

            if (sample_tick) begin

                if (restart_voice[HIT])
                    hit_waiting <= 1'b0;

                if (restart_voice[CUE])
                    cue_waiting <= 1'b0;

            end

        end

    end

    always_ff @(posedge clk) begin

        if (rst) begin

            active <= '0;
            requested <= '0;
            fractional_phase <= '0;

            for (int i = 0; i < 3; i++) begin

                voices[i] <= {
                    18'd0,
                    14'd0,
                    8'd128,
                    2'd0
                };

            end

        end else if (sample_tick) begin

            fractional_phase <= phase_sum[7:0];

            requested <=
                {active[2:1], phase_sum[8]} &
                ~restart_voice &
                ~stop_voice;

            active <=
                (active | restart_voice) &
                ~stop_voice;

            for (int i = 0; i < 3; i++) begin

                if (restart_voice[i])
                    voices[i] <= initial_voice[i];

            end

        end else begin

            if (prepare_voice) begin

                if (active[selected_voice] &&
                    requested[selected_voice] &&
                    voices[selected_voice].samples_left == 0) begin

                    if (selected_voice == ROLL) begin

                        voices[ROLL].address <= 18'd0;
                        voices[ROLL].samples_left <= 14'd15359;
                        voices[ROLL].level <= 8'd141;

                    end else begin

                        active[selected_voice] <= 1'b0;

                    end

                end

            end

            if (fetch_pipeline[2]) begin

                voices[selected_voice].address <=
                    voices[selected_voice].address + 1'b1;

                if (code_finished) begin

                    voices[selected_voice].level <=
                        update_pcm(
                            voices[selected_voice].level,
                            reconstructed_code
                        );

                    voices[selected_voice].samples_left <=
                        voices[selected_voice].samples_left - 1'b1;

                end

            end

        end

    end

    wire needs_decode =
        active[selected_voice] &&
        requested[selected_voice] &&
        (voices[selected_voice].samples_left != 0);

    always_ff @(posedge clk) begin

        if (rst) begin

            selected_voice <= 0;

            prepare_voice <= 1'b0;
            finish_voice <= 1'b0;
            fetch_pipeline <= 3'b000;

            underrun <= 1'b0;

        end else if (sample_tick) begin

            if (decoder_busy)
                underrun <= 1'b1;

            selected_voice <= 0;

            prepare_voice <= 1'b1;
            finish_voice <= 1'b0;
            fetch_pipeline <= 3'b000;

        end else begin

            prepare_voice <= 1'b0;
            finish_voice <= 1'b0;

            fetch_pipeline <= fetch_pipeline << 1;

            if (prepare_voice) begin

                if (needs_decode)
                    fetch_pipeline <= 3'b001;
                else
                    finish_voice <= 1'b1;

            end

            if (fetch_pipeline[2]) begin

                if (code_finished)
                    finish_voice <= 1'b1;
                else
                    fetch_pipeline <= 3'b001;

            end

            if (finish_voice) begin

                if (selected_voice != 2) begin

                    selected_voice <= selected_voice + 1'b1;
                    prepare_voice <= 1'b1;

                end

            end

        end

    end

    always_ff @(posedge clk) begin

        if (rst) begin

            unary_count <= '0;
            remainder_value <= '0;
            reading_remainder <= 1'b0;
            remainder_left <= '0;

        end else if (!sample_tick) begin

            if (prepare_voice) begin

                unary_count <= '0;
                remainder_value <= '0;
                reading_remainder <= 1'b0;
                remainder_left <= '0;

            end else if (fetch_pipeline[2]) begin

                unary_count <= next_unary;
                remainder_value <= next_remainder;

                reading_remainder <= next_remainder_mode;
                remainder_left <= next_remainder_left;

            end

        end

    end

endmodule
