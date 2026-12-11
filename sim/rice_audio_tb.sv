`timescale 1ns/1ps
module rice_audio_tb;
    logic clk=0,rst=1,tick=0,rolling=0,hit=0;
    logic [1:0] cue=0;
    logic signed [8:0] pcm[0:2];
    logic [2:0] active;
    logic underrun;
    logic [7:0] original[0:65535];
    always #5 clk=~clk;
    rice_audio dut(.clk,.rst,.sample_tick(tick),.rolling,.roll_rate(8'd255),.hit,.cue,.pcm,.active,.underrun);
    task step_sample;
        @(negedge clk);tick=1;
        @(negedge clk);tick=0;hit=0;cue=0;
        wait(!dut.decoder_busy);@(negedge clk);
        if(underrun) $fatal(1,"FAIL decoder overrun");
    endtask
    initial begin
        integer v,n,idx,oldremaining,checked;
        $readmemh("assets/bowling_audio.mem",original);
        repeat(4) @(negedge clk);rst=0;checked=0;
        for(int clip=0;clip<4;clip++) begin
            v=clip==0?0:clip==2?1:2;
            n=clip==0?15360:clip==2?8400:11520;
            rolling=clip==0;hit=clip==2;cue=clip==1?1:clip==3?3:0;
            step_sample();idx=0;
            while(idx<n) begin
                if(dut.voices[v].level!==original[clip*16384+idx])
                    $fatal(1,"FAIL clip %0d sample %0d actual %0d expected %0d",clip,idx,dut.voices[v].level,original[clip*16384+idx]);
                checked++;idx++;
                if(idx<n) begin
                    oldremaining=dut.voices[v].samples_left;
                    do step_sample(); while(dut.voices[v].samples_left==oldremaining);
                end
            end
            rolling=0;step_sample();
        end
        $display("PASS all %0d PCM samples decode bit-exactly",checked);$finish;
    end
    initial begin #300000000;$fatal(1,"FAIL timeout");end
endmodule
