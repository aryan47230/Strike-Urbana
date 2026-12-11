// Strike-Urbana audio mixer: effects, music ducking, 170 ms echo, volume and PWM output. 12 kHz mono.
// Rewritten by the team from an AI-assisted draft.
module dynamic_audio #(
    parameter SAMPLE_CYCLES = 2100,
    parameter ASSET_DIR = "assets/",
    parameter MUSIC_TRACK = 0
)(
    input logic clk, rst, rolling, music_enable,
    input logic [16:0] speed,
    input logic hit,
    input logic [7:0] impact,
    input logic [1:0] result_cue,
    input logic [2:0] volume,
    input logic music_on, sfx_on,
    output logic pwm
);

    localparam int TIMER_WIDTH = $clog2(SAMPLE_CYCLES);

    logic [TIMER_WIDTH-1:0] sample_timer;

    wire sample_tick = (sample_timer == 0);

    always_ff @(posedge clk) begin
        if (rst || sample_tick)
            sample_timer <= TIMER_WIDTH'(SAMPLE_CYCLES - 1);
        else
            sample_timer <= sample_timer - 1'b1;
    end

    logic [6:0] cooldown;
    logic [7:0] collision_gain;

    wire accept_hit = hit && (cooldown == 0);

    always_ff @(posedge clk) begin
        if (rst) begin
            cooldown       <= 0;
            collision_gain <= 8'd128;
        end else if (accept_hit) begin
            cooldown <= 7'd96;

            if (impact >= 8'd48)
                collision_gain <= impact;
            else
                collision_gain <= 8'd48;

        end else if (sample_tick && cooldown != 0) begin
            cooldown <= cooldown - 1'b1;
        end
    end

    logic [7:0] playback_rate;

    always_comb begin
        playback_rate = 8'(speed >> 9) + 8'd32;

        if (speed < 17'd57000)
            playback_rate = 8'd128;

        if (speed > 17'd106000)
            playback_rate = 8'd250;
    end

    logic signed [8:0] effects_pcm [0:2];
    logic [2:0] effects_active;
    logic effects_underrun;

    rice_audio #(
        .ASSET_DIR(ASSET_DIR)
    ) effects (
        .clk(clk),
        .rst(rst),
        .sample_tick(sample_tick),
        .rolling(rolling),
        .roll_rate(playback_rate),
        .hit(accept_hit),
        .cue(result_cue),
        .pcm(effects_pcm),
        .active(effects_active),
        .underrun(effects_underrun)
    );

    logic signed [10:0] synthesized;
    logic signed [10:0] soundtrack;

    fm_music #(
        .ASSET_DIR(ASSET_DIR)
    ) synth (
        .clk(clk),
        .rst(rst),
        .sample_tick(sample_tick),
        .enable(MUSIC_TRACK ? !music_enable : music_enable),
        .sample(synthesized)
    );

    generate
        if (MUSIC_TRACK) begin : recorded

            wire signed [7:0] recording;
            wire recording_underrun;

            adpcm_music #(
                .ASSET_DIR(ASSET_DIR)
            ) player (
                .clk(clk),
                .rst(rst),
                .sample_tick(sample_tick),
                .enable(music_enable),
                .sample(recording),
                .underrun(recording_underrun)
            );

            assign soundtrack =
                synthesized + (11'(recording) >>> 1);

        end else begin : original

            assign soundtrack = synthesized;

        end
    endgenerate

    logic signed [17:0] collision_product;
    logic signed [12:0] channels [0:3];
    logic signed [12:0] direct_audio;

    wire duck_music =
        sfx_on && (effects_active[1] || effects_active[2]);

    always_comb begin
        collision_product =
            effects_pcm[1] * $signed({1'b0, collision_gain});

        channels[0] = 13'(effects_pcm[0]);
        channels[1] = 13'(collision_product >>> 7);
        channels[2] = 13'(effects_pcm[2]);

        if (!sfx_on) begin
            for (int i = 0; i < 3; i++)
                channels[i] = 13'sd0;
        end

        channels[3] = 13'(soundtrack);

        if (duck_music)
            channels[3] = channels[3] >>> 1;

        if (!music_on)
            channels[3] = 13'sd0;

        direct_audio = 13'sd0;

        for (int i = 0; i < 4; i++)
            direct_audio = direct_audio + channels[i];
    end

    (* ram_style = "block" *)
    logic signed [9:0] delay_memory [0:2047];

    logic [10:0] write_address;
    logic delay_ready;

    logic signed [9:0] delayed_audio;
    logic signed [12:0] feedback;
    logic signed [12:0] combined_audio;

    function automatic logic signed [9:0] limit_feedback(
        input logic signed [12:0] value
    );
        // if/else, not case (1'b1): in xsim the case form read every value as
        // below -512, so the echo memory filled with -512 and the output buzzed.
        if (value > 13'sd511)
            limit_feedback = 10'sd511;
        else if (value < -13'sd512)
            limit_feedback = -10'sd512;
        else
            limit_feedback = 10'(value);
    endfunction

    always_ff @(posedge clk)
        delayed_audio <= delay_memory[write_address];

    always_comb begin
        feedback = 13'sd0;

        if (delay_ready)
            feedback = 13'(delayed_audio) / 13'sd4;

        combined_audio = direct_audio + feedback;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            write_address <= 0;
            delay_ready   <= 0;

        end else if (sample_tick) begin

            delay_memory[write_address] <=
                limit_feedback(combined_audio);

            write_address <= write_address + 1'b1;

            if (&write_address)
                delay_ready <= 1'b1;
        end
    end

    logic signed [16:0] extended_audio;
    logic signed [16:0] weighted_audio;
    logic signed [12:0] output_audio;

    always_comb begin
        extended_audio = 17'(combined_audio);

        if (volume == 3'd7) begin
            weighted_audio = extended_audio <<< 3;

        end else begin
            weighted_audio = 17'sd0;

            for (int i = 0; i < 3; i++) begin
                if (volume[i])
                    weighted_audio =
                        weighted_audio + (extended_audio <<< i);
            end
        end

        output_audio = 13'(weighted_audio >>> 3);
    end

    function automatic logic [7:0] encode_duty(
        input logic signed [12:0] value
    );
        logic signed [12:0] bounded;

        begin
            bounded = value;

            if (bounded > 13'sd127)
                bounded = 13'sd127;

            if (bounded < -13'sd128)
                bounded = -13'sd128;

            encode_duty = 8'(bounded) ^ 8'h80;
        end
    endfunction

    logic [7:0] pwm_phase;
    logic [7:0] duty_level;

    always_ff @(posedge clk) begin
        if (rst) begin
            pwm_phase  <= 8'hFF;
            duty_level <= 8'd128;
            pwm        <= 1'b0;

        end else begin
            pwm_phase <= pwm_phase - 1'b1;

            pwm <= (~pwm_phase) < duty_level;

            if (pwm_phase == 0)
                duty_level <= encode_duty(output_audio);
        end
    end

endmodule
