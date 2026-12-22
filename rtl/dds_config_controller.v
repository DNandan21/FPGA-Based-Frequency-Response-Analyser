
`timescale 1ns / 1ps

module dds_config_controller #(

    parameter integer WAIT_CYCLES = 16

)(

    input wire clk,
    input wire rst_n,

    input wire [47:0] phase_increment,
    input wire pinc_valid,

    output reg [47:0] config_tdata,
    output reg config_tvalid,

    output reg config_done,
    output reg config_busy

);

    // FSM states
    localparam IDLE        = 2'd0;
    localparam SEND_CONFIG = 2'd1;
    localparam WAIT_DDS    = 2'd2;
    localparam DONE        = 2'd3;

    reg [1:0] state;

    reg [31:0] wait_count;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state         <= IDLE;
            wait_count    <= 0;

            config_tdata  <= 48'd0;
            config_tvalid <= 1'b0;
            config_done   <= 1'b0;
            config_busy   <= 1'b0;

        end else begin

            // Default pulse values
            config_tvalid <= 1'b0;
            config_done   <= 1'b0;

            case (state)

                // STATE 0: Wait for calculated PINC
                IDLE: begin

                    config_busy <= 1'b0;
                    wait_count  <= 0;

                    if (pinc_valid) begin

                        config_tdata <= phase_increment;
                        config_busy  <= 1'b1;

                        state <= SEND_CONFIG;

                    end

                end

                // STATE 1: Send configuration to DDS
                SEND_CONFIG: begin

                    config_tvalid <= 1'b1;
                    wait_count    <= 0;

                    state <= WAIT_DDS;

                end

                // STATE 2: Wait for DDS update
                WAIT_DDS: begin

                    if (wait_count == WAIT_CYCLES - 1) begin

                        wait_count <= 0;
                        state      <= DONE;

                    end else begin

                        wait_count <= wait_count + 1'b1;

                    end

                end

                // STATE 3: Configuration completed
                DONE: begin

                    config_done <= 1'b1;
                    config_busy <= 1'b0;

                    state <= IDLE;

                end

                default: begin

                    state       <= IDLE;
                    config_busy <= 1'b0;
                    wait_count  <= 0;

                end

            endcase

        end

    end

endmodule
