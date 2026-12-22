`timescale 1ns/1ps
// One runtime-length Xilinx FFT v9.1, natural order, unscaled, non-real-time.
// See README for exact IP configuration. Input 48 bits, output 80 bits, config 16 bits.
module fft_controller(input clk,rst_n,start,input [3:0] log_n,input bank,
    output rd,output rd_bank,output [9:0] rd_addr,input [47:0] rd_data,
    output reg busy,done,error,output reg [9:0] peak_bin,
    output reg signed [34:0] t_re,t_im,f_re,f_im,output reg [70:0] t_power,f_power,
    output reg [79:0] t_total,f_total);
    localparam IDLE=0,CONFIG=1,READ=2,HOLD=3,SEND=4,RECEIVE=5,NEXT=6;
    reg [2:0] state;
    reg feedback_select;
    reg [10:0] n;
    reg [3:0] ln;
    reg bank_q;
    reg [9:0] in_idx,out_idx;
    reg [23:0] sample;
    reg [31:0] watchdog;
    reg reset_fft;
    wire cfg_ready,in_ready,out_valid,out_last;
    wire [79:0] out_data;
    wire signed [34:0] re=out_data[34:0],im=out_data[74:40];
    reg signed [34:0] re_q,im_q;
    reg [69:0] re2,im2;
    reg [70:0] power;
    reg signed [35:0] re2_ll,re2_lh,re2_hl,re2_hh;
    reg signed [36:0] re2_mid;
    reg signed [69:0] re2_sum;
    reg signed [35:0] im2_ll,im2_lh,im2_hl,im2_hh;
    reg signed [36:0] im2_mid;
    reg signed [69:0] im2_sum;
    reg [2:0] pipe;
    reg last_q;
    reg [9:0] idx_q;
    reg peak_gt;
    reg [79:0] total_q;
    wire out_ready=busy && pipe==0 && (state==SEND||state==READ||state==HOLD||state==RECEIVE);
    assign rd=state==READ;
    assign rd_bank=bank_q;
    assign rd_addr=in_idx;
    wire [15:0] cfg={7'b0,1'b1,3'b0,1'b0,ln};
    xfft_fra fft(
        .aclk(clk),
        .aresetn(rst_n && !reset_fft),
        .s_axis_config_tdata(cfg),
        .s_axis_config_tvalid(state==CONFIG),
        .s_axis_config_tready(cfg_ready),
    .s_axis_data_tdata({24'b0,sample}),
        .s_axis_data_tvalid(state==SEND),
        .s_axis_data_tready(in_ready),
        .s_axis_data_tlast(in_idx==n-1'b1),
    .m_axis_data_tdata(out_data),.m_axis_data_tvalid(out_valid),.m_axis_data_tready(out_ready),.m_axis_data_tlast(out_last));
    always @(posedge clk) begin
        if(!rst_n) begin
            state<=IDLE;
            feedback_select<=0;
            n<=0;
            ln<=0;
            bank_q<=0;
            in_idx<=0;
            out_idx<=0;
            sample<=0;
            watchdog<=0;
            reset_fft<=0;
            busy<=0;
            done<=0;
            error<=0;
            peak_bin<=0;
            t_re<=0;
            t_im<=0;
            f_re<=0;
            f_im<=0;
            t_power<=0;
            f_power<=0;
            t_total<=0;
            f_total<=0;
            pipe<=0;
            re2_ll<=0;
            re2_lh<=0;
            re2_hl<=0;
            re2_hh<=0;
            re2_mid<=0;
            re2_sum<=0;
            im2_ll<=0;
            im2_lh<=0;
            im2_hl<=0;
            im2_hh<=0;
            im2_mid<=0;
            im2_sum<=0;
            re_q<=0;
            im_q<=0;
            re2<=0;
            im2<=0;
            power<=0;
            last_q<=0;
            idx_q<=0;
            peak_gt<=0;
            total_q<=0;
        end
        else begin
            done<=0;
            reset_fft<=0;
            case(state)
                IDLE: if(start) begin
                    pipe<=0;
                    n<=11'd1<<log_n;
                    ln<=log_n;
                    bank_q<=bank;
                    in_idx<=0;
                    out_idx<=0;
                    feedback_select<=0;
                    busy<=1;
                    error<=0;
                    peak_bin<=0;
                    t_power<=0;
                    f_power<=0;
                    t_total<=0;
                    f_total<=0;
                    t_re<=0;
                    t_im<=0;
                    f_re<=0;
                    f_im<=0;
                    watchdog<=0;
                    state<=CONFIG;
                end
                CONFIG: if(cfg_ready) begin
                    in_idx<=0;
                    out_idx<=0;
                    state<=READ;
                end
                READ: state<=HOLD;
                HOLD: begin
                    sample<=feedback_select?rd_data[23:0]:rd_data[47:24];
                    state<=SEND;
                end
                SEND: if(in_ready) begin
                    if(in_idx==n-1'b1) state<=RECEIVE;
                    else begin
                        in_idx<=in_idx+1'b1;
                        state<=READ;
                    end
                end
                RECEIVE: ;
                NEXT: if(!feedback_select) begin
                    feedback_select<=1;
                    state<=CONFIG;
                end
                else begin
                    busy<=0;
                    done<=1;
                    state<=IDLE;
                end
                default: state<=IDLE;
            endcase
            if(busy) begin
                watchdog<=watchdog+1'b1;
                // Eight registered stages, no bin can be overwritten while processing.
                case(pipe)
                    0: if(out_valid && out_ready) begin
                        re_q<=re;
                        im_q<=im;
                        last_q<=out_last;
                        idx_q<=out_idx;
                        pipe<=1;
                    end
                    1: begin
                        re2_ll<=$signed({1'b0,re_q[16:0]})*$signed({1'b0,re_q[16:0]});
                        re2_lh<=$signed({1'b0,re_q[16:0]})*$signed(re_q[34:17]);
                        re2_hl<=$signed(re_q[34:17])*$signed({1'b0,re_q[16:0]});
                        re2_hh<=$signed(re_q[34:17])*$signed(re_q[34:17]);
                        im2_ll<=$signed({1'b0,im_q[16:0]})*$signed({1'b0,im_q[16:0]});
                        im2_lh<=$signed({1'b0,im_q[16:0]})*$signed(im_q[34:17]);
                        im2_hl<=$signed(im_q[34:17])*$signed({1'b0,im_q[16:0]});
                        im2_hh<=$signed(im_q[34:17])*$signed(im_q[34:17]);
                        pipe<=5;
                    end
                    5: begin
                        re2_mid<=$signed({re2_lh[35],re2_lh})+$signed({re2_hl[35],re2_hl});
                        im2_mid<=$signed({im2_lh[35],im2_lh})+$signed({im2_hl[35],im2_hl});
                        pipe<=6;
                    end
                    6: begin
                        re2_sum<=($signed(re2_hh)<<<34)+($signed(re2_mid)<<<17);
                        im2_sum<=($signed(im2_hh)<<<34)+($signed(im2_mid)<<<17);
                        pipe<=7;
                    end
                    7: begin
                        re2<=re2_sum+$signed(re2_ll);
                        im2<=im2_sum+$signed(im2_ll);
                        pipe<=2;
                    end
                    2: begin
                        power<={1'b0,re2}+{1'b0,im2};
                        pipe<=3;
                    end
                    3: begin
                        peak_gt<=power>t_power;
                        total_q<=(feedback_select?f_total:t_total)+power;
                        pipe<=4;
                    end
                    4: begin
                        if(idx_q!=0 && idx_q<(n>>1)) begin
                            if(!feedback_select) begin
                                t_total<=total_q;
                                if(peak_gt) begin
                                    t_power<=power;
                                    peak_bin<=idx_q;
                                    t_re<=re_q;
                                    t_im<=im_q;
                                end
                            end
                            else begin
                                f_total<=total_q;
                                if(idx_q==peak_bin) begin
                                    f_power<=power;
                                    f_re<=re_q;
                                    f_im<=im_q;
                                end
                            end
                        end
                        pipe<=0;
                        if(last_q!=(idx_q==n-1'b1)) begin
                            error<=1;
                            reset_fft<=1;
                            busy<=0;
                            done<=1;
                            state<=IDLE;
                        end
                        else if(last_q) state<=NEXT;
                        else out_idx<=out_idx+1'b1;
                    end
                    default:pipe<=0;
                endcase
                if(watchdog>=100000) begin
                    pipe<=0;
                    error<=1;
                    reset_fft<=1;
                    busy<=0;
                    done<=1;
                    state<=IDLE;
                end
            end
        end
    end
endmodule
