`timescale 1ns / 1ps

module dac_manual_write_controller (

    input wire clk,
    input wire rst_n,

    // Manual write request interface
    input wire write_start,
    input wire [7:0] write_addr,
    input wire [15:0] write_data,

    // Manual write status
    output wire write_ready,
    output wire write_busy,
    output reg write_done,
    output reg write_error,

    // DAC load controller interface
    output reg [23:0] frame_data,
    output reg frame_valid,
    output reg frame_needs_ldac,

    input wire frame_ready,
    input wire transaction_done

);

    // =========================================
    // FSM STATES
    // =========================================

    localparam [1:0] IDLE      = 2'd0,
                     SEND      = 2'd1,
                     WAIT_DONE = 2'd2,
                     COMPLETE  = 2'd3;

    reg [1:0] state;


    // =========================================
    // REQUEST STORAGE
    // =========================================

    reg [7:0] addr_reg;

    reg [15:0] data_reg;


    // =========================================
    // WRITE ADDRESS VALIDATION
    // =========================================

    function valid_write_addr;

        input [7:0] addr;

        begin

            case (addr[7:4])

                // Channel-specific write commands

                4'h0,
                4'h1,
                4'h2,
                4'h3,
                4'h4: begin

                    valid_write_addr = !addr[0];

                end

                default: begin

                    valid_write_addr = 1'b0;

                end

            endcase

        end

    endfunction


    // =========================================
    // STATUS SIGNALS
    // =========================================

    assign write_ready =
        rst_n && (state == IDLE);

    assign write_busy =
        (state != IDLE);


    // =========================================
    // DAC FRAME GENERATION
    // =========================================

    always @(*) begin

        frame_data       = 24'd0;
        frame_valid      = 1'b0;
        frame_needs_ldac = 1'b0;

        case (state)

            SEND: begin

                frame_data = {
                    addr_reg,
                    data_reg
                };

                frame_valid = 1'b1;


                // Write DAC input register:
                // Generate LDAC to update the output.

                if (addr_reg[7:4] == 4'h0) begin

                    frame_needs_ldac = 1'b1;

                end

            end

            default: begin

                frame_data       = 24'd0;
                frame_valid      = 1'b0;
                frame_needs_ldac = 1'b0;

            end

        endcase

    end


    // =========================================
    // MANUAL WRITE FSM
    // =========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state <= IDLE;

            addr_reg <= 8'd0;
            data_reg <= 16'd0;

            write_done  <= 1'b0;
            write_error <= 1'b0;

        end else begin

            // Default: single-clock status pulses

            write_done  <= 1'b0;
            write_error <= 1'b0;


            case (state)

                // ---------------------------------
                // Wait for manual write request
                // ---------------------------------

                IDLE: begin

                    if (write_start && write_ready) begin

                        if (valid_write_addr(write_addr)) begin

                            addr_reg <= write_addr;
                            data_reg <= write_data;

                            state <= SEND;

                        end else begin

                            write_error <= 1'b1;
                            write_done  <= 1'b1;

                        end

                    end

                end


                // ---------------------------------
                // Send frame to DAC load controller
                // ---------------------------------

                SEND: begin

                    if (frame_valid && frame_ready) begin

                        state <= WAIT_DONE;

                    end

                end


                // ---------------------------------
                // Wait for SPI and LDAC completion
                // ---------------------------------

                WAIT_DONE: begin

                    if (transaction_done) begin

                        state <= COMPLETE;

                    end

                end


                // ---------------------------------
                // Report successful completion
                // ---------------------------------

                COMPLETE: begin

                    write_done <= 1'b1;

                    state <= IDLE;

                end


                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule