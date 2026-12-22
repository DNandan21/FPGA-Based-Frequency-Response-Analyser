`timescale 1ns / 1ps

module dac_config_cdc (

    // =========================================
    // GENERATOR / AXI CLOCK DOMAIN
    // =========================================

    input wire gen_clk,
    input wire gen_rst_n,

    input wire gen_config_start,
    input wire [3:0] gen_range_sel,

    output wire gen_config_ready,
    output reg gen_config_busy,
    output reg gen_config_done,
    output reg gen_config_error,

    output reg [3:0] gen_active_range,


    // =========================================
    // SPI CLOCK DOMAIN
    // =========================================

    input wire spi_clk,
    input wire spi_rst_n,

    output reg spi_config_start,
    output reg [3:0] spi_range_sel,

    input wire spi_config_ready,
    input wire spi_config_done,
    input wire spi_config_error,

    input wire [3:0] spi_active_range

);

    parameter [3:0] DEFAULT_RANGE = 4'h3;


    // =========================================
    // REQUEST AND RESPONSE STORAGE
    // =========================================

    reg [3:0] range_hold;

    reg [3:0] active_range_hold;

    reg error_hold;

    reg req_toggle;
    reg ack_toggle;

    reg req_seen;
    reg ack_seen;


    // =========================================
    // CDC SYNCHRONIZERS
    // =========================================

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] req_sync;

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] ack_sync;


    assign gen_config_ready =

        gen_rst_n &&
        !gen_config_busy;


    // =========================================
    // REQUEST SYNCHRONIZER
    // GENERATOR DOMAIN --> SPI DOMAIN
    // =========================================

    always @(posedge spi_clk or negedge spi_rst_n)
    begin

        if (!spi_rst_n) begin

            req_sync <= 3'b000;

        end else begin

            req_sync <= {

                req_sync[1:0],
                req_toggle

            };

        end

    end


    // =========================================
    // ACKNOWLEDGEMENT SYNCHRONIZER
    // SPI DOMAIN --> GENERATOR DOMAIN
    // =========================================

    always @(posedge gen_clk or negedge gen_rst_n)
    begin

        if (!gen_rst_n) begin

            ack_sync <= 3'b000;

        end else begin

            ack_sync <= {

                ack_sync[1:0],
                ack_toggle

            };

        end

    end


    // =========================================
    // GENERATOR-DOMAIN REQUEST AND RESPONSE
    // =========================================

    always @(posedge gen_clk or negedge gen_rst_n)
    begin

        if (!gen_rst_n) begin

            range_hold <= DEFAULT_RANGE;

            req_toggle <= 1'b0;
            ack_seen <= 1'b0;

            gen_config_busy <= 1'b0;
            gen_config_done <= 1'b0;
            gen_config_error <= 1'b0;

            gen_active_range <= DEFAULT_RANGE;

        end else begin

            // Default one-clock completion pulse

            gen_config_done <= 1'b0;


            // ---------------------------------
            // Accept a new configuration request
            // ---------------------------------

            if (gen_config_start &&
                gen_config_ready) begin

                range_hold <= gen_range_sel;

                req_toggle <= ~req_toggle;

                gen_config_busy <= 1'b1;

                gen_config_error <= 1'b0;

            end


            // ---------------------------------
            // Detect returned acknowledgement
            // ---------------------------------

            if (gen_config_busy &&
                (ack_sync[2] != ack_seen)) begin

                ack_seen <= ack_sync[2];

                gen_config_error <= error_hold;


                // Update active range only after
                // successful DAC configuration.

                if (!error_hold) begin

                    gen_active_range <=
                        active_range_hold;

                end


                gen_config_done <= 1'b1;

                gen_config_busy <= 1'b0;

            end

        end

    end


    // =========================================
    // SPI-DOMAIN FSM STATES
    // =========================================

    localparam [1:0]

        IDLE      = 2'd0,
        ISSUE     = 2'd1,
        WAIT_DONE = 2'd2;


    reg [1:0] state;


    // =========================================
    // SPI-DOMAIN CONFIGURATION CONTROLLER
    // =========================================

    always @(posedge spi_clk or negedge spi_rst_n)
    begin

        if (!spi_rst_n) begin

            state <= IDLE;

            req_seen <= 1'b0;

            ack_toggle <= 1'b0;

            spi_config_start <= 1'b0;

            spi_range_sel <= DEFAULT_RANGE;

            active_range_hold <= DEFAULT_RANGE;

            error_hold <= 1'b0;

        end else begin

            case (state)


                // =============================
                // DETECT NEW CONFIG REQUEST
                // =============================

                IDLE: begin

                    spi_config_start <= 1'b0;


                    if (req_sync[2] != req_seen)
                    begin

                        req_seen <= req_sync[2];

                        spi_range_sel <= range_hold;

                        state <= ISSUE;

                    end

                end


                // =============================
                // ISSUE CONFIGURATION REQUEST
                // =============================

                ISSUE: begin

                    spi_config_start <= 1'b1;


                    if (spi_config_start &&
                        spi_config_ready) begin

                        spi_config_start <= 1'b0;

                        state <= WAIT_DONE;

                    end

                end


                // =============================
                // WAIT FOR DAC CONFIG COMPLETION
                // =============================

                WAIT_DONE: begin

                    spi_config_start <= 1'b0;


                    if (spi_config_done) begin

                        active_range_hold <=
                            spi_active_range;

                        error_hold <=
                            spi_config_error;


                        // Notify generator domain

                        ack_toggle <= req_seen;

                        state <= IDLE;

                    end

                end


                // =============================
                // DEFAULT RECOVERY
                // =============================

                default: begin

                    spi_config_start <= 1'b0;

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule