// rev18 check: with music off and no effects playing, the output must settle to exact silence.
module audio_mute_tb;
    logic clk=0,rst=1,music_on=1,pwm;
    always #1 clk=~clk;
    dynamic_audio #(.SAMPLE_CYCLES(64)) dut(.clk,.rst,.rolling(1'b0),.music_enable(1'b1),.speed(17'd0),.hit(1'b0),
        .impact(8'd0),.result_cue(2'd0),.pwm,.volume(3'd5),.music_on,.sfx_on(1'b1));
    int nz;
    initial begin
        repeat(10) @(negedge clk); rst=0;
        repeat(64*8000) @(negedge clk);              // music fills the echo
        music_on=0;
        repeat(64*6000) @(negedge clk);              // let the echo decay
        nz=0;
        repeat(4096) begin repeat(64) @(negedge clk); if(dut.output_audio!=0) nz++; end
        if(nz!=0) $display("FAIL %0d of 4096 samples not silent with music off (echo residue)",nz);
        else $display("PASS music off settles to exact silence");
        $finish;
    end
endmodule
