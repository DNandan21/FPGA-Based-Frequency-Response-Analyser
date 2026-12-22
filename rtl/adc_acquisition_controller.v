`timescale 1ns/1ps
// Native NAFE SPI, autonomous CMD_MC, status-pointer polling.
// 36 kSPS nominal, zero programmed delay. Polling requires board validation.
// Parameters are board-specific defaults, NOT a verified pin map.
module adc_acquisition_controller #(
    parameter DEV_ADDR=1'b1,parameter [3:0] TCMD_AIP=1,FB_AIP=3,AIN=7,
    parameter [4:0] DRO=4,parameter [5:0] CH_DELAY=0,
    parameter BOOT_TICKS=6000000,DRDY_TIMEOUT=100000, SPI_HALF_DIV=2,
    parameter DISCARD_PAIRS=2, CONVERSION_TICKS=2778, CS_GAP_TICKS=8
    )(input clk,rst_n,input shared_spi_clk, shared_spi_stable, input [2:0] shared_spi_sel, input adc_drdy,adc_miso,output adc_cs_n,adc_sck,adc_mosi,
    // PS configures the SPI clock before issuing this one-shot boot request.
    input boot_start,
    output boot_pending, output reg boot_done,
    output reg [31:0] diag_meta,
    output reg [63:0] diag_rx,
    output reg [15:0] diag_initial_status, diag_reset_status, diag_pn2,
    output reg [2:0] diag_valid,
    input adc_run, input [7:0] cfg_t, cfg_f,
    input [4:0] cfg_rate, input [5:0] cfg_delay,
    input manual_start, manual_read, manual_wide, input [3:0] manual_channel,
    input [12:0] manual_addr, input [23:0] manual_data,
    output manual_ready, output reg manual_done, output reg [23:0] manual_result,
    input [2:0] cfg_gain_t, cfg_gain_f,
    output reg [2:0] gain_t,gain_f,output ready, output reg fault,
    output reg pair_valid,output reg signed [23:0] tcmd,feedback,
    output reg [31:0] pair_period,output reg [31:0] pair_time,output reg [31:0] tick);
    reg go;
    reg [63:0] tx;
    reg [6:0] bits;
    wire spi_done, spi_busy;
    wire [63:0] rx;
    // Native SPI samples the first payload bit on clock 17. Keep the
    // existing 40/48-clock frames and ignore their trailing eight clocks.
    (* MARK_DEBUG = "TRUE" *) wire [15:0] adc_readback16;
    assign adc_readback16 = rx[23:8];
    localparam [15:0] EXPECTED_PN2 = 16'h7338;
    adc_spi_master #(.HALF_DIV(SPI_HALF_DIV)) spi (
        .clk(clk), .rst_n(rst_n), .start(go), .spi_clk(shared_spi_clk), .spi_sel(shared_spi_sel), .tx(tx), .bits(bits),
        .miso(adc_miso), .cs_n(adc_cs_n), .sck(adc_sck), .mosi(adc_mosi),
        .busy(spi_busy), .done(spi_done), .rx(rx));

    // Sir's working code uses wire headers 0x8xxx / 0xCxxx.
    function [15:0] hdr;
        input rd;
        input [12:0] addr;
        begin hdr={DEV_ADDR,rd,addr,1'b0}; end
    endfunction
    task send;
        input [15:0] h;
        begin tx<={h,48'd0}; bits<=16; go<=1; end
    endtask
    task write16;
        input [12:0] a;
        input [15:0] d;
        begin tx<={hdr(1'b0,a),d,32'd0}; bits<=32; go<=1; end
    endtask
    task read16;
        input [12:0] a;
        begin tx<={hdr(1'b1,a),48'd0}; bits<=40; go<=1; end
    endtask
    task read24;
        input [12:0] a;
        begin tx<={hdr(1'b1,a),48'd0}; bits<=48; go<=1; end
    endtask
    function [15:0] config0;
        input [7:0] mux;
        input [2:0] gain;
        begin config0={mux,gain,1'b1,4'b0001}; end
    endfunction
    wire [15:0] conf_t=config0(cfg_t,gain_t);
    wire [15:0] conf_f=config0(cfg_f,gain_f);
    wire [15:0] conf_rate={8'd0,cfg_rate,3'd0};
    wire [15:0] conf_delay={cfg_delay,10'd0};

    localparam BOOT=0, ISSUE=1, WAIT_SPI=2, GAP=3, IDLE=4,
               CONVERT_WAIT=5, FAILED=6, WAIT_BOOT=7;
    localparam BOOT_RESET=0, BOOT_STATUS=1, BOOT_ID=2,
               INIT_FIRST=3, INIT_LAST=21,
               PAIR_SELECT=22, PAIR_CMD_T=23, PAIR_READ_T=24,
               PAIR_CMD_F=25, PAIR_READ_F=26,
               STOP_CMD=27, MAN_SELECT=28, MAN_ACCESS=29, FINAL_READ=30, PAIR_SELECT_F=31, POLL_T=32, POLL_F=33, BOOT_PRE_STATUS=34;
    (* MARK_DEBUG = "TRUE" *) reg [2:0] state;
    reg [2:0] next_state;
    (* MARK_DEBUG = "TRUE" *) reg [5:0] step;
    reg [31:0] counter, polls, last_stamp, stamp;
    reg have_stamp, ready_q;
    reg [31:0] discard;
    reg signed [23:0] ref_sample;
    reg [18:0] man_q;
    reg [23:0] man_data_q;
    assign boot_pending=(state==WAIT_BOOT) && !fault;
    assign ready=ready_q && adc_run && !fault;
    assign manual_ready=(state==IDLE) && !adc_run && !fault;

    always @(posedge clk) begin
        if(!rst_n) tick<=0;
        else tick<=tick+1'b1;
    end
    always @(posedge clk) begin
        if(!rst_n) begin
            go<=0; tx<=0; bits<=0; state<=WAIT_BOOT; next_state<=IDLE;
            step<=0; counter<=0; polls<=0; last_stamp<=0; stamp<=0;
            have_stamp<=0; ready_q<=0; fault<=0; discard<=0;
            gain_t<=0; gain_f<=0; pair_valid<=0; tcmd<=0; feedback<=0;
            pair_period<=0; pair_time<=0; ref_sample<=0;
            manual_done<=0; manual_result<=0; man_q<=0; man_data_q<=0;
            boot_done<=0;
            diag_meta<=0; diag_rx<=0;
            diag_initial_status<=0; diag_reset_status<=0; diag_pn2<=0;
            diag_valid<=0;
        end else begin
            go<=0; pair_valid<=0; manual_done<=0;
            case(state)
                WAIT_BOOT: begin
                    // No ADC clocks/commands until the PS explicitly starts boot.
                    if(boot_start && shared_spi_stable) begin
                        counter<=0; polls<=0; step<=BOOT_PRE_STATUS; state<=BOOT;
                    end
                end
                // Respect the original power-up delay; also allow the ADC to
                // finish resetting before starting post-reset polling.
                BOOT: if(shared_spi_stable && counter>=BOOT_TICKS) begin
                    counter<=0; state<=ISSUE;
                end else if(counter<BOOT_TICKS) counter<=counter+1'b1;
                IDLE: begin
                    ready_q<=0;
                    if(manual_start && !adc_run) begin
                        man_q<={manual_wide,manual_read,manual_channel,manual_addr};
                        man_data_q<=manual_data;
                        step<=MAN_SELECT; state<=ISSUE;
                    end else if(adc_run) begin
                        gain_t<=cfg_gain_t; gain_f<=cfg_gain_f;
                         if(cfg_rate!=5'd4 || cfg_delay!=6'd0 || !DEV_ADDR) begin fault<=1; state<=FAILED; end else begin
                        have_stamp<=0; pair_period<=0; discard<=DISCARD_PAIRS;
                        step<=INIT_FIRST; state<=ISSUE;
                         end
                    end
                end
                ISSUE: if(!spi_busy && !go && shared_spi_stable) begin
                    case(step)
                        BOOT_PRE_STATUS: read16(13'h0031);
                        BOOT_RESET: send(16'h8028);
                        BOOT_STATUS: read16(13'h0031);
                        BOOT_ID: read16(13'h007c);
                        3: write16(13'h0030,16'h8000);
                        4: read16(13'h0030);
                        5: write16(13'h0032,16'h0000);
                        6: write16(13'h0033,16'h0000);
                        7: write16(13'h0024,16'h0006);
                        8: read16(13'h0024);
                        9: send(16'h8004);
                        10: write16(13'h0020,conf_t);
                        11: read16(13'h0020);
                        12: write16(13'h0021,conf_rate);
                        13: read16(13'h0021);
                        14: write16(13'h0022,conf_delay);
                        15: read16(13'h0022);
                        16: send(16'h8002);
                        17: write16(13'h0020,conf_f);
                        18: read16(13'h0020);
                        19: write16(13'h0021,conf_rate);
                        20: read16(13'h0021);
                        21: write16(13'h0022,conf_delay);
                        FINAL_READ: read16(13'h0022);
                        PAIR_SELECT: send(16'h8002);
                        PAIR_SELECT_F: send(16'h8002);
                        PAIR_CMD_T: send(16'hc006);
                        POLL_T,POLL_F: read16(13'h0031);
                        PAIR_READ_T: read24(13'h0042);
                        PAIR_READ_F: read24(13'h0041);
                        STOP_CMD: send(16'h8020);
                        MAN_SELECT: send(16'h8000 | ({12'd0,man_q[16:13]}<<1));
                        MAN_ACCESS: begin
                            if(man_q[17]) begin
                                if(man_q[18]) read24(man_q[12:0]);
                                else read16(man_q[12:0]);
                            end else if(man_q[18]) begin
                                tx<={hdr(1'b0,man_q[12:0]),man_data_q,24'd0};
                                bits<=40; go<=1;
                            end else write16(man_q[12:0],man_data_q[15:0]);
                        end
                        default: send(16'h8020);
                    endcase
                    state<=WAIT_SPI;
                end
                WAIT_SPI: if(spi_done) begin
                    counter<=0; state<=GAP; next_state<=ISSUE;
                    // Atomic snapshot of the completed transaction. In FAILED,
                    // no more transactions occur, so the failure evidence stays latched.
                    diag_meta<={2'b00,1'b1,step,bits,tx[63:48]};
                    diag_rx<=rx;
                    case(step)
                        BOOT_PRE_STATUS: begin
                            diag_initial_status<=adc_readback16;
                            diag_valid[0]<=1;
                            step<=BOOT_RESET;
                        end
                        BOOT_RESET: begin
                            step<=BOOT_STATUS; polls<=0; state<=BOOT;
                        end
                        BOOT_STATUS: begin
                            diag_reset_status<=adc_readback16;
                            diag_valid[1]<=1;
                            if(adc_readback16 != 16'hffff && adc_readback16[13]) begin
                                step<=BOOT_ID; polls<=0;
                            end
                            else if(polls>=BOOT_TICKS/128 + DRDY_TIMEOUT/128) begin fault<=1; state<=FAILED; end
                            else polls<=polls+1'b1;
                        end
                        BOOT_ID: begin
                            diag_pn2<=adc_readback16;
                            diag_valid[2]<=1;
                            if(adc_readback16 == EXPECTED_PN2) begin
                                boot_done<=1; next_state<=IDLE;
                            end else begin fault<=1; state<=FAILED; end
                        end
                        // Compare readback to the actual configuration sent.
                        4,8,11,13,15,18,20: begin
                            if((step==4 && rx[23:8]!=16'h8000) ||
                               (step==8 && rx[23:8]!=16'h0006) ||
                               (step==11 && rx[23:8]!=conf_t) ||
                               (step==13 && rx[23:8]!=conf_rate) ||
                               (step==15 && rx[23:8]!=conf_delay) ||
                               (step==18 && rx[23:8]!=conf_f) ||
                               (step==20 && rx[23:8]!=conf_rate)) begin
                                fault<=1; state<=FAILED;
                            end else step<=step+1'b1;
                        end
                        21: step<=FINAL_READ;
                        FINAL_READ: begin
                            if(rx[23:8]!=conf_delay) begin fault<=1; state<=FAILED; end
                            else step<=PAIR_SELECT;
                        end
                        PAIR_SELECT: begin
                            if(!adc_run) step<=STOP_CMD;
                            else step<=PAIR_CMD_T;
                        end
                        PAIR_CMD_T: begin polls<=0; step<=POLL_T; end
                        // CH1 active means preceding CH2 has completed. Discard first pairs.
                        POLL_T: begin
                            if(!adc_run) step<=STOP_CMD;
                            else if(rx[15:12]==4'd1) begin stamp<=tick;step<=PAIR_READ_T;polls<=0;end
                            else if(polls>=DRDY_TIMEOUT/100) begin fault<=1;state<=FAILED;end
                            else polls<=polls+1'b1;
                        end
                        PAIR_READ_T: begin ref_sample<=rx[31:8];step<=POLL_F;end
                        POLL_F: begin
                            if(!adc_run) step<=STOP_CMD;
                            else if(rx[15:12]==4'd2) begin step<=PAIR_READ_F;polls<=0;end
                            else if(polls>=DRDY_TIMEOUT/100) begin fault<=1;state<=FAILED;end
                            else polls<=polls+1'b1;
                        end
                        PAIR_READ_F: begin
                            if(adc_run) begin
                                if(have_stamp) pair_period<=stamp-last_stamp;
                                last_stamp<=stamp;have_stamp<=1;
                                if(discard!=0) discard<=discard-1'b1;
                                else if(have_stamp) begin tcmd<=ref_sample;feedback<=rx[31:8];pair_time<=stamp;pair_valid<=1;ready_q<=1;end
                                step<=POLL_T;
                            end else begin ready_q<=0;step<=STOP_CMD;end
                        end
                        STOP_CMD: begin ready_q<=0; next_state<=IDLE; end
                        MAN_SELECT: step<=MAN_ACCESS;
                        MAN_ACCESS: begin
                            manual_result<=man_q[17] ? (man_q[18] ? rx[31:8] : {8'd0,rx[23:8]}) : 24'd0;
                            manual_done<=1; next_state<=IDLE;
                        end
                        default: step<=step+1'b1;
                    endcase
                end
                GAP: if(counter>=CS_GAP_TICKS-1) begin counter<=0; state<=next_state; end
                     else counter<=counter+1'b1;
                CONVERT_WAIT: if(counter>=CONVERSION_TICKS-1) begin counter<=0; state<=ISSUE; end
                              else counter<=counter+1'b1;
                FAILED: begin ready_q<=0; fault<=1; end
                default: begin state<=FAILED; fault<=1; end
            endcase
        end
    end
endmodule

