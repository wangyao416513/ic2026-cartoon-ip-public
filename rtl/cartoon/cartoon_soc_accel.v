`timescale 1ns / 1ps

module cartoon_soc_accel #(
    parameter MAX_W=256, parameter MAX_H=256
)(
    input aclk,input display_clk,input aresetn,input cam_clk,input cam_rst_n,
    input [4:0] s_awid,input [31:0] s_awaddr,input [7:0] s_awlen,
    input s_awvalid,output s_awready,input [31:0] s_wdata,input [3:0] s_wstrb,
    input s_wlast,input s_wvalid,output s_wready,output reg [4:0] s_bid,
    output [1:0] s_bresp,output reg s_bvalid,input s_bready,
    input [4:0] s_arid,input [31:0] s_araddr,input [7:0] s_arlen,
    input s_arvalid,output s_arready,output reg [4:0] s_rid,
    output reg [31:0] s_rdata,output [1:0] s_rresp,output s_rlast,
    output reg s_rvalid,input s_rready,
    input [15:0] video_addr,output [15:0] video_input_pixel,
    output [15:0] video_output_pixel,output video_enable,
    output [7:0] image_width,output [7:0] image_height,output [3:0] active_mode,
    input ext_frame_we,input [15:0] ext_frame_addr,input [15:0] ext_frame_pixel,
    input ext_frame_commit,input ext_params_valid,input [3:0] ext_mode,
    input [10:0] ext_threshold,input [2:0] ext_grade,input [8:0] ext_strength,
    input [15:0] ext_edge_color,input ext_adaptive_enable,
    input ext_source_valid,input ext_source_value,input ext_mode_next,input ext_mode_prev,
    input ext_param_select,input ext_param_inc,input ext_param_dec,input ext_adaptive_toggle,
    input ext_control_select_valid,input [1:0] ext_control_select,
    input cam_frame_we,input [15:0] cam_frame_addr,input [15:0] cam_frame_pixel,
    input cam_frame_toggle,
    output status_adaptive,output status_source,output [10:0] status_base_threshold,
    output [2:0] status_base_grade,output [8:0] status_base_strength,
    output [10:0] status_actual_threshold,output [2:0] status_actual_grade,
    output [8:0] status_actual_strength,output [15:0] status_edges,
    output [15:0] status_dark,output [15:0] status_bright,
    output [7:0] status_min,output [7:0] status_max,output [1:0] status_control_select
);
    localparam integer PIXELS=MAX_W*MAX_H;
    localparam [19:0] REG_ID=20'h00000,REG_VERSION=20'h00004,REG_CONTROL=20'h00008,
        REG_STATUS=20'h0000c,REG_MODE=20'h00010,REG_THRESHOLD=20'h00014,
        REG_POSTER=20'h00018,REG_EDGE=20'h0001c,REG_CYCLES=20'h00020,
        REG_SIZE=20'h00024,REG_CAPS=20'h00028,REG_STRENGTH=20'h0002c,
        REG_ADAPTIVE=20'h00030,IMAGE_BASE=20'h08000;
    reg [3:0] mode_reg;
    reg [10:0] threshold_reg,adapt_threshold;
    reg [2:0] grade_reg,adapt_grade;
    reg [8:0] strength_reg,adapt_strength;
    reg [15:0] edge_color_reg;
    reg adaptive_enable_reg,source_reg;
    reg [1:0] control_select;
    reg aw_hold,w_hold;
    reg [4:0] awid_hold;
    reg [19:0] awaddr_hold;
    reg [7:0] awlen_hold;
    reg [31:0] wdata_hold;
    reg [3:0] wstrb_hold;
    reg axi_high_pending;
    reg [15:0] axi_high_addr,axi_high_pixel;
    reg [31:0] cycles;
    reg copy_active,copy_valid,copy_issue_done,process_pending,upload_valid;
    reg source_request_pending,source_request_value,upload_commit_pending;
    reg [15:0] copy_addr,copy_load_addr;
    reg cam_t0,cam_t1,cam_tseen;
    wire [15:0] camera_pixel,upload_pixel;
    reg [31:0] stat_sum;
    reg [7:0] stat_min_r,stat_max_r,stat_prev_gray,last_min,last_max;
    reg [15:0] stat_edges_r,stat_dark_r,stat_bright_r,last_edges,last_dark,last_bright;
    reg stat_prev_valid;
    reg engine_start;
    wire engine_busy,engine_done,engine_frame_valid;
    wire adaptive_active=adaptive_enable_reg&&(mode_reg==5);
    wire [10:0] engine_threshold=adaptive_active?adapt_threshold:threshold_reg;
    wire [2:0] engine_grade=adaptive_active?adapt_grade:grade_reg;
    wire [8:0] engine_strength=adaptive_active?adapt_strength:strength_reg;
    wire write_commit=aw_hold&&w_hold&&!s_bvalid;
    function [7:0] gray565(input [15:0] p);
        reg [9:0] r,g,b;
        begin r={2'b0,p[15:11],p[15:13]};g={2'b0,p[10:5],p[10:9]};b={2'b0,p[4:0],p[4:2]};gray565=(r+(g<<1)+b)>>2;end
    endfunction
    wire axi_upload_we=write_commit&&(awlen_hold==0)&&awaddr_hold>=IMAGE_BASE&&
        awaddr_hold<IMAGE_BASE+PIXELS*2&&(wstrb_hold[0]||wstrb_hold[1]);
    wire [15:0] axi_upload_addr=(awaddr_hold-IMAGE_BASE)>>1;
    wire upload_write_we=ext_frame_we||axi_high_pending||axi_upload_we;
    wire [15:0] upload_write_addr=ext_frame_we?ext_frame_addr:
        (axi_high_pending?axi_high_addr:axi_upload_addr);
    wire [15:0] upload_write_pixel=ext_frame_we?ext_frame_pixel:
        (axi_high_pending?axi_high_pixel:wdata_hold[15:0]);
    wire [15:0] copy_pixel=source_reg?upload_pixel:camera_pixel;
    wire [7:0] copy_gray=gray565(copy_pixel);
    wire [8:0] copy_diff=(copy_gray>=stat_prev_gray)?copy_gray-stat_prev_gray:stat_prev_gray-copy_gray;

    frame_buffer_dp u_camera_frame(.wr_clk(cam_clk),.wr_en(cam_rst_n&&cam_frame_we),
        .wr_addr(cam_frame_addr),.wr_data(cam_frame_pixel),.rd_clk(aclk),.rd_addr(copy_addr),
        .rd_data(camera_pixel));
    frame_buffer_dp u_upload_frame(.wr_clk(aclk),.wr_en(upload_write_we),
        .wr_addr(upload_write_addr),.wr_data(upload_write_pixel),.rd_clk(aclk),.rd_addr(copy_addr),
        .rd_data(upload_pixel));

    cartoon_frame_engine #(.WIDTH(MAX_W),.HEIGHT(MAX_H)) u_engine(
        .clk(aclk),.display_clk(display_clk),.rst_n(aresetn),.load_we(copy_active&&copy_valid),.load_addr(copy_load_addr),
        .load_pixel(copy_pixel),.start(engine_start),.mode(mode_reg),
        .threshold(engine_threshold),.poster_grade(engine_grade),.edge_color(edge_color_reg),
        .strength(engine_strength),.busy(engine_busy),.done(engine_done),.frame_valid(engine_frame_valid),
        .display_addr(video_addr),.display_input_pixel(video_input_pixel),.display_output_pixel(video_output_pixel));
    assign video_enable=engine_frame_valid;assign active_mode=mode_reg;
    assign image_width=MAX_W[7:0];assign image_height=MAX_H[7:0];
    assign status_adaptive=adaptive_active;assign status_source=source_reg;
    assign status_base_threshold=threshold_reg;assign status_base_grade=grade_reg;
    assign status_base_strength=strength_reg;assign status_actual_threshold=engine_threshold;
    assign status_actual_grade=engine_grade;assign status_actual_strength=engine_strength;
    assign status_edges=last_edges;assign status_dark=last_dark;assign status_bright=last_bright;
    assign status_min=last_min;assign status_max=last_max;
    assign status_control_select=control_select;

    assign s_awready=!aw_hold&&!s_bvalid;assign s_wready=!w_hold&&!s_bvalid;
    assign s_bresp=(awlen_hold==0)?2'b00:2'b10;assign s_arready=!s_rvalid;
    assign s_rresp=(s_arlen==0)?2'b00:2'b10;assign s_rlast=1'b1;

    always @(posedge aclk) begin
        engine_start<=0;
        if(!aresetn)begin
            aw_hold<=0;w_hold<=0;s_bvalid<=0;s_bid<=0;s_rvalid<=0;s_rid<=0;s_rdata<=0;
            mode_reg<=5;threshold_reg<=100;grade_reg<=4;strength_reg<=256;edge_color_reg<=0;
            adaptive_enable_reg<=1;source_reg<=1;control_select<=1;cycles<=0;
            axi_high_pending<=0;axi_high_addr<=0;axi_high_pixel<=0;
            copy_active<=0;copy_valid<=0;copy_issue_done<=0;copy_addr<=0;copy_load_addr<=0;
            process_pending<=0;upload_valid<=0;cam_t0<=0;cam_t1<=0;cam_tseen<=0;
            source_request_pending<=0;source_request_value<=1;upload_commit_pending<=0;
            stat_sum<=0;stat_min_r<=255;stat_max_r<=0;stat_prev_gray<=0;stat_prev_valid<=0;
            stat_edges_r<=0;stat_dark_r<=0;stat_bright_r<=0;last_edges<=0;last_dark<=0;
            last_bright<=0;last_min<=0;last_max<=0;adapt_threshold<=100;adapt_grade<=4;adapt_strength<=256;
        end else begin
            cam_t0<=cam_frame_toggle;cam_t1<=cam_t0;
            if(axi_high_pending&&!ext_frame_we)axi_high_pending<=0;
            if(s_awvalid&&s_awready)begin aw_hold<=1;awid_hold<=s_awid;awaddr_hold<=s_awaddr[19:0];awlen_hold<=s_awlen;end
            if(s_wvalid&&s_wready)begin w_hold<=1;wdata_hold<=s_wdata;wstrb_hold<=s_wstrb;end
            if(write_commit)begin
                aw_hold<=0;w_hold<=0;s_bvalid<=1;s_bid<=awid_hold;
                if(awlen_hold==0&&awaddr_hold>=IMAGE_BASE&&
                    awaddr_hold<IMAGE_BASE+PIXELS*2&&(wstrb_hold[2]||wstrb_hold[3]))begin
                    axi_high_pending<=1;
                    axi_high_addr<=axi_upload_addr+1'b1;
                    axi_high_pixel<=wdata_hold[31:16];
                end
                if(awlen_hold==0)begin
                    case(awaddr_hold)
                        REG_CONTROL:if(wdata_hold[0])process_pending<=1;
                        REG_MODE:begin mode_reg<=wdata_hold[3:0];process_pending<=1;end
                        REG_THRESHOLD:begin threshold_reg<=wdata_hold[10:0];process_pending<=1;end
                        REG_POSTER:begin grade_reg<=wdata_hold[2:0];process_pending<=1;end
                        REG_EDGE:begin edge_color_reg<=wdata_hold[15:0];process_pending<=1;end
                        REG_STRENGTH:begin strength_reg<=(wdata_hold[8:0]>256)?256:wdata_hold[8:0];process_pending<=1;end
                        REG_ADAPTIVE:begin adaptive_enable_reg<=wdata_hold[0];process_pending<=1;end
                        default:;
                    endcase
                end
            end
            if(s_bvalid&&s_bready)s_bvalid<=0;
            if(s_arvalid&&s_arready)begin
                s_rvalid<=1;s_rid<=s_arid;
                case(s_araddr[19:0])
                    REG_ID:s_rdata<=32'h43415254;REG_VERSION:s_rdata<=32'h00020200;
                    REG_STATUS:s_rdata<={29'd0,1'b0,engine_frame_valid,engine_busy};
                    REG_MODE:s_rdata<={28'd0,mode_reg};REG_THRESHOLD:s_rdata<={21'd0,threshold_reg};
                    REG_POSTER:s_rdata<={29'd0,grade_reg};REG_EDGE:s_rdata<={16'd0,edge_color_reg};
                    REG_CYCLES:s_rdata<=cycles;REG_SIZE:s_rdata<=32'h01000100;
                    REG_CAPS:s_rdata<=32'h000001ff;REG_STRENGTH:s_rdata<={23'd0,strength_reg};
                    REG_ADAPTIVE:s_rdata<={31'd0,adaptive_enable_reg};default:s_rdata<=0;
                endcase
            end else if(s_rvalid&&s_rready)s_rvalid<=0;

            // Media and source commands may arrive while a frame is being copied
            // or filtered.  Latch them until both users of the engine frame RAM
            // are idle; a one-cycle STEP0/UDP pulse must never be discarded.
            if(ext_frame_commit)begin
                upload_valid<=1;upload_commit_pending<=1;
                source_request_pending<=1;source_request_value<=1;
            end
            if(ext_source_valid)begin
                source_request_pending<=1;source_request_value<=ext_source_value;
            end
            if(!copy_active&&!engine_busy)begin
                if(source_request_pending)begin
                    source_reg<=source_request_value;
                    source_request_pending<=0;
                    if((source_request_value&&upload_valid)||!source_request_value)begin
                        copy_active<=1;copy_valid<=0;copy_issue_done<=0;copy_addr<=0;
                    end
                    if(source_request_value)upload_commit_pending<=0;
                end else if(upload_commit_pending)begin
                    source_reg<=1;upload_commit_pending<=0;copy_active<=1;
                    copy_valid<=0;copy_issue_done<=0;copy_addr<=0;
                end
            end
            // A commit may arrive in the same cycle that the engine becomes
            // idle.  Start it directly instead of waiting for the nonblocking
            // pending flag to become visible on the next clock.
            if(ext_frame_commit&&!copy_active&&!engine_busy)begin
                source_reg<=1;source_request_pending<=0;upload_commit_pending<=0;
                copy_active<=1;copy_valid<=0;copy_issue_done<=0;copy_addr<=0;
            end else if(ext_source_valid&&!copy_active&&!engine_busy)begin
                source_reg<=ext_source_value;source_request_pending<=0;
                if((ext_source_value&&upload_valid)||!ext_source_value)begin
                    copy_active<=1;copy_valid<=0;copy_issue_done<=0;copy_addr<=0;
                end
            end
            if((cam_t1^cam_tseen)&&source_reg==0&&!copy_active&&!engine_busy)begin cam_tseen<=cam_t1;copy_active<=1;
                copy_valid<=0;copy_issue_done<=0;copy_addr<=0;end
            if(ext_params_valid)begin mode_reg<=ext_mode;threshold_reg<=ext_threshold;grade_reg<=ext_grade;
                strength_reg<=(ext_strength>256)?256:ext_strength;edge_color_reg<=ext_edge_color;
                adaptive_enable_reg<=ext_adaptive_enable;process_pending<=1;end
            if(ext_mode_next)begin mode_reg<=(mode_reg==8)?0:mode_reg+1;control_select<=0;process_pending<=1;end
            if(ext_mode_prev)begin mode_reg<=(mode_reg==0)?8:mode_reg-1;control_select<=0;process_pending<=1;end
            if(ext_param_select)begin
                if(mode_reg==5)control_select<=(control_select==1)?3:(control_select==3)?2:1;
                else if(mode_reg==4)control_select<=(control_select==3)?2:3;
                else if(mode_reg!=0)control_select<=2;
            end
            if(ext_control_select_valid)control_select<=ext_control_select;
            if(ext_param_inc||ext_param_dec)begin
                if(mode_reg==5)adaptive_enable_reg<=0;
                case(control_select)
                    1:if(mode_reg==5)threshold_reg<=ext_param_inc?((threshold_reg>=990)?1000:threshold_reg+10):((threshold_reg<10)?0:threshold_reg-10);
                    2:if(mode_reg!=0)strength_reg<=ext_param_inc?((strength_reg>=240)?256:strength_reg+16):((strength_reg<16)?0:strength_reg-16);
                    3:if(mode_reg==4||mode_reg==5)grade_reg<=ext_param_inc?((grade_reg==7)?7:grade_reg+1):((grade_reg==0)?0:grade_reg-1);
                    default:;
                endcase process_pending<=1;
            end
            if(ext_adaptive_toggle&&mode_reg==5)begin adaptive_enable_reg<=!adaptive_enable_reg;process_pending<=1;end

            if(copy_active)begin
                if(!copy_issue_done)begin
                    copy_load_addr<=copy_addr;copy_valid<=1;
                    if(copy_addr==PIXELS-1)copy_issue_done<=1;else copy_addr<=copy_addr+1;
                end
                if(copy_valid)begin
                    stat_sum<=stat_sum+copy_gray;if(copy_gray<stat_min_r)stat_min_r<=copy_gray;if(copy_gray>stat_max_r)stat_max_r<=copy_gray;
                    if(stat_prev_valid&&copy_diff>24)stat_edges_r<=stat_edges_r+1;
                    if(copy_gray<48)stat_dark_r<=stat_dark_r+1;if(copy_gray>208)stat_bright_r<=stat_bright_r+1;
                    stat_prev_gray<=copy_gray;stat_prev_valid<=1;
                    if(copy_load_addr==PIXELS-1)begin
                        copy_active<=0;copy_valid<=0;copy_issue_done<=0;copy_addr<=0;process_pending<=1;last_edges<=stat_edges_r;
                        last_dark<=stat_dark_r;last_bright<=stat_bright_r;last_min<=stat_min_r;last_max<=stat_max_r;
                        if(adaptive_enable_reg&&mode_reg==5)begin
                            adapt_threshold<=(stat_max_r-stat_min_r<60)?72:(stat_edges_r>14000)?260:150;
                            // Keep adaptive cartoonization one modest step
                            // stronger: 4/4/8 levels instead of 4/6/16.
                            adapt_grade<=(stat_max_r-stat_min_r<45)?2:(stat_max_r-stat_min_r>180)?4:2;
                            adapt_strength<=(stat_sum[23:16]<64||stat_dark_r>22000)?256:(stat_bright_r>20000)?216:240;
                        end
                        stat_sum<=0;stat_min_r<=255;stat_max_r<=0;stat_edges_r<=0;stat_dark_r<=0;stat_bright_r<=0;stat_prev_valid<=0;
                    end
                end
            end else if(process_pending&&!engine_busy)begin engine_start<=1;process_pending<=0;cycles<=0;end
            if(engine_busy)cycles<=cycles+1;
        end
    end
endmodule
