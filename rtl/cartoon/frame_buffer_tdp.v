`timescale 1ns / 1ps

// True dual-port RGB565 frame store. Port A can read or write in the SoC
// clock domain; port B is a read-only LCD scan port with an independent clock.
module frame_buffer_tdp #(
    parameter ADDR_W = 16,
    parameter DEPTH = (1 << ADDR_W)
) (
    input                       clk_a,
    input                       en_a,
    input                       we_a,
    input      [ADDR_W-1:0]     addr_a,
    input      [15:0]           wr_data_a,
    output reg [15:0]           rd_data_a,
    input                       clk_b,
    input                       en_b,
    input      [ADDR_W-1:0]     addr_b,
    output reg [15:0]           rd_data_b
);
    (* ram_style = "block" *) reg [15:0] memory [0:DEPTH-1];

    always @(posedge clk_a) begin
        if (en_a) begin
            if (we_a)
                memory[addr_a] <= wr_data_a;
            rd_data_a <= memory[addr_a];
        end
    end

    always @(posedge clk_b) begin
        if (en_b)
            rd_data_b <= memory[addr_b];
    end
endmodule
