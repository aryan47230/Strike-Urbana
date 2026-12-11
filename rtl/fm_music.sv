// Strike-Urbana FM music synth (original four-bar score, two-operator FM plus bass).
// Rewritten by the team from an AI-assisted draft.
module fm_music #(
    parameter ASSET_DIR = "assets/",
    parameter BEAT_SAMPLES = 3000
)(
    input logic clk, rst, sample_tick, enable,
    output logic signed [10:0] sample
);

    (* rom_style = "distributed" *)
    logic signed [7:0] waveform [0:255];

    (* rom_style = "distributed" *)
    logic [15:0] frequency [0:31];

    initial begin
        $readmemh({ASSET_DIR, "fm_sine.mem"}, waveform);
        $readmemh({ASSET_DIR, "fm_notes.mem"}, frequency);
    end

    localparam int MELODY = 0;
    localparam int MODULATION = 1;
    localparam int BASS = 2;

    logic [15:0] phase [0:2];
    logic [15:0] increment [0:2];

    logic [11:0] elapsed;
    logic [4:0] pitch;
    logic [7:0] amplitude;

    wire advance = sample_tick && enable;
    wire next_note = elapsed == BEAT_SAMPLES - 1;

    wire decay = !enable ||
                 (!next_note && elapsed[3:0] == 0);

    always_comb begin
        increment[MELODY] = frequency[pitch];

        increment[MODULATION] =
            frequency[pitch] << 1;

        increment[BASS] =
            frequency[{pitch[4:3], 3'b000}] >> 2;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            for (int i = 0; i < 3; i++)
                phase[i] <= '0;

            elapsed   <= '0;
            pitch     <= '0;
            amplitude <= '0;

        end else begin

            if (advance) begin
                for (int i = 0; i < 3; i++)
                    phase[i] <= phase[i] + increment[i];

                elapsed <= next_note
                         ? 12'd0
                         : elapsed + 1'b1;

                pitch <= pitch + 5'(next_note);
            end

            if (sample_tick) begin
                if (enable && next_note)
                    amplitude <= 8'hFF;
                else if (decay && amplitude != 0)
                    amplitude <= amplitude - 1'b1;
            end

        end
    end

    logic [5:0] pending;

    logic signed [7:0] modulation_value;
    logic signed [7:0] bass_value;
    logic signed [7:0] melody_value;

    logic signed [16:0] modulation_product;
    logic signed [16:0] melody_product;

    logic [7:0] melody_address;

    function automatic logic signed [16:0] apply_gain(
        input logic signed [7:0] value,
        input logic [7:0] gain
    );
        apply_gain = value * $signed({1'b0, gain});
    endfunction

    function automatic logic signed [10:0] mix_audio(
        input logic signed [16:0] melody,
        input logic signed [7:0] low_note,
        input logic bass_enabled
    );
        logic signed [10:0] main_channel;
        logic signed [10:0] bass_channel;

        begin
            main_channel = 11'(melody >>> 10);

            bass_channel = bass_enabled
                         ? (11'(low_note) >>> 3)
                         : 11'sd0;

            mix_audio = main_channel + bass_channel;
        end
    endfunction

    always_ff @(posedge clk) begin
        if (rst) begin
            pending <= '0;
            sample  <= '0;

        end else if (sample_tick) begin
            pending <= 6'b000001;

        end else begin
            pending <= pending << 1;

            if (pending[0]) begin
                modulation_value <=
                    waveform[phase[MODULATION][15:8]];

                bass_value <=
                    waveform[phase[BASS][15:8]];
            end

            if (pending[1])
                modulation_product <=
                    apply_gain(modulation_value, amplitude);

            if (pending[2])
                melody_address <=
                    phase[MELODY][15:8] +
                    8'(modulation_product >>> 9);

            if (pending[3])
                melody_value <= waveform[melody_address];

            if (pending[4])
                melody_product <=
                    apply_gain(melody_value, amplitude);

            if (pending[5])
                sample <= mix_audio(
                    melody_product,
                    bass_value,
                    enable
                );
        end
    end

endmodule
