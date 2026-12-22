`timescale 1ns / 1ps
// Integration wrapper: two independent AXI4-Lite slave ports, shared 100 MHz clock.
// Drive s_axi_aresetn from a reset synchronized to s_axi_aclk.
// AXI masters must configure/start ADC and poll readiness before starting generation.
// This RTL top is for functional simulation and later PS/AXI integration, not direct pin placement.
module fra_integrated_top #(
    parameter [2:0] DAC_CHANNEL = 3'd0,
    parameter [3:0] DAC_SPAN = 4'h3,
    parameter [15:0] INITIAL_CODE = 16'h8000,
    parameter [15:0] SETTLE_CYCLES = 16'd6400,
    parameter BOOT_TICKS = 6000000,
    parameter DRDY_TIMEOUT = 100000,
    parameter SPI_HALF_DIV = 2, // legacy parameter; shared selected clock drives ADC SPI
    parameter ALLOW_EXTENDED_PGA = 0,
    parameter DEV_ADDR = 1'b1,
    parameter [3:0] TCMD_AIP = 1, FB_AIP = 3, AIN = 7,
    parameter [4:0] DRO = 4,
    parameter [5:0] CH_DELAY = 0,
    parameter BEST_DEPTH = 10000, CYCLE_DEPTH = 4096
)(
    input wire s_axi_aclk,
    input wire s_axi_aresetn,
    input wire [11:0] gen_s_axi_awaddr,
    input wire [2:0] gen_s_axi_awprot,
    input wire gen_s_axi_awvalid,
    output wire gen_s_axi_awready,
    input wire [31:0] gen_s_axi_wdata,
    input wire [3:0] gen_s_axi_wstrb,
    input wire gen_s_axi_wvalid,
    output wire gen_s_axi_wready,
    output wire [1:0] gen_s_axi_bresp,
    output wire gen_s_axi_bvalid,
    input wire gen_s_axi_bready,
    input wire [11:0] gen_s_axi_araddr,
    input wire [2:0] gen_s_axi_arprot,
    input wire gen_s_axi_arvalid,
    output wire gen_s_axi_arready,
    output wire [31:0] gen_s_axi_rdata,
    output wire [1:0] gen_s_axi_rresp,
    output wire gen_s_axi_rvalid,
    input wire gen_s_axi_rready,
    output wire spi_sck,
    output wire spi_mosi,
    output wire spi_cs_n,
    input wire spi_miso,
    output wire dac_ldac_n,
    output wire dac_clr_n,
    input wire [7:0] acq_s_axi_awaddr,
    input wire [2:0] acq_s_axi_awprot,
    input wire acq_s_axi_awvalid,
    output wire acq_s_axi_awready,
    input wire [31:0] acq_s_axi_wdata,
    input wire [3:0] acq_s_axi_wstrb,
    input wire acq_s_axi_wvalid,
    output wire acq_s_axi_wready,
    output wire [1:0] acq_s_axi_bresp,
    output wire acq_s_axi_bvalid,
    input wire acq_s_axi_bready,
    input wire [7:0] acq_s_axi_araddr,
    input wire [2:0] acq_s_axi_arprot,
    input wire acq_s_axi_arvalid,
    output wire acq_s_axi_arready,
    output wire [31:0] acq_s_axi_rdata,
    output wire [1:0] acq_s_axi_rresp,
    output wire acq_s_axi_rvalid,
    input wire acq_s_axi_rready,
    input wire adc_drdy, // Legacy simulation port; tie low in block design
    input wire adc_miso,
    output wire adc_cs_n,
    output wire adc_sck,
    output wire adc_mosi,
    output wire adc2_cs_n,
    output wire adc_spi_ss_n,
    output wire sweep_complete
);

    // GPIO-selected ADC: keep unused ADC and hardware SS inactive.
    assign adc2_cs_n = 1'b1;
    assign adc_spi_ss_n = 1'b1;

    wire gen_sweep_start;
    wire gen_sweep_done;
    wire gen_cycle_start;
    wire gen_cycle_end;
    wire [31:0] gen_freq_mhz;
    wire [31:0] gen_period_ticks;
    wire [15:0] gen_cycle_index;
    wire gen_last_cycle;
    wire adc_ready;
    wire adc_fault;
    wire frequency_ready;
    wire clk_64mhz, clk_48mhz, clk_40mhz, adc_clock_available;

    fra_generation_axi_top #(
        .DAC_CHANNEL(DAC_CHANNEL),
        .DAC_SPAN(DAC_SPAN),
        .INITIAL_CODE(INITIAL_CODE),
        .SETTLE_CYCLES(SETTLE_CYCLES),
        .INTEGRATED_MODE(1)
    ) u_gen (
        .s_axi_aclk(s_axi_aclk),
        .s_axi_aresetn(s_axi_aresetn),
        .s_axi_awaddr(gen_s_axi_awaddr),
        .s_axi_awprot(gen_s_axi_awprot),
        .s_axi_awvalid(gen_s_axi_awvalid),
        .s_axi_awready(gen_s_axi_awready),
        .s_axi_wdata(gen_s_axi_wdata),
        .s_axi_wstrb(gen_s_axi_wstrb),
        .s_axi_wvalid(gen_s_axi_wvalid),
        .s_axi_wready(gen_s_axi_wready),
        .s_axi_bresp(gen_s_axi_bresp),
        .s_axi_bvalid(gen_s_axi_bvalid),
        .s_axi_bready(gen_s_axi_bready),
        .s_axi_araddr(gen_s_axi_araddr),
        .s_axi_arprot(gen_s_axi_arprot),
        .s_axi_arvalid(gen_s_axi_arvalid),
        .s_axi_arready(gen_s_axi_arready),
        .s_axi_rdata(gen_s_axi_rdata),
        .s_axi_rresp(gen_s_axi_rresp),
        .s_axi_rvalid(gen_s_axi_rvalid),
        .s_axi_rready(gen_s_axi_rready),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_cs_n(spi_cs_n),
        .spi_miso(spi_miso),
        .dac_ldac_n(dac_ldac_n),
        .dac_clr_n(dac_clr_n),
        .acq_adc_ready(adc_ready),
        .acq_adc_fault(adc_fault),
        .acq_frequency_ready(frequency_ready),
        .clk_64mhz(clk_64mhz), .clk_48mhz(clk_48mhz), .clk_40mhz(clk_40mhz),
        .adc_clock_available(adc_clock_available),
        .gen_sweep_start(gen_sweep_start),
        .gen_sweep_done(gen_sweep_done),
        .gen_cycle_start(gen_cycle_start),
        .gen_cycle_end(gen_cycle_end),
        .gen_freq_mhz(gen_freq_mhz),
        .gen_period_ticks(gen_period_ticks),
        .gen_cycle_index(gen_cycle_index),
        .gen_last_cycle(gen_last_cycle)
    );

    fra_acquisition_axi_top #(
        .BOOT_TICKS(BOOT_TICKS),
        .DRDY_TIMEOUT(DRDY_TIMEOUT),
        .SPI_HALF_DIV(SPI_HALF_DIV),
        .ALLOW_EXTENDED_PGA(ALLOW_EXTENDED_PGA),
        .DEV_ADDR(DEV_ADDR),
        .TCMD_AIP(TCMD_AIP),
        .FB_AIP(FB_AIP),
        .AIN(AIN),
        .DRO(DRO),
        .CH_DELAY(CH_DELAY),
        .BEST_DEPTH(BEST_DEPTH),
        .CYCLE_DEPTH(CYCLE_DEPTH)
    ) u_acq (
        .s_axi_aclk(s_axi_aclk),
        .s_axi_aresetn(s_axi_aresetn),
        .s_axi_awaddr(acq_s_axi_awaddr),
        .s_axi_awprot(acq_s_axi_awprot),
        .s_axi_awvalid(acq_s_axi_awvalid),
        .s_axi_awready(acq_s_axi_awready),
        .s_axi_wdata(acq_s_axi_wdata),
        .s_axi_wstrb(acq_s_axi_wstrb),
        .s_axi_wvalid(acq_s_axi_wvalid),
        .s_axi_wready(acq_s_axi_wready),
        .s_axi_bresp(acq_s_axi_bresp),
        .s_axi_bvalid(acq_s_axi_bvalid),
        .s_axi_bready(acq_s_axi_bready),
        .s_axi_araddr(acq_s_axi_araddr),
        .s_axi_arprot(acq_s_axi_arprot),
        .s_axi_arvalid(acq_s_axi_arvalid),
        .s_axi_arready(acq_s_axi_arready),
        .s_axi_rdata(acq_s_axi_rdata),
        .s_axi_rresp(acq_s_axi_rresp),
        .s_axi_rvalid(acq_s_axi_rvalid),
        .s_axi_rready(acq_s_axi_rready),
        .gen_sweep_start(gen_sweep_start),
        .gen_sweep_done(gen_sweep_done),
        .gen_cycle_start(gen_cycle_start),
        .gen_cycle_end(gen_cycle_end),
        .gen_freq_mhz(gen_freq_mhz),
        .gen_period_ticks(gen_period_ticks),
        .gen_cycle_index(gen_cycle_index),
        .gen_last_cycle(gen_last_cycle),
        .adc_drdy(adc_drdy),
        .clk_64mhz(clk_64mhz), .clk_48mhz(clk_48mhz), .clk_40mhz(clk_40mhz),
        .adc_clock_available(adc_clock_available),
        .adc_miso(adc_miso),
        .adc_cs_n(adc_cs_n),
        .adc_sck(adc_sck),
        .adc_mosi(adc_mosi),
        .adc_ready(adc_ready),
        .adc_fault(adc_fault),
        .sweep_complete(sweep_complete),
        .frequency_ready(frequency_ready)
    );
endmodule
