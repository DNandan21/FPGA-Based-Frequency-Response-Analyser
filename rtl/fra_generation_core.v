`timescale 1ns / 1ps

module fra_generation_core #(
    parameter [2:0] DAC_CHANNEL = 3'd0,
    parameter [3:0] DAC_SPAN = 4'h3,
    parameter [15:0] INITIAL_CODE = 16'h8000,
    parameter [15:0] SETTLE_CYCLES = 16'd6400,
    parameter INTEGRATED_MODE = 0
)(
    input wire gen_clk, rst_n,
    input wire start,
    input wire [31:0] start_freq, stop_freq, step_freq, num_cycles,
    // Already converted and latched Q0.16 scale from AXI registers.
    input wire [15:0] amplitude,

    input wire dac_config_start,
    input wire [3:0] dac_range_sel,
    output wire dac_config_ready, dac_config_busy,
    output wire dac_config_done, dac_config_error,
    output wire [3:0] active_range,

    input wire freq_start,
    input wire [2:0] freq_sel,
    output wire freq_ready, freq_busy, freq_done, freq_error,
    output wire [2:0] active_freq_sel,

    output wire start_ready, clk_locked, subsystem_rst_n, init_done_gen,
    output wire [31:0] current_freq,
    output wire busy, sweep_done, error, overflow, early_sample,
    output wire [15:0] sample_data,
    output wire sample_valid,

    input wire dac_read_start,
    input wire [7:0] dac_read_cmd,
    output wire dac_read_ready, dac_read_busy, dac_read_done, dac_read_error,
    output wire [15:0] dac_read_data,

    input wire dac_write_start,
    input wire [7:0] dac_write_addr,
    input wire [15:0] dac_write_data,
    input wire dac_write_batch_busy,
    output wire dac_write_ready, dac_write_busy, dac_write_done, dac_write_error,

    output wire spi_sck, spi_mosi, spi_cs_n,
    input wire spi_miso,
    output wire dac_ldac_n, dac_clr_n,
    output wire spi_clk, init_done_spi, spi_done, sample_update, dac_busy_spi,
    input wire acq_adc_ready, acq_adc_fault, acq_frequency_ready,
    output wire clk_64mhz, clk_48mhz, clk_40mhz,
    output wire gen_sweep_start, gen_sweep_done,
    output wire gen_cycle_start, gen_cycle_end,
    output wire [31:0] gen_freq_mhz, gen_period_ticks,
    output wire [15:0] gen_cycle_index,
    output wire gen_last_cycle
);
    wire read_ready_internal, write_ready_internal, config_ready_internal;
    wire switch_idle_gen;
    // Each LDAC update is one SPI-clock pulse. A toggle survives crossing
    // from the selected SPI fabric clock to the common 100 MHz clock.
    // The generated sample interval is 10 us, so toggles cannot alias in
    // normal operation. Reset is common to the DAC and this bridge.
    (* ASYNC_REG = "TRUE" *) reg [2:0] ldac_spi_reset;
    always @(posedge spi_clk or negedge subsystem_rst_n) begin
        if (!subsystem_rst_n) ldac_spi_reset <= 0;
        else ldac_spi_reset <= {ldac_spi_reset[1:0],1'b1};
    end
    wire ldac_spi_rst_n = ldac_spi_reset[2];
    reg ldac_toggle;
    (* ASYNC_REG = "TRUE" *) reg [2:0] ldac_sync;
    reg ldac_seen;
    always @(posedge spi_clk or negedge ldac_spi_rst_n) begin
        if (!ldac_spi_rst_n) ldac_toggle <= 0;
        else if (sample_update) ldac_toggle <= ~ldac_toggle;
    end
    always @(posedge gen_clk or negedge subsystem_rst_n) begin
        if (!subsystem_rst_n) begin ldac_sync <= 0; ldac_seen <= 0; end
        else begin
            ldac_sync <= {ldac_sync[1:0],ldac_toggle};
            ldac_seen <= ldac_sync[2];
        end
    end
    wire dac_update_gen = ldac_sync[2] ^ ldac_seen;
    wire acq_admit = !INTEGRATED_MODE ||
                     (acq_adc_ready && !acq_adc_fault && acq_frequency_ready);
    wire operational = subsystem_rst_n && init_done_gen;
    wire config_clear = !dac_config_busy && !freq_busy &&
                        !dac_config_start && !freq_start;
    wire manual_clear = !dac_read_busy && !dac_write_busy &&
                        !dac_read_start && !dac_write_start &&
                        !dac_write_batch_busy;

    // Start a sweep only after the previous output pipeline has drained.
    assign start_ready = operational && !busy && config_clear &&
                         manual_clear && switch_idle_gen && acq_admit;

    assign dac_read_ready = operational && !busy && !start &&
                            config_clear && !dac_write_busy &&
                            !dac_write_start && !dac_write_batch_busy &&
                            read_ready_internal;

    // Do not block the individual writes belonging to an active batch.
    assign dac_write_ready = operational && !busy && !start &&
                             config_clear && !dac_read_busy &&
                             !dac_read_start && write_ready_internal;

    assign dac_config_ready = operational && !busy && !start &&
                              manual_clear && !freq_busy && !freq_start &&
                              config_ready_internal;

    wire switch_admit = operational && !busy && !start && manual_clear &&
                        !dac_config_busy && !dac_config_start && switch_idle_gen;

    spi_frequency_controller #(.SWITCH_WAIT_CYCLES(16'd100)) u_freq_config (
        .clk(gen_clk), .rst_n(subsystem_rst_n),
        .freq_start(freq_start), .freq_sel(freq_sel),
        .switch_admit(switch_admit), .freq_ready(freq_ready),
        .freq_busy(freq_busy), .freq_done(freq_done), .freq_error(freq_error),
        .active_freq_sel(active_freq_sel)
    );

    fra_clock_reset u_clock_reset (
        .gen_clk(gen_clk), .rst_n(rst_n), .spi_freq_sel(active_freq_sel),
        .spi_clk(spi_clk), .clk_locked(clk_locked),
        .clk_64mhz(clk_64mhz), .clk_48mhz(clk_48mhz), .clk_40mhz(clk_40mhz),
        .subsystem_rst_n(subsystem_rst_n)
    );

    sine_wave_generator #(
        .CLK_FREQ(100000000), .SAMPLE_RATE(100000), .WAIT_CYCLES(16),
        .INTEGRATED_MODE(INTEGRATED_MODE)
    ) u_generator (
        .clk(gen_clk), .rst_n(subsystem_rst_n), .start(start && start_ready),
        .start_freq(start_freq), .stop_freq(stop_freq), .step_freq(step_freq),
        .num_cycles(num_cycles), .amplitude(amplitude),
        .sample_data(sample_data), .sample_valid(sample_valid),
        .current_freq(current_freq), .busy(busy), .sweep_done(sweep_done),
        .error(error),
        .dac_update_gen(dac_update_gen), .dac_pipeline_idle(switch_idle_gen),
        .acq_frequency_ready(acq_frequency_ready),
        .active_range(active_range),
        .gen_sweep_start(gen_sweep_start), .gen_sweep_done(gen_sweep_done),
        .gen_cycle_start(gen_cycle_start), .gen_cycle_end(gen_cycle_end),
        .gen_freq_mhz(gen_freq_mhz), .gen_period_ticks(gen_period_ticks),
        .gen_cycle_index(gen_cycle_index), .gen_last_cycle(gen_last_cycle)
    );

    spi_dac_top #(
        .DAC_CHANNEL(DAC_CHANNEL), .DAC_SPAN(DAC_SPAN),
        .INITIAL_CODE(INITIAL_CODE), .SETTLE_CYCLES(SETTLE_CYCLES)
    ) u_dac (
        .gen_clk(gen_clk), .spi_clk(spi_clk), .rst_n(subsystem_rst_n),
        .sample_data(sample_data), .sample_valid(sample_valid),
        .init_done_gen(init_done_gen), .overflow(overflow), .early_sample(early_sample),
        .dac_read_start(dac_read_start && dac_read_ready),
        .dac_read_cmd(dac_read_cmd), .dac_read_ready(read_ready_internal),
        .dac_read_busy(dac_read_busy), .dac_read_done(dac_read_done),
        .dac_read_error(dac_read_error), .dac_read_data(dac_read_data),
        .dac_write_start(dac_write_start && dac_write_ready),
        .dac_write_addr(dac_write_addr), .dac_write_data(dac_write_data),
        .dac_write_ready(write_ready_internal), .dac_write_busy(dac_write_busy),
        .dac_write_done(dac_write_done), .dac_write_error(dac_write_error),
        .active_freq_sel(active_freq_sel), .freq_switch_busy(freq_busy),
        .dac_config_start(dac_config_start && dac_config_ready),
        .dac_range_sel(dac_range_sel), .dac_config_ready(config_ready_internal),
        .dac_config_busy(dac_config_busy), .dac_config_done(dac_config_done),
        .dac_config_error(dac_config_error), .active_range(active_range),
        .switch_idle_gen(switch_idle_gen),
        .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_cs_n(spi_cs_n), .spi_miso(spi_miso),
        .dac_ldac_n(dac_ldac_n), .dac_clr_n(dac_clr_n),
        .init_done_spi(init_done_spi), .spi_done(spi_done),
        .sample_update(sample_update), .busy(dac_busy_spi)
    );
endmodule
