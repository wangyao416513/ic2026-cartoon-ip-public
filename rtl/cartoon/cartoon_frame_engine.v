`timescale 1ns / 1ps

// BRAM-oriented standalone implementation of the nine Cartoon IP modes.
// One 3x3 sample is read every two clocks. A 128x128 frame completes in
// about 0.36 M clocks (7.2 ms at 50 MHz), fast enough for the OV5640 stream.
(* use_dsp = "no" *)
module cartoon_frame_engine #(
    parameter WIDTH = 128,
    parameter HEIGHT = 128,
    parameter ADDR_W = (WIDTH*HEIGHT <= 1) ? 1 : $clog2(WIDTH*HEIGHT)
) (
    input clk, input display_clk, input rst_n,
    input load_we, input [ADDR_W-1:0] load_addr, input [15:0] load_pixel,
    input start, input [3:0] mode, input [10:0] threshold,
    input [2:0] poster_grade, input [15:0] edge_color, input [8:0] strength,
    output reg busy, output reg done,
    output reg frame_valid,
    input [ADDR_W-1:0] display_addr,
    output [15:0] display_input_pixel, output [15:0] display_output_pixel
);
    localparam PIXELS = WIDTH*HEIGHT;
    localparam S_IDLE=0, S_REQ=1, S_USE=2, S_CALC=3, S_STORE=4;
    // The processed image uses front/back banks. The display only reads the
    // completed front bank while the engine writes the other bank.
    wire [ADDR_W-1:0] input_port_a_addr = (load_we && !busy) ? load_addr : sample_addr[ADDR_W-1:0];
    wire [15:0] input_process_q, display_in_q, display_out_q;
    wire [ADDR_W:0] output_write_addr = {(~display_bank), {ADDR_W{1'b0}}} + (py*WIDTH+px);
    wire [ADDR_W:0] output_display_addr = {display_bank_d2, {ADDR_W{1'b0}}} + display_addr;
    reg display_bank, display_valid;
    reg display_bank_d1,display_bank_d2,display_valid_d1,display_valid_d2;
    assign display_input_pixel=display_in_q;
    assign display_output_pixel=display_valid_d2 ? display_out_q : 16'h0000;

    function [7:0] clamp8;
        input integer v;
        begin if(v<0) clamp8=0; else if(v>255) clamp8=255; else clamp8=v[7:0]; end
    endfunction
    function [7:0] r8; input [15:0] p; begin r8={p[15:11],p[15:13]}; end endfunction
    function [7:0] g8; input [15:0] p; begin g8={p[10:5],p[10:9]}; end endfunction
    function [7:0] b8; input [15:0] p; begin b8={p[4:0],p[4:2]}; end endfunction
    function [15:0] rgb565; input [7:0] r,g,b; begin rgb565={r[7:3],g[7:2],b[7:3]}; end endfunction
    function integer weight;
        input [3:0] k;
        begin case(k) 0,2,6,8:weight=1; 1,3,5,7:weight=2; default:weight=4; endcase end
    endfunction
    function integer sx;
        input [3:0] k;
        begin case(k) 0,6:sx=-1; 3:sx=-2; 2,8:sx=1; 5:sx=2; default:sx=0; endcase end
    endfunction
    function integer sy;
        input [3:0] k;
        begin case(k) 0,2:sy=-1; 1:sy=-2; 6,8:sy=1; 7:sy=2; default:sy=0; endcase end
    endfunction
    function [7:0] poster8;
        input [7:0] v; input [2:0] grade;
        begin case(grade)
            0:poster8=(v<128)?0:255;
            1:poster8=(v<64)?0:((v<192)?128:255);
            2:poster8=(v<43)?0:((v<128)?85:((v<213)?170:255));
            3:poster8=(v<26)?0:((v<77)?51:((v<128)?102:((v<179)?153:((v<230)?204:255))));
            4:poster8=(v<18)?0:((v<55)?36:((v<91)?73:((v<128)?109:((v<164)?146:((v<201)?182:((v<237)?219:255))))));
            5:poster8={v[7:4],v[7:4]}; 6:poster8={v[7:3],v[7:5]}; default:poster8={v[7:2],v[7:6]};
        endcase end
    endfunction

    reg [2:0] state;
    reg [7:0] px,py;
    reg [3:0] k;
    integer sample_x,sample_y,sample_addr;
    wire [15:0] sample_pixel = input_process_q;
    integer sum_r,sum_g,sum_b,gx,gy;
    reg [15:0] center_pixel;
    reg [7:0] center_gray,tl_gray;
    reg [7:0] up_r,up_g,up_b,left_r,left_g,left_b,right_r,right_g,right_b,down_r,down_g,down_b;
    wire [7:0] sample_r=r8(sample_pixel), sample_g=g8(sample_pixel), sample_b=b8(sample_pixel);
    wire [7:0] sample_gray=({2'b0,sample_r}+({2'b0,sample_g}<<1)+{2'b0,sample_b})>>2;
    always @* begin
        case(k) 0,3,6:sample_x=(px==0)?0:px-1; 2,5,8:sample_x=(px==WIDTH-1)?WIDTH-1:px+1; default:sample_x=px; endcase
        case(k) 0,1,2:sample_y=(py==0)?0:py-1; 6,7,8:sample_y=(py==HEIGHT-1)?HEIGHT-1:py+1; default:sample_y=py; endcase
        sample_addr=sample_y*WIDTH+sample_x;
    end

    integer blur_r,blur_g,blur_b,edge_mag,sharp_r,sharp_g,sharp_b,emboss;
    integer orig_r,orig_g,orig_b,effect_r,effect_g,effect_b,mix_r,mix_g,mix_b;
    reg [15:0] result_pixel;
    reg [15:0] computed_pixel;
    always @* begin
        blur_r=sum_r>>>4; blur_g=sum_g>>>4; blur_b=sum_b>>>4;
        edge_mag=(gx<0?-gx:gx)+(gy<0?-gy:gy);
        orig_r=r8(center_pixel); orig_g=g8(center_pixel); orig_b=b8(center_pixel);
        sharp_r=orig_r*5-up_r-left_r-right_r-down_r;
        sharp_g=orig_g*5-up_g-left_g-right_g-down_g;
        sharp_b=orig_b*5-up_b-left_b-right_b-down_b;
        emboss=128+center_gray-tl_gray;
        effect_r=orig_r; effect_g=orig_g; effect_b=orig_b;
        case(mode)
            1:begin effect_r=center_gray;effect_g=center_gray;effect_b=center_gray;end
            2:begin effect_r=clamp8(blur_r);effect_g=clamp8(blur_g);effect_b=clamp8(blur_b);end
            3:begin effect_r=clamp8(edge_mag);effect_g=clamp8(edge_mag);effect_b=clamp8(edge_mag);end
            4:begin effect_r=poster8(clamp8(blur_r),poster_grade);effect_g=poster8(clamp8(blur_g),poster_grade);effect_b=poster8(clamp8(blur_b),poster_grade);end
            5:if(edge_mag>threshold)begin effect_r=r8(edge_color);effect_g=g8(edge_color);effect_b=b8(edge_color);end
              else begin effect_r=poster8(clamp8(blur_r),poster_grade);effect_g=poster8(clamp8(blur_g),poster_grade);effect_b=poster8(clamp8(blur_b),poster_grade);end
            6:begin effect_r=clamp8(sharp_r);effect_g=clamp8(sharp_g);effect_b=clamp8(sharp_b);end
            7:begin effect_r=clamp8(emboss);effect_g=clamp8(emboss);effect_b=clamp8(emboss);end
            8:if(center_gray<64)begin effect_r=0;effect_g=clamp8(center_gray*4);effect_b=255;end
              else if(center_gray<128)begin effect_r=0;effect_g=255;effect_b=clamp8(255-(center_gray-64)*4);end
              else if(center_gray<192)begin effect_r=clamp8((center_gray-128)*4);effect_g=255;effect_b=0;end
              else begin effect_r=255;effect_g=clamp8(255-(center_gray-192)*4);effect_b=0;end
            default:begin end
        endcase
        if(mode==0 || strength>=256)begin mix_r=effect_r;mix_g=effect_g;mix_b=effect_b;end
        else if(strength==0)begin mix_r=orig_r;mix_g=orig_g;mix_b=orig_b;end
        else begin
            mix_r=(orig_r*(256-strength)+effect_r*strength+128)>>>8;
            mix_g=(orig_g*(256-strength)+effect_g*strength+128)>>>8;
            mix_b=(orig_b*(256-strength)+effect_b*strength+128)>>>8;
        end
        computed_pixel=rgb565(clamp8(mix_r),clamp8(mix_g),clamp8(mix_b));
    end

    // Explicit RAM wrappers keep the 256x256 stores in block RAM. Port A is
    // shared by upload and filtering; port B continuously serves the LCD.
    frame_buffer_tdp #(.ADDR_W(ADDR_W),.DEPTH(PIXELS)) u_input_frame (
        .clk_a(clk),.en_a((load_we && !busy) || (busy && state==S_REQ)),
        .we_a(load_we && !busy && load_addr<PIXELS),.addr_a(input_port_a_addr),
        .wr_data_a(load_pixel),.rd_data_a(input_process_q),
        .clk_b(display_clk),.en_b(1'b1),.addr_b(display_addr),.rd_data_b(display_in_q));

    frame_buffer_dp #(.ADDR_W(ADDR_W+1),.DEPTH(2*PIXELS)) u_output_frame (
        .wr_clk(clk),.wr_en(busy && state==S_STORE),.wr_addr(output_write_addr),
        .wr_data(result_pixel),.rd_clk(display_clk),.rd_addr(output_display_addr),
        .rd_data(display_out_q));

    // The LCD scanner owns the second BRAM port. Keeping this read entirely
    // in the 25 MHz display domain removes a false synchronous path from the
    // SoC clock into the panel clock.
    always @(posedge display_clk) begin
        if(!rst_n) begin
            display_bank_d1<=1'b0;display_bank_d2<=1'b0;
            display_valid_d1<=1'b0;display_valid_d2<=1'b0;
        end else begin
            display_bank_d1<=display_bank;
            display_bank_d2<=display_bank_d1;
            display_valid_d1<=display_valid;
            display_valid_d2<=display_valid_d1;
        end
    end

    always @(posedge clk) begin
        if(!rst_n)begin state<=S_IDLE;busy<=0;done<=0;px<=0;py<=0;k<=0;sum_r<=0;sum_g<=0;sum_b<=0;gx<=0;gy<=0;
            display_bank<=0;display_valid<=0;frame_valid<=0;result_pixel<=0;end
        else begin
            done<=0;
            case(state)
                S_IDLE:if(start)begin busy<=1;px<=0;py<=0;k<=0;sum_r<=0;sum_g<=0;sum_b<=0;gx<=0;gy<=0;state<=S_REQ;end
                S_REQ:state<=S_USE;
                S_USE:begin
                    sum_r<=sum_r+sample_r*weight(k); sum_g<=sum_g+sample_g*weight(k); sum_b<=sum_b+sample_b*weight(k);
                    gx<=gx+sample_gray*sx(k); gy<=gy+sample_gray*sy(k);
                    if(k==0)tl_gray<=sample_gray;
                    if(k==1)begin up_r<=sample_r;up_g<=sample_g;up_b<=sample_b;end
                    if(k==3)begin left_r<=sample_r;left_g<=sample_g;left_b<=sample_b;end
                    if(k==4)begin center_pixel<=sample_pixel;center_gray<=sample_gray;end
                    if(k==5)begin right_r<=sample_r;right_g<=sample_g;right_b<=sample_b;end
                    if(k==7)begin down_r<=sample_r;down_g<=sample_g;down_b<=sample_b;end
                    if(k==8)state<=S_CALC;else begin k<=k+1'b1;state<=S_REQ;end
                end
                // Register the 31-level filter expression before the BRAM
                // write. S_CALC was already a dedicated pipeline state, so
                // this removes the critical path without adding frame time.
                S_CALC:begin result_pixel<=computed_pixel;state<=S_STORE;end
                S_STORE:begin
                    k<=0;sum_r<=0;sum_g<=0;sum_b<=0;gx<=0;gy<=0;
                    if(px==WIDTH-1)begin px<=0;if(py==HEIGHT-1)begin py<=0;busy<=0;done<=1;state<=S_IDLE;
                        display_bank<=~display_bank;display_valid<=1;frame_valid<=1;end else begin py<=py+1'b1;state<=S_REQ;end end
                    else begin px<=px+1'b1;state<=S_REQ;end
                end
                default:begin state<=S_IDLE;busy<=0;end
            endcase
        end
    end
endmodule
