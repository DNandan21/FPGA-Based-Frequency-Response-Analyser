`timescale 1ns / 1ps

module dac_manual_write_cdc (

    // =========================================
    // GENERATOR / AXI CLOCK DOMAIN
    // =========================================

    input wire gen_clk,
    input wire gen_rst_n,

    input wire gen_write_start,
    input wire [7:0] gen_write_addr,
    input wire [15:0] gen_write_data,

    output wire gen_write_ready,
    output reg gen_write_busy,
    output reg gen_write_done,
    output reg gen_write_error,


    // =========================================
    // SPI CLOCK DOMAIN
    // =========================================

    input wire spi_clk,
    input wire spi_rst_n,

    output reg spi_write_start,
    output reg [7:0] spi_write_addr,
    output reg [15:0] spi_write_data,

    input wire spi_write_ready,
    input wire spi_write_done,
    input wire spi_write_error

);

    // =========================================
    // REQUEST AND RESPONSE STORAGE
    // =========================================

    reg [7:0] addr_hold;

    reg [15:0] data_hold;

    reg error_hold;

    reg req_toggle;
    reg ack_toggle;


    // =========================================
    // CDC SYNCHRONIZERS
    // =========================================

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] req_sync;

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] ack_sync;

    reg req_seen;
    reg ack_seen;


    assign gen_write_ready =
        gen_rst_n && !gen_write_busy;


    // =========================================
    // REQUEST SYNCHRONIZER
    // 100 MHz --> 64 MHz
    // =========================================

    always @(posedge spi_clk or negedge spi_rst_n) begin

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
    // 64 MHz --> 100 MHz
    // =========================================

    always @(posedge gen_clk or negedge gen_rst_n) begin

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

    always @(posedge gen_clk or negedge gen_rst_n) begin

        if (!gen_rst_n) begin

            addr_hold <= 8'd0;
            data_hold <= 16'd0;

            req_toggle <= 1'b0;
            ack_seen   <= 1'b0;

            gen_write_busy  <= 1'b0;
            gen_write_done  <= 1'b0;
            gen_write_error <= 1'b0;

        end else begin

            // Default: completion is a one-clock pulse

            gen_write_done <= 1'b0;


            // ---------------------------------
            // Accept a new write request
            // ---------------------------------

            if (gen_write_start &&
                gen_write_ready) begin

                addr_hold <= gen_write_addr;
                data_hold <= gen_write_data;

                req_toggle <= ~req_toggle;

                gen_write_busy  <= 1'b1;
                gen_write_error <= 1'b0;

            end


            // ---------------------------------
            // Detect returned acknowledgement
            // ---------------------------------

            if (gen_write_busy &&
                (ack_sync[2] != ack_seen)) begin

                ack_seen <= ack_sync[2];

                gen_write_error <= error_hold;

                gen_write_done <= 1'b1;
                gen_write_busy <= 1'b0;

            end

        end

    end


    // =========================================
    // SPI-DOMAIN FSM STATES
    // =========================================

    localparam [1:0] IDLE      = 2'd0,
                     ISSUE     = 2'd1,
                     WAIT_DONE = 2'd2;

    reg [1:0] state;


    // =========================================
    // SPI-DOMAIN REQUEST CONTROLLER
    // =========================================

    always @(posedge spi_clk or negedge spi_rst_n) begin

        if (!spi_rst_n) begin

            state <= IDLE;

            req_seen   <= 1'b0;
            ack_toggle <= 1'b0;

            spi_write_start <= 1'b0;
            spi_write_addr  <= 8'd0;
            spi_write_data  <= 16'd0;

            error_hold <= 1'b0;

        end else begin

            case (state)

                // ---------------------------------
                // Detect new write request
                // ---------------------------------

                IDLE: begin

                    spi_write_start <= 1'b0;

                    if (req_sync[2] != req_seen) begin

                        req_seen <= req_sync[2];

                        spi_write_addr <= addr_hold;
                        spi_write_data <= data_hold;

                        state <= ISSUE;

                    end

                end


                // ---------------------------------
                // Issue request to write controller
                // ---------------------------------

                ISSUE: begin

                    spi_write_start <= 1'b1;

                    if (spi_write_start &&
                        spi_write_ready) begin

                        spi_write_start <= 1'b0;

                        state <= WAIT_DONE;

                    end

                end


                // ---------------------------------
                // Wait for transaction completion
                // ---------------------------------

                WAIT_DONE: begin

                    spi_write_start <= 1'b0;

                    if (spi_write_done) begin

                        error_hold <= spi_write_error;

                        ack_toggle <= req_seen;

                        state <= IDLE;

                    end

                end


                default: begin

                    spi_write_start <= 1'b0;

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule