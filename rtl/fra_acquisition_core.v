`timescale 1ns/1ps
module fra_acquisition_core #(
    parameter BOOT_TICKS=6000000,DRDY_TIMEOUT=100000, SPI_HALF_DIV=2,
    parameter DEV_ADDR=1'b0,parameter [3:0] TCMD_AIP=1,FB_AIP=2,AIN=7,
    parameter [4:0] DRO=0,parameter [5:0] CH_DELAY=17,
    parameter BEST_DEPTH=10000,CYCLE_DEPTH=4096
    )(input clk,rst_n,input gen_sweep_start,gen_sweep_done,gen_cycle_start,gen_cycle_end,
    input [31:0] gen_freq_mhz,gen_period_ticks,input [15:0] gen_cycle_index,input gen_last_cycle,
    input boot_start, output boot_pending, boot_done,
    output [31:0] diag_meta, output [63:0] diag_rx,
    output [15:0] diag_initial_status, diag_reset_status, diag_pn2,
    output [2:0] diag_valid,
    input adc_run, input [7:0] cfg_t, cfg_f,
    input [4:0] cfg_rate, input [5:0] cfg_delay,
    input [2:0] cfg_gain_t, cfg_gain_f,
    input mode_t_diff, mode_f_diff,
    input manual_start, manual_read, manual_wide, input [3:0] manual_channel,
    input [12:0] manual_addr, input [23:0] manual_data,
    output manual_ready, output manual_done, output [23:0] manual_result,
    input shared_spi_clk, shared_spi_stable, input [2:0] shared_spi_sel,
    input adc_drdy,adc_miso,output adc_cs_n,adc_sck,adc_mosi,output adc_ready,adc_fault,
    output frequency_ready, output reg sweep_complete,output capture_active,output reg processing_busy,output overflow,
    input [31:0] best_index,cycle_index,input [11:0] raw_index,
    output [159:0] best_read,cycle_read,output best_read_valid,cycle_read_valid,output [47:0] raw_read,
    output [31:0] best_count,cycle_count,output [31:0] measured_pair_ticks,output [2:0] adc_gain_t,adc_gain_f,
    output reg [31:0] last_processing_ticks,max_processing_ticks,
    output reg deadline_miss);
    wire [31:0] tick,pair_time;
    wire pair_valid;
    wire signed [23:0] tcmd,feedback;
    adc_acquisition_controller #(.DEV_ADDR(DEV_ADDR),
        .TCMD_AIP(TCMD_AIP),
        .FB_AIP(FB_AIP),
        .AIN(AIN),
        .DRO(DRO),
        .CH_DELAY(CH_DELAY),
        .BOOT_TICKS(BOOT_TICKS),
        .DRDY_TIMEOUT(DRDY_TIMEOUT),
        .SPI_HALF_DIV(SPI_HALF_DIV)) adc(
    .boot_start(boot_start), .boot_pending(boot_pending), .boot_done(boot_done),
    .diag_meta(diag_meta), .diag_rx(diag_rx),
    .diag_initial_status(diag_initial_status), .diag_reset_status(diag_reset_status),
    .diag_pn2(diag_pn2), .diag_valid(diag_valid),
    .adc_run(adc_run), .cfg_t(cfg_t), .cfg_f(cfg_f), .cfg_rate(cfg_rate), .cfg_delay(cfg_delay),
    .manual_start(manual_start), .manual_read(manual_read), .manual_wide(manual_wide),
    .manual_channel(manual_channel), .manual_addr(manual_addr), .manual_data(manual_data),
    .manual_ready(manual_ready), .manual_done(manual_done), .manual_result(manual_result),
    .clk(clk),
        .rst_n(rst_n),
        .adc_drdy(adc_drdy), .shared_spi_clk(shared_spi_clk), .shared_spi_sel(shared_spi_sel),
        .shared_spi_stable(shared_spi_stable),
        .adc_miso(adc_miso),
        .adc_cs_n(adc_cs_n),
        .adc_sck(adc_sck),
        .adc_mosi(adc_mosi),
        .cfg_gain_t(cfg_gain_t),
        .cfg_gain_f(cfg_gain_f),
        .gain_t(adc_gain_t),
        .gain_f(adc_gain_f),
        .ready(adc_ready),
        .fault(adc_fault),
        .pair_valid(pair_valid),
        .tcmd(tcmd),
        .feedback(feedback),
        .pair_period(measured_pair_ticks),
        .pair_time(pair_time),
        .tick(tick));
    wire wr,wr_bank;
    wire [9:0] wr_addr;
    wire [47:0] wr_data;
    wire [1:0] raw_slot;
    wire frame_valid,frame_bank,frame_last,frame_bad,capture_overflow,capture_idle;
    wire [3:0] frame_log_n;
    wire [31:0] frame_freq,frame_period,frame_skew,frame_end_tick;
    wire [15:0] frame_cycle;
    wire [2:0] frame_gt,frame_gf;
    wire [10:0] frame_count;
    wire [1:0] frame_raw_slot;
    reg frame_take,frame_release,release_bank;
    fra_sync_controller #(.MARGIN_TICKS(300)) capture(
        .clk(clk),
        .rst_n(rst_n),
        .gen_cycle_start(gen_cycle_start),
        .gen_cycle_end(gen_cycle_end),
        .gen_freq_mhz(gen_freq_mhz),
        .gen_period_ticks(gen_period_ticks),
        .gen_cycle_index(gen_cycle_index),
        .gen_last_cycle(gen_last_cycle),
        .tick(tick),
        .pair_time(pair_time),
        .pair_period(measured_pair_ticks),
        .pair_valid(pair_valid),
        .adc_ready(adc_ready),
        .adc_fault(adc_fault),
        .tcmd(tcmd),
        .feedback(feedback),
        .gain_t(adc_gain_t),
        .gain_f(adc_gain_f),
        .mode_t_diff(mode_t_diff),
        .mode_f_diff(mode_f_diff),
        .wr(wr),
        .wr_bank(wr_bank),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .raw_slot(raw_slot),
        .frame_valid(frame_valid),
        .frame_bank(frame_bank),
        .frame_take(frame_take),
        .frame_release(frame_release),
        .release_bank(release_bank),
        .frame_log_n(frame_log_n),
        .frame_freq(frame_freq),
        .frame_period(frame_period),
        .frame_skew(frame_skew),
        .frame_end_tick(frame_end_tick),
        .frame_cycle(frame_cycle),
        .frame_last(frame_last),
        .frame_bad(frame_bad),
        .frame_gt(frame_gt),
        .frame_gf(frame_gf),
        .frame_count(frame_count),
        .frame_raw_slot(frame_raw_slot),
        .active(capture_active),
        .overflow(capture_overflow),
        .idle(capture_idle));
    wire rd,rd_bank;
    wire [9:0] rd_addr;
    wire [47:0] rd_data;
    sample_buffer mem(
        .clk(clk),
        .wr(wr),
        .bank(wr_bank),
        .addr(wr_addr),
        .data(wr_data),
        .raw_slot(raw_slot),
        .rd(rd),
        .rd_bank(rd_bank),
        .rd_addr(rd_addr),
        .rd_data(rd_data),
        .raw_addr(raw_index),
        .raw_data(raw_read));
    reg fft_start,math_start;
    wire fft_busy,fft_done,fft_error;
    wire [9:0] peak_bin;
    wire signed [34:0] t_re,t_im,f_re,f_im;
    wire [70:0] t_power,f_power;
    wire [79:0] t_total,f_total;
    reg b,last,bad;
    reg [3:0] log_n;
    reg [31:0] freq,period,skew;
    reg [15:0] cyc;
    reg [2:0] gt,gf;
    reg [1:0] slot;
    fft_controller fft(
        .clk(clk),
        .rst_n(rst_n),
        .start(fft_start),
        .log_n(log_n),
        .bank(b),
        .rd(rd),
        .rd_bank(rd_bank),
        .rd_addr(rd_addr),
        .rd_data(rd_data),
        .busy(fft_busy),
        .done(fft_done),
        .error(fft_error),
        .peak_bin(peak_bin),
        .t_re(t_re),
        .t_im(t_im),
        .f_re(f_re),
        .f_im(f_im),
        .t_power(t_power),
        .f_power(f_power),
        .t_total(t_total),
        .f_total(f_total));
    wire math_busy,math_done,math_valid;
    wire signed [31:0] gain_mdb,phase_mdeg,quality_mdb;
    gain_phase_calculator calc(
        .clk(clk),
        .rst_n(rst_n),
        .start(math_start),
        .peak_bin(peak_bin),
        .t_re(t_re),
        .t_im(t_im),
        .f_re(f_re),
        .f_im(f_im),
        .t_power(t_power),
        .f_power(f_power),
        .t_total(t_total),
        .f_total(f_total),
        .gain_t(gt),
        .gain_f(gf),
        .period_ticks(period),
        .skew_ticks(skew),
        .busy(math_busy),
        .done(math_done),
        .valid(math_valid),
        .gain_mdb(gain_mdb),
        .phase_mdeg(phase_mdeg),
        .quality_mdb(quality_mdb));
    reg push_cycle;
    reg [159:0] cycle_data;
    wire push_best;
    wire [159:0] best_data;
    wire best_overflow;
    fra_best_result_selector selector(
        .clk(clk),
        .rst_n(rst_n),
        .clear(gen_sweep_start),
        .push(push_cycle),
        .record_in(cycle_data),
        .last_cycle(cycle_data[126]),
        .push_best(push_best),
        .best_data(best_data));
    fra_result_buffer #(.BEST_DEPTH(BEST_DEPTH),
        .CYCLE_DEPTH(CYCLE_DEPTH)) results(
        .clk(clk),
        .rst_n(rst_n),
        .clear(gen_sweep_start),
        .push_cycle(push_cycle),
        .push_best(push_best),
        .cycle_data(cycle_data),
        .best_data(best_data),
        .best_count(best_count),
        .cycle_count(cycle_count),
        .best_overflow(best_overflow),
        .best_index(best_index),
        .cycle_index(cycle_index),
        .best_read(best_read),
        .cycle_read(cycle_read),
        .best_read_valid(best_read_valid),
        .cycle_read_valid(cycle_read_valid));
    // Diagnostic idle indication only. Do NOT gate normal frequency updates.
    assign frequency_ready=adc_ready && capture_idle && !processing_busy && !push_cycle && !push_best;
    assign overflow=best_overflow||capture_overflow;
    reg [2:0] state;
    reg seen_done;
    reg [2:0] drain;
    reg [31:0] begin_tick;
    reg [31:0] elapsed;
    wire [31:0] flags={(!bad&&math_valid&&!fft_error),last,slot,gt,gf,log_n,cyc,1'b0,1'b0};
    wire [31:0] invalid_flags={1'b0,last,slot,gt,gf,log_n,cyc,1'b1,1'b0};
    always @(posedge clk) begin
        if(!rst_n) begin
            state<=0;
            seen_done<=0;
            drain<=0;
            sweep_complete<=0;
            processing_busy<=0;
            frame_take<=0;
            frame_release<=0;
            release_bank<=0;
            fft_start<=0;
            math_start<=0;
            push_cycle<=0;
            cycle_data<=0;
            b<=0;
            last<=0;
            bad<=0;
            log_n<=0;
            freq<=0;
            period<=0;
            skew<=0;
            cyc<=0;
            gt<=0;
            gf<=0;
            slot<=0;
            begin_tick<=0;
            elapsed<=0;
            last_processing_ticks<=0;
            max_processing_ticks<=0;
            deadline_miss<=0;
        end
        else begin
            frame_take<=0;
            frame_release<=0;
            fft_start<=0;
            math_start<=0;
            push_cycle<=0;
            if(gen_sweep_start) begin
                seen_done<=0;
                sweep_complete<=0;
                drain<=0;
                last_processing_ticks<=0;
                max_processing_ticks <= 0;
                deadline_miss <= 0;
            end
            else if(gen_sweep_done) seen_done<=1;
            if(seen_done && capture_idle && !processing_busy && !push_cycle && !push_best && !gen_sweep_start) begin
                if(drain==4) sweep_complete<=1;
                else drain<=drain+1'b1;
            end
            else drain<=0;
            case(state)
                0: if(frame_valid) begin
                    frame_take<=1;
                    b<=frame_bank;
                    last<=frame_last;
                    bad<=frame_bad;
                    log_n<=frame_log_n;
                    freq<=frame_freq;
                    period<=frame_period;
                    skew<=frame_skew;
                    cyc<=frame_cycle;
                    gt<=frame_gt;
                    gf<=frame_gf;
                    slot<=frame_raw_slot;
                    begin_tick<=frame_end_tick;
                    processing_busy<=1;
                    state<=1;
                end
                1: if(bad) begin
                    cycle_data<={32'h80000000,invalid_flags,32'b0,32'b0,freq};
                    push_cycle<=1;
                    state<=4;
                end
                else begin
                    fft_start<=1;
                    state<=2;
                end
                2: if(fft_done) begin
                    if(fft_error) begin
                        cycle_data<={32'h80000000,invalid_flags,32'b0,32'b0,freq};
                        push_cycle<=1;
                        state<=4;
                    end
                    else begin
                        math_start<=1;
                        state<=3;
                    end
                end
                3: if(math_done) begin
                    cycle_data<={quality_mdb,flags,phase_mdeg,gain_mdb,freq};
                    push_cycle<=1;
                    state<=4;
                end
                4: begin
                    frame_release<=1;
                    release_bank<=b;
                    // Bank is free, but keep processing_busy asserted until
                    // cycle and best-result memory pipelines have committed.
                    state <= 5;
                end
                5: state <= 6;
                6: state <= 7;
                7: begin
                    elapsed <= tick - begin_tick;
                    last_processing_ticks <= tick - begin_tick;
                    if (tick - begin_tick > max_processing_ticks)
                        max_processing_ticks <= tick - begin_tick;
                    if (tick - begin_tick > 32'd100000)
                        deadline_miss <= 1;
                    processing_busy <= 0;
                    state <= 0;
                end
                default:state<=0;
            endcase
        end
    end
endmodule
