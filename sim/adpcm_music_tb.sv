module adpcm_music_tb;
    logic clk=0,rst=1,sample_tick=0,enable=1,underrun;
    wire signed [7:0] sample;
    logic signed [15:0] expected[0:274283];
    adpcm_music dut(.*);
    always #5 clk=~clk;
    task tick;
        @(negedge clk);sample_tick=1;
        @(negedge clk);sample_tick=0;
        repeat(7) @(negedge clk);
    endtask
    initial begin
        logic [18:0] saved_position;
        $readmemh("feel_heat_reference.mem",expected);
        repeat(5) @(negedge clk);rst=0;
        repeat(4) @(negedge clk);
        for(int i=0;i<274300;i++) begin
            tick();
            if(sample !== expected[i%274284][15:8])
                $fatal(1,"FAIL sample %0d expected %0d got %0d",i,expected[i%274284]>>>8,sample);
            if(i%274284!=274283 && dut.accumulator !== expected[i%274284])
                $fatal(1,"FAIL 16-bit predictor at %0d",i);
            if(i==1000) begin
                saved_position=dut.cursor;enable=0;
                repeat(10) tick();
                if(sample!==0 || dut.cursor!==saved_position) $fatal(1,"FAIL pause/mute");
                enable=1;
            end
        end
        if(underrun) $fatal(1,"FAIL decoder underrun");
        rst=1;repeat(3) @(negedge clk);rst=0;
        repeat(4) @(negedge clk);tick();
        if(sample!==expected[0][15:8] || dut.cursor!=1) $fatal(1,"FAIL reset/restart");
        $display("PASS all 274284 samples bit-exact vs Python IMA decoder, ROM bank crossing, loop restart, pause/mute, reset, no underrun");
        $finish;
    end
endmodule
