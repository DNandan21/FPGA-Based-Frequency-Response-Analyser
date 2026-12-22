`timescale 1ns / 1ps

module spi_frequency_controller #(

    parameter [15:0] SWITCH_WAIT_CYCLES = 16'd100

)(

    // Generator clock domain: 100 MHz
    input wire clk,
    input wire rst_n,

    // Frequency configuration request
    input wire freq_start,
    input wire [2:0] freq_sel,

    // Complete subsystem idle indication
    input wire switch_admit,

    // Frequency configuration status
    output wire freq_ready,
    output wire freq_busy,
    output reg freq_done,
    output reg freq_error,

    // Active frequency selection
    output reg [2:0] active_freq_sel

);

    // =========================================
    // FSM STATES
    // =========================================

    localparam [1:0]

        IDLE        = 2'd0,
        SWITCH_WAIT = 2'd1,
        COMPLETE    = 2'd2;

    reg [1:0] state;

    reg [15:0] wait_count;


    // =========================================
    // STATUS SIGNALS
    // =========================================

    assign freq_ready =

        rst_n &&
        (state == IDLE) &&
        switch_admit;


    assign freq_busy =
        (state != IDLE);


    // =========================================
    // FREQUENCY SWITCHING FSM
    // =========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state <= IDLE;

            wait_count <= 16'd0;

            // Default SPI frequency: 32 MHz
            active_freq_sel <= 3'd0;

            freq_done <= 1'b0;
            freq_error <= 1'b0;

        end else begin

            // Default single-clock pulses
            freq_done <= 1'b0;
            freq_error <= 1'b0;


            case (state)


                // =============================
                // WAIT FOR FREQUENCY REQUEST
                // =============================

                IDLE: begin

                    wait_count <= 16'd0;

                    if (freq_start &&
                        freq_ready) begin


                        // Reject unsupported selections

                        if (freq_sel > 3'd4) begin

                            freq_error <= 1'b1;

                            freq_done <= 1'b1;

                        end


                        // Requested frequency is
                        // already active

                        else if (
                            freq_sel == active_freq_sel
                        ) begin

                            freq_done <= 1'b1;

                        end


                        // Begin frequency switching

                        else begin

                            active_freq_sel <= freq_sel;

                            wait_count <=
                                SWITCH_WAIT_CYCLES;

                            state <= SWITCH_WAIT;

                        end

                    end

                end


                // =============================
                // CLOCK SWITCHING GUARD PERIOD
                // =============================

                SWITCH_WAIT: begin

                    if (wait_count <= 16'd1) begin

                        wait_count <= 16'd0;

                        state <= COMPLETE;

                    end else begin

                        wait_count <=
                            wait_count - 16'd1;

                    end

                end


                // =============================
                // SWITCHING COMPLETED
                // =============================

                COMPLETE: begin

                    freq_done <= 1'b1;

                    state <= IDLE;

                end


                // =============================
                // DEFAULT RECOVERY
                // =============================

                default: begin

                    state <= IDLE;

                    wait_count <= 16'd0;

                    // Preserve the active selection.

                end

            endcase

        end

    end

endmodule