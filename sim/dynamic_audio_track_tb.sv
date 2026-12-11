module dynamic_audio_track_tb;
    logic clk=0,rst=1,rolling=0,hit=0,pwm;
    logic [1:0] cue=0;
    logic [16:0] speed=60000;
    logic [7:0] impact=80;
    always #5 clk=~clk;
    logic music_enable=1;
    dynamic_audio #(.MUSIC_TRACK(1)) dut(.clk,.rst,.rolling,.music_enable,.speed,.hit,.impact,.result_cue(cue),.pwm,.volume(3'd7),.music_on(1'b1),.sfx_on(1'b1));
    task samples(input integer n);
        repeat(n) begin @(posedge dut.sample_tick);@(negedge clk);end
    endtask
    initial begin
        integer low_left,fast_left,old_left,clipped,changed;
        repeat(4) @(negedge clk);rst=0;rolling=1;
        samples(2);old_left=dut.effects.voices[0].samples_left;samples(200);low_left=old_left-dut.effects.voices[0].samples_left;
        speed=105000;old_left=dut.effects.voices[0].samples_left;samples(200);fast_left=old_left-dut.effects.voices[0].samples_left;
        if(fast_left<=low_left+40) $fatal(1,"FAIL pitch does not follow speed");
        hit=1;cue=1;@(negedge clk);hit=0;cue=0;samples(2);
        if(dut.effects_active!=7) $fatal(1,"FAIL voices do not overlap");
        samples(4000);
        if(dut.effects_underrun || !dut.delay_ready || dut.recorded.player.cursor<4000 || dut.recorded.recording_underrun) $fatal(1,"FAIL decoder/echo/sequencer");
        if(dut.soundtrack !== ((11'(dut.recorded.recording)>>>1)+dut.synthesized)) $fatal(1,"FAIL track not mixed");
        begin
            logic [18:0] held;
            music_enable=0;samples(2);held=dut.recorded.player.cursor;samples(3100);
            if(dut.recorded.player.cursor!=held || dut.recorded.recording!==0 || dut.synth.pitch==0)
                $fatal(1,"FAIL result theme or paused recording");
            music_enable=1;samples(3);
            if(dut.recorded.player.cursor<=held) $fatal(1,"FAIL recording resume");
        end
        if($isunknown(dut.duty_level)) $fatal(1,"FAIL undefined audio");
        force dut.combined_audio=13'sd500;repeat(257) @(negedge clk);if(dut.duty_level!=255) $fatal(1,"FAIL positive saturation");
        force dut.combined_audio=-13'sd500;repeat(257) @(negedge clk);if(dut.duty_level!=0) $fatal(1,"FAIL negative saturation");release dut.combined_audio;
        $display("PASS roll pitch %0d/%0d, overlapping voices, recorded music, FM result theme, pause/resume, initialized echo, saturation, no underruns",low_left,fast_left);$finish;
    end
endmodule
