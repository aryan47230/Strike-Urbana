`timescale 1ns/1ps
module pin_dsp_equiv_tb;
    logic clk=0;
    logic [9:0] dx=0,dy=0,x0=20,x1=600,y0=10,y1=470;
    logic signed [31:0] t0,d0,mtx,mty,mdx,mdy;
    logic in_r,in_g;
    logic signed [31:0] tr,dr,tg,dg;
    integer checked=0;
    always #5 clk=~clk;
    pin_unit reference(.clk,.dx,.dy,.x0,.x1,.y0,.y1,.t0,.d0,.mtx,.mty,.mdx,.mdy,.in(in_r),.t(tr),.d(dr));
    pin_unit_dsp_impl mapped(.clk,.dx,.dy,.x0,.x1,.y0,.y1,.t0,.d0,.mtx,.mty,.mdx,.mdy,.in(in_g),.t(tg),.d(dg));
    initial begin
        // Wait out the FPGA global-reset primitive; vary all signed 32-bit operands.
        repeat(30) @(negedge clk);
        for(int frame=0;frame<3;frame++) begin
            t0=$urandom;d0=$urandom;mtx=$urandom;mty=$urandom;mdx=$urandom;mdy=$urandom;
            for(int y=0;y<525;y++) for(int x=0;x<800;x++) begin
                @(negedge clk);dx=x;dy=y;
                @(posedge clk);#1;
                if(y>0 && in_r!==in_g) $fatal(1,"FAIL synthesized coverage latency");
                if(in_r===1'b1) begin
                    if(tr!==tg || dr!==dg) $fatal(1,"FAIL DSP arithmetic f%0d xy%0d,%0d RTL %h/%h mapped %h/%h",frame,x,y,tr,dr,tg,dg);
                    checked++;
                end
            end
        end
        $display("PASS %0d visible pixels: synthesized DSP values and latency exactly match RTL",checked);$finish;
    end
endmodule
