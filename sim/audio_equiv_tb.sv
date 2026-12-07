// AI-assisted. rev10 audio equivalence: the packed effect ROM (bowling_audio) must produce the
// same PWM stream as the rev9 padded ROM (bowling_audio_ref, from git) for every clip.
module audio_equiv_tb;
    logic clk = 0, rst = 1, rolling = 0, music_enable = 1;
    logic [1:0] cue = 0;
    logic pwm_new, pwm_ref;
    always #5 clk = ~clk;
    bowling_audio     #(.SAMPLE_CYCLES(3), .MUSIC_CYCLES(5)) dut (.clk, .rst, .rolling, .music_enable, .result_cue(cue), .pwm(pwm_new));
    bowling_audio_ref #(.SAMPLE_CYCLES(3), .MUSIC_CYCLES(5)) ref_ (.clk, .rst, .rolling, .music_enable, .result_cue(cue), .pwm(pwm_ref));
    int errs = 0, n = 0, sdiff = 0;
    always @(posedge clk) if (!rst) begin
        n++;
        if (pwm_new !== pwm_ref) errs++;
        if (dut.playing && dut.sample_data !== ref_.sample_data) sdiff++;
    end
    initial begin
        repeat (5) @(posedge clk); rst = 0;
        // rolling clip 0 for its full length, then clips 1..3 to completion
        rolling = 1; repeat (15360 * 3 + 100) @(posedge clk); rolling = 0; repeat (20) @(posedge clk);
        for (int c = 1; c < 4; c++) begin
            @(posedge clk) cue = 2'(c); @(posedge clk) cue = 0;
            repeat (15400 * 3) @(posedge clk);
        end
        $display("AUDIO EQUIV: %0d clocks, pwm mismatches %0d, sample mismatches %0d", n, errs, sdiff);
        $finish;
    end
endmodule
