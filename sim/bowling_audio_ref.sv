// AI-assisted RTL. Streams attributed effects and music from separate block ROMs.
module bowling_audio_ref #(
    parameter integer SAMPLE_CYCLES = 2100,
    parameter integer MUSIC_CYCLES = 3150,
    parameter integer MUSIC_LENGTH = 98304,
    parameter PCM_FILE = "C:/Users/aryan/ECE385Final/assets/bowling_audio.mem",
    parameter MUSIC_FILE = "C:/Users/aryan/ECE385Final/assets/bowling_music.mem"
) (
    input logic clk, rst,
    input logic rolling, music_enable,
    input logic [1:0] result_cue,
    output logic pwm
);
    (* rom_style="block" *) logic [7:0] pcm [0:65535];
    (* rom_style="block" *) logic [7:0] music [0:MUSIC_LENGTH-1];
    initial begin
        $readmemh(PCM_FILE, pcm);
        $readmemh(MUSIC_FILE, music);
    end

    logic [1:0] clip;
    logic [13:0] offset, end_offset;
    logic [7:0] sample_data, music_data, carrier, duty;
    logic [$clog2(SAMPLE_CYCLES+1)-1:0] divider;
    logic [$clog2(MUSIC_CYCLES+1)-1:0] music_divider;
    logic [$clog2(MUSIC_LENGTH)-1:0] music_offset;
    logic playing, rolling_previous;
    logic [5:0] ramp_divider;
    logic [3:0] music_gain, target_gain;
    logic signed [8:0] music_pcm, effect_pcm;
    logic signed [13:0] music_scaled;
    logic signed [9:0] mix;

    always_comb begin
        case (clip)
            0: end_offset = 14'd15359;
            2: end_offset = 14'd8399;
            default: end_offset = 14'd11519;
        endcase

        // 8/64 is -18 dB; 4/64 is -24 dB. Gain steps every 8 ms
        // avoid an abrupt background level change on an effect transition.
        target_gain = playing ? 4'd4 : 4'd8;
        music_pcm = $signed({1'b0,music_data}) - 9'sd128;
        effect_pcm = playing ? $signed({1'b0,sample_data}) - 9'sd128 : 9'sd0;
        music_scaled = music_pcm * $signed({1'b0,music_gain});
        mix = 10'sd128 + effect_pcm;
        if (music_enable) mix = mix + 10'((music_scaled + 14'sd32) >>> 6);
    end

    always_ff @(posedge clk) begin
        sample_data <= pcm[{clip,offset}];
        music_data <= music[music_offset];
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            playing <= 0;
            rolling_previous <= 0;
            clip <= 0;
            divider <= 0;
            offset <= 0;
            carrier <= 0;
            duty <= 8'd128;
            pwm <= 0;
        end else begin
            carrier <= carrier + 1'b1;
            if (carrier == 8'hff) begin
                if (mix < 0) duty <= 0;
                else if (mix > 10'sd255) duty <= 8'hff;
                else duty <= mix[7:0];
            end
            pwm <= carrier < duty;
            rolling_previous <= rolling;
            if (result_cue != 0 || (rolling && !rolling_previous)) begin
                clip <= result_cue;
                playing <= 1;
                divider <= 0;
                offset <= 0;
            end else if (playing && clip == 0 && !rolling) begin
                playing <= 0;
            end else if (playing) begin
                if (divider == SAMPLE_CYCLES-1) begin
                    divider <= 0;
                    if (offset != end_offset) offset <= offset+1'b1;
                    else if (clip == 0) offset <= 0;
                    else playing <= 0;
                end else divider <= divider+1'b1;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst || !music_enable) begin
            music_divider <= 0;
            music_offset <= 0;
            ramp_divider <= 0;
            music_gain <= 0;
        end else if (music_divider == MUSIC_CYCLES-1) begin
            music_divider <= 0;
            music_offset <= music_offset == MUSIC_LENGTH-1 ? '0 : music_offset+1'b1;
            ramp_divider <= ramp_divider+1'b1;
            if (&ramp_divider) begin
                if (music_gain < target_gain) music_gain <= music_gain+1'b1;
                else if (music_gain > target_gain) music_gain <= music_gain-1'b1;
            end
        end else music_divider <= music_divider+1'b1;
    end
endmodule
