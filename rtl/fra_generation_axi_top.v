`timescale 1ns / 1ps

module fra_generation_axi_top #(
    parameter [2:0] DAC_CHANNEL = 3'd0,
    parameter [3:0] DAC_SPAN = 4'h3,
    parameter [15:0] INITIAL_CODE = 16'h8000,
    parameter [15:0] SETTLE_CYCLES = 16'd6400,
    parameter INTEGRATED_MODE = 1
)(
    input wire s_axi_aclk,
    input wire s_axi_aresetn,
    input wire [11:0] s_axi_awaddr,
    input wire [2:0] s_axi_awprot,
    input wire s_axi_awvalid,
    output wire s_axi_awready,
    input wire [31:0] s_axi_wdata,
    input wire [3:0] s_axi_wstrb,
    input wire s_axi_wvalid,
    output wire s_axi_wready,
    output wire [1:0] s_axi_bresp,
    output wire s_axi_bvalid,
    input wire s_axi_bready,
    input wire [11:0] s_axi_araddr,
    input wire [2:0] s_axi_arprot,
    input wire s_axi_arvalid,
    output wire s_axi_arready,
    output wire [31:0] s_axi_rdata,
    output wire [1:0] s_axi_rresp,
    output wire s_axi_rvalid,
    input wire s_axi_rready,
    output wire spi_sck,
    output wire spi_mosi,
    output wire spi_cs_n,
    input wire spi_miso,
    output wire dac_ldac_n,
    output wire dac_clr_n,
    input wire acq_adc_ready, acq_adc_fault, acq_frequency_ready,
    output wire clk_64mhz, clk_48mhz, clk_40mhz, adc_clock_available,
    output wire gen_sweep_start, gen_sweep_done,
    output wire gen_cycle_start, gen_cycle_end,
    output wire [31:0] gen_freq_mhz, gen_period_ticks,
    output wire [15:0] gen_cycle_index,
    output wire gen_last_cycle
);

    (* ASYNC_REG = "TRUE" *) reg [2:0] axi_reset_sync;
    wire axi_reset_n = axi_reset_sync[2];
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) axi_reset_sync <= 3'b000;
        else axi_reset_sync <= {axi_reset_sync[1:0], 1'b1};
    end

    wire start;
    wire [31:0] start_freq;
    wire [31:0] stop_freq;
    wire [31:0] step_freq;
    wire [31:0] num_cycles;
    wire [15:0] amplitude;
    wire dac_config_start;
    wire [3:0] dac_range_sel;
    wire dac_config_ready;
    wire dac_config_busy;
    wire dac_config_done;
    wire dac_config_error;
    wire [3:0] active_range;
    wire freq_start;
    wire [2:0] freq_sel;
    wire freq_ready;
    wire freq_busy;
    wire freq_done;
    wire freq_error;
    wire [2:0] active_freq_sel;
    assign adc_clock_available=subsystem_rst_n;
    wire start_ready;
    wire busy;
    wire init_done_gen;
    wire sweep_done;
    wire error;
    wire overflow;
    wire early_sample;
    wire [31:0] current_freq;
    wire dac_read_start;
    wire [7:0] dac_read_cmd;
    wire dac_read_ready;
    wire dac_read_busy;
    wire dac_read_done;
    wire dac_read_error;
    wire [15:0] dac_read_data;
    wire dac_write_start;
    wire [7:0] dac_write_addr;
    wire [15:0] dac_write_data;
    wire dac_write_batch_busy;
    wire dac_write_ready;
    wire dac_write_busy;
    wire dac_write_done;
    wire dac_write_error;
    wire clk_locked;
    wire subsystem_rst_n;
    wire [15:0] sample_data;
    wire sample_valid;
    wire spi_clk;
    wire init_done_spi;
    wire spi_done;
    wire sample_update;
    wire dac_busy_spi;

    fra_axi_lite_regs #(
        .DAC_CHANNEL(DAC_CHANNEL), .DAC_SPAN(DAC_SPAN),
        .INTEGRATED_MODE(INTEGRATED_MODE)
    ) u_axi (
        .s_axi_aclk(s_axi_aclk),
        .s_axi_aresetn(axi_reset_n),
        .s_axi_awaddr(s_axi_awaddr),
        .s_axi_awprot(s_axi_awprot),
        .s_axi_awvalid(s_axi_awvalid),
        .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata),
        .s_axi_wstrb(s_axi_wstrb),
        .s_axi_wvalid(s_axi_wvalid),
        .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp),
        .s_axi_bvalid(s_axi_bvalid),
        .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr),
        .s_axi_arprot(s_axi_arprot),
        .s_axi_arvalid(s_axi_arvalid),
        .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata),
        .s_axi_rresp(s_axi_rresp),
        .s_axi_rvalid(s_axi_rvalid),
        .s_axi_rready(s_axi_rready),
        .start(start),
        .start_freq(start_freq),
        .stop_freq(stop_freq),
        .step_freq(step_freq),
        .num_cycles(num_cycles),
        .amplitude(amplitude),
        .dac_config_start(dac_config_start),
        .dac_range_sel(dac_range_sel),
        .dac_config_ready(dac_config_ready),
        .dac_config_busy(dac_config_busy),
        .dac_config_done(dac_config_done),
        .dac_config_error(dac_config_error),
        .active_range(active_range),
        .freq_start(freq_start),
        .freq_sel(freq_sel),
        .freq_ready(freq_ready),
        .freq_busy(freq_busy),
        .freq_done(freq_done),
        .freq_error(freq_error),
        .active_freq_sel(active_freq_sel),
        .start_ready(start_ready),
        .busy(busy),
        .init_done_gen(init_done_gen),
        .sweep_done(sweep_done),
        .error(error),
        .overflow(overflow),
        .early_sample(early_sample),
        .current_freq(current_freq),
        .dac_read_start(dac_read_start),
        .dac_read_cmd(dac_read_cmd),
        .dac_read_ready(dac_read_ready),
        .dac_read_busy(dac_read_busy),
        .dac_read_done(dac_read_done),
        .dac_read_error(dac_read_error),
        .dac_read_data(dac_read_data),
        .dac_write_start(dac_write_start),
        .dac_write_addr(dac_write_addr),
        .dac_write_data(dac_write_data),
        .dac_write_batch_busy(dac_write_batch_busy),
        .dac_write_ready(dac_write_ready),
        .dac_write_busy(dac_write_busy),
        .dac_write_done(dac_write_done),
        .dac_write_error(dac_write_error)
    );

    fra_generation_core #(
        .DAC_CHANNEL(DAC_CHANNEL), .DAC_SPAN(DAC_SPAN),
        .INITIAL_CODE(INITIAL_CODE), .SETTLE_CYCLES(SETTLE_CYCLES),
        .INTEGRATED_MODE(INTEGRATED_MODE)
    ) u_core (
        .gen_clk(s_axi_aclk),
        .rst_n(axi_reset_n),
        .start(start),
        .start_freq(start_freq),
        .stop_freq(stop_freq),
        .step_freq(step_freq),
        .num_cycles(num_cycles),
        .amplitude(amplitude),
        .dac_config_start(dac_config_start),
        .dac_range_sel(dac_range_sel),
        .dac_config_ready(dac_config_ready),
        .dac_config_busy(dac_config_busy),
        .dac_config_done(dac_config_done),
        .dac_config_error(dac_config_error),
        .active_range(active_range),
        .freq_start(freq_start),
        .freq_sel(freq_sel),
        .freq_ready(freq_ready),
        .freq_busy(freq_busy),
        .freq_done(freq_done),
        .freq_error(freq_error),
        .active_freq_sel(active_freq_sel),
        .start_ready(start_ready),
        .clk_locked(clk_locked),
        .subsystem_rst_n(subsystem_rst_n),
        .init_done_gen(init_done_gen),
        .current_freq(current_freq),
        .busy(busy),
        .sweep_done(sweep_done),
        .error(error),
        .overflow(overflow),
        .early_sample(early_sample),
        .sample_data(sample_data),
        .sample_valid(sample_valid),
        .dac_read_start(dac_read_start),
        .dac_read_cmd(dac_read_cmd),
        .dac_read_ready(dac_read_ready),
        .dac_read_busy(dac_read_busy),
        .dac_read_done(dac_read_done),
        .dac_read_error(dac_read_error),
        .dac_read_data(dac_read_data),
        .dac_write_start(dac_write_start),
        .dac_write_addr(dac_write_addr),
        .dac_write_data(dac_write_data),
        .dac_write_batch_busy(dac_write_batch_busy),
        .dac_write_ready(dac_write_ready),
        .dac_write_busy(dac_write_busy),
        .dac_write_done(dac_write_done),
        .dac_write_error(dac_write_error),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_cs_n(spi_cs_n),
        .spi_miso(spi_miso),
        .dac_ldac_n(dac_ldac_n),
        .dac_clr_n(dac_clr_n),
        .spi_clk(spi_clk),
        .init_done_spi(init_done_spi),
        .spi_done(spi_done),
        .sample_update(sample_update),
        .dac_busy_spi(dac_busy_spi),
        .acq_adc_ready(acq_adc_ready), .acq_adc_fault(acq_adc_fault),
        .acq_frequency_ready(acq_frequency_ready),
        .clk_64mhz(clk_64mhz), .clk_48mhz(clk_48mhz), .clk_40mhz(clk_40mhz),
        .gen_sweep_start(gen_sweep_start), .gen_sweep_done(gen_sweep_done),
        .gen_cycle_start(gen_cycle_start), .gen_cycle_end(gen_cycle_end),
        .gen_freq_mhz(gen_freq_mhz), .gen_period_ticks(gen_period_ticks),
        .gen_cycle_index(gen_cycle_index), .gen_last_cycle(gen_last_cycle)
    );
endmodule
