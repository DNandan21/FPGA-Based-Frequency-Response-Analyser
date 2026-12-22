`timescale 1ns / 1ps

module spi_dac_top #(

    parameter [2:0] DAC_CHANNEL = 3'd0,
    parameter [3:0] DAC_SPAN = 4'h3,
    parameter [15:0] INITIAL_CODE = 16'h8000,
    parameter [15:0] SETTLE_CYCLES = 16'd6400

)(

    // Common inputs
    input wire gen_clk,
    input wire spi_clk,
    input wire rst_n,

    // Sine wave sample interface
    input wire [15:0] sample_data,
    input wire sample_valid,

    // Generator-domain status
    output wire init_done_gen,
    output wire overflow,
    output reg early_sample,

    // DAC read interface
    input wire dac_read_start,
    input wire [7:0] dac_read_cmd,

    output wire dac_read_ready,
    output wire dac_read_busy,
    output wire dac_read_done,
    output wire dac_read_error,
    output wire [15:0] dac_read_data,

    // DAC manual write interface
    input wire dac_write_start,
    input wire [7:0] dac_write_addr,
    input wire [15:0] dac_write_data,

    output wire dac_write_ready,
    output wire dac_write_busy,
    output wire dac_write_done,
    output wire dac_write_error,

    // Configuration interface (generator clock domain)
    input wire [2:0] active_freq_sel,
    input wire freq_switch_busy,
    input wire dac_config_start,
    input wire [3:0] dac_range_sel,
    output wire dac_config_ready,
    output wire dac_config_busy,
    output wire dac_config_done,
    output wire dac_config_error,
    output wire [3:0] active_range,
    output wire switch_idle_gen,

    // Physical SPI pins
    output wire spi_sck,
    output wire spi_mosi,
    output wire spi_cs_n,
    input wire spi_miso,

    // Physical DAC control pins
    output wire dac_ldac_n,
    output wire dac_clr_n,

    // SPI-domain status
    output wire init_done_spi,
    output wire spi_done,
    output wire sample_update,
    output wire busy

);

    // =========================================
    // RESET SYNCHRONIZATION
    // =========================================

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] gen_reset_sync;

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] spi_reset_sync;


    wire gen_rst_n;
    wire spi_rst_n;

    assign gen_rst_n = gen_reset_sync[2];
    assign spi_rst_n = spi_reset_sync[2];


    always @(posedge gen_clk or negedge rst_n) begin

        if (!rst_n)
            gen_reset_sync <= 3'b000;

        else
            gen_reset_sync <= {
                gen_reset_sync[1:0],
                1'b1
            };

    end


    always @(posedge spi_clk or negedge rst_n) begin

        if (!rst_n)
            spi_reset_sync <= 3'b000;

        else
            spi_reset_sync <= {
                spi_reset_sync[1:0],
                1'b1
            };

    end


    // =========================================
    // INITIALIZATION STATUS SYNCHRONIZATION
    // =========================================

    reg init_done_src;

    (* ASYNC_REG = "TRUE" *)
    reg [1:0] init_done_sync;


    always @(posedge spi_clk or negedge spi_rst_n) begin

        if (!spi_rst_n)
            init_done_src <= 1'b0;

        else
            init_done_src <= init_done_spi;

    end


    always @(posedge gen_clk or negedge gen_rst_n) begin

        if (!gen_rst_n)
            init_done_sync <= 2'b00;

        else
            init_done_sync <= {
                init_done_sync[0],
                init_done_src
            };

    end


    assign init_done_gen = init_done_sync[1];


    // =========================================
    // EARLY SAMPLE ERROR DETECTION
    // =========================================

    always @(posedge gen_clk or negedge gen_rst_n) begin

        if (!gen_rst_n)
            early_sample <= 1'b0;

        else if (sample_valid && !init_done_gen)
            early_sample <= 1'b1;

    end


    // =========================================
    // INTERNAL SIGNALS
    // =========================================

    // AXI Stream connections

    wire [15:0] a_data;
    wire a_valid;
    wire a_ready;

    wire [15:0] b_data;
    wire b_valid;
    wire b_ready;


    // DAC formatter connections

    wire [23:0] sample_frame_data;
    wire sample_frame_valid;
    wire sample_frame_ready;


    // Initialization controller connections

    wire [23:0] init_frame_data;
    wire init_frame_valid;
    wire init_frame_ready;
    wire init_frame_needs_ldac;
    wire init_transaction_done;


    // Manual write controller connections

    wire [23:0] manual_frame_data;
    wire manual_frame_valid;
    wire manual_frame_ready;
    wire manual_frame_needs_ldac;
    wire manual_transaction_done;

    wire manual_ctrl_ready;
    wire manual_ctrl_busy;


    // DAC load controller connections

    wire [23:0] load_frame_data;
    wire load_frame_valid;
    wire load_frame_ready;
    wire load_needs_ldac;

    wire startup_ready;
    wire transaction_done;
    wire load_busy;
    wire raw_sample_update;


    // SPI write connections

    wire [23:0] write_frame_data;
    wire write_frame_valid;
    wire write_frame_ready;
    wire write_spi_done;


    // SPI read connections

    wire [23:0] read_frame_data;
    wire read_frame_valid;
    wire read_frame_ready;
    wire read_spi_done;

    wire read_ctrl_ready;
    wire read_ctrl_busy;
    wire read_ctrl_mode;


    // SPI master connections

    wire [23:0] spi_frame_data;
    wire [23:0] spi_rx_data;

    wire spi_frame_valid;
    wire spi_frame_ready;
    wire spi_read_mode;
    wire raw_spi_done;
    wire spi_busy;


    // DAC read CDC connections

    wire spi_read_start;
    wire [7:0] spi_read_cmd;

    wire spi_read_ready;
    wire spi_read_done;
    wire spi_read_error;
    wire [15:0] spi_read_data;


    // DAC manual write CDC connections

    wire spi_manual_start;
    wire [7:0] spi_manual_addr;
    wire [15:0] spi_manual_data;

    wire spi_manual_ready;
    wire spi_manual_done;
    wire spi_manual_error;


    // Operation admission signals

    wire read_admit;
    wire manual_admit;
    wire write_pipeline_active;

    wire read_cdc_ready;
    wire manual_cdc_ready;

    reg [4:0] write_idle_count;

    wire spi_config_start, spi_config_ready;
    wire spi_config_done, spi_config_error, spi_config_busy;
    wire [3:0] spi_range_sel, spi_active_range;
    wire config_cdc_ready;
    wire range_admit;

    // The selection is held stable by the generator-domain controller
    // throughout the switching guard and all subsequent transactions.
    (* ASYNC_REG = "TRUE" *) reg [2:0] freq_sel_sync1;
    (* ASYNC_REG = "TRUE" *) reg [2:0] freq_sel_sync2;
    (* ASYNC_REG = "TRUE" *) reg [2:0] freq_sel_sync3;

    always @(posedge spi_clk or negedge spi_rst_n) begin
        if (!spi_rst_n) begin
            freq_sel_sync1 <= 3'd0;
            freq_sel_sync2 <= 3'd0;
            freq_sel_sync3 <= 3'd0;
        end else begin
            freq_sel_sync1 <= active_freq_sel;
            freq_sel_sync2 <= freq_sel_sync1;
            freq_sel_sync3 <= freq_sel_sync2;
        end
    end

    // Confirm the destination pipeline is empty, then synchronize
    // that status back into the generator domain.
    wire spi_idle_confirmed = init_done_spi &&
        (write_idle_count == 5'd31) && !write_pipeline_active &&
        !read_ctrl_busy && !manual_ctrl_busy && !spi_config_busy &&
        !spi_config_start && !spi_read_start && !spi_manual_start;

    // Register the SPI-domain idle predicate before crossing domains.
    reg spi_idle_src;
    always @(posedge spi_clk or negedge spi_rst_n) begin
        if (!spi_rst_n)
            spi_idle_src <= 1'b0;
        else
            spi_idle_src <= spi_idle_confirmed;
    end

    (* ASYNC_REG = "TRUE" *) reg [2:0] idle_sync;
    reg [7:0] gen_quiet_count;

    always @(posedge gen_clk or negedge gen_rst_n) begin
        if (!gen_rst_n) begin
            idle_sync <= 3'b000;
            gen_quiet_count <= 8'd0;
        end else begin
            idle_sync <= {idle_sync[1:0], spi_idle_src};
            if (sample_valid || a_valid || !init_done_gen ||
                dac_read_busy || dac_write_busy || dac_config_busy ||
                dac_read_start || dac_write_start || dac_config_start)
                gen_quiet_count <= 8'd0;
            else if (gen_quiet_count != 8'd255)
                gen_quiet_count <= gen_quiet_count + 1'b1;
        end
    end

    // 2.55 us source-side quiet guard plus destination idle status.
    // A queued FIFO frame is also covered by write_pipeline_active.
    assign switch_idle_gen = gen_rst_n && init_done_gen && idle_sync[2] &&
        (gen_quiet_count == 8'd255) && !sample_valid && !a_valid &&
        !dac_read_busy && !dac_write_busy && !dac_config_busy &&
        !dac_read_start && !dac_write_start && !dac_config_start;

    // Core arbitrates registered requests. Do not feed qualified starts
    // back into the ready paths; that creates a combinational cycle.
    assign dac_config_ready = config_cdc_ready && init_done_gen &&
        !freq_switch_busy && !dac_read_busy && !dac_write_busy;

    assign range_admit = init_done_spi && !write_pipeline_active &&
        !read_ctrl_busy && !manual_ctrl_busy &&
        !spi_read_start && !spi_manual_start &&
        (write_idle_count == 5'd31);



    // =========================================
    // COMMON STATUS SIGNALS
    // =========================================

    // Only generated sine-wave updates are reported
    // through the existing sample_update signal.

    assign sample_update =
        raw_sample_update &&
        init_done_spi &&
        !manual_ctrl_busy && !spi_config_busy;


    assign spi_done = write_spi_done;


    assign busy =
        !init_done_spi ||
        load_busy ||
        spi_busy ||
        read_ctrl_busy ||
        manual_ctrl_busy || spi_config_busy;


    // Prevent simultaneous manual read and write
    // requests at the generator-domain interface.

    assign dac_read_ready =
        read_cdc_ready && !dac_config_busy && !freq_switch_busy &&
        !dac_write_busy;


    assign dac_write_ready =
        manual_cdc_ready && !dac_config_busy && !freq_switch_busy &&
        !dac_read_busy;


    // =========================================
    // WRITE PIPELINE IDLE DETECTION
    // =========================================

    assign write_pipeline_active =
        b_valid ||
        sample_frame_valid ||
        init_frame_valid ||
        manual_frame_valid ||
        load_frame_valid ||
        write_frame_valid ||
        load_busy ||
        spi_busy;


    always @(posedge spi_clk or negedge spi_rst_n) begin

        if (!spi_rst_n) begin

            write_idle_count <= 5'd0;

        end else if (!init_done_spi ||
                     write_pipeline_active ||
                     read_ctrl_busy ||
                     manual_ctrl_busy || spi_config_busy) begin

            write_idle_count <= 5'd0;

        end else if (write_idle_count != 5'd31) begin

            write_idle_count <=
                write_idle_count + 5'd1;

        end

    end


    // =========================================
    // READ AND MANUAL WRITE ADMISSION
    // =========================================

    assign read_admit =
        init_done_spi &&
        !write_pipeline_active &&
        !manual_ctrl_busy && !spi_config_busy && !spi_config_start &&
        (write_idle_count == 5'd31);


    assign manual_admit =
        init_done_spi &&
        !write_pipeline_active &&
        !read_ctrl_busy &&
        !spi_read_start && !spi_config_busy && !spi_config_start &&
        (write_idle_count == 5'd31);


    assign spi_read_ready =
        read_ctrl_ready &&
        read_admit;


    assign spi_manual_ready =
        manual_ctrl_ready &&
        manual_admit;


    // =========================================
    // BLOCK 1: AXI STREAM OUTPUT CONTROLLER
    // =========================================

    axis_output_controller #(

        .DATA_WIDTH(16)

    ) u_axis_output (

        .clk(gen_clk),
        .rst_n(gen_rst_n),

        .sample_data(sample_data),

        .sample_valid(
            sample_valid && init_done_gen
        ),

        .m_axis_tdata(a_data),
        .m_axis_tvalid(a_valid),
        .m_axis_tready(a_ready),

        .overflow(overflow)

    );


    // =========================================
    // BLOCK 2: ASYNCHRONOUS SAMPLE BUFFER
    // =========================================

    axis_sample_buffer u_fifo (

        .gen_clk(gen_clk),
        .spi_clk(spi_clk),
        .rst_n(gen_rst_n),

        .s_axis_tdata(a_data),
        .s_axis_tvalid(a_valid),
        .s_axis_tready(a_ready),

        .m_axis_tdata(b_data),
        .m_axis_tvalid(b_valid),
        .m_axis_tready(b_ready)

    );


    // =========================================
    // BLOCK 3: DAC DATA FORMATTER
    // =========================================

    dac_data_formatter #(

        .DAC_CHANNEL(DAC_CHANNEL),
        .UPDATE_ON_WRITE(1'b1),
        .AMPLITUDE_SHIFT(0)

    ) u_formatter (

        .clk(spi_clk),
        .rst_n(spi_rst_n),

        .s_axis_tdata(b_data),
        .s_axis_tvalid(b_valid),
        .s_axis_tready(b_ready),

        .frame_data(sample_frame_data),
        .frame_valid(sample_frame_valid),
        .frame_ready(sample_frame_ready)

    );


    // =========================================
    // DAC RANGE CONFIGURATION CDC
    // =========================================
    dac_config_cdc #(.DEFAULT_RANGE(DAC_SPAN)) u_config_cdc (
        .gen_clk(gen_clk), .gen_rst_n(gen_rst_n),
        .gen_config_start(dac_config_start && dac_config_ready),
        .gen_range_sel(dac_range_sel),
        .gen_config_ready(config_cdc_ready),
        .gen_config_busy(dac_config_busy),
        .gen_config_done(dac_config_done),
        .gen_config_error(dac_config_error),
        .gen_active_range(active_range),
        .spi_clk(spi_clk), .spi_rst_n(spi_rst_n),
        .spi_config_start(spi_config_start),
        .spi_range_sel(spi_range_sel),
        .spi_config_ready(spi_config_ready),
        .spi_config_done(spi_config_done),
        .spi_config_error(spi_config_error),
        .spi_active_range(spi_active_range)
    );

    // =========================================
    // BLOCK 4: DAC INITIALIZATION CONTROLLER
    // =========================================

    dac_init_controller #(

        .DAC_CHANNEL(DAC_CHANNEL),
        .DAC_SPAN(DAC_SPAN),
        .INITIAL_CODE(INITIAL_CODE),
        .SETTLE_CYCLES(SETTLE_CYCLES)

    ) u_init (

        .clk(spi_clk),
        .rst_n(spi_rst_n),

        .sample_frame_data(sample_frame_data),
        .sample_frame_valid(sample_frame_valid),
        .sample_frame_ready(sample_frame_ready),

        .range_start(spi_config_start),
        .range_sel(spi_range_sel),
        .range_admit(range_admit),
        .range_ready(spi_config_ready),
        .range_busy(spi_config_busy),
        .range_done(spi_config_done),
        .range_error(spi_config_error),
        .active_range(spi_active_range),

        .startup_ready(startup_ready),

        .transaction_done(init_transaction_done),

        .frame_data(init_frame_data),
        .frame_valid(init_frame_valid),
        .frame_needs_ldac(init_frame_needs_ldac),
        .frame_ready(init_frame_ready),

        .init_done(init_done_spi)

    );


    // =========================================
    // BLOCK 5: MANUAL WRITE CDC
    // =========================================

    dac_manual_write_cdc u_manual_cdc (

        .gen_clk(gen_clk),
        .gen_rst_n(gen_rst_n),

        .gen_write_start(
            dac_write_start && dac_write_ready
        ),

        .gen_write_addr(dac_write_addr),
        .gen_write_data(dac_write_data),

        .gen_write_ready(manual_cdc_ready),
        .gen_write_busy(dac_write_busy),
        .gen_write_done(dac_write_done),
        .gen_write_error(dac_write_error),

        .spi_clk(spi_clk),
        .spi_rst_n(spi_rst_n),

        .spi_write_start(spi_manual_start),
        .spi_write_addr(spi_manual_addr),
        .spi_write_data(spi_manual_data),

        .spi_write_ready(spi_manual_ready),
        .spi_write_done(spi_manual_done),
        .spi_write_error(spi_manual_error)

    );


    // =========================================
    // BLOCK 6: MANUAL WRITE CONTROLLER
    // =========================================

    dac_manual_write_controller u_manual_write (

        .clk(spi_clk),
        .rst_n(spi_rst_n),

        .write_start(
            spi_manual_start && manual_admit
        ),

        .write_addr(spi_manual_addr),
        .write_data(spi_manual_data),

        .write_ready(manual_ctrl_ready),
        .write_busy(manual_ctrl_busy),
        .write_done(spi_manual_done),
        .write_error(spi_manual_error),

        .frame_data(manual_frame_data),
        .frame_valid(manual_frame_valid),

        .frame_needs_ldac(
            manual_frame_needs_ldac
        ),

        .frame_ready(manual_frame_ready),

        .transaction_done(
            manual_transaction_done
        )

    );


    // =========================================
    // BLOCK 7: DAC WRITE SOURCE SELECTION
    // =========================================

    // Manual write operation owns the load
    // controller until its transaction completes.

    assign load_frame_data =
        manual_ctrl_busy ?
        manual_frame_data :
        init_frame_data;


    assign load_frame_valid =
        manual_ctrl_busy ?
        manual_frame_valid :
        init_frame_valid;


    assign load_needs_ldac =
        manual_ctrl_busy ?
        manual_frame_needs_ldac :
        init_frame_needs_ldac;


    // Route ready only to the selected source.

    assign init_frame_ready =
        !manual_ctrl_busy &&
        load_frame_ready;


    assign manual_frame_ready =
        manual_ctrl_busy &&
        load_frame_ready;


    // Route completion only to the selected source.

    assign init_transaction_done =
        !manual_ctrl_busy &&
        transaction_done;


    assign manual_transaction_done =
        manual_ctrl_busy &&
        transaction_done;


    // =========================================
    // BLOCK 8: DAC LOAD CONTROLLER
    // =========================================

    dac_load_controller u_load (

        .clk(spi_clk),
        .rst_n(spi_rst_n),

        .frame_data(load_frame_data),
        .frame_valid(load_frame_valid),
        .frame_needs_ldac(load_needs_ldac),
        .frame_ready(load_frame_ready),

        .spi_frame_data(write_frame_data),
        .spi_frame_valid(write_frame_valid),
        .spi_frame_ready(write_frame_ready),

        .spi_done(write_spi_done),

        .dac_ldac_n(dac_ldac_n),
        .dac_clr_n(dac_clr_n),

        .startup_ready(startup_ready),
        .busy(load_busy),

        .sample_update(raw_sample_update),
        .transaction_done(transaction_done)

    );


    // =========================================
    // BLOCK 9: DAC READ CDC
    // =========================================

    dac_read_cdc u_read_cdc (

        .gen_clk(gen_clk),
        .gen_rst_n(gen_rst_n),

        .gen_read_start(
            dac_read_start && dac_read_ready
        ),

        .gen_read_cmd(dac_read_cmd),

        .gen_read_ready(read_cdc_ready),
        .gen_read_busy(dac_read_busy),
        .gen_read_done(dac_read_done),
        .gen_read_error(dac_read_error),
        .gen_read_data(dac_read_data),

        .spi_clk(spi_clk),
        .spi_rst_n(spi_rst_n),

        .spi_read_start(spi_read_start),
        .spi_read_cmd(spi_read_cmd),

        .spi_read_ready(spi_read_ready),
        .spi_read_done(spi_read_done),
        .spi_read_error(spi_read_error),
        .spi_read_data(spi_read_data)

    );


    // =========================================
    // BLOCK 10: DAC READ CONTROLLER
    // =========================================

    dac_read_controller u_read (

        .clk(spi_clk),
        .rst_n(spi_rst_n),

        .read_start(
            spi_read_start && read_admit
        ),

        .read_cmd(spi_read_cmd),

        .read_ready(read_ctrl_ready),
        .read_busy(read_ctrl_busy),

        .read_done(spi_read_done),
        .read_error(spi_read_error),
        .read_data(spi_read_data),

        .frame_data(read_frame_data),
        .frame_valid(read_frame_valid),
        .frame_ready(read_frame_ready),

        .read_mode(read_ctrl_mode),

        .spi_done(read_spi_done),
        .rx_data(spi_rx_data)

    );


    // =========================================
    // BLOCK 11: SPI TRANSACTION ARBITER
    // =========================================

    spi_transaction_arbiter u_arbiter (

        .clk(spi_clk),
        .rst_n(spi_rst_n),

        .write_frame_data(write_frame_data),
        .write_frame_valid(write_frame_valid),
        .write_frame_ready(write_frame_ready),
        .write_spi_done(write_spi_done),

        .read_frame_data(read_frame_data),
        .read_frame_valid(read_frame_valid),
        .read_frame_ready(read_frame_ready),
        .read_busy(read_ctrl_busy),
        .read_spi_done(read_spi_done),

        .spi_frame_data(spi_frame_data),
        .spi_frame_valid(spi_frame_valid),
        .spi_frame_ready(spi_frame_ready),

        .spi_read_mode(spi_read_mode),
        .spi_done(raw_spi_done)

    );


    // =========================================
    // BLOCK 12: SPI MASTER CONTROLLER
    // =========================================

    spi_master_controller u_spi (

        .spi_freq_sel(freq_sel_sync3),
        .clk(spi_clk),
        .rst_n(spi_rst_n),

        .frame_data(spi_frame_data),
        .frame_valid(spi_frame_valid),
        .frame_ready(spi_frame_ready),

        .read_mode(spi_read_mode),

        .spi_miso(spi_miso),
        .rx_data(spi_rx_data),

        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_cs_n(spi_cs_n),

        .busy(spi_busy),
        .spi_done(raw_spi_done)

    );

endmodule