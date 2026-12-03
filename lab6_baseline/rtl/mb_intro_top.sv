
`timescale 1ns / 1ps
//mb_intro_top
//
//Replacement block diagram wrapper file and top level for use with ECE 385
//MicroBlaze introduction tutorial. Note that this instances only the block
//design with no additional logic. You will have to modify this for future labs
//to instantiate additional logic.
//
//Distribution starting with Fall 2023 semester
//modified 7/25/2023 - Zuofu

module mb_intro_top
   (input  logic clk,
    output logic [15:0] led,
    input  logic [15:0] sw,
    input  logic [3:0] btn,
    output logic uart_rxd,
    input  logic uart_txd);

  microblaze mb_block_i
       (.clk_100MHz(clk),
        .gpio_rtl_0_tri_o(led),
        .gpio_rtl_1_tri_i(sw),
        .gpio_rtl_2_tri_i(btn[1]),
        .reset_rtl_0(~btn[0]),
        .uart_rtl_0_rxd(uart_txd),
        .uart_rtl_0_txd(uart_rxd));

endmodule
