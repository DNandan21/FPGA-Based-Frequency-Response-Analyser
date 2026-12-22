`timescale 1ns/1ps

module adc_spi_master #(
    parameter HALF_DIV = 2
)(
    input wire clk, rst_n, start,
    input wire spi_clk,
    input wire [2:0] spi_sel,
    input wire [63:0] tx,
    input wire [6:0] bits,
    input wire miso,

    output reg cs_n, sck, mosi,
    output reg busy, done,
    output reg [63:0] rx
);

    // =========================================
    // ADC SPI RESET SYNCHRONIZER
    // =========================================

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] spi_reset_sync;

    always @(posedge spi_clk or negedge rst_n) begin
        if (!rst_n)
            spi_reset_sync <= 3'b000;
        else
            spi_reset_sync <= {
                spi_reset_sync[1:0], 1'b1
            };
    end

    wire spi_rst_n = spi_reset_sync[2];

    // =========================================
    // CDC REGISTERS
    // =========================================

    reg req, ack;

    reg [63:0] tx_hold, rx_hold;
    reg [6:0] bits_hold;

    (* ASYNC_REG = "TRUE" *)
    reg ack1, ack2, req1, req2;

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] sel1, sel2;

    // =========================================
    // 100 MHz CLOCK DOMAIN
    // =========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            req       <= 0;
            ack1      <= 0;
            ack2      <= 0;
            tx_hold   <= 0;
            bits_hold <= 0;
            busy      <= 0;
            done      <= 0;
            rx        <= 0;

        end else begin

            ack1 <= ack;
            ack2 <= ack1;
            done <= 0;

            if (!busy && start &&
                bits > 0 && bits <= 64) begin

                tx_hold   <= tx;
                bits_hold <= bits;
                req       <= ~req;
                busy      <= 1;

            end else if (busy && ack2 == req) begin

                rx   <= rx_hold;
                busy <= 0;
                done <= 1;

            end
        end
    end

    // =========================================
    // SPI FSM
    // =========================================

    localparam IDLE  = 0,
               SETUP = 1,
               RISE  = 2,
               FALL  = 3,
               HOLD  = 4;

    reg [2:0] state;
    reg [63:0] sh;
    reg [6:0] left;
    reg [3:0] div, half;

    // =========================================
    // ADC SPI CLOCK DOMAIN
    // Uses synchronized reset release
    // =========================================

    always @(posedge spi_clk or negedge spi_rst_n) begin

        if (!spi_rst_n) begin

            req1    <= 0;
            req2    <= 0;
            sel1    <= 0;
            sel2    <= 0;
            ack     <= 0;
            state   <= IDLE;
            cs_n    <= 1;
            sck     <= 0;
            mosi    <= 0;
            sh      <= 0;
            left    <= 0;
            div     <= 0;
            half    <= 1;
            rx_hold <= 0;

        end else begin

            req1 <= req;
            req2 <= req1;

            sel1 <= spi_sel;
            sel2 <= sel1;

            case (state)

                IDLE: begin

                    if (req2 != ack) begin

                        case (sel2)
                            0,1: half <= 1;
                            2,3: half <= 2;
                            4:   half <= 4;
                            default: half <= 4;
                        endcase

                        sh      <= tx_hold;
                        left    <= bits_hold;
                        rx_hold <= 0;
                        cs_n    <= 0;
                        sck     <= 0;
                        div     <= 0;
                        state   <= SETUP;

                    end
                end

                SETUP: begin

                    sck   <= 1;
                    mosi  <= sh[63];
                    div   <= 0;
                    state <= FALL;

                end

                RISE: begin

                    if (div == half-1) begin

                        sck   <= 1;
                        mosi  <= sh[63];
                        div   <= 0;
                        state <= FALL;

                    end else begin

                        div <= div + 1'b1;

                    end
                end

                FALL: begin

                    if (div == half-1) begin

                        sck     <= 0;
                        rx_hold <= {rx_hold[62:0], miso};
                        sh      <= {sh[62:0], 1'b0};
                        left    <= left - 1'b1;
                        div     <= 0;

                        state <= (left == 1) ?
                                 HOLD : RISE;

                    end else begin

                        div <= div + 1'b1;

                    end
                end

                HOLD: begin

                    cs_n  <= 1;
                    mosi  <= 0;
                    ack   <= req2;
                    state <= IDLE;

                end

                default: begin

                    cs_n  <= 1;
                    sck   <= 0;
                    state <= IDLE;

                end

            endcase
        end
    end

endmodule