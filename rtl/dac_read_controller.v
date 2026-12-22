`timescale 1ns / 1ps

module dac_read_controller (

    input  wire        clk,
    input  wire        rst_n,

    // Read request interface
    input  wire        read_start,
    input  wire [7:0]  read_cmd,

    output wire        read_ready,
    output wire        read_busy,
    output reg         read_done,
    output reg         read_error,
    output reg  [15:0] read_data,

    // SPI master interface
    output reg  [23:0] frame_data,
    output reg         frame_valid,
    input  wire        frame_ready,

    output wire        read_mode,

    input  wire        spi_done,
    input  wire [23:0] rx_data
);

    // FSM states
    localparam [2:0] IDLE     = 3'd0,
                     SEND_CMD = 3'd1,
                     WAIT_CMD = 3'd2,
                     SEND_NOP = 3'd3,
                     WAIT_NOP = 3'd4,
                     COMPLETE = 3'd5;

    localparam [23:0] NOP_FRAME = 24'hFF0000;

    reg [2:0] state;
    reg [7:0] cmd_reg;

    // =========================================
    // VALIDATE LTC2686 READ COMMANDS
    // =========================================

    function valid_read_cmd;

        input [7:0] cmd;

        begin

            case (cmd[7:4])

                4'h8,
                4'h9,
                4'hA,
                4'hB: begin

                    // Valid DAC channel addresses:
                    // 0, 2, 4, 6, 8, A, C, E
                    //
                    // Address bit A0 must be zero.

                    valid_read_cmd = !cmd[0];

                end

                4'hF: begin

                    // Global read registers:
                    // F0 through F7

                    valid_read_cmd = !cmd[3];

                end

                default: begin

                    valid_read_cmd = 1'b0;

                end

            endcase

        end

    endfunction

    // =========================================
    // STATUS SIGNALS
    // =========================================

    assign read_ready = rst_n &&
                        (state == IDLE);

    assign read_busy = (state != IDLE);

    // Both read and write use 32 MHz SCK.
    // read_mode enables MISO reception.

    assign read_mode = read_busy;

    // =========================================
    // SPI FRAME GENERATION
    // =========================================

    always @(*) begin

        frame_data  = 24'd0;
        frame_valid = 1'b0;

        case (state)

            SEND_CMD: begin

                frame_data  = {cmd_reg, 16'h0000};
                frame_valid = 1'b1;

            end

            SEND_NOP: begin

                frame_data  = NOP_FRAME;
                frame_valid = 1'b1;

            end

            default: begin

                frame_data  = 24'd0;
                frame_valid = 1'b0;

            end

        endcase

    end

    // =========================================
    // READ OPERATION FSM
    // =========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state      <= IDLE;
            cmd_reg    <= 8'd0;

            read_data  <= 16'd0;
            read_done  <= 1'b0;
            read_error <= 1'b0;

        end else begin

            // Default one-clock pulses

            read_done  <= 1'b0;
            read_error <= 1'b0;

            case (state)

                IDLE: begin

                    if (read_start && read_ready) begin

                        if (valid_read_cmd(read_cmd)) begin

                            cmd_reg <= read_cmd;
                            state   <= SEND_CMD;

                        end else begin

                            // Invalid register address.
                            // No SPI transaction is issued.

                            read_error <= 1'b1;
                            read_done  <= 1'b1;

                        end

                    end

                end

                SEND_CMD: begin

                    if (frame_valid && frame_ready) begin

                        state <= WAIT_CMD;

                    end

                end

                WAIT_CMD: begin

                    if (spi_done) begin

                        state <= SEND_NOP;

                    end

                end

                SEND_NOP: begin

                    if (frame_valid && frame_ready) begin

                        state <= WAIT_NOP;

                    end

                end

                WAIT_NOP: begin

                    if (spi_done) begin

                        // LTC2686 24-bit readback:
                        // Upper eight bits are ignored.
                        // Lower sixteen bits contain data.

                        read_data <= rx_data[15:0];

                        state <= COMPLETE;

                    end

                end

                COMPLETE: begin

                    read_done <= 1'b1;

                    state <= IDLE;

                end

                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule