`timescale 1ns / 1ps

module dac_read_cdc (

    // Generator / AXI clock domain
    input  wire        gen_clk,
    input  wire        gen_rst_n,

    input  wire        gen_read_start,
    input  wire [7:0]  gen_read_cmd,

    output wire        gen_read_ready,
    output reg         gen_read_busy,
    output reg         gen_read_done,
    output reg         gen_read_error,
    output reg  [15:0] gen_read_data,

    // SPI clock domain
    input  wire        spi_clk,
    input  wire        spi_rst_n,

    output reg         spi_read_start,
    output reg  [7:0]  spi_read_cmd,

    input  wire        spi_read_ready,
    input  wire        spi_read_done,
    input  wire        spi_read_error,
    input  wire [15:0] spi_read_data
);

    // -----------------------------------------
    // Request and response storage
    // -----------------------------------------

    reg [7:0]  cmd_hold;
    reg [15:0] data_hold;
    reg        error_hold;

    reg req_toggle;
    reg ack_toggle;

    // -----------------------------------------
    // CDC synchronizers
    // -----------------------------------------

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] req_sync;

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] ack_sync;

    reg req_seen;
    reg ack_seen;

    assign gen_read_ready =
           gen_rst_n && !gen_read_busy;

    // -----------------------------------------
    // Request synchronizer
    // 100 MHz --> 64 MHz
    // -----------------------------------------

    always @(posedge spi_clk or negedge spi_rst_n)
    begin

        if (!spi_rst_n)
            req_sync <= 3'b000;

        else
            req_sync <= {
                req_sync[1:0],
                req_toggle
            };

    end

    // -----------------------------------------
    // Acknowledgement synchronizer
    // 64 MHz --> 100 MHz
    // -----------------------------------------

    always @(posedge gen_clk or negedge gen_rst_n)
    begin

        if (!gen_rst_n)
            ack_sync <= 3'b000;

        else
            ack_sync <= {
                ack_sync[1:0],
                ack_toggle
            };

    end

    // -----------------------------------------
    // Generator-domain request and response
    // -----------------------------------------

    always @(posedge gen_clk or negedge gen_rst_n)
    begin

        if (!gen_rst_n) begin

            cmd_hold       <= 8'd0;
            req_toggle     <= 1'b0;
            ack_seen       <= 1'b0;

            gen_read_busy  <= 1'b0;
            gen_read_done  <= 1'b0;
            gen_read_error <= 1'b0;
            gen_read_data  <= 16'd0;

        end else begin

            gen_read_done <= 1'b0;

            // Accept a new read request
            if (gen_read_start && gen_read_ready)
            begin

                cmd_hold <= gen_read_cmd;

                req_toggle <= ~req_toggle;

                gen_read_busy  <= 1'b1;
                gen_read_error <= 1'b0;

            end

            // Detect returned acknowledgement
            if (gen_read_busy &&
                (ack_sync[2] != ack_seen))
            begin

                ack_seen <= ack_sync[2];

                gen_read_data  <= data_hold;
                gen_read_error <= error_hold;

                gen_read_done <= 1'b1;
                gen_read_busy <= 1'b0;

            end

        end

    end

    // -----------------------------------------
    // SPI-domain FSM
    // -----------------------------------------

    localparam [1:0] IDLE      = 2'd0,
                     ISSUE     = 2'd1,
                     WAIT_DONE = 2'd2;

    reg [1:0] state;

    always @(posedge spi_clk or negedge spi_rst_n)
    begin

        if (!spi_rst_n) begin

            state          <= IDLE;

            req_seen       <= 1'b0;
            ack_toggle     <= 1'b0;

            spi_read_start <= 1'b0;
            spi_read_cmd   <= 8'd0;

            data_hold      <= 16'd0;
            error_hold     <= 1'b0;

        end else begin

            case (state)

                IDLE: begin

                    spi_read_start <= 1'b0;

                    // Detect new request
                    if (req_sync[2] != req_seen)
                    begin

                        req_seen <= req_sync[2];

                        spi_read_cmd <= cmd_hold;

                        state <= ISSUE;

                    end

                end

                ISSUE: begin

                    // Hold request until accepted
                    spi_read_start <= 1'b1;

                    if (spi_read_start &&
                        spi_read_ready)
                    begin

                        spi_read_start <= 1'b0;

                        state <= WAIT_DONE;

                    end

                end

                WAIT_DONE: begin

                    spi_read_start <= 1'b0;

                    if (spi_read_done) begin

                        // Store returned result
                        data_hold  <= spi_read_data;
                        error_hold <= spi_read_error;

                        // Notify generator domain
                        ack_toggle <= req_seen;

                        state <= IDLE;

                    end

                end

                default: begin

                    spi_read_start <= 1'b0;
                    state <= IDLE;

                end

            endcase

        end

    end

endmodule