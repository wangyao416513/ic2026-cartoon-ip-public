`timescale 1ns / 1ps


(* use_dsp = "no" *)
module cartoon_accel #(
    parameter MAX_W = 128,
    parameter MAX_H = 128
)(
    input              aclk,
    input              aresetn,

    input      [4:0]   s_awid,
    input      [31:0]  s_awaddr,
    input      [7:0]   s_awlen,
    input              s_awvalid,
    output             s_awready,
    input      [31:0]  s_wdata,
    input      [3:0]   s_wstrb,
    input              s_wlast,
    input              s_wvalid,
    output             s_wready,
    output reg [4:0]   s_bid,
    output     [1:0]   s_bresp,
    output reg         s_bvalid,
    input              s_bready,

    input      [4:0]   s_arid,
    input      [31:0]  s_araddr,
    input      [7:0]   s_arlen,
    input              s_arvalid,
    output             s_arready,
    output reg [4:0]   s_rid,
    output reg [31:0]  s_rdata,
    output     [1:0]   s_rresp,
    output             s_rlast,
    output reg         s_rvalid,
    input              s_rready,

    input      [13:0]  video_addr,
    output     [15:0]  video_input_pixel,
    output     [15:0]  video_output_pixel,
    output             video_enable,
    output     [7:0]   image_width,
    output     [7:0]   image_height,
    output     [3:0]   active_mode
);

    localparam [31:0] IP_ID      = 32'h4341_5254; // "CART"
    localparam [31:0] IP_VERSION = 32'h0001_0100;
    localparam integer PIXELS = MAX_W * MAX_H;
    localparam integer IMAGE_WORDS = (PIXELS + 1) / 2;
    localparam integer IMAGE_BYTES = PIXELS * 2;

    localparam [15:0] REG_ID        = 16'h0000;
    localparam [15:0] REG_VERSION   = 16'h0004;
    localparam [15:0] REG_CONTROL   = 16'h0008;
    localparam [15:0] REG_STATUS    = 16'h000c;
    localparam [15:0] REG_MODE      = 16'h0010;
    localparam [15:0] REG_THRESHOLD = 16'h0014;
    localparam [15:0] REG_POSTER    = 16'h0018;
    localparam [15:0] REG_EDGE_CLR  = 16'h001c;
    localparam [15:0] REG_CYCLES    = 16'h0020;
    localparam [15:0] REG_SIZE      = 16'h0024;
    localparam [15:0] REG_CAPS      = 16'h0028;
    localparam [15:0] REG_STRENGTH  = 16'h002c;
    localparam [15:0] IMAGE_BASE    = 16'h8000;


    (* ram_style = "block" *) reg [31:0] input_engine [0:IMAGE_WORDS-1];
    (* ram_style = "block" *) reg [31:0] input_video  [0:IMAGE_WORDS-1];
    (* ram_style = "block" *) reg [31:0] output_mem   [0:IMAGE_WORDS-1];

    reg [3:0] mode_reg;
    reg [10:0] threshold_reg;

    reg [2:0] poster_grade_reg;
    reg [15:0] edge_color_reg;
    reg [8:0] strength_reg;
    reg busy, done, error;
    reg [31:0] cycle_count;

    assign image_width  = MAX_W[7:0];
    assign image_height = MAX_H[7:0];
    assign active_mode  = mode_reg;
    assign video_enable = done & ~error;

    function [31:0] merge_wstrb;
        input [31:0] old_word;
        input [31:0] new_word;
        input [3:0] strobe;
        begin
            merge_wstrb = old_word;
            if (strobe[0]) merge_wstrb[7:0]   = new_word[7:0];
            if (strobe[1]) merge_wstrb[15:8]  = new_word[15:8];
            if (strobe[2]) merge_wstrb[23:16] = new_word[23:16];
            if (strobe[3]) merge_wstrb[31:24] = new_word[31:24];
        end
    endfunction

    function [15:0] select_half;
        input [31:0] word;
        input lane;
        begin select_half = lane ? word[31:16] : word[15:0]; end
    endfunction

    function [31:0] replace_half;
        input [31:0] word;
        input lane;
        input [15:0] value;
        begin
            replace_half = word;
            if (lane) replace_half[31:16] = value;
            else      replace_half[15:0]  = value;
        end
    endfunction

    function [7:0] clamp8;
        input integer value;
        begin
            if (value < 0) clamp8 = 8'd0;
            else if (value > 255) clamp8 = 8'd255;
            else clamp8 = value[7:0];
        end
    endfunction

    function [7:0] poster8;
        input [7:0] value;
        input [2:0] grade;
        begin

            case (grade)
                3'd0: poster8 = (value < 8'd128) ? 8'd0 : 8'd255;
                3'd1: begin
                    if (value < 8'd64) poster8 = 8'd0;
                    else if (value < 8'd192) poster8 = 8'd128;
                    else poster8 = 8'd255;
                end
                3'd2: begin
                    if (value < 8'd43) poster8 = 8'd0;
                    else if (value < 8'd128) poster8 = 8'd85;
                    else if (value < 8'd213) poster8 = 8'd170;
                    else poster8 = 8'd255;
                end
                3'd3: begin
                    if (value < 8'd26) poster8 = 8'd0;
                    else if (value < 8'd77) poster8 = 8'd51;
                    else if (value < 8'd128) poster8 = 8'd102;
                    else if (value < 8'd179) poster8 = 8'd153;
                    else if (value < 8'd230) poster8 = 8'd204;
                    else poster8 = 8'd255;
                end
                3'd4: begin
                    if (value < 8'd18) poster8 = 8'd0;
                    else if (value < 8'd55) poster8 = 8'd36;
                    else if (value < 8'd91) poster8 = 8'd73;
                    else if (value < 8'd128) poster8 = 8'd109;
                    else if (value < 8'd164) poster8 = 8'd146;
                    else if (value < 8'd201) poster8 = 8'd182;
                    else if (value < 8'd237) poster8 = 8'd219;
                    else poster8 = 8'd255;
                end
                3'd5: poster8 = {value[7:4], value[7:4]};
                3'd6: poster8 = {value[7:3], value[7:5]};
                default: poster8 = {value[7:2], value[7:6]};
            endcase
        end
    endfunction

    function [15:0] pack565;
        input [7:0] red;
        input [7:0] green;
        input [7:0] blue;
        begin pack565 = {red[7:3], green[7:2], blue[7:3]}; end
    endfunction

    function integer gauss_weight;
        input [3:0] index;
        begin
            case (index)
                0,2,6,8: gauss_weight = 1;
                1,3,5,7: gauss_weight = 2;
                default: gauss_weight = 4;
            endcase
        end
    endfunction

    function integer sobel_x;
        input [3:0] index;
        begin
            case (index)
                0,6: sobel_x = -1;
                3:   sobel_x = -2;
                2,8: sobel_x = 1;
                5:   sobel_x = 2;
                default: sobel_x = 0;
            endcase
        end
    endfunction

    function integer sobel_y;
        input [3:0] index;
        begin
            case (index)
                0,2: sobel_y = -1;
                1:   sobel_y = -2;
                6,8: sobel_y = 1;
                7:   sobel_y = 2;
                default: sobel_y = 0;
            endcase
        end
    endfunction

    reg aw_hold, w_hold;
    reg [4:0] awid_hold;
    reg [15:0] awaddr_hold;
    reg [7:0] awlen_hold;
    reg [31:0] wdata_hold;
    reg [3:0] wstrb_hold;
    wire write_commit = aw_hold & w_hold & ~s_bvalid;
    wire start_request = write_commit && (awlen_hold == 0) &&
                         (awaddr_hold == REG_CONTROL) && wdata_hold[0];
    wire clear_request = write_commit && (awlen_hold == 0) &&
                         (awaddr_hold == REG_CONTROL) && wdata_hold[1];

    assign s_awready = ~aw_hold & ~s_bvalid;
    assign s_wready  = ~w_hold & ~s_bvalid;
    assign s_bresp   = (awlen_hold == 0) ? 2'b00 : 2'b10;
    assign s_arready = ~s_rvalid;
    assign s_rresp   = (s_arlen == 0) ? 2'b00 : 2'b10;
    assign s_rlast   = 1'b1;

    integer axi_word;
    always @(posedge aclk) begin
        if (!aresetn) begin
            aw_hold <= 1'b0;
            w_hold <= 1'b0;
            s_bvalid <= 1'b0;
            s_bid <= 5'd0;
            mode_reg <= 4'd5;
            threshold_reg <= 11'd100;
            poster_grade_reg <= 3'd4;
            edge_color_reg <= 16'h0000;
            strength_reg <= 9'd256;
        end else begin
            if (s_awvalid & s_awready) begin
                aw_hold <= 1'b1;
                awid_hold <= s_awid;
                awaddr_hold <= s_awaddr[15:0];
                awlen_hold <= s_awlen;
            end
            if (s_wvalid & s_wready) begin
                w_hold <= 1'b1;
                wdata_hold <= s_wdata;
                wstrb_hold <= s_wstrb;
            end
            if (write_commit) begin
                aw_hold <= 1'b0;
                w_hold <= 1'b0;
                s_bvalid <= 1'b1;
                s_bid <= awid_hold;
                if ((awlen_hold == 0) && !busy) begin
                    case (awaddr_hold)
                        REG_MODE:      mode_reg <= wdata_hold[3:0];
                        REG_THRESHOLD: threshold_reg <= wdata_hold[10:0];
                        REG_POSTER:    poster_grade_reg <= wdata_hold[2:0];
                        REG_EDGE_CLR: edge_color_reg <= wdata_hold[15:0];
                        REG_STRENGTH: begin
                            if (wdata_hold[8:0] > 256) strength_reg <= 9'd256;
                            else strength_reg <= wdata_hold[8:0];
                        end
                    endcase
                    if ((awaddr_hold >= IMAGE_BASE) &&
                        (awaddr_hold < IMAGE_BASE + IMAGE_BYTES)) begin
                        axi_word = (awaddr_hold - IMAGE_BASE) >> 2;
                
                        input_engine[axi_word] <= wdata_hold;
                        input_video[axi_word]  <= wdata_hold;
                    end
                end
            end
            if (s_bvalid & s_bready) s_bvalid <= 1'b0;
        end
    end

    always @(posedge aclk) begin
        if (!aresetn) begin
            s_rvalid <= 1'b0;
            s_rid <= 5'd0;
            s_rdata <= 32'd0;
        end else begin
            if (s_arvalid & s_arready) begin
                s_rvalid <= 1'b1;
                s_rid <= s_arid;
                case (s_araddr[15:0])
                    REG_ID:        s_rdata <= IP_ID;
                    REG_VERSION:   s_rdata <= IP_VERSION;
                    REG_STATUS:    s_rdata <= {29'd0, error, done, busy};
                    REG_MODE:      s_rdata <= {28'd0, mode_reg};
                    REG_THRESHOLD: s_rdata <= {21'd0, threshold_reg};
                    REG_POSTER:    s_rdata <= {29'd0, poster_grade_reg};
                    REG_EDGE_CLR:  s_rdata <= {16'd0, edge_color_reg};
                    REG_CYCLES:    s_rdata <= cycle_count;
                    REG_SIZE:      s_rdata <= {8'd0, MAX_H[7:0], 8'd0, MAX_W[7:0]};
                    REG_CAPS:      s_rdata <= 32'h0000_01ff; // modes 0..8
                    REG_STRENGTH:  s_rdata <= {23'd0, strength_reg};
                    default:       s_rdata <= 32'd0;
                endcase
            end else if (s_rvalid & s_rready) begin
                s_rvalid <= 1'b0;
            end
        end
    end


    reg [31:0] video_input_word, video_output_word;
    reg video_lane;
    always @(posedge aclk) begin
        video_input_word  <= input_video[video_addr[13:1]];
        video_output_word <= output_mem[video_addr[13:1]];
        video_lane <= video_addr[0];
    end
    assign video_input_pixel  = select_half(video_input_word, video_lane);
    assign video_output_pixel = select_half(video_output_word, video_lane);


    localparam [2:0] ST_IDLE=0, ST_REQ=1, ST_USE=2, ST_CALC=3,
                     ST_STORE=4, ST_DONE=5, ST_BLEND=6;
    reg [2:0] state;
    reg [6:0] px, py;
    reg [3:0] kernel_index;
    reg [31:0] sample_word;
    reg sample_lane;
    integer sample_x, sample_y, sample_address;
    integer sum_r, sum_g, sum_b;
    integer gx_acc, gy_acc;
    reg [15:0] center_pixel;
    reg [7:0] center_gray, tl_gray;
    reg [7:0] up_r, up_g, up_b;
    reg [7:0] left_r, left_g, left_b;
    reg [7:0] right_r, right_g, right_b;
    reg [7:0] down_r, down_g, down_b;

    wire [15:0] sample_pixel = select_half(sample_word, sample_lane);
    wire [7:0] sample_r = {sample_pixel[15:11], sample_pixel[15:13]};
    wire [7:0] sample_g = {sample_pixel[10:5],  sample_pixel[10:9]};
    wire [7:0] sample_b = {sample_pixel[4:0],   sample_pixel[4:2]};
    wire [9:0] sample_gray_wide = {2'b0,sample_r} + ({2'b0,sample_g} << 1) + {2'b0,sample_b};
    wire [7:0] sample_gray = sample_gray_wide[9:2];

    always @* begin
        case (kernel_index)
            0,3,6: sample_x = (px == 0) ? 0 : px - 1;
            2,5,8: sample_x = (px == MAX_W-1) ? MAX_W-1 : px + 1;
            default: sample_x = px;
        endcase
        case (kernel_index)
            0,1,2: sample_y = (py == 0) ? 0 : py - 1;
            6,7,8: sample_y = (py == MAX_H-1) ? MAX_H-1 : py + 1;
            default: sample_y = py;
        endcase
        sample_address = sample_y * MAX_W + sample_x;
    end

    integer blur_r, blur_g, blur_b, edge_mag;
    integer blur_r8, blur_g8, blur_b8, blur_max, blur_min, blur_luma;
    integer sharp_r, sharp_g, sharp_b, emboss_value;
    reg [7:0] poster_r, poster_g, poster_b, poster_gray;
    reg [7:0] effect_r, effect_g, effect_b;
    reg [7:0] effect_r_q, effect_g_q, effect_b_q;
    reg [7:0] original_r_q, original_g_q, original_b_q;
    reg [7:0] result_r, result_g, result_b;
    reg [15:0] result_pixel_comb;
    reg [15:0] result_pixel_q;
    integer original_r, original_g, original_b;
    always @* begin
        blur_r = sum_r >>> 4;
        blur_g = sum_g >>> 4;
        blur_b = sum_b >>> 4;
        blur_r8 = clamp8(blur_r);
        blur_g8 = clamp8(blur_g);
        blur_b8 = clamp8(blur_b);
        blur_max = blur_r8;
        if (blur_g8 > blur_max) blur_max = blur_g8;
        if (blur_b8 > blur_max) blur_max = blur_b8;
        blur_min = blur_r8;
        if (blur_g8 < blur_min) blur_min = blur_g8;
        if (blur_b8 < blur_min) blur_min = blur_b8;
        blur_luma = (blur_r8 + (blur_g8 << 1) + blur_b8) >>> 2;
        poster_r = poster8(blur_r8, poster_grade_reg);
        poster_g = poster8(blur_g8, poster_grade_reg);
        poster_b = poster8(blur_b8, poster_grade_reg);
        poster_gray = poster8(blur_luma[7:0], poster_grade_reg);
    
        if ((blur_max - blur_min) <= 32) begin
            poster_r = poster_gray;
            poster_g = poster_gray;
            poster_b = poster_gray;
        end
        edge_mag = (gx_acc < 0 ? -gx_acc : gx_acc) +
                   (gy_acc < 0 ? -gy_acc : gy_acc);
        sharp_r = ({center_pixel[15:11],center_pixel[15:13]} * 5) - up_r - left_r - right_r - down_r;
        sharp_g = ({center_pixel[10:5], center_pixel[10:9]}  * 5) - up_g - left_g - right_g - down_g;
        sharp_b = ({center_pixel[4:0],  center_pixel[4:2]}    * 5) - up_b - left_b - right_b - down_b;
        emboss_value = 128 + center_gray - tl_gray;
        original_r = {center_pixel[15:11],center_pixel[15:13]};
        original_g = {center_pixel[10:5], center_pixel[10:9]};
        original_b = {center_pixel[4:0],  center_pixel[4:2]};
        effect_r = 0; effect_g = 0; effect_b = 0;
        case (mode_reg)
            0: begin
                effect_r = original_r;
                effect_g = original_g;
                effect_b = original_b;
            end
            1: begin effect_r=center_gray; effect_g=center_gray; effect_b=center_gray; end
            2: begin effect_r=clamp8(blur_r); effect_g=clamp8(blur_g); effect_b=clamp8(blur_b); end
            3: begin
                effect_r=clamp8(edge_mag); effect_g=clamp8(edge_mag); effect_b=clamp8(edge_mag);
            end
            4: begin
                effect_r=poster_r;
                effect_g=poster_g;
                effect_b=poster_b;
            end
            5: begin
                if (edge_mag > threshold_reg) begin
                    effect_r={edge_color_reg[15:11],edge_color_reg[15:13]};
                    effect_g={edge_color_reg[10:5],edge_color_reg[10:9]};
                    effect_b={edge_color_reg[4:0],edge_color_reg[4:2]};
                end else begin
                    effect_r=poster_r;
                    effect_g=poster_g;
                    effect_b=poster_b;
                end
            end
            6: begin effect_r=clamp8(sharp_r); effect_g=clamp8(sharp_g); effect_b=clamp8(sharp_b); end
            7: begin
                effect_r=clamp8(emboss_value); effect_g=clamp8(emboss_value); effect_b=clamp8(emboss_value);
            end
            8: begin
         
                if (center_gray < 64) begin effect_r=0; effect_g=clamp8(center_gray*4); effect_b=255; end
                else if (center_gray < 128) begin effect_r=0; effect_g=255; effect_b=clamp8(255-(center_gray-64)*4); end
                else if (center_gray < 192) begin effect_r=clamp8((center_gray-128)*4); effect_g=255; effect_b=0; end
                else begin effect_r=255; effect_g=clamp8(255-(center_gray-192)*4); effect_b=0; end
            end
            default: begin effect_r=8'hff; effect_g=0; effect_b=8'hff; end
        endcase

        if ((mode_reg == 0) || (strength_reg >= 256)) begin
            result_r = effect_r_q; result_g = effect_g_q; result_b = effect_b_q;
        end else if (strength_reg == 0) begin
            result_r = original_r_q; result_g = original_g_q; result_b = original_b_q;
        end else begin
            result_r = clamp8((original_r_q * (256-strength_reg) + effect_r_q * strength_reg + 128) >>> 8);
            result_g = clamp8((original_g_q * (256-strength_reg) + effect_g_q * strength_reg + 128) >>> 8);
            result_b = clamp8((original_b_q * (256-strength_reg) + effect_b_q * strength_reg + 128) >>> 8);
        end
        result_pixel_comb = pack565(result_r,result_g,result_b);
    end

    integer out_word_index;
    reg [15:0] pending_pixel;
    always @(posedge aclk) begin
        if (!aresetn) begin
            state <= ST_IDLE;
            busy <= 1'b0;
            done <= 1'b0;
            error <= 1'b0;
            cycle_count <= 0;
            px <= 0; py <= 0; kernel_index <= 0;
        end else begin
            if (clear_request && !busy) begin
                done <= 1'b0;
                error <= 1'b0;
            end
            if (busy) cycle_count <= cycle_count + 1;
            case (state)
                ST_IDLE: if (start_request) begin
                    busy <= 1'b1; done <= 1'b0; error <= 1'b0;
                    cycle_count <= 0; px <= 0; py <= 0; kernel_index <= 0;
                    sum_r <= 0; sum_g <= 0; sum_b <= 0; gx_acc <= 0; gy_acc <= 0;
                    state <= ST_REQ;
                end
                ST_REQ: begin
                    sample_word <= input_engine[sample_address >> 1];
                    sample_lane <= sample_address[0];
                    state <= ST_USE;
                end
                ST_USE: begin
                    sum_r <= sum_r + sample_r * gauss_weight(kernel_index);
                    sum_g <= sum_g + sample_g * gauss_weight(kernel_index);
                    sum_b <= sum_b + sample_b * gauss_weight(kernel_index);
                    gx_acc <= gx_acc + sample_gray * sobel_x(kernel_index);
                    gy_acc <= gy_acc + sample_gray * sobel_y(kernel_index);
                    if (kernel_index == 0) tl_gray <= sample_gray;
                    if (kernel_index == 1) begin up_r<=sample_r; up_g<=sample_g; up_b<=sample_b; end
                    if (kernel_index == 3) begin left_r<=sample_r; left_g<=sample_g; left_b<=sample_b; end
                    if (kernel_index == 4) begin center_pixel<=sample_pixel; center_gray<=sample_gray; end
                    if (kernel_index == 5) begin right_r<=sample_r; right_g<=sample_g; right_b<=sample_b; end
                    if (kernel_index == 7) begin down_r<=sample_r; down_g<=sample_g; down_b<=sample_b; end
                    if (kernel_index == 8) state <= ST_CALC;
                    else begin kernel_index <= kernel_index + 1; state <= ST_REQ; end
                end
                ST_CALC: begin
                 
                    effect_r_q <= effect_r; effect_g_q <= effect_g; effect_b_q <= effect_b;
                    original_r_q <= original_r; original_g_q <= original_g; original_b_q <= original_b;
                    state <= ST_BLEND;
                end
                ST_BLEND: begin
                  
                    result_pixel_q <= result_pixel_comb;
                    state <= ST_STORE;
                end
                ST_STORE: begin
                    out_word_index = (py * MAX_W + px) >> 1;
                 
                    if (!px[0]) pending_pixel <= result_pixel_q;
                    else output_mem[out_word_index] <= {result_pixel_q, pending_pixel};
                    kernel_index <= 0;
                    sum_r <= 0; sum_g <= 0; sum_b <= 0; gx_acc <= 0; gy_acc <= 0;
                    if (px == MAX_W-1) begin
                        px <= 0;
                        if (py == MAX_H-1) state <= ST_DONE;
                        else begin py <= py + 1; state <= ST_REQ; end
                    end else begin px <= px + 1; state <= ST_REQ; end
                end
                ST_DONE: begin busy <= 1'b0; done <= 1'b1; state <= ST_IDLE; end
                default: begin busy <= 1'b0; error <= 1'b1; state <= ST_IDLE; end
            endcase
        end
    end
endmodule
