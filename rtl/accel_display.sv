// AI-assisted diagnostic display for the Strike-Urbana Nunchuk.
// rev12: the 7-segment accelerometer readout was removed to free LUTs for Chaos mode. The module
// keeps its ports (and the XDC pins) and still synchronises the play buttons; the displays stay dark.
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
    (* ASYNC_REG = "TRUE" *) logic [1:0] debug_sync;
    (* ASYNC_REG = "TRUE" *) logic [2:0] button_meta, button_sync;

    // SW (debug_switch) still mutes the play buttons, as before
    assign play_buttons = debug_sync[1] ? 2'b00 : button_sync[1:0];

    always_ff @(posedge clk) begin
        if (rst) begin
            debug_sync <= 0;
            button_meta <= 0;
            button_sync <= 0;
        end else begin
            debug_sync <= {debug_sync[0], debug_switch};
            button_meta <= buttons;
            button_sync <= button_meta;
        end
    end

    // displays off: the common-anode grid is active low
    assign left_segments = 8'hFF;
    assign right_segments = 8'hFF;
    assign left_grid = 4'b1111;
    assign right_grid = 4'b1111;
endmodule
