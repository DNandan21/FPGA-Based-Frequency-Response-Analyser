
`timescale 1ns / 1ps

module frequency_sweep_controller #(parameter INTEGRATED_MODE = 0) (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [31:0] start_freq,
    input wire [31:0] stop_freq,
    input wire [31:0] step_freq,
    input wire [31:0] num_cycles,

    input wire cycle_done,
    input wire config_done,

    output reg [31:0] current_freq,
    output reg freq_update,
    output reg count_enable,
    output reg busy,
    output reg sweep_done,
    output reg error,
    input wire dac_update_gen, dac_pipeline_idle,
    input wire acq_frequency_ready,
    output reg measure_enable,
    output reg gen_sweep_start, gen_cycle_start, gen_cycle_end,
    output wire [15:0] gen_cycle_index,
    output wire gen_last_cycle,
    output reg zero_sample,
    output reg [31:0] gen_period_ticks
);

    // FSM states
    localparam IDLE         = 3'd0;
    localparam CONFIGURE    = 3'd1;
    localparam WAIT_CONFIG  = 3'd2;
    localparam COUNT_CYCLES = 3'd3;
    localparam NEXT_FREQ    = 3'd4;
    localparam DONE         = 3'd5;
    localparam WAIT_FIRST_DAC = 3'd6;

    localparam [3:0] ZERO_DRAIN=4'd7, ZERO_SEND=4'd8,
                     ZERO_WAIT_UPDATE=4'd9, ZERO_WAIT_IDLE=4'd10,
                     ZERO_FAILED=4'd11;
    reg [3:0] state;
    // Bound the zero-output sequence; never report successful completion
    // if the DAC update cannot be confirmed. Reset is required to recover.
    reg [19:0] zero_wait;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) zero_wait <= 0;
        else if (state==ZERO_DRAIN || state==ZERO_SEND ||
                 state==ZERO_WAIT_UPDATE || state==ZERO_WAIT_IDLE) begin
            if (zero_wait < 20'd1000000) zero_wait <= zero_wait + 1'b1;
        end else zero_wait <= 0;
    end
    // A stalled DAC/configuration handshake must not hang a sweep forever.
    // Normal operation is far shorter than 100 us at all supported SCKs.
    localparam [13:0] HANDSHAKE_TIMEOUT = 14'd10000;
    reg [13:0] wait_ticks;
    // Allow final capture/FFT/result memory to drain before changing frequency.
    reg [19:0] analysis_wait;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) analysis_wait <= 0;
        else if (state != NEXT_FREQ) analysis_wait <= 0;
        else if (analysis_wait < 20'd1000000) analysis_wait <= analysis_wait + 1'b1;
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) wait_ticks <= 0;
        else if (state == WAIT_CONFIG || state == WAIT_FIRST_DAC || state == NEXT_FREQ) begin
            if (wait_ticks < HANDSHAKE_TIMEOUT) wait_ticks <= wait_ticks + 1'b1;
        end else wait_ticks <= 0;
    end

    // Internal registers
    reg [31:0] cycle_count;
    reg [31:0] stop_freq_reg;
    reg [31:0] step_freq_reg;
    reg [31:0] num_cycles_reg;

    // 33-bit addition to prevent overflow
    wire [32:0] next_freq;

    assign next_freq = {1'b0, current_freq}
                     + {1'b0, step_freq_reg};

    // Frequency is in millihertz. 100 MHz * 1000 = 100000000000.
    // Restoring division, one bit per clock, no combinational wide divider.
    reg [36:0] numerator, quotient;
    reg [31:0] remainder;
    reg [5:0] div_left;
    wire [32:0] trial = {remainder, numerator[36]};
    wire take_bit = trial >= {1'b0,current_freq};
    wire [32:0] rem_next = take_bit ? trial - {1'b0,current_freq} : trial;
    wire [36:0] quot_next = {quotient[35:0],take_bit};
    assign gen_cycle_index = cycle_count[15:0];
    assign gen_last_cycle = (cycle_count == num_cycles_reg - 1'b1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            numerator <= 0; quotient <= 0; remainder <= 0;
            div_left <= 0; gen_period_ticks <= 0;
        end else if (state == CONFIGURE) begin
            numerator <= 37'd100000000000;
            quotient <= 0; remainder <= 0; div_left <= 37;
            gen_period_ticks <= 0;
        end else if (div_left != 0) begin
            numerator <= {numerator[35:0],1'b0};
            quotient <= quot_next; remainder <= rem_next[31:0];
            div_left <= div_left - 1'b1;
            if (div_left == 1) gen_period_ticks <= quot_next[31:0];
        end
    end

    // Main FSM
    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state          <= IDLE;
            zero_sample    <= 0;
            current_freq   <= 0;
            cycle_count    <= 0;

            stop_freq_reg  <= 0;
            step_freq_reg  <= 0;
            num_cycles_reg <= 0;

            freq_update    <= 0;
            count_enable   <= 0;
            busy           <= 0;
            sweep_done     <= 0;
            error          <= 0;
            measure_enable <= 0;
            gen_sweep_start <= 0;
            gen_cycle_start <= 0;
            gen_cycle_end <= 0;

        end else begin

            // Default pulse values
            zero_sample <= 0;
            freq_update <= 0;
            sweep_done  <= 0;
            gen_sweep_start <= 0;
            gen_cycle_start <= 0;
            gen_cycle_end <= 0;

            case (state)

                // STATE 0: Wait for start
                IDLE: begin

                    busy         <= 0;
                    count_enable <= 0;
                    cycle_count  <= 0;
                    measure_enable <= 0;

                    if (start) begin

                        if ((start_freq == 0) ||
                            (stop_freq < start_freq) ||
                            (step_freq == 0) ||
                            (num_cycles == 0) ||
                            (INTEGRATED_MODE && ((num_cycles > 32'd65536) ||
                             (start_freq < 32'd100) || (stop_freq > 32'd1000000)))) begin

                            error <= 1;

                        end else begin

                            error <= 0;
                            busy  <= 1;
                            gen_sweep_start <= 1;

                            current_freq   <= start_freq;
                            stop_freq_reg  <= stop_freq;
                            step_freq_reg  <= step_freq;
                            num_cycles_reg <= num_cycles;

                            state <= CONFIGURE;

                        end
                    end
                end

                // STATE 1: Request new frequency
                CONFIGURE: begin

                    freq_update  <= 1;
                    count_enable <= 0;
                    cycle_count  <= 0;

                    state <= WAIT_CONFIG;

                end

                // STATE 2: Wait for DDS configuration
                WAIT_CONFIG: begin

                    if (config_done) begin

                        count_enable <= 1;
                        cycle_count  <= 0;

                        if (INTEGRATED_MODE) begin
                            measure_enable <= 0;
                            state <= WAIT_FIRST_DAC;
                        end else begin
                            measure_enable <= 1;
                            gen_cycle_start <= 1;
                            state <= COUNT_CYCLES;
                        end

                    end else if (INTEGRATED_MODE && wait_ticks == HANDSHAKE_TIMEOUT) begin
                        error <= 1;
                        count_enable <= 0;
                        measure_enable <= 0;
                        state <= INTEGRATED_MODE ? ZERO_DRAIN : DONE;
                    end
                end

                // Samples are already flowing. Start phase measurement only
                // after the first generated DAC sample reaches LDAC.
                WAIT_FIRST_DAC: begin
                    if (dac_update_gen && gen_period_ticks != 0) begin
                        measure_enable <= 1;
                        gen_cycle_start <= 1;
                        state <= COUNT_CYCLES;
                    end else if (wait_ticks == HANDSHAKE_TIMEOUT) begin
                        error <= 1;
                        count_enable <= 0;
                        measure_enable <= 0;
                        state <= INTEGRATED_MODE ? ZERO_DRAIN : DONE;
                    end
                end

                // STATE 3: Count completed sine cycles
                COUNT_CYCLES: begin

                    if (cycle_done) begin
                        gen_cycle_end <= 1;

                        if (cycle_count == num_cycles_reg - 1'b1) begin

                            cycle_count  <= cycle_count + 1'b1;
                            count_enable <= 0;
                            measure_enable <= 0;

                            state <= NEXT_FREQ;

                        end else begin

                            cycle_count <= cycle_count + 1'b1;
                            gen_cycle_start <= 1;

                        end
                    end
                end

                // STATE 4: Move to next frequency
                NEXT_FREQ: begin

                    if (!INTEGRATED_MODE || (dac_pipeline_idle &&
                        acq_frequency_ready && !gen_cycle_end && analysis_wait != 0)) begin
                    if (next_freq <= {1'b0, stop_freq_reg}) begin

                        current_freq <= next_freq[31:0];
                        cycle_count  <= 0;

                        state <= CONFIGURE;

                    end else begin

                        state <= INTEGRATED_MODE ? ZERO_DRAIN : DONE;

                    end
                    end else if (analysis_wait == 20'd1000000) begin
                        error <= 1;
                        state <= INTEGRATED_MODE ? ZERO_DRAIN : DONE;
                    end
                end

                // Keep BUSY asserted and ordinary samples disabled until the
                // entire DAC pipeline has drained and the final zero update
                // has been observed in the generator clock domain.
                ZERO_DRAIN: begin
                    count_enable <= 0;
                    measure_enable <= 0;
                    if (zero_wait == 20'd1000000) begin
                        error <= 1; state <= ZERO_FAILED;
                    end else if (dac_pipeline_idle && !dac_update_gen) begin
                        state <= ZERO_SEND;
                    end
                end
                ZERO_SEND: begin
                    zero_sample <= 1;
                    state <= ZERO_WAIT_UPDATE;
                end
                ZERO_WAIT_UPDATE: begin
                    if (zero_wait == 20'd1000000) begin
                        error <= 1; state <= ZERO_FAILED;
                    end else if (dac_update_gen) state <= ZERO_WAIT_IDLE;
                end
                ZERO_WAIT_IDLE: begin
                    if (zero_wait == 20'd1000000) begin
                        error <= 1; state <= ZERO_FAILED;
                    end else if (dac_pipeline_idle) state <= DONE;
                end
                ZERO_FAILED: begin
                    busy <= 1;
                    error <= 1;
                    count_enable <= 0;
                    measure_enable <= 0;
                end

                // STATE 5: Sweep completed
                DONE: begin

                    sweep_done   <= 1;
                    busy         <= 0;
                    count_enable <= 0;

                    state <= IDLE;

                end

                default: begin

                    state        <= IDLE;
                    busy         <= 0;
                    count_enable <= 0;
                    measure_enable <= 0;
                    error        <= 1;

                end

            endcase
        end
    end

endmodule
