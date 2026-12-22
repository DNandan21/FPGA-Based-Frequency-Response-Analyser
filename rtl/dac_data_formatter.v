`timescale 1ns / 1ps

module dac_data_formatter #(

    parameter [2:0] DAC_CHANNEL = 3'd0,
    parameter UPDATE_ON_WRITE = 1'b0,

    // Retained for compatibility.
    // Amplitude is now controlled by output_controller.
    parameter integer AMPLITUDE_SHIFT = 0

)(

    input wire clk,
    input wire rst_n,

    // AXI Stream input interface
    input wire [15:0] s_axis_tdata,
    input wire s_axis_tvalid,
    output wire s_axis_tready,

    // DAC frame output interface
    output reg [23:0] frame_data,
    output reg frame_valid,
    input wire frame_ready

);

    // =========================================
    // DAC COMMAND AND CHANNEL ADDRESS
    // =========================================

    localparam [3:0] DAC_CMD =
        UPDATE_ON_WRITE ? 4'h4 : 4'h0;

    localparam [3:0] DAC_ADDR =
        {DAC_CHANNEL, 1'b0};


    // =========================================
    // DAC DATA CONVERSION
    // =========================================

    wire signed [15:0] scaled_sample;

    wire [15:0] dac_code;


    assign scaled_sample =
        $signed(s_axis_tdata) >>> AMPLITUDE_SHIFT;

    assign dac_code =
        scaled_sample ^ 16'h8000;


    // =========================================
    // AXI STREAM HANDSHAKE
    // =========================================

    assign s_axis_tready =
        rst_n && !frame_valid;


    // =========================================
    // DAC FRAME GENERATION
    // =========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            frame_data  <= 24'd0;
            frame_valid <= 1'b0;

        end else if (frame_valid) begin

            if (frame_ready) begin

                frame_valid <= 1'b0;

            end

        end else if (s_axis_tvalid &&
                     s_axis_tready) begin

            frame_data <= {
                DAC_CMD,
                DAC_ADDR,
                dac_code
            };

            frame_valid <= 1'b1;

        end

    end

endmodule