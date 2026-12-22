`timescale 1ns / 1ps

module dac_load_controller (

    input  wire        clk,
    input  wire        rst_n,

    // Incoming frame interface
    input  wire [23:0] frame_data,
    input  wire        frame_valid,
    input  wire        frame_needs_ldac,
    output wire        frame_ready,

    // Interface to SPI controller
    output wire [23:0] spi_frame_data,
    output wire        spi_frame_valid,
    input  wire        spi_frame_ready,
    input  wire        spi_done,

    // Physical DAC control pins
    output reg         dac_ldac_n,
    output reg         dac_clr_n,

    // Status signals
    output wire        startup_ready,
    output wire        busy,
    output reg         sample_update,
    output reg         transaction_done
);

    // FSM states
    localparam [2:0] CLEAR_HOLD = 3'd0,
                     CLEAR_WAIT = 3'd1,
                     IDLE       = 3'd2,
                     WAIT_SPI   = 3'd3,
                     LOAD_DELAY = 3'd4,
                     LOAD_LOW   = 3'd5,
                     LOAD_GAP   = 3'd6;

    reg [2:0] state;
    reg [5:0] count;
    reg       needs_ldac;
    reg       direct_update;

    wire allow_frame;

    assign allow_frame = rst_n && (state == IDLE);

    // Forward the frame to the SPI controller
    assign spi_frame_data = frame_data;

    assign spi_frame_valid = allow_frame &&
                             frame_valid;

    assign frame_ready = allow_frame &&
                         spi_frame_ready;

    assign busy = (state != IDLE);

    assign startup_ready = rst_n &&
                           (state != CLEAR_HOLD) &&
                           (state != CLEAR_WAIT);

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state            <= CLEAR_HOLD;
            count            <= 6'd0;
            needs_ldac       <= 1'b0;
            direct_update    <= 1'b0;

            dac_ldac_n       <= 1'b1;
            dac_clr_n        <= 1'b0;

            sample_update    <= 1'b0;
            transaction_done <= 1'b0;

        end else begin

            sample_update    <= 1'b0;
            transaction_done <= 1'b0;

            case (state)

                CLEAR_HOLD: begin

                    // Hold CLR low for four clocks
                    // after reset release

                    if (count == 6'd3) begin

                        dac_clr_n <= 1'b1;
                        count     <= 6'd0;
                        state     <= CLEAR_WAIT;

                    end else begin

                        count <= count + 6'd1;

                    end
                end

                CLEAR_WAIT: begin

                    // Initial digital startup guard

                    if (count == 6'd63) begin

                        count <= 6'd0;
                        state <= IDLE;

                    end else begin

                        count <= count + 6'd1;

                    end
                end

                IDLE: begin

                    // Accept a frame only when SPI
                    // is also ready to receive it

                    if (frame_valid &&
                        frame_ready) begin

                        needs_ldac <= frame_needs_ldac;
                        direct_update <= (frame_data[23:20] == 4'h4);

                        state <= WAIT_SPI;

                    end
                end

                WAIT_SPI: begin

                    if (spi_done) begin

                        if (needs_ldac) begin

                            state <= LOAD_DELAY;

                        end else begin

                            // Command 4 commits at CS rising; preserve
                            // the digital update event without pulsing LDAC.
                            sample_update <= direct_update;
                            transaction_done <= 1'b1;

                            state <= IDLE;

                        end
                    end
                end

                LOAD_DELAY: begin

                    // Generate falling edge of LDAC

                    dac_ldac_n    <= 1'b0;
                    sample_update <= 1'b1;

                    count <= 6'd0;
                    state <= LOAD_LOW;

                end

                LOAD_LOW: begin

                    // Hold LDAC low for two clocks

                    if (count == 6'd1) begin

                        dac_ldac_n <= 1'b1;
                        count      <= 6'd0;

                        state <= LOAD_GAP;

                    end else begin

                        count <= count + 6'd1;

                    end
                end

                LOAD_GAP: begin

                    // Additional guard cycle
                    // before accepting another frame

                    transaction_done <= 1'b1;

                    state <= IDLE;

                end

                default: begin

                    state      <= CLEAR_HOLD;
                    count      <= 6'd0;
                    needs_ldac <= 1'b0;
                    direct_update <= 1'b0;

                    dac_ldac_n <= 1'b1;
                    dac_clr_n  <= 1'b0;

                end

            endcase
        end
    end

endmodule