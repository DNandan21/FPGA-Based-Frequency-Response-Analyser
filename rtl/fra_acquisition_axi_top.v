`timescale 1ns/1ps
// AXI4-Lite slave with ADC control and idle-only register transactions.
module fra_acquisition_axi_top #(
    parameter BOOT_TICKS=6000000,DRDY_TIMEOUT=100000,SPI_HALF_DIV=2,ALLOW_EXTENDED_PGA=0,
    parameter DEV_ADDR=1'b1,parameter [3:0] TCMD_AIP=1,FB_AIP=3,AIN=7,
    parameter [4:0] DRO=4,parameter [5:0] CH_DELAY=0,parameter BEST_DEPTH=10000,CYCLE_DEPTH=4096
    )(input s_axi_aclk,s_axi_aresetn,input [7:0] s_axi_awaddr,input [2:0] s_axi_awprot,input s_axi_awvalid,output s_axi_awready,
    input [31:0] s_axi_wdata,input [3:0] s_axi_wstrb,input s_axi_wvalid,output s_axi_wready,output reg [1:0] s_axi_bresp,output reg s_axi_bvalid,input s_axi_bready,
    input [7:0] s_axi_araddr,input [2:0] s_axi_arprot,input s_axi_arvalid,output s_axi_arready,output reg [31:0] s_axi_rdata,output reg [1:0] s_axi_rresp,output reg s_axi_rvalid,input s_axi_rready,
    input gen_sweep_start,gen_sweep_done,gen_cycle_start,gen_cycle_end,input [31:0] gen_freq_mhz,gen_period_ticks,input [15:0] gen_cycle_index,input gen_last_cycle,
    input clk_64mhz, clk_48mhz, clk_40mhz, adc_clock_available,
    input adc_drdy,adc_miso,output adc_cs_n,adc_sck,adc_mosi,output adc_ready,adc_fault,sweep_complete, output frequency_ready);
    reg adc_run, sweep_active, manual_start, manual_pending, manual_done_latched;
    reg boot_start;
    wire boot_pending, boot_done;
    wire [31:0] diag_meta;
    wire [63:0] diag_rx;
    wire [15:0] diag_initial_status, diag_reset_status, diag_pn2;
    wire [2:0] diag_valid;
    reg [7:0] cfg_t,cfg_f;
    // Conversion rate is fixed throughout the sweep (and in this release).
    wire [4:0] cfg_rate = DRO;
    wire [5:0] cfg_delay = CH_DELAY;
    // 0x7C: [2:0] T PGA, [6:4] F PGA, [8:9] differential modes,
    // [10:11] manual gain override enables. Reset uses Sir's differential
    // AI1P/AI1N and AI3P/AI3N, PGA code 3 on both channels.
    reg [11:0] range_cfg;
    wire mode_t_diff = range_cfg[8];
    wire mode_f_diff = range_cfg[9];
    wire [2:0] cfg_gain_t = range_cfg[10] ? range_cfg[2:0] : (mode_t_diff ? 3'd1 : 3'd0);
    wire [2:0] cfg_gain_f = range_cfg[11] ? range_cfg[6:4] : (mode_f_diff ? 3'd1 : 3'd0);
    function mux_valid;
        input [7:0] mux;
        input diff;
        reg p_signal, n_signal, p_ref, n_ref;
        begin
            p_signal = mux[7:4] >= 1 && mux[7:4] <= 4;
            n_signal = mux[3:0] >= 1 && mux[3:0] <= 4;
            p_ref = mux[7:4] == 0 || mux[7:4] == 7;
            n_ref = mux[3:0] == 0 || mux[3:0] == 7;
            mux_valid = diff ? (p_signal && n_signal) :
                        ((p_signal && n_ref) || (p_ref && n_signal));
        end
    endfunction
    wire config_valid = mux_valid(cfg_t,mode_t_diff) && mux_valid(cfg_f,mode_f_diff);
    reg [18:0] manual_control;
    reg [23:0] manual_data;
    wire manual_ready,manual_done;
    // Independent ADC speed: 0/1/2/3/4 = 32/24/16/10/8 MHz.
    // Switch only before boot or when the acquisition FSM is idle. Guard for 100 AXI ticks.
    reg [2:0] adc_spi_sel;
    reg [7:0] adc_switch_guard;
    wire adc_spi_clk, adc_clk_64_48;
    wire adc_spi_stable = adc_clock_available && (adc_switch_guard == 0);
    wire adc_speed_ready = (boot_pending || manual_ready) && !boot_start && !adc_run && !manual_pending &&
                           !sweep_active && !gen_sweep_start && adc_spi_stable;
    BUFGMUX_CTRL adc_mux_1 (.I0(clk_64mhz), .I1(clk_48mhz),
        .S(adc_spi_sel == 3'd1), .O(adc_clk_64_48));
    BUFGMUX_CTRL adc_mux_2 (.I0(adc_clk_64_48), .I1(clk_40mhz),
        .S(adc_spi_sel == 3'd3), .O(adc_spi_clk));
    wire [23:0] manual_result;
    wire manual_read=manual_control[17],manual_wide=manual_control[18];
    // Register map access permissions from NXP tables 29-31.
    function reg_allowed;
        input [12:0] a;
        input rd,wide;
        input [23:0] data;
        begin
            reg_allowed=0;
            if(wide) begin
                if((a>=13'h40 && a<=13'h6f)||(a>=13'h80 && a<=13'had))
                reg_allowed=rd || ((a>=13'h50 && a<=13'h6f)||(a>=13'h80 && a<=13'had));
            end
            else begin
                if((a>=13'h20 && a<=13'h27)||(a>=13'h29 && a<=13'h37)||(a>=13'h7c && a<=13'h7f))
                reg_allowed=rd || (a<=13'h24)||(a>=13'h2a && a<=13'h2c)||a==13'h2f||a==13'h32||a==13'h33||a==13'h37;
                // Permit SYS_CONFIG0 writes only with the protocol kept in 24-bit, no CRC/status mode.
                if(a==13'h30 && !rd) reg_allowed=(data[15:0]&16'h40c0)==0;
            end
        end
    endfunction
    wire [3:0] manual_channel=manual_control[16:13];
    wire [12:0] manual_addr=manual_control[12:0];
    reg [31:0] best_index,cycle_index;
    reg [11:0] raw_index;
    wire [159:0] best_read,cycle_read;
    wire [47:0] raw_read;
    wire best_read_valid,cycle_read_valid;
    wire [31:0] best_count,cycle_count,measured_pair_ticks,last_processing_ticks,max_processing_ticks;
    wire [2:0] adc_gain_t,adc_gain_f;
    wire capture_active,processing_busy,overflow,deadline_miss;
    fra_acquisition_core #(.BOOT_TICKS(BOOT_TICKS),
        .DRDY_TIMEOUT(DRDY_TIMEOUT),
        .SPI_HALF_DIV(SPI_HALF_DIV),
        .DEV_ADDR(DEV_ADDR),
        .TCMD_AIP(TCMD_AIP),
        .FB_AIP(FB_AIP),
        .AIN(AIN),
        .DRO(DRO),
        .CH_DELAY(CH_DELAY),
        .BEST_DEPTH(BEST_DEPTH),
        .CYCLE_DEPTH(CYCLE_DEPTH)) core(
    .boot_start(boot_start), .boot_pending(boot_pending), .boot_done(boot_done),
    .diag_meta(diag_meta), .diag_rx(diag_rx),
    .diag_initial_status(diag_initial_status), .diag_reset_status(diag_reset_status),
    .diag_pn2(diag_pn2), .diag_valid(diag_valid),
    .adc_run(adc_run), .cfg_t(cfg_t), .cfg_f(cfg_f), .cfg_rate(cfg_rate), .cfg_delay(cfg_delay),
    .cfg_gain_t(cfg_gain_t), .cfg_gain_f(cfg_gain_f), .mode_t_diff(mode_t_diff), .mode_f_diff(mode_f_diff),
    .manual_start(manual_start), .manual_read(manual_read), .manual_wide(manual_wide),
    .manual_channel(manual_channel), .manual_addr(manual_addr), .manual_data(manual_data),
    .manual_ready(manual_ready), .manual_done(manual_done), .manual_result(manual_result),
    .clk(s_axi_aclk),
        .rst_n(s_axi_aresetn),
        .gen_sweep_start(gen_sweep_start),
        .gen_sweep_done(gen_sweep_done),
        .gen_cycle_start(gen_cycle_start),
        .gen_cycle_end(gen_cycle_end),
        .gen_freq_mhz(gen_freq_mhz),
        .gen_period_ticks(gen_period_ticks),
        .gen_cycle_index(gen_cycle_index),
        .gen_last_cycle(gen_last_cycle),
        .adc_drdy(adc_drdy), .shared_spi_clk(adc_spi_clk), .shared_spi_sel(adc_spi_sel),
        .shared_spi_stable(adc_spi_stable),
        .adc_miso(adc_miso),
        .adc_cs_n(adc_cs_n),
        .adc_sck(adc_sck),
        .adc_mosi(adc_mosi),
        .adc_ready(adc_ready),
        .adc_fault(adc_fault),
        .sweep_complete(sweep_complete),
        .frequency_ready(frequency_ready),
        .capture_active(capture_active),
        .processing_busy(processing_busy),
        .overflow(overflow),
        .best_index(best_index),
        .cycle_index(cycle_index),
        .raw_index(raw_index),
        .best_read(best_read),
        .cycle_read(cycle_read),
        .best_read_valid(best_read_valid),
        .cycle_read_valid(cycle_read_valid),
        .raw_read(raw_read),
        .best_count(best_count),
        .cycle_count(cycle_count),
        .measured_pair_ticks(measured_pair_ticks),
        .adc_gain_t(adc_gain_t),
        .adc_gain_f(adc_gain_f),
        .last_processing_ticks(last_processing_ticks),
        .max_processing_ticks(max_processing_ticks),
        .deadline_miss(deadline_miss));
    reg aw_hold,w_hold;
    reg [7:0] aw_q;
    reg [31:0] w_q;
    reg [3:0] strb_q;
    reg [7:0] ar_q;
    reg [1:0] read_wait;
    assign s_axi_awready=!aw_hold&&!s_axi_bvalid;
    assign s_axi_wready=!w_hold&&!s_axi_bvalid;
    assign s_axi_arready=!s_axi_rvalid&&read_wait==0;
    function [31:0] merge;
        input [31:0] oldval,newval;
        input [3:0] mask;
        integer k;
        begin
            merge=oldval;
            for(k=0;k<4;k=k+1)if(mask[k])merge[k*8+:8]=newval[k*8+:8];
        end
    endfunction
    always @(posedge s_axi_aclk) begin
        if(!s_axi_aresetn) begin
            adc_run<=0;
            boot_start<=0;
            adc_spi_sel<=3'd0;
            adc_switch_guard<=0;
            sweep_active<=0;
            manual_start<=0;
            manual_pending<=0;
            manual_done_latched<=0;
            cfg_t<={TCMD_AIP,TCMD_AIP};
            cfg_f<={FB_AIP,FB_AIP};
            range_cfg<=12'hF33;
            manual_control<=0;
            manual_data<=0;
            aw_hold<=0;
            w_hold<=0;
            aw_q<=0;
            w_q<=0;
            strb_q<=0;
            s_axi_bvalid<=0;
            s_axi_bresp<=0;
            best_index<=0;
            cycle_index<=0;
            raw_index<=0;
            ar_q<=0;
            read_wait<=0;
            s_axi_rdata<=0;
            s_axi_rresp<=0;
            s_axi_rvalid<=0;
        end
        else begin
            boot_start<=0;
            manual_start<=0;
            if(adc_switch_guard!=0) adc_switch_guard<=adc_switch_guard-1'b1;
            if(gen_sweep_start) sweep_active<=1;
            if(sweep_complete && !gen_sweep_start) sweep_active<=0;
            if(manual_done) begin
                manual_pending<=0;
                manual_done_latched<=1;
            end
            if(s_axi_awready&&s_axi_awvalid) begin
                aw_hold<=1;
                aw_q<=s_axi_awaddr;
            end
            if(s_axi_wready&&s_axi_wvalid) begin
                w_hold<=1;
                w_q<=s_axi_wdata;
                strb_q<=s_axi_wstrb;
            end
            if(s_axi_bvalid&&s_axi_bready) s_axi_bvalid<=0;
            if(aw_hold&&w_hold&&!s_axi_bvalid) begin
                aw_hold<=0;
                w_hold<=0;
                s_axi_bvalid<=1;
                s_axi_bresp<=0;
                case(aw_q)
                    8'h10:best_index<=merge(best_index,w_q,strb_q);
                    8'h28:cycle_index<=merge(cycle_index,w_q,strb_q);
                    8'h40:raw_index<=merge({20'b0,raw_index},w_q,strb_q);
                    8'h60: if(strb_q==4'hf && !sweep_active && !manual_pending && !gen_sweep_start) begin
                        if(w_q[0] && !adc_run && (!manual_ready || !config_valid || !adc_spi_stable)) s_axi_bresp<=2'b10;
                        else adc_run<=w_q[0];
                    end
                    else s_axi_bresp<=2'b10;
                    8'h64: if(!adc_run && !manual_pending && strb_q==4'hf && w_q[15:12]<=7 && w_q[11:8]<=7 && w_q[7:4]<=7 && w_q[3:0]<=7) begin
                        cfg_t<=w_q[7:0];
                        cfg_f<=w_q[15:8];
                    end
                    else s_axi_bresp<=2'b10;
                    // Fixed-rate register: readback only. Reject writes.
                    8'h68: s_axi_bresp <= 2'b10;
                    // New 0x88 command: write 1 only before boot, with settled SPI clock.
                    // Faults are sticky until hardware reset; no automatic retry.
                    8'h88: if(boot_pending && !boot_start && adc_speed_ready &&
                              strb_q==4'hf && w_q==32'd1) boot_start<=1;
                            else s_axi_bresp<=2'b10;
                    8'h80: if(adc_speed_ready && strb_q==4'hf && w_q<=4) begin
                        if(adc_spi_sel!=w_q[2:0]) begin
                            adc_spi_sel<=w_q[2:0];
                            adc_switch_guard<=8'd100;
                        end
                    end else s_axi_bresp<=2'b10;
                    8'h7c: if (!adc_run && !manual_pending && strb_q == 4'hf &&
                               (w_q & 32'hfffff088) == 0 &&
                               (ALLOW_EXTENDED_PGA ||
                                ((!w_q[10] || w_q[2:0] <= 3) &&
                                 (!w_q[11] || w_q[6:4] <= 3)))) begin
                        range_cfg <= w_q[11:0];
                    end else s_axi_bresp <= 2'b10;
                    8'h6c: if(!adc_run && !manual_pending && strb_q==4'hf) manual_control<=w_q[18:0];
                    else s_axi_bresp<=2'b10;
                    8'h70: if(!adc_run && !manual_pending && strb_q==4'hf) manual_data<=w_q[23:0];
                    else s_axi_bresp<=2'b10;
                    8'h74: if(manual_ready && adc_spi_stable && !manual_pending && strb_q==4'hf && w_q[0] && reg_allowed(manual_addr,manual_read,manual_wide,manual_data)) begin
                        manual_start<=1;
                        manual_pending<=1;
                        manual_done_latched<=0;
                    end
                    else s_axi_bresp<=2'b10;
                    default:s_axi_bresp<=2'b10;
                endcase
            end
            if(s_axi_rvalid&&s_axi_rready) s_axi_rvalid<=0;
            if(s_axi_arvalid&&s_axi_arready) begin
                ar_q<=s_axi_araddr;
                read_wait<=2;
            end
            else if(read_wait!=0) begin
                read_wait<=read_wait-1'b1;
                if(read_wait==1) begin
                    s_axi_rvalid<=1;
                    s_axi_rresp<=0;
                    s_axi_rdata<=0;
                    case(ar_q)
                        8'h00:s_axi_rdata<=32'h46524113;
                        8'h04:s_axi_rdata<={23'b0,deadline_miss,cycle_read_valid,best_read_valid,overflow,adc_fault,sweep_complete,processing_busy,capture_active,adc_ready};
                        8'h08:s_axi_rdata<=best_count;
                        8'h0c:s_axi_rdata<=cycle_count;
                        8'h10:s_axi_rdata<=best_index;
                        8'h14:s_axi_rdata<=best_read_valid?best_read[31:0]:0;
                        8'h18:s_axi_rdata<=best_read_valid?best_read[63:32]:0;
                        8'h1c:s_axi_rdata<=best_read_valid?best_read[95:64]:0;
                        8'h20:s_axi_rdata<=best_read_valid?best_read[127:96]:0;
                        8'h24:s_axi_rdata<=best_read_valid?best_read[159:128]:0;
                        8'h28:s_axi_rdata<=cycle_index;
                        8'h2c:s_axi_rdata<=cycle_read_valid?cycle_read[31:0]:0;
                        8'h30:s_axi_rdata<=cycle_read_valid?cycle_read[63:32]:0;
                        8'h34:s_axi_rdata<=cycle_read_valid?cycle_read[95:64]:0;
                        8'h38:s_axi_rdata<=cycle_read_valid?cycle_read[127:96]:0;
                        8'h3c:s_axi_rdata<=cycle_read_valid?cycle_read[159:128]:0;
                        8'h40:s_axi_rdata<={20'b0,raw_index};
                        8'h44:s_axi_rdata<={{8{raw_read[47]}},raw_read[47:24]};
                        8'h48:s_axi_rdata<={{8{raw_read[23]}},raw_read[23:0]};
                        8'h4c:s_axi_rdata<=measured_pair_ticks;
                        8'h50:s_axi_rdata<={26'b0,adc_gain_f,adc_gain_t};
                        8'h54:s_axi_rdata<=last_processing_ticks;
                        8'h58:s_axi_rdata<=max_processing_ticks;
                        8'h60:s_axi_rdata<={28'b0,frequency_ready,manual_ready,sweep_active,adc_run};
                        8'h64:s_axi_rdata<={16'b0,cfg_f,cfg_t};
                        8'h68:s_axi_rdata<={18'b0,cfg_delay,3'b0,cfg_rate};
                        8'h6c:s_axi_rdata<={13'b0,manual_control};
                        8'h70:s_axi_rdata<={8'b0,manual_data};
                        8'h74:s_axi_rdata<={29'b0,manual_ready,manual_done_latched,manual_pending};
                        8'h78:s_axi_rdata<={8'b0,manual_result};
                        8'h7c:s_axi_rdata<={20'b0,range_cfg};
                        8'h80:s_axi_rdata<={29'b0,adc_spi_sel};
                        // bit0: ready to change; bit1: switching; bit2: clock stable
                        8'h84:s_axi_rdata<={29'b0,adc_spi_stable,(adc_switch_guard!=0),adc_speed_ready};
                        // bit0 awaiting PS, bit1 boot active, bit2 boot verified, bit3 fault
                        8'h88:s_axi_rdata<={28'b0,adc_fault,boot_done,
                            (!boot_pending && !boot_done && !adc_fault),boot_pending};
                        // [15:0] header, [22:16] bit count, [28:23] FSM step, [29] valid
                        8'h8c:s_axi_rdata<=diag_meta;
                        8'h90:s_axi_rdata<=diag_rx[31:0];
                        8'h94:s_axi_rdata<=diag_rx[63:32];
                        8'h98:s_axi_rdata<={diag_reset_status,diag_initial_status};
                        8'h9c:s_axi_rdata<={13'b0,diag_valid,diag_pn2};
                        default:s_axi_rresp<=2'b10;
                    endcase
                end
            end
        end
    end
endmodule
