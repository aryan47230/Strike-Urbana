// Strike-Urbana button synchroniser (hex displays held dark since rev12).
// Rewritten by the team from an AI-assisted draft.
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

    (* ASYNC_REG = "TRUE" *) logic [3:0] input_stage;
    (* ASYNC_REG = "TRUE" *) logic [3:0] stable_stage;

    always_ff @(posedge clk) begin
        input_stage  <= rst ? 4'b0000 : {debug_switch, buttons};
        stable_stage <= rst ? 4'b0000 : input_stage;
    end

    assign play_buttons = stable_stage[1:0] 
                        & {2{~stable_stage[3]}};

    assign {
        left_segments,
        right_segments,
        left_grid,
        right_grid
    } = 24'hFFFFFF;

endmodule
