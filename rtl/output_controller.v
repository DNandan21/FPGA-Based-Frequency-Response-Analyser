`timescale 1ns / 1ps

module output_controller #(

    parameter integer CLK_FREQ    = 100000000,
    parameter integer SAMPLE_RATE = 100000

)(

    input wire clk,
    input wire rst_n,

    input wire output_enable,

    // User-configurable amplitude
    input wire [15:0] amplitude,

    // DDS output interface
    input wire [15:0] dds_data,
    input wire dds_valid,

    // Sample output interface
    output reg [15:0] sample_data,
    output reg sample_valid

);

    // =========================================
    // SAMPLING INTERVAL
    // =========================================

    localparam integer SAMPLE_DIV =
        CLK_FREQ / SAMPLE_RATE;

    localparam integer COUNTER_WIDTH =
        (SAMPLE_DIV <= 1) ? 1 : $clog2(SAMPLE_DIV);

    reg [COUNTER_WIDTH-1:0] sample_count;


    // =========================================
    // AMPLITUDE SCALING
    // =========================================

    wire signed [15:0] signed_dds_data;

    wire signed [16:0] signed_amplitude;

    wire signed [32:0] amplitude_product;

    wire signed [15:0] scaled_sample;


    assign signed_dds_data = $signed(dds_data);

    assign signed_amplitude =
        $signed({1'b0, amplitude});

    assign amplitude_product =
        signed_dds_data * signed_amplitude;


    // Preserve the original DDS value at full scale.
    // Otherwise apply unsigned Q0.16 amplitude scaling.

    assign scaled_sample =
        (amplitude == 16'hFFFF) ?
        signed_dds_data :
        $signed(amplitude_product[31:16]);


    // =========================================
    // SAMPLE OUTPUT CONTROLLER
    // =========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            sample_count <= 0;
            sample_data  <= 16'd0;
            sample_valid <= 1'b0;

        end else begin

            // Default: valid is a one-clock pulse

            sample_valid <= 1'b0;


            // Output disabled

            if (!output_enable) begin

                sample_count <= 0;
                sample_data  <= 16'd0;

            end else begin


                // Sampling interval completed

                if (sample_count == SAMPLE_DIV - 1) begin

                    sample_count <= 0;


                    // Capture only valid DDS samples

                    if (dds_valid) begin

                        sample_data  <= scaled_sample;
                        sample_valid <= 1'b1;

                    end

                end else begin

                    sample_count <= sample_count + 1'b1;

                end

            end

        end

    end

endmodule