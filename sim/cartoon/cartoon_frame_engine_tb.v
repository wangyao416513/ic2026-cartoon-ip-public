`timescale 1ns / 1ps
module tb_cartoon_frame_engine;
    reg clk=0; reg display_clk=0; always #5 clk=~clk; always #7 display_clk=~display_clk;
    reg rst_n=0, load_we=0, start=0;
    reg [5:0] load_addr=0, display_addr=0;
    reg [15:0] load_pixel=0;
    reg [3:0] mode=0;
    wire busy, done;
    wire [15:0] in_pixel, out_pixel;
    cartoon_frame_engine #(.WIDTH(8),.HEIGHT(8)) dut (
        .clk(clk),.display_clk(display_clk),.rst_n(rst_n),.load_we(load_we),.load_addr(load_addr),.load_pixel(load_pixel),
        .start(start),.mode(mode),.threshold(11'd40),.poster_grade(3'd4),
        .edge_color(16'h07e0),.strength(9'd256),.busy(busy),.done(done),
        .display_addr(display_addr),.display_input_pixel(in_pixel),.display_output_pixel(out_pixel)
    );
    integer i, m, timeout;
    initial begin
        repeat (3) @(posedge clk); rst_n=1;
        for (i=0;i<64;i=i+1) begin
            @(negedge clk); load_we=1; load_addr=i; load_pixel={i[5:1],i[5:0],i[5:1]};
        end
        @(negedge clk); load_we=0;
        for (m=0;m<9;m=m+1) begin
            @(posedge clk); mode=m; start=1;
            @(posedge clk); start=0;
            timeout=0; while (!done && timeout<5000) begin @(posedge clk); timeout=timeout+1; end
            if (!done || busy) begin $display("[CARTOON_ENGINE] FAIL mode=%0d timeout=%0d",m,timeout); $finish; end
            display_addr=27; @(posedge clk); #1;
            $display("[CARTOON_ENGINE] mode=%0d pixel=%h",m,out_pixel);
            if (^out_pixel === 1'bx) begin $display("[CARTOON_ENGINE] FAIL X output mode=%0d",m); $finish; end
        end
        $display("[CARTOON_ENGINE] PASS all nine modes");
        $finish;
    end
endmodule
