`timescale 1ns / 1ps

module cartoon_accel_tb;
localparam MAX_W = 4;
localparam MAX_H = 4;
localparam IMAGE_BASE = 16'h8000;

reg clk = 1'b0;
reg resetn = 1'b0;
reg [4:0] s_awid = 5'b0;
reg [31:0] s_awaddr = 32'b0;
reg [7:0] s_awlen = 8'b0;
reg s_awvalid = 1'b0;
wire s_awready;
reg [31:0] s_wdata = 32'b0;
reg [3:0] s_wstrb = 4'hf;
reg s_wlast = 1'b1;
reg s_wvalid = 1'b0;
wire s_wready;
wire [4:0] s_bid;
wire [1:0] s_bresp;
wire s_bvalid;
reg s_bready = 1'b0;
reg [4:0] s_arid = 5'b0;
reg [31:0] s_araddr = 32'b0;
reg [7:0] s_arlen = 8'b0;
reg s_arvalid = 1'b0;
wire s_arready;
wire [4:0] s_rid;
wire [31:0] s_rdata;
wire [1:0] s_rresp;
wire s_rlast;
wire s_rvalid;
reg s_rready = 1'b0;
reg [13:0] video_addr = 14'b0;
wire [15:0] video_input_pixel;
wire [15:0] video_output_pixel;
wire video_enable;
wire [7:0] image_width;
wire [7:0] image_height;
wire [3:0] active_mode;

reg [15:0] source_pixels [0:15];
integer failures = 0;
integer i;
integer timeout_count;
reg [31:0] read_value;

always #5 clk = ~clk;

cartoon_accel #(
    .MAX_W(MAX_W),
    .MAX_H(MAX_H)
) dut (
    .aclk(clk),
    .aresetn(resetn),
    .s_awid(s_awid),
    .s_awaddr(s_awaddr),
    .s_awlen(s_awlen),
    .s_awvalid(s_awvalid),
    .s_awready(s_awready),
    .s_wdata(s_wdata),
    .s_wstrb(s_wstrb),
    .s_wlast(s_wlast),
    .s_wvalid(s_wvalid),
    .s_wready(s_wready),
    .s_bid(s_bid),
    .s_bresp(s_bresp),
    .s_bvalid(s_bvalid),
    .s_bready(s_bready),
    .s_arid(s_arid),
    .s_araddr(s_araddr),
    .s_arlen(s_arlen),
    .s_arvalid(s_arvalid),
    .s_arready(s_arready),
    .s_rid(s_rid),
    .s_rdata(s_rdata),
    .s_rresp(s_rresp),
    .s_rlast(s_rlast),
    .s_rvalid(s_rvalid),
    .s_rready(s_rready),
    .video_addr(video_addr),
    .video_input_pixel(video_input_pixel),
    .video_output_pixel(video_output_pixel),
    .video_enable(video_enable),
    .image_width(image_width),
    .image_height(image_height),
    .active_mode(active_mode)
);

task check;
    input condition;
    input [255:0] label;
begin
    if (!condition) begin
        failures = failures + 1;
        $display("[CARTOON_UNIT] FAIL: %0s", label);
    end
end
endtask

task axi_write;
    input [15:0] address;
    input [31:0] data;
begin
    @(negedge clk);
    s_awid = 5'h12;
    s_awaddr = {16'b0, address};
    s_awlen = 8'b0;
    s_awvalid = 1'b1;
    while (!s_awready) @(posedge clk);
    @(posedge clk);
    @(negedge clk);
    s_awvalid = 1'b0;

    s_wdata = data;
    s_wstrb = 4'hf;
    s_wlast = 1'b1;
    s_wvalid = 1'b1;
    while (!s_wready) @(posedge clk);
    @(posedge clk);
    @(negedge clk);
    s_wvalid = 1'b0;

    while (!s_bvalid) @(posedge clk);
    #1;
    check(s_bresp == 2'b00, "AXI write response");
    check(s_bid == 5'h12, "AXI write ID");
    s_bready = 1'b1;
    @(posedge clk);
    @(negedge clk);
    s_bready = 1'b0;
end
endtask

task axi_read;
    input [15:0] address;
    output [31:0] data;
begin
    @(negedge clk);
    s_arid = 5'h0d;
    s_araddr = {16'b0, address};
    s_arlen = 8'b0;
    s_arvalid = 1'b1;
    while (!s_arready) @(posedge clk);
    @(posedge clk);
    @(negedge clk);
    s_arvalid = 1'b0;
    while (!s_rvalid) @(posedge clk);
    #1;
    data = s_rdata;
    check(s_rresp == 2'b00, "AXI read response");
    check(s_rid == 5'h0d, "AXI read ID");
    check(s_rlast, "AXI read last");
    s_rready = 1'b1;
    @(posedge clk);
    @(negedge clk);
    s_rready = 1'b0;
end
endtask

task wait_for_done;
begin
    timeout_count = 0;
    while (!video_enable && timeout_count < 1000) begin
        @(posedge clk);
        timeout_count = timeout_count + 1;
    end
    check(video_enable, "processing timeout");
end
endtask

task check_video_pixel;
    input integer index;
    input [15:0] expected_input;
    input [15:0] expected_output;
begin
    @(negedge clk);
    video_addr = index[13:0];
    @(posedge clk);
    #1;
    if (video_input_pixel !== expected_input) begin
        failures = failures + 1;
        $display("[CARTOON_UNIT] FAIL: input pixel %0d got=%04x expected=%04x",
                 index, video_input_pixel, expected_input);
    end
    if (video_output_pixel !== expected_output) begin
        failures = failures + 1;
        $display("[CARTOON_UNIT] FAIL: output pixel %0d got=%04x expected=%04x",
                 index, video_output_pixel, expected_output);
    end
end
endtask

initial begin
    source_pixels[0]  = 16'hf800;
    source_pixels[1]  = 16'h07e0;
    source_pixels[2]  = 16'h001f;
    source_pixels[3]  = 16'hffff;
    source_pixels[4]  = 16'h0000;
    source_pixels[5]  = 16'hffe0;
    source_pixels[6]  = 16'h07ff;
    source_pixels[7]  = 16'hf81f;
    source_pixels[8]  = 16'h1234;
    source_pixels[9]  = 16'h5678;
    source_pixels[10] = 16'h9abc;
    source_pixels[11] = 16'hdef0;
    source_pixels[12] = 16'h1111;
    source_pixels[13] = 16'h2222;
    source_pixels[14] = 16'h3333;
    source_pixels[15] = 16'h4444;

    repeat (4) @(posedge clk);
    resetn = 1'b1;
    repeat (2) @(posedge clk);

    check(image_width == MAX_W, "image width");
    check(image_height == MAX_H, "image height");
    axi_read(16'h0000, read_value);
    check(read_value == 32'h4341_5254, "IP identifier");
    axi_read(16'h0004, read_value);
    check(read_value == 32'h0001_0100, "IP version");
    axi_read(16'h0024, read_value);
    check(read_value == 32'h0004_0004, "image size register");
    axi_read(16'h0028, read_value);
    check(read_value == 32'h0000_01ff, "mode capability register");

    for (i = 0; i < 8; i = i + 1) begin
        axi_write(IMAGE_BASE + i * 4,
                  {source_pixels[i * 2 + 1], source_pixels[i * 2]});
    end
    axi_write(16'h0010, 32'd0);
    axi_write(16'h0008, 32'd1);
    wait_for_done();
    check(active_mode == 4'd0, "original mode active");
    axi_read(16'h0020, read_value);
    check(read_value == 32'd337, "cycle count for 4x4 frame");
    for (i = 0; i < 16; i = i + 1)
        check_video_pixel(i, source_pixels[i], source_pixels[i]);

    axi_write(16'h0008, 32'd2);
    check(!video_enable, "clear done status");
    for (i = 0; i < 8; i = i + 1)
        axi_write(IMAGE_BASE + i * 4, 32'hf800_f800);
    axi_write(16'h0010, 32'd1);
    axi_write(16'h0008, 32'd1);
    wait_for_done();
    check(active_mode == 4'd1, "grayscale mode active");
    for (i = 0; i < 16; i = i + 1)
        check_video_pixel(i, 16'hf800, 16'h39e7);

    if (failures == 0)
        $display("[CARTOON_UNIT] PASS: AXI, original/grayscale filters, video BRAM, status and cycles");
    else
        $display("[CARTOON_UNIT] FAIL: %0d checks failed", failures);
    $finish(failures != 0);
end
endmodule
