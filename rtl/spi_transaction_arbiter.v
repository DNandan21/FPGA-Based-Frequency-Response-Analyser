`timescale 1ns / 1ps

module spi_transaction_arbiter (

    input  wire        clk,
    input  wire        rst_n,

    // Write controller interface
    input  wire [23:0] write_frame_data,
    input  wire        write_frame_valid,
    output reg         write_frame_ready,
    output reg         write_spi_done,

    // Read controller interface
    input  wire [23:0] read_frame_data,
    input  wire        read_frame_valid,
    input  wire        read_busy,
    output reg         read_frame_ready,
    output reg         read_spi_done,

    // SPI master interface
    output reg  [23:0] spi_frame_data,
    output reg         spi_frame_valid,
    input  wire        spi_frame_ready,
    output reg         spi_read_mode,
    input  wire        spi_done
);

    localparam [1:0] IDLE  = 2'd0,
                     WRITE = 2'd1,
                     READ  = 2'd2;

    reg [1:0] state;

    // Frame selection and completion routing
    always @(*) begin

        write_frame_ready = 1'b0;
        read_frame_ready  = 1'b0;

        write_spi_done = 1'b0;
        read_spi_done  = 1'b0;

        spi_frame_data  = 24'd0;
        spi_frame_valid = 1'b0;
        spi_read_mode   = 1'b0;

        case (state)

            IDLE: begin

                // Reserve SPI for the entire
                // readback operation
                if (read_busy) begin

                    spi_frame_data  = read_frame_data;
                    spi_frame_valid = read_frame_valid;
                    read_frame_ready = spi_frame_ready;

                    spi_read_mode = 1'b1;

                end else begin

                    spi_frame_data  = write_frame_data;
                    spi_frame_valid = write_frame_valid;
                    write_frame_ready = spi_frame_ready;

                    spi_read_mode = 1'b0;

                end

            end

            WRITE: begin

                // Completion belongs only to
                // the write controller
                write_spi_done = spi_done;

            end

            READ: begin

                // Completion belongs only to
                // the read controller
                read_spi_done = spi_done;

                spi_read_mode = 1'b1;

            end

            default: begin

                spi_frame_valid = 1'b0;

            end

        endcase

    end

    // Track ownership of the active SPI frame
    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state <= IDLE;

        end else begin

            case (state)

                IDLE: begin

                    if (spi_frame_valid &&
                        spi_frame_ready) begin

                        if (read_busy)
                            state <= READ;
                        else
                            state <= WRITE;

                    end

                end

                WRITE: begin

                    if (spi_done)
                        state <= IDLE;

                end

                READ: begin

                    if (spi_done)
                        state <= IDLE;

                end

                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule