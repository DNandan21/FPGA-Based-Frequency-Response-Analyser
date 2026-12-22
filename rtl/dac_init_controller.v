`timescale 1ns / 1ps

module dac_init_controller #(

    parameter [2:0] DAC_CHANNEL = 3'd0,
    parameter [3:0] DAC_SPAN = 4'h3,
    parameter [15:0] INITIAL_CODE = 16'h8000,
    parameter [15:0] SETTLE_CYCLES = 16'd6400

)(

    input wire clk,
    input wire rst_n,

    // Runtime DAC range configuration
    input wire range_start,
    input wire [3:0] range_sel,
    input wire range_admit,

    output wire range_ready,
    output wire range_busy,
    output reg range_done,
    output reg range_error,

    output reg [3:0] active_range,

    // Sample frame interface
    input wire [23:0] sample_frame_data,
    input wire sample_frame_valid,
    output wire sample_frame_ready,

    // DAC load controller status
    input wire startup_ready,
    input wire transaction_done,

    // DAC frame output interface
    output reg [23:0] frame_data,
    output reg frame_valid,
    output reg frame_needs_ldac,

    input wire frame_ready,

    // Initialization status
    output wire init_done

);

    // =========================================
    // DAC COMMANDS AND ADDRESS
    // =========================================

    localparam [3:0] DAC_ADDR =
        {DAC_CHANNEL, 1'b0};

    localparam [23:0] RESET_FRAME =
        24'h708000;

    localparam [23:0] ZERO_FRAME =
        {4'h4, DAC_ADDR, INITIAL_CODE};

    localparam [15:0] RESET_WAIT_CYCLES =
        16'd6400;


    // =========================================
    // FSM STATES
    // =========================================

    localparam [3:0]

        WAIT_START      = 4'd0,
        SEND_RESET      = 4'd1,
        WAIT_RESET      = 4'd2,
        RESET_WAIT      = 4'd3,

        SEND_SPAN       = 4'd4,
        WAIT_SPAN       = 4'd5,

        SEND_ZERO       = 4'd6,
        WAIT_ZERO       = 4'd7,

        SETTLE          = 4'd8,
        RUN             = 4'd9,

        RANGE_SEND_SPAN = 4'd10,
        RANGE_WAIT_SPAN = 4'd11,

        RANGE_SEND_ZERO = 4'd12,
        RANGE_WAIT_ZERO = 4'd13,

        RANGE_SETTLE    = 4'd14;


    reg [3:0] state;

    reg [15:0] settle_count;

    reg [3:0] pending_range;

    reg initialized;


    // =========================================
    // STATUS SIGNALS
    // =========================================

    assign init_done =
        rst_n && initialized;


    assign range_ready =

        rst_n &&
        initialized &&
        (state == RUN) &&
        range_admit &&
        !sample_frame_valid;


    assign range_busy =

        (state == RANGE_SEND_SPAN) ||
        (state == RANGE_WAIT_SPAN) ||
        (state == RANGE_SEND_ZERO) ||
        (state == RANGE_WAIT_ZERO) ||
        (state == RANGE_SETTLE);


    assign sample_frame_ready =

        init_done &&
        (state == RUN) &&
        frame_ready;


    // =========================================
    // DAC RANGE VALIDATION
    // =========================================

    function valid_range;

        input [3:0] span;

        begin

            case (span)

                4'd0,   // 0 V to 5 V
                4'd1,   // 0 V to 10 V
                4'd2,   // -5 V to +5 V
                4'd3,   // -10 V to +10 V
                4'd4:   // -15 V to +15 V

                    valid_range = 1'b1;

                default:

                    valid_range = 1'b0;

            endcase

        end

    endfunction


    // =========================================
    // DAC FRAME GENERATION
    // =========================================

    always @(*) begin

        frame_data = 24'd0;

        frame_valid = 1'b0;

        frame_needs_ldac = 1'b0;


        if (rst_n) begin

            case (state)


                // Initial software reset

                SEND_RESET: begin

                    frame_data = RESET_FRAME;

                    frame_valid = 1'b1;

                end


                // Initial DAC span

                SEND_SPAN: begin

                    frame_data = {

                        4'h1,
                        DAC_ADDR,
                        12'd0,
                        DAC_SPAN

                    };

                    frame_valid = 1'b1;

                end


                // Initial DAC output code

                SEND_ZERO: begin

                    frame_data = ZERO_FRAME;

                    frame_valid = 1'b1;

                    frame_needs_ldac = 1'b0;

                end


                // Normal sine-wave generation

                RUN: begin

                    // range_ready requires !sample_frame_valid, so a
                    // range request cannot compete with a valid sample.
                    // Keep outgoing valid independent of range_ready.
                    frame_data = sample_frame_data;
                    frame_valid = sample_frame_valid;
                    frame_needs_ldac = 1'b0; // Command 4 updates at CS rising.

                end


                // Runtime span configuration

                RANGE_SEND_SPAN: begin

                    frame_data = {

                        4'h1,
                        DAC_ADDR,
                        12'd0,
                        pending_range

                    };

                    frame_valid = 1'b1;

                end


                // Apply new span and midscale code

                RANGE_SEND_ZERO: begin

                    frame_data = {

                        4'h4,
                        DAC_ADDR,
                        16'h8000

                    };

                    frame_valid = 1'b1;

                    frame_needs_ldac = 1'b0;

                end


                default: begin

                    frame_data = 24'd0;

                    frame_valid = 1'b0;

                    frame_needs_ldac = 1'b0;

                end

            endcase

        end

    end


    // =========================================
    // INITIALIZATION AND RANGE CONTROL FSM
    // =========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state <= WAIT_START;

            settle_count <= 16'd0;

            pending_range <= DAC_SPAN;

            active_range <= DAC_SPAN;

            initialized <= 1'b0;

            range_done <= 1'b0;

            range_error <= 1'b0;

        end else begin


            // Default one-clock pulses

            range_done <= 1'b0;

            range_error <= 1'b0;


            case (state)


                // =============================
                // POWER-UP INITIALIZATION
                // =============================

                WAIT_START: begin

                    if (startup_ready) begin

                        state <= SEND_RESET;

                    end

                end


                SEND_RESET: begin

                    if (frame_valid &&
                        frame_ready) begin

                        state <= WAIT_RESET;

                    end

                end


                WAIT_RESET: begin

                    if (transaction_done) begin

                        settle_count <=
                            RESET_WAIT_CYCLES;

                        state <= RESET_WAIT;

                    end

                end


                RESET_WAIT: begin

                    if (settle_count <= 16'd1) begin

                        settle_count <= 16'd0;

                        state <= SEND_SPAN;

                    end else begin

                        settle_count <=
                            settle_count - 1'b1;

                    end

                end


                SEND_SPAN: begin

                    if (frame_valid &&
                        frame_ready) begin

                        state <= WAIT_SPAN;

                    end

                end


                WAIT_SPAN: begin

                    if (transaction_done) begin

                        state <= SEND_ZERO;

                    end

                end


                SEND_ZERO: begin

                    if (frame_valid &&
                        frame_ready) begin

                        state <= WAIT_ZERO;

                    end

                end


                WAIT_ZERO: begin

                    if (transaction_done) begin

                        settle_count <=
                            SETTLE_CYCLES;


                        if (SETTLE_CYCLES == 0) begin

                            initialized <= 1'b1;

                            state <= RUN;

                        end else begin

                            state <= SETTLE;

                        end

                    end

                end


                SETTLE: begin

                    if (settle_count <= 16'd1) begin

                        settle_count <= 16'd0;

                        initialized <= 1'b1;

                        state <= RUN;

                    end else begin

                        settle_count <=
                            settle_count - 1'b1;

                    end

                end


                // =============================
                // NORMAL OPERATION
                // =============================

                RUN: begin

                    if (range_start &&
                        range_ready) begin


                        // Reject invalid DAC ranges

                        if (!valid_range(range_sel)) begin

                            range_error <= 1'b1;

                            range_done <= 1'b1;

                        end


                        // No change required

                        else if (
                            range_sel == active_range
                        ) begin

                            range_done <= 1'b1;

                        end


                        // Begin range configuration

                        else begin

                            pending_range <=
                                range_sel;

                            state <= RANGE_SEND_SPAN;

                        end

                    end

                end


                // =============================
                // RUNTIME DAC RANGE UPDATE
                // =============================

                RANGE_SEND_SPAN: begin

                    if (frame_valid &&
                        frame_ready) begin

                        state <= RANGE_WAIT_SPAN;

                    end

                end


                RANGE_WAIT_SPAN: begin

                    if (transaction_done) begin

                        state <= RANGE_SEND_ZERO;

                    end

                end


                RANGE_SEND_ZERO: begin

                    if (frame_valid &&
                        frame_ready) begin

                        state <= RANGE_WAIT_ZERO;

                    end

                end


                RANGE_WAIT_ZERO: begin

                    if (transaction_done) begin

                        settle_count <=
                            SETTLE_CYCLES;


                        if (SETTLE_CYCLES == 0) begin

                            active_range <=
                                pending_range;

                            range_done <= 1'b1;

                            state <= RUN;

                        end else begin

                            state <= RANGE_SETTLE;

                        end

                    end

                end


                RANGE_SETTLE: begin

                    if (settle_count <= 16'd1) begin

                        settle_count <= 16'd0;

                        active_range <=
                            pending_range;

                        range_done <= 1'b1;

                        state <= RUN;

                    end else begin

                        settle_count <=
                            settle_count - 1'b1;

                    end

                end


                // =============================
                // DEFAULT RECOVERY
                // =============================

                default: begin

                    state <= WAIT_START;

                    initialized <= 1'b0;

                    settle_count <= 16'd0;

                    active_range <= DAC_SPAN;

                    pending_range <= DAC_SPAN;

                end

            endcase

        end

    end

endmodule