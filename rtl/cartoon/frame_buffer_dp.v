`timescale 1ns / 1ps

// 256x256 RGB565 true dual-port frame store.  The independent write/read
// clocks make camera PCLK to SoC-clock transfer explicit and BRAM-friendly.
module frame_buffer_dp #(
    parameter ADDR_W=16,
    parameter DEPTH=(1 << ADDR_W)
)(
    input wr_clk,input wr_en,input [ADDR_W-1:0] wr_addr,input [15:0] wr_data,
    input rd_clk,input [ADDR_W-1:0] rd_addr,output reg [15:0] rd_data
);
    (* ram_style="block" *) reg [15:0] memory[0:DEPTH-1];
    always @(posedge wr_clk) if(wr_en) memory[wr_addr]<=wr_data;
    always @(posedge rd_clk) rd_data<=memory[rd_addr];
endmodule
