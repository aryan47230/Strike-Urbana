`timescale 1ns/1ps
module ell_dsp_equiv_tb;
    logic clk=0;
    logic [9:0] dx=0,dy=0,x0=20,x1=600,y0=10,y1=470;
    logic signed [31:0] u0sq,ds0,dds,v0sq,dv0,ddv;
    logic in_r,in_g;
    logic signed [31:0] sr,sg;
    integer checked=0;
    always #5 clk=~clk;
    ell_unit reference(.clk,.dx,.dy,.x0,.x1,.y0,.y1,.u0sq,.ds0,.dds,.v0sq,.dv0,.ddv,.in(in_r),.s(sr));
    ell_unit_dsp_impl mapped(.clk,.dx,.dy,.x0,.x1,.y0,.y1,.u0sq,.ds0,.dds,.v0sq,.dv0,.ddv,.in(in_g),.s(sg));
    initial begin
        repeat(30) @(negedge clk);
        for(int frame=0;frame<3;frame++) begin
            u0sq=$urandom;ds0=$urandom;dds=$urandom;v0sq=$urandom;dv0=$urandom;ddv=$urandom;
            for(int y=0;y<525;y++) for(int x=0;x<800;x++) begin
                @(negedge clk);dx=x;dy=y;
                @(posedge clk);#1;
                if(y>0 && in_r!==in_g) $fatal(1,"FAIL synthesized ellipse coverage latency");
                if(in_r===1'b1) begin
                    if(sr!==sg) $fatal(1,"FAIL ellipse DSP arithmetic f%0d xy%0d,%0d RTL %h mapped %h",frame,x,y,sr,sg);
                    checked++;
                end
            end
        end
        $display("PASS %0d ellipse pixels: synthesized DSP values and latency exactly match RTL",checked);$finish;
    end
endmodule
