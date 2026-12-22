`timescale 1ns/1ps
// All generator signals must be synchronous to clk. End old cycle and start next may coincide.
// Voltage ranges are fixed during the sweep; frames retain their own timing and PGA metadata.
module fra_sync_controller #(parameter MARGIN_TICKS=300)(input clk,rst_n,
    input gen_cycle_start,gen_cycle_end,input [31:0] gen_freq_mhz,gen_period_ticks,input [15:0] gen_cycle_index,input gen_last_cycle,
    input [31:0] tick,pair_time,pair_period,input pair_valid,adc_ready,adc_fault,input signed [23:0] tcmd,feedback,input [2:0] gain_t,gain_f,
    input mode_t_diff, mode_f_diff,
    output reg wr,wr_bank,output reg [9:0] wr_addr,output reg [47:0] wr_data,output reg [1:0] raw_slot,
    output frame_valid,output frame_bank,input frame_take,frame_release,input release_bank,
    output [3:0] frame_log_n,output [31:0] frame_freq,frame_period,frame_skew,frame_end_tick,output [15:0] frame_cycle,
    output frame_last,frame_bad,output [2:0] frame_gt,frame_gf,output [10:0] frame_count,output [1:0] frame_raw_slot,
    output reg active,overflow,output idle);
    reg [31:0] period_q,pair_period_q;
    reg [2:0] setup_pipe;
    reg [63:0] margin_q;
    // Three times the sine period, registered alongside the ADC margin.
    // 34 bits are sufficient for 3 * an unsigned 32-bit period.
    reg [33:0] period_x3_q;
    reg [7:0] fit_q;
    reg [3:0] log_q;
    reg possible_q;
    wire [3:0] new_log;
    wire [10:0] new_n;
    wire [31:0] new_step;
    wire possible;
    // Parallel comparisons followed by encoding and grid-step registration.
    assign new_log=log_q;
    assign new_n=11'd1<<log_q;
    assign new_step=period_q>>log_q;
    assign possible=possible_q;
    function [3:0] choose_log;
        input [7:0] fit;
        integer k;
        begin
            choose_log=3;
            for(k=0;k<8;k=k+1)if(fit[k])choose_log=k+3;
        end
    endfunction
    reg [1:0] used,pending;
    reg bank;
    reg [31:0] seq,seqs[0:1];
    reg [3:0] logs[0:1];
    reg [31:0] freqs[0:1],periods[0:1],skews[0:1],end_ticks[0:1];
    reg [15:0] cycles[0:1];
    reg lasts[0:1],bads[0:1];
    reg [2:0] gts[0:1],gfs[0:1];
    reg [10:0] counts[0:1];
    reg [1:0] slots[0:1];
    assign frame_valid=|pending;
    assign frame_bank=pending[0] && pending[1] ? (seqs[1]<seqs[0]) : pending[1];
    assign frame_log_n=logs[frame_bank];
    assign frame_freq=freqs[frame_bank];
    assign frame_period=periods[frame_bank];
    assign frame_skew=skews[frame_bank];
    assign frame_end_tick = end_ticks[frame_bank];
    assign frame_cycle=cycles[frame_bank];
    assign frame_last=lasts[frame_bank];
    assign frame_bad=bads[frame_bank];
    assign frame_gt=gts[frame_bank];
    assign frame_gf=gfs[frame_bank];
    assign frame_count=counts[frame_bank];
    assign frame_raw_slot=slots[frame_bank];
    assign idle=!(|used)&&!active;
    reg [31:0] target,step_ticks,cycle_start_tick;
    reg [10:0] n,count;
    reg [3:0] lg;
    reg bad,have_gain;
    reg [2:0] locked_t,locked_f;
    // Nominal limit: SE uses half the differential input span. The
    // datasheet's nominal operating range is 80% of its stated full scale.
    wire [23:0] limit_t = mode_t_diff ? 24'd6710886 : 24'd3355443;
    wire [23:0] limit_f = mode_f_diff ? 24'd6710886 : 24'd3355443;
    function [23:0] abs24;
        input signed [23:0] x;
        begin
            abs24=x[23]?-x:x;
        end
    endfunction
    reg prev_valid;
    reg signed [23:0] prev_t,prev_f;
    reg [31:0] prev_time;
    reg [2:0] prev_gt,prev_gf;
    reg div_start;
    reg [31:0] num,den;
    wire div_busy,div_done;
    wire [16:0] fraction;
    frac_divider divider(clk,rst_n,div_start,num,den,div_busy,div_done,fraction);
    reg signed [24:0] dt,df;
    reg signed [23:0] base_t,base_f;
    reg interp_pending;
    reg signed [42:0] mul_t,mul_f;
    reg [1:0] interp_pipe;
    wire signed [42:0] out_t=$signed(base_t)+(mul_t>>>16),out_f=$signed(base_f)+(mul_f>>>16);
    wire bracket=($signed(target-prev_time)>=0)&&($signed(pair_time-target)>=0);
    wire free0=!used[0] || (frame_release && !release_bank);
    wire free1=!used[1] || (frame_release && release_bank);
    wire next_bank=!free0;
    integer j;
    always @(posedge clk) begin
        if(!rst_n) begin
            setup_pipe<=0;
            period_q<=0;
            pair_period_q<=0;
            margin_q<=0;
            period_x3_q<=0;
            fit_q<=0;
            log_q<=3;
            possible_q<=0;
            interp_pipe<=0;
            mul_t<=0;
            mul_f<=0;
            used<=0;
            pending<=0;
            bank<=0;
            seq<=0;
            active<=0;
            overflow<=0;
            wr<=0;
            wr_bank<=0;
            wr_addr<=0;
            wr_data<=0;
            raw_slot<=0;
            target<=0;
            step_ticks<=0;
            cycle_start_tick<=0;
            n<=0;
            lg<=0;
            count<=0;
            bad<=0;
            have_gain<=0;
            locked_t<=0;
            locked_f<=0;
            prev_valid<=0;
            prev_t<=0;
            prev_f<=0;
            prev_time<=0;
            prev_gt<=0;
            prev_gf<=0;
            div_start<=0;
            num<=0;
            den<=0;
            dt<=0;
            df<=0;
            base_t<=0;
            base_f<=0;
            interp_pending<=0;
            for(j=0;j<2;j=j+1) begin
                seqs[j]<=0;
                logs[j]<=0;
                freqs[j]<=0;
                periods[j]<=0;
                skews[j]<=0;
                end_ticks[j]<=0;
                cycles[j]<=0;
                lasts[j]<=0;
                bads[j]<=1;
                gts[j]<=0;
                gfs[j]<=0;
                counts[j]<=0;
                slots[j]<=0;
            end
        end
        else begin
            wr<=0;
            div_start<=0;
            if(frame_take && frame_valid) pending[frame_bank]<=0;
            if(frame_release) used[release_bank]<=0;
            if(!adc_ready) prev_valid<=0;
            if(pair_valid) begin
                prev_valid<=1;
                prev_t<=tcmd;
                prev_f<=feedback;
                prev_time<=pair_time;
                prev_gt<=gain_t;
                prev_gf<=gain_f;
            end
            if(setup_pipe!=0 && !gen_cycle_end && !gen_cycle_start) begin
                case(setup_pipe)
                    1: begin
                        margin_q<={32'b0,pair_period_q}+MARGIN_TICKS;
                        period_x3_q<=({2'b0,period_q}<<1)+{2'b0,period_q};
                        setup_pipe<=2;
                    end
                    2: begin
                        // N=8 retains the original hard feasibility limit.
                        // This preserves the upper-frequency operating range.
                        fit_q[0]<=({32'b0,period_q}>=(margin_q<<4));
                        // N=16..1024: switch down at 75% of the original
                        // maximum frequency. Test 3*T >= 4*(2*N*margin).
                        for(j=1;j<8;j=j+1)
                            fit_q[j]<=({30'b0,period_x3_q}>=(margin_q<<(j+6)));
                        setup_pipe<=3;
                    end
                    3: begin
                        log_q<=pair_period_q!=0?choose_log(fit_q):4'd3;
                        possible_q<=fit_q[0] && pair_period_q!=0;
                        setup_pipe<=4;
                    end
                    4: begin
                        logs[bank]<=new_log;
                        n<=new_n;
                        lg<=new_log;
                        step_ticks<=new_step;
                        setup_pipe<=5;
                    end
                    5: begin
                        target<=cycle_start_tick+(step_ticks>>1);
                        bad<=bad||!possible||adc_fault;
                        setup_pipe<=0;
                    end
                    default:setup_pipe<=0;
                endcase
            end
            if(active && !gen_cycle_end && !gen_cycle_start) begin
                if(adc_fault || !adc_ready) bad<=1;
                if(pair_valid && $signed(pair_time-cycle_start_tick)>=0) begin
                    if(!have_gain) begin
                        locked_t<=gain_t;
                        locked_f<=gain_f;
                        have_gain<=1;
                        skews[bank]<=pair_period>>1;
                    end
                    else if(gain_t!=locked_t||gain_f!=locked_f) bad<=1;
                    // Out-of-nominal-range frames are flagged, never re-ranged.
                    if (abs24(tcmd) > limit_t || abs24(feedback) > limit_f)
                        bad <= 1;
                    if(setup_pipe==0 && count<n && !interp_pending && !div_busy && !div_start) begin
                        if(prev_valid && prev_gt==gain_t && prev_gf==gain_f && bracket && pair_time!=prev_time) begin
                            num<=target-prev_time;
                            den<=pair_time-prev_time;
                            base_t<=prev_t;
                            base_f<=prev_f;
                            dt<=$signed({tcmd[23],tcmd})-$signed({prev_t[23],prev_t});
                            df<=$signed({feedback[23],feedback})-$signed({prev_f[23],prev_f});
                            div_start<=1;
                            interp_pending<=1;
                        end
                        else if($signed(pair_time-target)>0 && (!prev_valid || $signed(prev_time-target)>0 || prev_gt!=gain_t || prev_gf!=gain_f)) bad<=1;
                    end
                end
                if(div_done && interp_pending) begin
                    mul_t<=dt*$signed({1'b0,fraction});
                    mul_f<=df*$signed({1'b0,fraction});
                    interp_pipe<=1;
                end
                if(interp_pipe==1 && interp_pending) begin
                    interp_pipe<=0;
                    wr<=1;
                    wr_bank<=bank;
                    wr_addr<=count[9:0];
                    wr_data<={out_t[23:0],out_f[23:0]};
                    raw_slot<=slots[bank];
                    count<=count+1'b1;
                    target<=target+step_ticks;
                    interp_pending<=0;
                end
            end
            if(gen_cycle_end || gen_cycle_start) begin
                if(active) begin
                    pending[bank]<=1;
                    counts[bank]<=count;
                    bads[bank]<=bad||!have_gain||count!=n||interp_pending||setup_pipe!=0;
                    gts[bank]<=locked_t;
                    gfs[bank]<=locked_f;
                    end_ticks[bank] <= tick;
                end
                active<=0;
                interp_pending<=0;
                interp_pipe<=0;
                setup_pipe<=0;
                if(gen_cycle_start) begin
                    if(free0||free1) begin
                        bank<=next_bank;
                        used[next_bank]<=1;
                        active<=1;
                        seq<=seq+1'b1;
                        seqs[next_bank]<=seq;
                        logs[next_bank]<=3;
                        freqs[next_bank]<=gen_freq_mhz;
                        periods[next_bank]<=gen_period_ticks;
                        skews[next_bank]<=pair_period>>1;
                        cycles[next_bank]<=gen_cycle_index;
                        lasts[next_bank]<=gen_last_cycle;
                        slots[next_bank]<=seq[1:0];
                        count<=0;
                        n<=0;
                        lg<=3;
                        step_ticks<=0;
                        cycle_start_tick<=tick;
                        target<=tick;
                        bad<=adc_fault || !adc_ready;
                        period_q<=gen_period_ticks;
                        pair_period_q<=pair_period;
                        setup_pipe<=1;
                        have_gain<=0;
                        locked_t<=gain_t;
                        locked_f<=gain_f;
                    end
                    else overflow<=1;
                end
            end
        end
    end
endmodule
