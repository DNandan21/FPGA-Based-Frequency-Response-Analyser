`timescale 1ns / 1ps

module spi_master_controller (

    input wire clk,
    input wire rst_n,

    // SPI frequency selection
    input wire [2:0] spi_freq_sel,

    // Frame input interface
    input wire [23:0] frame_data,
    input wire frame_valid,
    output wire frame_ready,

    // Readback interface
    input wire read_mode,
    input wire spi_miso,

    output reg [23:0] rx_data,

    // Physical SPI signals
    output reg spi_sck,
    output reg spi_mosi,
    output reg spi_cs_n,

    // Status signals
    output wire busy,
    output reg spi_done

);

    // =========================================
    // FSM STATES
    // =========================================

    localparam [2:0] IDLE       = 3'd0,
                     SCK_RISE   = 3'd1,
                     SCK_FALL   = 3'd2,
                     CS_RELEASE = 3'd3,
                     CS_GAP     = 3'd4;

    reg [2:0] state;


    // =========================================
    // INTERNAL REGISTERS
    // =========================================

    reg [4:0] bit_count;

    reg [22:0] shift_reg;

    reg [23:0] rx_shift_reg;

    reg read_mode_reg;


    // =========================================
    // PROGRAMMABLE SPI CLOCK DIVIDER
    // =========================================

    reg [2:0] half_period_div;

    reg [2:0] active_div;

    reg [2:0] clock_count;


    always @(*) begin

        case (spi_freq_sel)

            // 64 MHz / (2 * 1) = 32 MHz
            3'd0: half_period_div = 3'd1;

            // 48 MHz / (2 * 1) = 24 MHz
            3'd1: half_period_div = 3'd1;

            // 64 MHz / (2 * 2) = 16 MHz
            3'd2: half_period_div = 3'd2;

            // 40 MHz / (2 * 2) = 10 MHz
            3'd3: half_period_div = 3'd2;

            // 64 MHz / (2 * 4) = 8 MHz
            3'd4: half_period_div = 3'd4;

            // Default divider
            default: half_period_div = 3'd1;

        endcase

    end


    // =========================================
    // CLOCK INTERVAL COMPLETION
    // =========================================

    wire half_period_done;

    assign half_period_done =
        (clock_count == active_div - 3'd1);


    // =========================================
    // STATUS SIGNALS
    // =========================================

    assign frame_ready =

        rst_n &&
        (state == IDLE) &&
        (spi_freq_sel <= 3'd4);


    assign busy =
        (state != IDLE);


    // =========================================
    // SPI MASTER FSM
    // =========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state <= IDLE;

            bit_count <= 5'd0;

            shift_reg <= 23'd0;

            rx_shift_reg <= 24'd0;

            rx_data <= 24'd0;

            read_mode_reg <= 1'b0;

            active_div <= 3'd1;

            clock_count <= 3'd0;

            spi_sck <= 1'b0;

            spi_mosi <= 1'b0;

            spi_cs_n <= 1'b1;

            spi_done <= 1'b0;

        end else begin

            // Default completion pulse
            spi_done <= 1'b0;


            case (state)


                // =============================
                // IDLE
                // =============================

                IDLE: begin

                    spi_sck <= 1'b0;

                    spi_cs_n <= 1'b1;

                    clock_count <= 3'd0;


                    if (frame_valid &&
                        frame_ready) begin

                        shift_reg <=
                            frame_data[22:0];

                        spi_mosi <= frame_data[23];

                        spi_cs_n <= 1'b0;

                        bit_count <= 5'd0;

                        rx_shift_reg <= 24'd0;

                        read_mode_reg <= read_mode;


                        // Lock divider for the
                        // entire SPI transaction.

                        active_div <= half_period_div;

                        state <= SCK_RISE;

                    end

                end


                // =============================
                // GENERATE SCK RISING EDGE
                // =============================

                SCK_RISE: begin

                    if (half_period_done) begin

                        clock_count <= 3'd0;

                        spi_sck <= 1'b1;

                        state <= SCK_FALL;

                    end else begin

                        clock_count <=
                            clock_count + 3'd1;

                    end

                end


                // =============================
                // GENERATE SCK FALLING EDGE
                // =============================

                SCK_FALL: begin

                    if (half_period_done) begin

                        clock_count <= 3'd0;


                        // Capture SDO before the
                        // next falling edge reaches
                        // the physical DAC.

                        if (read_mode_reg) begin

                            rx_shift_reg <= {

                                rx_shift_reg[22:0],
                                spi_miso

                            };

                        end


                        spi_sck <= 1'b0;


                        if (bit_count == 5'd23) begin

                            state <= CS_RELEASE;

                        end else begin

                            bit_count <=
                                bit_count + 5'd1;

                            spi_mosi <= shift_reg[22];

                            shift_reg <= {

                                shift_reg[21:0],
                                1'b0

                            };

                            state <= SCK_RISE;

                        end

                    end else begin

                        clock_count <=
                            clock_count + 3'd1;

                    end

                end


                // =============================
                // RELEASE CHIP SELECT
                // =============================

                CS_RELEASE: begin

                    if (half_period_done) begin

                        clock_count <= 3'd0;

                        spi_cs_n <= 1'b1;


                        if (read_mode_reg) begin

                            rx_data <= rx_shift_reg;

                        end


                        spi_done <= 1'b1;

                        state <= CS_GAP;

                    end else begin

                        clock_count <=
                            clock_count + 3'd1;

                    end

                end


                // =============================
                // CHIP SELECT HIGH GUARD
                // =============================

                CS_GAP: begin

                    if (half_period_done) begin

                        clock_count <= 3'd0;

                        state <= IDLE;

                    end else begin

                        clock_count <=
                            clock_count + 3'd1;

                    end

                end


                // =============================
                // DEFAULT RECOVERY
                // =============================

                default: begin

                    state <= IDLE;

                    bit_count <= 5'd0;

                    shift_reg <= 23'd0;

                    rx_shift_reg <= 24'd0;

                    read_mode_reg <= 1'b0;

                    active_div <= 3'd1;

                    clock_count <= 3'd0;

                    spi_sck <= 1'b0;

                    spi_mosi <= 1'b0;

                    spi_cs_n <= 1'b1;

                end

            endcase

        end

    end

endmodule