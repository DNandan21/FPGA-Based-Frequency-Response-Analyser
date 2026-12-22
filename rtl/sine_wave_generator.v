`timescale 1ns / 1ps

module sine_wave_generator #(

    parameter integer CLK_FREQ    = 100000000,
    parameter integer SAMPLE_RATE = 100000,
    parameter integer WAIT_CYCLES = 16,
    parameter INTEGRATED_MODE = 0

)(

    // Common inputs
    input wire clk,
    input wire rst_n,

    // Sweep configuration inputs
    input wire start,
    input wire [31:0] start_freq,
    input wire [31:0] stop_freq,
    input wire [31:0] step_freq,
    input wire [31:0] num_cycles,

    // User-configurable amplitude
    input wire [15:0] amplitude,

    // Sine wave output
    output wire [15:0] sample_data,
    output wire sample_valid,

    // Status outputs
    output wire [31:0] current_freq,
    output wire busy,
    output wire sweep_done,
    output wire error,
    input wire dac_update_gen, dac_pipeline_idle,
    input wire acq_frequency_ready,
    input wire [3:0] active_range,
    output wire gen_sweep_start, gen_sweep_done,
    output wire gen_cycle_start, gen_cycle_end,
    output wire [31:0] gen_freq_mhz, gen_period_ticks,
    output wire [15:0] gen_cycle_index,
    output wire gen_last_cycle

);

    // =========================================
    // INTERNAL CONNECTIONS
    // =========================================

    // Frequency sweep controller signals
    wire freq_update;
    wire count_enable;
    wire measure_enable;
    wire zero_sample;
    wire [15:0] normal_sample_data;
    wire normal_sample_valid;
    // Formatter XORs input with 8000: signed zero maps to bipolar midscale;
    // signed minimum maps to unipolar zero scale. Bypass amplitude scaling.
    assign sample_data = zero_sample ?
        ((active_range == 4'd0 || active_range == 4'd1) ? 16'h8000 : 16'h0000)
        : normal_sample_data;
    assign sample_valid = normal_sample_valid | zero_sample;
    assign gen_freq_mhz = current_freq;
    assign gen_sweep_done = sweep_done;

    // Phase increment calculator signals
    wire [47:0] phase_increment;
    wire pinc_valid;

    // DDS configuration controller signals
    wire [47:0] config_tdata;
    wire config_tvalid;
    wire config_done;
    wire config_busy;

    // DDS sine output signals
    wire [15:0] dds_data;
    wire dds_valid;

    // DDS phase output signals
    wire [47:0] phase_data;
    wire phase_valid;

    // Phase wrap detector signal
    wire cycle_done;

    // Output controller enable
    wire output_enable;


    assign output_enable = busy && count_enable;


    // =========================================
    // BLOCK 1: FREQUENCY SWEEP CONTROLLER
    // =========================================

    frequency_sweep_controller #(.INTEGRATED_MODE(INTEGRATED_MODE)) u_sweep (

        .clk(clk),
        .rst_n(rst_n),

        .start(start),
        .start_freq(start_freq),
        .stop_freq(stop_freq),
        .step_freq(step_freq),
        .num_cycles(num_cycles),

        .cycle_done(cycle_done),
        .config_done(config_done),

        .current_freq(current_freq),
        .freq_update(freq_update),
        .count_enable(count_enable),

        .busy(busy),
        .sweep_done(sweep_done),
        .error(error),
        .dac_update_gen(dac_update_gen), .dac_pipeline_idle(dac_pipeline_idle),
        .acq_frequency_ready(acq_frequency_ready),
        .zero_sample(zero_sample),
        .measure_enable(measure_enable), .gen_sweep_start(gen_sweep_start),
        .gen_cycle_start(gen_cycle_start), .gen_cycle_end(gen_cycle_end),
        .gen_period_ticks(gen_period_ticks), .gen_cycle_index(gen_cycle_index),
        .gen_last_cycle(gen_last_cycle)

    );


    // =========================================
    // BLOCK 2: PHASE INCREMENT CALCULATOR
    // =========================================

    phase_increment_calculator u_pinc (

        .clk(clk),
        .rst_n(rst_n),

        .current_freq(current_freq),
        .freq_update(freq_update),

        .phase_increment(phase_increment),
        .pinc_valid(pinc_valid)

    );


    // =========================================
    // BLOCK 3: DDS CONFIGURATION CONTROLLER
    // =========================================

    dds_config_controller #(

        .WAIT_CYCLES(WAIT_CYCLES)

    ) u_config (

        .clk(clk),
        .rst_n(rst_n),

        .phase_increment(phase_increment),
        .pinc_valid(pinc_valid),

        .config_tdata(config_tdata),
        .config_tvalid(config_tvalid),

        .config_done(config_done),
        .config_busy(config_busy)

    );


    // =========================================
    // BLOCK 4: DDS COMPILER IP
    // =========================================

    dds_sine_gen u_dds (

        .aclk(clk),
        .aclken(1'b1),
        .aresetn(rst_n),

        .s_axis_config_tvalid(config_tvalid),
        .s_axis_config_tdata(config_tdata),

        .m_axis_data_tvalid(dds_valid),
        .m_axis_data_tdata(dds_data),

        .m_axis_phase_tvalid(phase_valid),
        .m_axis_phase_tdata(phase_data)

    );


    // =========================================
    // BLOCK 5: PHASE WRAP DETECTOR
    // =========================================

    phase_wrap_detector u_wrap (

        .clk(clk),
        .rst_n(rst_n),

        .count_enable(INTEGRATED_MODE ? measure_enable : count_enable),

        .phase_valid(phase_valid),
        .phase_data(phase_data),

        .cycle_done(cycle_done)

    );


    // =========================================
    // BLOCK 6: OUTPUT CONTROLLER
    // =========================================

    output_controller #(

        .CLK_FREQ(CLK_FREQ),
        .SAMPLE_RATE(SAMPLE_RATE)

    ) u_output (

        .clk(clk),
        .rst_n(rst_n),

        .output_enable(output_enable),

        .amplitude(amplitude),

        .dds_data(dds_data),
        .dds_valid(dds_valid),

        .sample_data(normal_sample_data),
        .sample_valid(normal_sample_valid)

    );

endmodule