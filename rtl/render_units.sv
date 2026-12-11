// AI-assisted Strike-Urbana v2 renderer building blocks.
// Cite per course policy.

module ell_unit (
    input logic clk,
    input logic [9:0] dx, dy,
    input logic [9:0] x0, x1, y0, y1,
    input logic signed [31:0] u0sq, ds0, dds,
    input logic signed [31:0] v0sq, dv0, ddv,
    output logic in,
    output logic signed [31:0] s
);

    logic signed [31:0] horizontal_value;
    logic signed [31:0] horizontal_gradient;

    (* use_dsp = "yes" *)
    logic signed [31:0] vertical_value;

    (* use_dsp = "yes" *)
    logic signed [31:0] vertical_gradient;

    logic signed [31:0] horizontal_next;
    logic signed [31:0] vertical_snapshot;

    logic vertical_visible;
    logic horizontal_visible;

    wire row_boundary = (dx == 10'd799);
    wire horizontal_origin = (dx == x0);

    wire [9:0] next_row =
        (dy + 10'd1) & {10{dy != 10'd524}};

    wire vertical_origin = (next_row == y0);

    always_comb begin
        horizontal_next = horizontal_origin
                        ? u0sq
                        : horizontal_value + horizontal_gradient;
    end

    always_ff @(posedge clk) begin
        if (row_boundary) begin

            vertical_visible <=
                (next_row >= y0) && (next_row <= y1);

            vertical_value <= vertical_origin
                            ? v0sq
                            : vertical_value + vertical_gradient;

            vertical_gradient <= vertical_origin
                               ? dv0
                               : vertical_gradient + ddv;

        end
    end

    always_ff @(posedge clk) begin

        horizontal_value <= horizontal_next;

        horizontal_gradient <= horizontal_origin
                             ? ds0
                             : horizontal_gradient + dds;

        if (horizontal_origin)
            vertical_snapshot <= vertical_value;

        horizontal_visible <=
            vertical_visible && (dx >= x0) && (dx <= x1);

    end

    assign s = horizontal_value + vertical_snapshot;
    assign in = horizontal_visible;

endmodule


(* use_dsp = "yes" *)
module pin_unit (
    input logic clk,
    input logic [9:0] dx, dy,
    input logic [9:0] x0, x1, y0, y1,
    input logic signed [31:0] t0, d0,
    input logic signed [31:0] mtx, mty, mdx, mdy,
    output logic in,
    output logic signed [31:0] t, d
);

    typedef logic signed [31:0] coordinate_t;

    coordinate_t origin [0:1];
    coordinate_t row_vector [0:1];
    coordinate_t pixel_vector [0:1];

    coordinate_t horizontal_step [0:1];
    coordinate_t vertical_step [0:1];

    logic row_visible;

    wire row_advance = (dx == 10'd799);
    wire pixel_reload = (dx == x0);

    wire [9:0] following_row =
        (dy == 10'd524) ? 10'd0 : dy + 10'd1;

    wire row_reload = (following_row == y0);

    always_comb begin
        origin[0] = t0;
        origin[1] = d0;

        horizontal_step[0] = mtx;
        horizontal_step[1] = mdx;

        vertical_step[0] = mty;
        vertical_step[1] = mdy;
    end

    always_ff @(posedge clk) begin

        if (row_advance) begin

            for (int axis = 0; axis < 2; axis++) begin

                row_vector[axis] <= row_reload
                                  ? origin[axis]
                                  : row_vector[axis] +
                                    vertical_step[axis];

            end

            row_visible <=
                (following_row >= y0) &&
                (following_row <= y1);

        end

        for (int axis = 0; axis < 2; axis++) begin

            pixel_vector[axis] <= pixel_reload
                                ? row_vector[axis]
                                : pixel_vector[axis] +
                                  horizontal_step[axis];

        end

        in <= row_visible &&
              (dx >= x0) &&
              (dx <= x1);

    end

    assign t = pixel_vector[0];
    assign d = pixel_vector[1];

endmodule


module seq_div #(
    parameter int NW = 44,
    parameter int DW = 32
)(
    input logic clk,
    input logic start,
    input logic signed [NW-1:0] n,
    input logic [DW-1:0] d,
    output logic done,
    output logic signed [NW-1:0] q
);

    logic [NW-1:0] dividend;
    logic [NW-1:0] quotient;

    logic [DW-1:0] denominator;
    logic [DW-1:0] remainder_value;

    logic [DW:0] expanded_remainder;
    logic [DW+1:0] subtraction;

    logic negative_result;
    logic quotient_bit;

    logic [6:0] remaining;
    logic running;

    logic [NW-1:0] visible_result;

    always_comb begin

        expanded_remainder = {
            remainder_value,
            dividend[NW-1]
        };

        subtraction =
            {1'b0, expanded_remainder} -
            {2'b00, denominator};

        quotient_bit = !subtraction[DW+1];

        visible_result = dividend | quotient;

    end

    always_ff @(posedge clk) begin

        done <= 1'b0;

        if (start) begin

            negative_result <= n[NW-1];

            dividend <= n[NW-1]
                      ? NW'(-n)
                      : NW'(n);

            quotient        <= '0;
            denominator     <= d;
            remainder_value <= '0;
            remaining       <= 7'(NW);
            running         <= 1'b1;

        end else if (running) begin

            dividend <= dividend << 1;

            quotient <=
                (quotient << 1) | NW'(quotient_bit);

            remainder_value <= quotient_bit
                             ? subtraction[DW-1:0]
                             : expanded_remainder[DW-1:0];

            remaining <= remaining - 1'b1;

            running <= (remaining != 7'd1);
            done    <= (remaining == 7'd1);

        end

    end

    assign q = negative_result
             ? -$signed(visible_result)
             : $signed(visible_result);

endmodule


module seq_isqrt (
    input logic clk,
    input logic start,
    input logic [31:0] v,
    output logic done,
    output logic [15:0] root
);

    logic [31:0] radicand;
    logic [17:0] remainder_value;
    logic [15:0] partial_root;

    logic [4:0] digits_left;
    logic running;

    logic [17:0] incoming;
    logic [17:0] trial;
    logic [18:0] difference;

    logic accepted;

    logic [31:0] visible_root;

    always_comb begin

        incoming =
            (remainder_value << 2) |
            18'(radicand[31:30]);

        trial =
            (18'(partial_root) << 2) |
            18'd1;

        difference =
            {1'b0, incoming} -
            {1'b0, trial};

        accepted = !difference[18];

        visible_root =
            32'(partial_root) << digits_left;

    end

    always_ff @(posedge clk) begin

        done <= 1'b0;

        if (start) begin

            radicand        <= v;
            remainder_value <= '0;
            partial_root    <= '0;
            digits_left     <= 5'd16;
            running         <= 1'b1;

        end else if (running) begin

            if (digits_left != 0) begin

                radicand <= radicand << 2;

                partial_root <= {
                    partial_root[14:0],
                    accepted
                };

                remainder_value <= accepted
                                 ? difference[17:0]
                                 : incoming;

                digits_left <= digits_left - 1'b1;

            end else begin

                running <= 1'b0;
                done    <= 1'b1;

            end

        end

    end

    assign root = visible_root[15:0];

endmodule
