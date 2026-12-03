// AI-assisted diagnostic display for the Strike-Urbana Nunchuk.
module accel_display #(
    parameter integer SAMPLE_CYCLES = 315000
) (
    input logic clk, rst, game_ce, valid,
    input logic debug_switch,
    input logic [2:0] buttons,
    input logic [9:0] accel_x, accel_y, accel_z,
    output wire [1:0] play_buttons,
    output wire [7:0] left_segments, right_segments,
    output wire [3:0] left_grid, right_grid
);
    localparam integer TIMER_BITS = $clog2(SAMPLE_CYCLES + 1);
    (* ASYNC_REG = "TRUE" *) logic [1:0] debug_sync;
    (* ASYNC_REG = "TRUE" *) logic [2:0] button_meta, button_sync;
    logic [2:0] previous, stable, held;
    wire [2:0] pressed = stable & ~held;
    logic [1:0] axis;
    logic [TIMER_BITS-1:0] sample_timer;
    logic [3:0] sample_index;
    logic [13:0] sums [0:2];
    logic [9:0] averages [0:2];
    logic average_ready;
    wire [9:0] samples [0:2];
    assign samples[0] = accel_x;
    assign samples[1] = accel_y;
    assign samples[2] = accel_z;

    assign play_buttons = debug_sync[1] ? 2'b00 : button_sync[1:0];

    always_ff @(posedge clk) begin
        if (rst) begin
            debug_sync <= 0;
            button_meta <= 0;
            button_sync <= 0;
            previous <= 0;
            stable <= 0;
            held <= '1;
            axis <= 0;
        end else begin
            debug_sync <= {debug_sync[0],debug_switch};
            button_meta <= buttons;
            button_sync <= button_meta;
            if (game_ce) begin
                previous <= button_sync;
                stable <= (stable & (previous ^ button_sync)) | (previous & button_sync);
                held <= stable;
                if (debug_sync[1]) begin
                    if (pressed[0]) axis <= 0;
                    else if (pressed[1]) axis <= 1;
                    else if (pressed[2]) axis <= 2;
                end
            end
        end
    end

    // Take 16 evenly spaced snapshots of the I2C reader's latest values. This
    // makes an exact 200 ms window at 25.2 MHz and avoids a hardware divider.
    wire [13:0] next_sum [0:2];
    for (genvar i=0; i<3; i++) begin : axis_sum
        assign next_sum[i] = sums[i] + {4'b0,samples[i]};
    end
    always_ff @(posedge clk) begin
        if (rst || !valid) begin
            sample_timer <= 0;
            sample_index <= 0;
            average_ready <= 0;
            for (int i=0; i<3; i++) begin sums[i] <= 0; averages[i] <= 0; end
        end else if (sample_timer == TIMER_BITS'(SAMPLE_CYCLES - 1)) begin
            sample_timer <= 0;
            sample_index <= sample_index+1'b1;
            if (sample_index == 15) begin
                for (int i=0; i<3; i++) begin
                    averages[i] <= next_sum[i][13:4];
                    sums[i] <= 0;
                end
                average_ready <= 1;
            end else begin
                for (int i=0; i<3; i++) sums[i] <= next_sum[i];
            end
        end else sample_timer <= sample_timer+1'b1;
    end

    function automatic logic [15:0] decimal_digits(input logic [9:0] value);
        logic [15:0] digits;
        digits = 0;
        for (int k=9; k>=0; k--) begin
            for (int d=0; d<4; d++)
                if (digits[4*d+:4] >= 5) digits[4*d+:4] = digits[4*d+:4]+4'd3;
            digits = {digits[14:0],value[k]};
        end
        return digits;
    endfunction

    wire [15:0] bcd = decimal_digits(averages[axis]);
    wire [3:0] left_digit [4], right_digit [4];
    wire [3:0] driver_left_grid, driver_right_grid;
    assign left_digit[0] = !valid ? 4'hE : 4'hA + {2'b0,axis};
    assign left_digit[1] = 0;
    assign left_digit[2] = 0;
    assign left_digit[3] = 0;
    assign right_digit[0] = bcd[15:12];
    assign right_digit[1] = bcd[11:8];
    assign right_digit[2] = bcd[7:4];
    assign right_digit[3] = bcd[3:0];
    // The Lab 5 common-anode driver selects digit 0 with active-low grid bit 0.
    assign left_grid = driver_left_grid | 4'b1110;
    assign right_grid = valid && average_ready ? driver_right_grid : 4'b1111;
    hex_driver left_driver (.clk(clk), .reset(rst), .in(left_digit),
        .hex_seg(left_segments), .hex_grid(driver_left_grid));
    hex_driver right_driver (.clk(clk), .reset(rst), .in(right_digit),
        .hex_seg(right_segments), .hex_grid(driver_right_grid));
endmodule
