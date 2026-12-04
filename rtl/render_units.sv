// AI-assisted Strike-Urbana v2 renderer building blocks. Cite per course policy.
//
// Racing-the-beam pixel units. Every per-pixel quantity is an accumulator that is
// loaded at the left edge of its bounding box and stepped by a per-frame constant,
// so the pixel path has adders and comparators only (no multipliers).
//
//  ell_unit : s = u^2 + v^2 over an axis-aligned ellipse, u = (x-cx)/rx, v = (y-cy)/ry,
//             by second differences (Q24). The pixel is inside when s < 1.
//  pin_unit : affine map screen -> pin-local (t along the pin axis, d across it), Q16 in.
//  seq_div  : signed / unsigned restoring divider, one quotient bit per clock.
//  seq_isqrt: bit-serial integer square root.
//
// Timing: after the clock edge on which draw_x == x, the outputs describe pixel x.
// Row accumulators advance on draw_x == 799 for the next row (draw_y + 1).

module ell_unit (
    input  logic clk,
    input  logic [9:0] dx, dy,
    input  logic [9:0] x0, x1, y0, y1,
    input  logic signed [31:0] u0sq, ds0, dds, v0sq, dv0, ddv,
    output logic in,
    output logic signed [31:0] s
);
    logic signed [31:0] v2, dv, ds;
    logic rowin;
    wire [9:0] ny = dy == 10'd524 ? 10'd0 : dy + 1'b1;
    always_ff @(posedge clk) begin
        if (dx == 10'd799) begin
            rowin <= ny >= y0 && ny <= y1;
            if (ny == y0) begin v2 <= v0sq; dv <= dv0; end
            else begin v2 <= v2 + dv; dv <= dv + ddv; end
        end
        if (dx == x0) begin s <= u0sq + v2; ds <= ds0; end
        else begin s <= s + ds; ds <= ds + dds; end
        in <= rowin && dx >= x0 && dx <= x1;
    end
endmodule

module pin_unit (
    input  logic clk,
    input  logic [9:0] dx, dy,
    input  logic [9:0] x0, x1, y0, y1,
    input  logic signed [31:0] t0, d0, mtx, mty, mdx, mdy,
    output logic in,
    output logic signed [31:0] t, d
);
    logic signed [31:0] trow, drow;
    logic rowin;
    wire [9:0] ny = dy == 10'd524 ? 10'd0 : dy + 1'b1;
    always_ff @(posedge clk) begin
        if (dx == 10'd799) begin
            rowin <= ny >= y0 && ny <= y1;
            if (ny == y0) begin trow <= t0; drow <= d0; end
            else begin trow <= trow + mty; drow <= drow + mdy; end
        end
        if (dx == x0) begin t <= trow; d <= drow; end
        else begin t <= t + mtx; d <= d + mdx; end
        in <= rowin && dx >= x0 && dx <= x1;
    end
endmodule

// q = n / d, n signed (NW bits), d unsigned (DW bits), quotient truncated toward zero.
// start is a pulse; done pulses when q is valid (NW + 1 clocks later). d == 0 gives max.
module seq_div #(parameter int NW = 44, parameter int DW = 32) (
    input  logic clk,
    input  logic start,
    input  logic signed [NW-1:0] n,
    input  logic [DW-1:0] d,
    output logic done,
    output logic signed [NW-1:0] q
);
    logic [NW-1:0] qq;
    logic [DW:0] r;
    logic [DW-1:0] dd;
    logic neg, busy;
    logic [6:0] i;
    always_ff @(posedge clk) begin
        done <= 0;
        if (start) begin
            neg <= n[NW-1];
            qq <= n[NW-1] ? NW'(-n) : NW'(n);
            dd <= d; r <= 0; i <= 7'(NW); busy <= 1;
        end else if (busy) begin
            logic [DW:0] r2;
            r2 = {r[DW-1:0], qq[NW-1]};
            if (r2 >= {1'b0, dd}) begin r <= r2 - {1'b0, dd}; qq <= {qq[NW-2:0], 1'b1}; end
            else begin r <= r2; qq <= {qq[NW-2:0], 1'b0}; end
            i <= i - 1'b1;
            if (i == 7'd1) begin busy <= 0; done <= 1; end
        end
    end
    assign q = neg ? -$signed(qq) : $signed(qq);
endmodule

module seq_isqrt (
    input  logic clk,
    input  logic start,
    input  logic [31:0] v,
    output logic done,
    output logic [15:0] root
);
    logic [31:0] rem, res, bitv;
    logic busy;
    always_ff @(posedge clk) begin
        done <= 0;
        if (start) begin rem <= v; res <= 0; bitv <= 32'h4000_0000; busy <= 1; end
        else if (busy) begin
            if (bitv == 0) begin busy <= 0; done <= 1; end
            else begin
                if (rem >= res + bitv) begin rem <= rem - (res + bitv); res <= (res >> 1) + bitv; end
                else res <= res >> 1;
                bitv <= bitv >> 2;
            end
        end
    end
    assign root = res[15:0];
endmodule
