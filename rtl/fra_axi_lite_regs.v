`timescale 1ns / 1ps

module fra_axi_lite_regs #(
    parameter [2:0] DAC_CHANNEL = 3'd0,
    parameter [3:0] DAC_SPAN = 4'h3,
    parameter INTEGRATED_MODE = 0
)( 

    // =========================================
    // AXI4-LITE INTERFACE
    // =========================================

    input wire s_axi_aclk,
    input wire s_axi_aresetn,

    // AXI write address channel
    input wire [11:0] s_axi_awaddr,
    input wire [2:0] s_axi_awprot,
    input wire s_axi_awvalid,
    output wire s_axi_awready,

    // AXI write data channel
    input wire [31:0] s_axi_wdata,
    input wire [3:0] s_axi_wstrb,
    input wire s_axi_wvalid,
    output wire s_axi_wready,

    // AXI write response channel
    output reg [1:0] s_axi_bresp,
    output reg s_axi_bvalid,
    input wire s_axi_bready,

    // AXI read address channel
    input wire [11:0] s_axi_araddr,
    input wire [2:0] s_axi_arprot,
    input wire s_axi_arvalid,
    output wire s_axi_arready,

    // AXI read data channel
    output reg [31:0] s_axi_rdata,
    output reg [1:0] s_axi_rresp,
    output reg s_axi_rvalid,
    input wire s_axi_rready,


    // =========================================
    // FREQUENCY SWEEP CONTROL
    // =========================================

    output reg start,

    output reg [31:0] start_freq,
    output reg [31:0] stop_freq,
    output reg [31:0] step_freq,
    output reg [31:0] num_cycles,

    output reg [15:0] amplitude,

    // DAC range and SPI frequency configuration
    output reg dac_config_start,
    output reg [3:0] dac_range_sel,
    input wire dac_config_ready, dac_config_busy,
    input wire dac_config_done, dac_config_error,
    input wire [3:0] active_range,
    output reg freq_start,
    output reg [2:0] freq_sel,
    input wire freq_ready, freq_busy, freq_done, freq_error,
    input wire [2:0] active_freq_sel,


    // =========================================
    // FREQUENCY SWEEP STATUS
    // =========================================

    input wire start_ready,
    input wire busy,
    input wire init_done_gen,

    input wire sweep_done,
    input wire error,
    input wire overflow,
    input wire early_sample,

    input wire [31:0] current_freq,


    // =========================================
    // DAC READBACK CONTROL AND STATUS
    // =========================================

    output reg dac_read_start,
    output reg [7:0] dac_read_cmd,

    input wire dac_read_ready,
    input wire dac_read_busy,
    input wire dac_read_done,
    input wire dac_read_error,

    input wire [15:0] dac_read_data,


    // =========================================
    // DAC MANUAL WRITE CONTROL AND STATUS
    // =========================================

    output reg dac_write_start,
    output reg [7:0] dac_write_addr,
    output reg [15:0] dac_write_data,

    output wire dac_write_batch_busy,

    input wire dac_write_ready,
    input wire dac_write_busy,
    input wire dac_write_done,
    input wire dac_write_error

);

    // =========================================
    // REGISTER ADDRESS MAP
    // =========================================

    localparam [11:0]

        // Existing sweep registers

        A_CONTROL = 12'h000,
        A_STATUS  = 12'h004,
        A_START   = 12'h008,
        A_STOP    = 12'h00C,
        A_STEP    = 12'h010,
        A_CYCLES  = 12'h014,
        A_CURRENT = 12'h018,


        // Existing DAC readback registers

        A_DAC_READ_ADDR   = 12'h01C,
        A_DAC_READ_CTRL   = 12'h020,
        A_DAC_READ_STATUS = 12'h024,
        A_DAC_READ_DATA   = 12'h028,


        // New amplitude register

        A_AMPLITUDE = 12'h02C,


        // New DAC manual write registers

        A_DAC_WRITE_ADDR       = 12'h030,
        A_DAC_WRITE_COUNT      = 12'h034,
        A_DAC_WRITE_CTRL       = 12'h038,
        A_DAC_WRITE_STATUS     = 12'h03C,
        A_DAC_WRITE_MODE       = 12'h040,
        A_DAC_WRITE_BYTES_DONE = 12'h044,
        A_DAC_RANGE            = 12'h048,
        A_SPI_FREQ             = 12'h04C,
        A_DAC_RANGE_STATUS     = 12'h050,
        A_SPI_FREQ_STATUS      = 12'h054,


        // Manual write data buffer

        A_BUFFER_BASE = 12'h100,
        A_BUFFER_LAST = 12'h4FC;


    // AXI response types

    localparam [1:0] OKAY   = 2'b00,
                     SLVERR = 2'b10;


    // =========================================
    // AXI ADDRESS AND DATA STORAGE
    // =========================================

    reg aw_pending;
    reg w_pending;

    reg [11:0] awaddr_q;
    reg [31:0] wdata_q;
    reg [3:0] wstrb_q;


    // =========================================
    // SWEEP CONFIGURATION REGISTERS
    // =========================================

    reg [31:0] cfg_start;
    reg [31:0] cfg_stop;
    reg [31:0] cfg_step;
    reg [31:0] cfg_cycles;

    // PS amplitude is in millivolts peak-to-peak.
    reg [15:0] cfg_amplitude;
    wire [15:0] calculated_scale;
    wire amplitude_valid;
    reg range_done_sticky, range_error_sticky, range_rejected_sticky;
    reg freq_done_sticky, freq_error_sticky, freq_rejected_sticky;

    amplitude_calculator u_amplitude (
        .clk(s_axi_aclk),
        .rst_n(s_axi_aresetn),
        .amplitude_mv_pp(cfg_amplitude),
        .dac_range(active_range),
        .amplitude_scale(calculated_scale),
        .amplitude_valid(amplitude_valid)
    );

    reg done_sticky;
    reg rejected_sticky;


    // =========================================
    // DAC READBACK REGISTERS
    // =========================================

    reg [7:0] cfg_dac_read_cmd;

    reg [15:0] dac_read_data_reg;

    reg dac_done_sticky;
    reg dac_error_sticky;
    reg dac_rejected_sticky;


    // =========================================
    // DAC MANUAL WRITE CONFIGURATION
    // =========================================

    reg [7:0] cfg_dac_write_addr;

    reg [31:0] cfg_dac_write_count;

    // Mode 0: Fixed address
    // Mode 1: Sequential channel addresses

    reg cfg_dac_write_mode;


    // Manual write status registers

    reg write_done_sticky;
    reg write_error_sticky;
    reg write_rejected_sticky;

    reg [9:0] bytes_done;


    // =========================================
    // MANUAL WRITE DATA BUFFER
    // =========================================

    // 256 words, each containing 16-bit DAC data.

    reg [15:0] write_buffer [0:255];

    // Track which buffer entries have been written.

    reg [255:0] buffer_valid;


    wire buffer_write_address;
    wire buffer_read_address;

    wire [7:0] buffer_write_index;
    wire [7:0] buffer_read_index;


    assign buffer_write_address =

        (awaddr_q >= A_BUFFER_BASE) &&
        (awaddr_q <= A_BUFFER_LAST) &&
        (awaddr_q[1:0] == 2'b00);


    assign buffer_read_address =

        (s_axi_araddr >= A_BUFFER_BASE) &&
        (s_axi_araddr <= A_BUFFER_LAST) &&
        (s_axi_araddr[1:0] == 2'b00);


    assign buffer_write_index =
        (awaddr_q - A_BUFFER_BASE) >> 2;


    assign buffer_read_index =
        (s_axi_araddr - A_BUFFER_BASE) >> 2;


    // =========================================
    // MANUAL WRITE BATCH FSM
    // =========================================

    localparam [2:0]

        MW_IDLE      = 3'd0,
        MW_VALIDATE  = 3'd1,
        MW_PREPARE   = 3'd2,
        MW_ISSUE     = 3'd3,
        MW_WAIT_DONE = 3'd4;


    reg [2:0] write_state;


    // Active batch configuration

    reg [7:0] active_write_addr;

    reg [8:0] active_word_count;

    reg active_write_mode;


    // Buffer indices

    reg [7:0] validate_index;

    reg [7:0] write_index;


    assign dac_write_batch_busy =
        (write_state != MW_IDLE);


    // =========================================
    // COMMON AXI WRITE COMMIT
    // =========================================

    wire write_commit;

    assign write_commit =

        aw_pending &&
        w_pending &&
        !s_axi_bvalid;


    // =========================================
    // SWEEP CONFIGURATION VALIDATION
    // =========================================

    wire config_ok;
    wire config_idle = !dac_config_start && !dac_config_busy &&
                       !freq_start && !freq_busy;
    wire range_allowed = init_done_gen && !busy && !start && config_idle &&
                         !dac_read_start && !dac_read_busy &&
                         !dac_write_start && !dac_write_busy &&
                         !dac_write_batch_busy && dac_config_ready;
    wire freq_allowed = init_done_gen && !busy && !start && config_idle &&
                        !dac_read_start && !dac_read_busy &&
                        !dac_write_start && !dac_write_busy &&
                        !dac_write_batch_busy && freq_ready;
    wire [31:0] range_write_value = merge_bytes({28'd0, active_range}, wdata_q, wstrb_q);
    wire [31:0] freq_write_value = merge_bytes({29'd0, active_freq_sel}, wdata_q, wstrb_q);
    wire [31:0] amp_write_value = merge_bytes({16'd0, cfg_amplitude}, wdata_q, wstrb_q);

    assign config_ok =

        (cfg_start >= 32'd100) &&
        (cfg_stop <= 32'd1000000) &&
        (cfg_stop >= cfg_start) &&
        (cfg_step >= 32'd100) &&
        (cfg_cycles != 32'd0) &&
        (!INTEGRATED_MODE || cfg_cycles <= 32'd65536);


    // =========================================
    // SWEEP START ACCEPTANCE
    // =========================================

    wire sweep_allowed;
    wire start_commit;


    assign sweep_allowed =

        config_ok && amplitude_valid && config_idle &&
        start_ready &&
        !busy &&
        init_done_gen &&
        !overflow &&
        !early_sample &&

        !dac_read_busy &&
        !dac_read_start &&

        !dac_write_busy &&
        !dac_write_start &&
        !dac_write_batch_busy;


    assign start_commit =

        write_commit &&
        (awaddr_q == A_CONTROL) &&
        wstrb_q[0] &&
        wdata_q[0] &&
        sweep_allowed;


    // =========================================
    // DAC READ ACCEPTANCE
    // =========================================

    wire dac_read_allowed;
    wire dac_read_commit;


    assign dac_read_allowed =
        config_idle &&

        init_done_gen &&
        !busy &&
        !start &&

        dac_read_ready &&
        !dac_read_busy &&
        !dac_read_start &&

        !dac_write_busy &&
        !dac_write_start &&
        !dac_write_batch_busy;


    assign dac_read_commit =

        write_commit &&
        (awaddr_q == A_DAC_READ_CTRL) &&
        wstrb_q[0] &&
        wdata_q[0] &&
        dac_read_allowed;


    // =========================================
    // MANUAL WRITE ADDRESS VALIDATION
    // =========================================

    function valid_manual_addr;

        input [7:0] addr;

        begin

            case (addr[7:4])

                4'h0,
                4'h1,
                4'h2,
                4'h3,
                4'h4:

                    valid_manual_addr =
                        !addr[0];

                default:

                    valid_manual_addr =
                        1'b0;

            endcase

        end

    endfunction


    // =========================================
    // MANUAL WRITE COUNT VALIDATION
    // =========================================

    wire write_count_ok;

    wire [31:0] cfg_word_count;

    wire [32:0] sequential_end_channel;

    wire sequential_range_ok;

    wire manual_config_ok;


    // Each DAC register contains two data bytes.

    assign cfg_word_count =
        cfg_dac_write_count >> 1;


    assign write_count_ok =

        (cfg_dac_write_count >= 32'd2) &&
        (cfg_dac_write_count <= 32'd512) &&
        !cfg_dac_write_count[0];


    // Sequential mode must remain within the
    // eight channels of the same command type.

    assign sequential_end_channel =

        {30'd0, cfg_dac_write_addr[3:1]} +
        {1'b0, cfg_word_count} -
        33'd1;


    assign sequential_range_ok =

        !cfg_dac_write_mode ||
        (sequential_end_channel <= 33'd7);


    // Protect the generator channel settings, offset and gain from raw
    // manual writes, which would invalidate the voltage conversion.
    wire protected_channel_hit =
        (cfg_dac_write_addr[3:1] == DAC_CHANNEL) ||
        (cfg_dac_write_mode &&
         (cfg_dac_write_addr[3:1] <= DAC_CHANNEL) &&
         (sequential_end_channel >= {30'd0, DAC_CHANNEL}));
    wire protected_command = (cfg_dac_write_addr[7:4] == 4'h1) ||
                             (cfg_dac_write_addr[7:4] == 4'h2) ||
                             (cfg_dac_write_addr[7:4] == 4'h3);

    assign manual_config_ok =

        !(protected_channel_hit && protected_command) &&
        write_count_ok &&
        valid_manual_addr(cfg_dac_write_addr) &&
        sequential_range_ok;


    // =========================================
    // MANUAL WRITE BATCH ACCEPTANCE
    // =========================================

    wire dac_write_allowed;
    wire dac_write_commit;


    assign dac_write_allowed =
        config_idle &&

        init_done_gen &&
        !busy &&
        !start &&

        !dac_read_busy &&
        !dac_read_start &&

        dac_write_ready &&
        !dac_write_busy &&
        !dac_write_start &&
        !dac_write_batch_busy;


    assign dac_write_commit =

        write_commit &&
        (awaddr_q == A_DAC_WRITE_CTRL) &&
        wstrb_q[0] &&
        wdata_q[0] &&
        dac_write_allowed &&
        manual_config_ok;


    // =========================================
    // AXI HANDSHAKE SIGNALS
    // =========================================

    assign s_axi_awready =

        s_axi_aresetn &&
        !aw_pending &&
        !s_axi_bvalid;


    assign s_axi_wready =

        s_axi_aresetn &&
        !w_pending &&
        !s_axi_bvalid;


    assign s_axi_arready =

        s_axi_aresetn &&
        !s_axi_rvalid;


    // =========================================
    // BYTE-STROBE HANDLING
    // =========================================

    function [31:0] merge_bytes;

        input [31:0] old_value;
        input [31:0] new_value;
        input [3:0] strobes;

        integer j;

        begin

            merge_bytes = old_value;

            for (j = 0; j < 4; j = j + 1) begin

                if (strobes[j]) begin

                    merge_bytes[j*8 +: 8] =
                        new_value[j*8 +: 8];

                end

            end

        end

    endfunction


    // =========================================
    // AXI WRITE CHANNEL AND REGISTER BANK
    // =========================================

    always @(posedge s_axi_aclk or
             negedge s_axi_aresetn) begin

        if (!s_axi_aresetn) begin

            // AXI write channel reset

            aw_pending <= 1'b0;
            w_pending  <= 1'b0;

            awaddr_q <= 12'd0;
            wdata_q  <= 32'd0;
            wstrb_q  <= 4'd0;

            s_axi_bvalid <= 1'b0;
            s_axi_bresp  <= OKAY;


            // Default sweep configuration

            cfg_start  <= 32'd1000000;
            cfg_stop   <= 32'd1000000;
            cfg_step   <= 32'd100;
            cfg_cycles <= 32'd1;

            start_freq <= 32'd1000000;
            stop_freq  <= 32'd1000000;
            step_freq  <= 32'd100;
            num_cycles <= 32'd1;

            start <= 1'b0;

            done_sticky     <= 1'b0;
            rejected_sticky <= 1'b0;


            // Default requested amplitude: 1250 mV peak-to-peak

            cfg_amplitude <= 16'd1250;
            amplitude     <= 16'd0; // computed when sweep is accepted
            dac_config_start <= 1'b0;
            dac_range_sel <= DAC_SPAN;
            freq_start <= 1'b0;
            freq_sel <= 3'd0;
            range_done_sticky <= 1'b0;
            range_error_sticky <= 1'b0;
            range_rejected_sticky <= 1'b0;
            freq_done_sticky <= 1'b0;
            freq_error_sticky <= 1'b0;
            freq_rejected_sticky <= 1'b0;


            // Default DAC readback configuration

            cfg_dac_read_cmd <= 8'hF0;

            dac_read_cmd   <= 8'hF0;
            dac_read_start <= 1'b0;

            dac_read_data_reg <= 16'd0;

            dac_done_sticky     <= 1'b0;
            dac_error_sticky    <= 1'b0;
            dac_rejected_sticky <= 1'b0;


            // Default manual write configuration

            cfg_dac_write_addr  <= 8'h00;
            cfg_dac_write_count <= 32'd2;
            cfg_dac_write_mode  <= 1'b0;

            dac_write_start <= 1'b0;
            dac_write_addr  <= 8'd0;
            dac_write_data  <= 16'd0;

            write_done_sticky     <= 1'b0;
            write_error_sticky    <= 1'b0;
            write_rejected_sticky <= 1'b0;

            bytes_done <= 10'd0;


            // Reset manual write batch FSM

            write_state <= MW_IDLE;

            active_write_addr <= 8'd0;
            active_word_count <= 9'd0;
            active_write_mode <= 1'b0;

            validate_index <= 8'd0;
            write_index    <= 8'd0;


            // Mark all buffer entries as empty

            buffer_valid <= 256'd0;


        end else begin


            // =================================
            // DEFAULT SINGLE-CLOCK REQUESTS
            // =================================

            start           <= 1'b0;
            dac_config_start <= 1'b0;
            freq_start <= 1'b0;
            if (dac_config_done) begin
                range_done_sticky <= 1'b1;
                range_error_sticky <= dac_config_error;
            end
            if (freq_done) begin
                freq_done_sticky <= 1'b1;
                freq_error_sticky <= freq_error;
            end
            dac_read_start  <= 1'b0;
            dac_write_start <= 1'b0;


            // =================================
            // AXI WRITE RESPONSE
            // =================================

            if (s_axi_bvalid && s_axi_bready) begin

                s_axi_bvalid <= 1'b0;

            end


            // =================================
            // CAPTURE AXI WRITE ADDRESS
            // =================================

            if (s_axi_awvalid &&
                s_axi_awready) begin

                awaddr_q   <= s_axi_awaddr;
                aw_pending <= 1'b1;

            end


            // =================================
            // CAPTURE AXI WRITE DATA
            // =================================

            if (s_axi_wvalid &&
                s_axi_wready) begin

                wdata_q   <= s_axi_wdata;
                wstrb_q   <= s_axi_wstrb;
                w_pending <= 1'b1;

            end


            // =================================
            // COMMIT AXI REGISTER WRITE
            // =================================

            if (write_commit) begin

                aw_pending <= 1'b0;
                w_pending  <= 1'b0;

                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= OKAY;


                case (awaddr_q)


                    // =========================
                    // SWEEP CONTROL
                    // =========================

                    A_CONTROL: begin

                        // Bit 1: Clear sticky flags

                        if (wstrb_q[0] &&
                            wdata_q[1]) begin

                            done_sticky <= 1'b0;

                            rejected_sticky <= 1'b0;

                        end


                        // Bit 0: Start sweep

                        if (wstrb_q[0] &&
                            wdata_q[0]) begin

                            if (start_commit) begin

                                start_freq <= cfg_start;
                                stop_freq  <= cfg_stop;
                                step_freq  <= cfg_step;
                                num_cycles <= cfg_cycles;

                                amplitude <= calculated_scale;

                                start <= 1'b1;

                                done_sticky <= 1'b0;

                            end else begin

                                s_axi_bresp <= SLVERR;

                                rejected_sticky <= 1'b1;

                            end

                        end

                    end


                    // =========================
                    // SWEEP CONFIGURATION
                    // =========================

                    A_START: begin

                        cfg_start <= merge_bytes(

                            cfg_start,
                            wdata_q,
                            wstrb_q

                        );

                    end


                    A_STOP: begin

                        cfg_stop <= merge_bytes(

                            cfg_stop,
                            wdata_q,
                            wstrb_q

                        );

                    end


                    A_STEP: begin

                        cfg_step <= merge_bytes(

                            cfg_step,
                            wdata_q,
                            wstrb_q

                        );

                    end


                    A_CYCLES: begin

                        cfg_cycles <= merge_bytes(

                            cfg_cycles,
                            wdata_q,
                            wstrb_q

                        );

                    end


                    // =========================
                    // AMPLITUDE CONFIGURATION
                    // =========================

                    A_AMPLITUDE: begin
                        // Accept a pending amplitude up to the largest span;
                        // validate against the active span at sweep start.
                        if (amp_write_value <= 32'd30000)
                            cfg_amplitude <= amp_write_value[15:0];
                        else
                            s_axi_bresp <= SLVERR;
                    end

                    A_DAC_RANGE: begin
                        if (wstrb_q != 4'd0) begin
                            if (range_allowed && range_write_value <= 32'd4) begin
                                dac_range_sel <= range_write_value[3:0];
                                dac_config_start <= 1'b1;
                                range_done_sticky <= 1'b0;
                                range_error_sticky <= 1'b0;
                                range_rejected_sticky <= 1'b0;
                            end else begin
                                s_axi_bresp <= SLVERR;
                                range_rejected_sticky <= 1'b1;
                            end
                        end
                    end

                    A_SPI_FREQ: begin
                        if (wstrb_q != 4'd0) begin
                            if (freq_allowed && freq_write_value <= 32'd4) begin
                                freq_sel <= freq_write_value[2:0];
                                freq_start <= 1'b1;
                                freq_done_sticky <= 1'b0;
                                freq_error_sticky <= 1'b0;
                                freq_rejected_sticky <= 1'b0;
                            end else begin
                                s_axi_bresp <= SLVERR;
                                freq_rejected_sticky <= 1'b1;
                            end
                        end
                    end

                    // =========================
                    // DAC READ ADDRESS
                    // =========================

                    A_DAC_READ_ADDR: begin

                        if (wstrb_q[0]) begin

                            cfg_dac_read_cmd <=
                                wdata_q[7:0];

                        end

                    end


                    // =========================
                    // DAC READ CONTROL
                    // =========================

                    A_DAC_READ_CTRL: begin

                        // Bit 1: Clear sticky flags

                        if (wstrb_q[0] &&
                            wdata_q[1]) begin

                            dac_done_sticky <= 1'b0;

                            dac_error_sticky <= 1'b0;

                            dac_rejected_sticky <= 1'b0;

                        end


                        // Bit 0: Start DAC read

                        if (wstrb_q[0] &&
                            wdata_q[0]) begin

                            if (dac_read_commit) begin

                                dac_read_cmd <=
                                    cfg_dac_read_cmd;

                                dac_read_start <= 1'b1;

                                dac_done_sticky <= 1'b0;

                                dac_error_sticky <= 1'b0;

                            end else begin

                                s_axi_bresp <= SLVERR;

                                dac_rejected_sticky <= 1'b1;

                            end

                        end

                    end


                    // =========================
                    // MANUAL WRITE START ADDRESS
                    // =========================

                    A_DAC_WRITE_ADDR: begin

                        if (dac_write_batch_busy) begin

                            s_axi_bresp <= SLVERR;

                            write_rejected_sticky <= 1'b1;

                        end else if (wstrb_q[0]) begin

                            cfg_dac_write_addr <=
                                wdata_q[7:0];

                        end

                    end


                    // =========================
                    // MANUAL WRITE BYTE COUNT
                    // =========================

                    A_DAC_WRITE_COUNT: begin

                        if (dac_write_batch_busy) begin

                            s_axi_bresp <= SLVERR;

                            write_rejected_sticky <= 1'b1;

                        end else begin

                            cfg_dac_write_count <=
                                merge_bytes(

                                    cfg_dac_write_count,
                                    wdata_q,
                                    wstrb_q

                                );

                        end

                    end


                    // =========================
                    // MANUAL WRITE ADDRESS MODE
                    // =========================

                    A_DAC_WRITE_MODE: begin

                        if (dac_write_batch_busy) begin

                            s_axi_bresp <= SLVERR;

                            write_rejected_sticky <= 1'b1;

                        end else if (wstrb_q[0]) begin

                            cfg_dac_write_mode <=
                                wdata_q[0];

                        end

                    end


                    // =========================
                    // MANUAL WRITE CONTROL
                    // =========================

                    A_DAC_WRITE_CTRL: begin

                        // Bit 1: Clear sticky flags

                        if (wstrb_q[0] &&
                            wdata_q[1]) begin

                            write_done_sticky <= 1'b0;

                            write_error_sticky <= 1'b0;

                            write_rejected_sticky <= 1'b0;

                        end


                        // Bit 2: Invalidate data buffer

                        if (wstrb_q[0] &&
                            wdata_q[2]) begin

                            if (!dac_write_batch_busy &&
                                !wdata_q[0]) begin

                                buffer_valid <= 256'd0;

                            end else begin

                                s_axi_bresp <= SLVERR;

                                write_rejected_sticky <= 1'b1;

                            end

                        end


                        // Bit 0: Start manual write batch

                        if (wstrb_q[0] &&
                            wdata_q[0]) begin

                            if (dac_write_commit &&
                                !wdata_q[2]) begin

                                // Capture batch configuration

                                active_write_addr <=
                                    cfg_dac_write_addr;

                                active_word_count <=
                                    cfg_word_count[8:0];

                                active_write_mode <=
                                    cfg_dac_write_mode;


                                // Start from buffer entry zero

                                validate_index <= 8'd0;

                                write_index <= 8'd0;

                                bytes_done <= 10'd0;


                                // Clear previous result

                                write_done_sticky <= 1'b0;

                                write_error_sticky <= 1'b0;


                                // Validate all required entries
                                // before transmitting any data

                                write_state <= MW_VALIDATE;

                            end else begin

                                s_axi_bresp <= SLVERR;

                                write_rejected_sticky <= 1'b1;

                            end

                        end

                    end


                    // =========================
                    // MANUAL WRITE BUFFER
                    // =========================

                    default: begin

                        if (buffer_write_address) begin

                            if (dac_write_batch_busy) begin

                                s_axi_bresp <= SLVERR;

                                write_rejected_sticky <= 1'b1;

                            end else if (

                                wstrb_q[0] &&
                                wstrb_q[1]

                            ) begin

                                // Store one complete 16-bit word

                                write_buffer[
                                    buffer_write_index
                                ] <= wdata_q[15:0];


                                buffer_valid[
                                    buffer_write_index
                                ] <= 1'b1;

                            end else if (

                                wstrb_q[0] ||
                                wstrb_q[1]

                            ) begin

                                // Reject incomplete data words

                                s_axi_bresp <= SLVERR;

                                write_rejected_sticky <= 1'b1;

                            end

                        end else begin

                            // Read-only or invalid address

                            s_axi_bresp <= SLVERR;

                        end

                    end

                endcase

            end


            // =================================
            // CAPTURE SWEEP COMPLETION
            // =================================

            if (sweep_done && !start_commit) begin

                done_sticky <= 1'b1;

            end


            // =================================
            // CAPTURE DAC READ COMPLETION
            // =================================

            if (dac_read_done &&
                !dac_read_commit) begin

                dac_done_sticky <= 1'b1;

                dac_error_sticky <= dac_read_error;


                if (!dac_read_error) begin

                    dac_read_data_reg <=
                        dac_read_data;

                end

            end


            // =================================
            // MANUAL WRITE BATCH FSM
            // =================================

            // Abort the batch if DAC initialization
            // is lost during an active operation.

            if (dac_write_batch_busy &&
                !init_done_gen) begin

                write_state <= MW_IDLE;

                dac_write_start <= 1'b0;

                write_done_sticky  <= 1'b1;
                write_error_sticky <= 1'b1;

            end else begin


                case (write_state)


                    // -------------------------
                    // Wait for batch start
                    // -------------------------

                    MW_IDLE: begin

                        // Batch start is handled
                        // by the AXI control register.

                    end


                    // -------------------------
                    // Validate buffer contents
                    // -------------------------

                    MW_VALIDATE: begin

                        if (!buffer_valid[
                            validate_index
                        ]) begin

                            // Missing data word.
                            // No SPI frames have been sent.

                            write_done_sticky <= 1'b1;

                            write_error_sticky <= 1'b1;

                            write_state <= MW_IDLE;

                        end else if (

                            ({1'b0, validate_index}
                             + 9'd1) ==
                            active_word_count

                        ) begin

                            write_index <= 8'd0;

                            write_state <= MW_PREPARE;

                        end else begin

                            validate_index <=
                                validate_index + 1'b1;

                        end

                    end


                    // -------------------------
                    // Prepare next DAC frame
                    // -------------------------

                    MW_PREPARE: begin

                        dac_write_data <=
                            write_buffer[write_index];


                        if (active_write_mode) begin

                            // Advance channel address by two.
                            // Upper command nibble is preserved
                            // by prior range validation.

                            dac_write_addr <=

                                active_write_addr +
                                (write_index << 1);

                        end else begin

                            // Fixed address mode

                            dac_write_addr <=
                                active_write_addr;

                        end


                        write_state <= MW_ISSUE;

                    end


                    // -------------------------
                    // Issue transaction request
                    // -------------------------

                    MW_ISSUE: begin

                        if (dac_write_ready &&
                            !dac_write_busy) begin

                            dac_write_start <= 1'b1;

                            write_state <= MW_WAIT_DONE;

                        end

                    end


                    // -------------------------
                    // Wait for write completion
                    // -------------------------

                    MW_WAIT_DONE: begin

                        if (dac_write_done) begin

                            if (dac_write_error) begin

                                // Stop batch on failure

                                write_done_sticky <= 1'b1;

                                write_error_sticky <= 1'b1;

                                write_state <= MW_IDLE;

                            end else begin

                                // Two payload bytes completed

                                bytes_done <=
                                    bytes_done + 10'd2;


                                if (

                                    ({1'b0, write_index}
                                     + 9'd1) ==
                                    active_word_count

                                ) begin

                                    // Entire batch completed

                                    write_done_sticky <= 1'b1;

                                    write_error_sticky <= 1'b0;

                                    write_state <= MW_IDLE;

                                end else begin

                                    // Advance to next data word

                                    write_index <=
                                        write_index + 1'b1;

                                    write_state <= MW_PREPARE;

                                end

                            end

                        end

                    end


                    default: begin

                        write_state <= MW_IDLE;

                        write_done_sticky <= 1'b1;

                        write_error_sticky <= 1'b1;

                    end

                endcase

            end

        end

    end


    // =========================================
    // INDEPENDENT AXI READ CHANNEL
    // =========================================

    always @(posedge s_axi_aclk or
             negedge s_axi_aresetn) begin

        if (!s_axi_aresetn) begin

            s_axi_rvalid <= 1'b0;

            s_axi_rdata <= 32'd0;

            s_axi_rresp <= OKAY;

        end else begin


            // Complete previous AXI read response

            if (s_axi_rvalid &&
                s_axi_rready) begin

                s_axi_rvalid <= 1'b0;

            end


            // Accept new AXI read request

            if (s_axi_arvalid &&
                s_axi_arready) begin

                s_axi_rvalid <= 1'b1;

                s_axi_rresp <= OKAY;


                case (s_axi_araddr)


                    // =========================
                    // EXISTING SWEEP REGISTERS
                    // =========================

                    A_CONTROL: begin

                        s_axi_rdata <= 32'd0;

                    end


                    A_STATUS: begin

                        s_axi_rdata <= {

                            24'd0,

                            rejected_sticky,
                            early_sample,
                            overflow,
                            error,
                            done_sticky,
                            init_done_gen,
                            busy,

                            start_ready && config_idle && amplitude_valid &&
                            !dac_read_busy &&
                            !dac_read_start &&
                            !dac_write_busy &&
                            !dac_write_start &&
                            !dac_write_batch_busy

                        };

                    end


                    A_START: begin

                        s_axi_rdata <= cfg_start;

                    end


                    A_STOP: begin

                        s_axi_rdata <= cfg_stop;

                    end


                    A_STEP: begin

                        s_axi_rdata <= cfg_step;

                    end


                    A_CYCLES: begin

                        s_axi_rdata <= cfg_cycles;

                    end


                    A_CURRENT: begin

                        s_axi_rdata <= current_freq;

                    end


                    // =========================
                    // EXISTING DAC READ REGISTERS
                    // =========================

                    A_DAC_READ_ADDR: begin

                        s_axi_rdata <= {

                            24'd0,
                            cfg_dac_read_cmd

                        };

                    end


                    A_DAC_READ_CTRL: begin

                        s_axi_rdata <= 32'd0;

                    end


                    A_DAC_READ_STATUS: begin

                        s_axi_rdata <= {

                            27'd0,

                            dac_rejected_sticky,
                            dac_error_sticky,
                            dac_done_sticky,

                            (dac_read_busy ||
                             dac_read_start),

                            dac_read_allowed

                        };

                    end


                    A_DAC_READ_DATA: begin

                        s_axi_rdata <= {

                            16'd0,
                            dac_read_data_reg

                        };

                    end


                    // =========================
                    // AMPLITUDE REGISTER
                    // =========================

                    A_AMPLITUDE: begin

                        s_axi_rdata <= {

                            16'd0,
                            cfg_amplitude

                        };

                    end


                    A_DAC_RANGE: s_axi_rdata <= {28'd0, active_range};
                    A_SPI_FREQ:  s_axi_rdata <= {29'd0, active_freq_sel};
                    A_DAC_RANGE_STATUS: s_axi_rdata <= {
                        27'd0, range_rejected_sticky, range_error_sticky,
                        range_done_sticky, (dac_config_busy || dac_config_start), range_allowed
                    };
                    A_SPI_FREQ_STATUS: s_axi_rdata <= {
                        27'd0, freq_rejected_sticky, freq_error_sticky,
                        freq_done_sticky, (freq_busy || freq_start), freq_allowed
                    };

                    // =========================
                    // MANUAL WRITE REGISTERS
                    // =========================

                    A_DAC_WRITE_ADDR: begin

                        s_axi_rdata <= {

                            24'd0,
                            cfg_dac_write_addr

                        };

                    end


                    A_DAC_WRITE_COUNT: begin

                        s_axi_rdata <=
                            cfg_dac_write_count;

                    end


                    A_DAC_WRITE_CTRL: begin

                        s_axi_rdata <= 32'd0;

                    end


                    A_DAC_WRITE_STATUS: begin

                        s_axi_rdata <= {

                            27'd0,

                            write_rejected_sticky,
                            write_error_sticky,
                            write_done_sticky,
                            dac_write_batch_busy,
                            dac_write_allowed

                        };

                    end


                    A_DAC_WRITE_MODE: begin

                        s_axi_rdata <= {

                            31'd0,
                            cfg_dac_write_mode

                        };

                    end


                    A_DAC_WRITE_BYTES_DONE: begin

                        s_axi_rdata <= {

                            22'd0,
                            bytes_done

                        };

                    end


                    // =========================
                    // MANUAL WRITE BUFFER READ
                    // =========================

                    default: begin

                        if (buffer_read_address) begin

                            if (buffer_valid[
                                buffer_read_index
                            ]) begin

                                s_axi_rdata <= {

                                    16'd0,

                                    write_buffer[
                                        buffer_read_index
                                    ]

                                };

                            end else begin

                                // Unwritten buffer entry

                                s_axi_rdata <= 32'd0;

                                s_axi_rresp <= SLVERR;

                            end

                        end else begin

                            // Invalid register address

                            s_axi_rdata <= 32'd0;

                            s_axi_rresp <= SLVERR;

                        end

                    end

                endcase

            end

        end

    end

endmodule