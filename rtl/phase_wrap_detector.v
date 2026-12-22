`timescale 1ns / 1ps

module phase_wrap_detector (

    input  wire        clk,
    input  wire        rst_n,

    input  wire        count_enable,

    input  wire        phase_valid,
    input  wire [47:0] phase_data,

    output reg         cycle_done

);

    // Phase storage registers
    reg [47:0] reference_phase;
    reg [47:0] previous_phase;
    reg        previous_valid;

    // Pipeline registers
    reg comparison_valid;
    reg wrapped_q;
    reg below_q;
    reg previous_below;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            reference_phase  <= 48'd0;
            previous_phase   <= 48'd0;
            previous_valid   <= 1'b0;

            comparison_valid <= 1'b0;
            wrapped_q        <= 1'b0;
            below_q          <= 1'b0;
            previous_below   <= 1'b0;

            cycle_done       <= 1'b0;

        end else begin

            // Default: one-clock completion pulse
            cycle_done <= 1'b0;

            if (!count_enable) begin

                previous_valid   <= 1'b0;
                comparison_valid <= 1'b0;
                previous_below   <= 1'b0;

            end else begin

                comparison_valid <= 1'b0;

                // PIPELINE STAGE 2:
                // Detect complete phase revolution

                if (comparison_valid) begin

                    if (wrapped_q)

                        cycle_done <= previous_below ||
                                      !below_q;

                    else

                        cycle_done <= previous_below &&
                                      !below_q;

                    previous_below <= below_q;

                end

                // PIPELINE STAGE 1:
                // Capture phase and compare

                if (phase_valid) begin

                    if (!previous_valid) begin

                        // Capture starting phase
                        reference_phase <= phase_data;
                        previous_valid  <= 1'b1;

                    end else begin

                        // Detect normal DDS phase wrap
                        wrapped_q <=
                            (phase_data < previous_phase);

                        // Compare with starting phase
                        below_q <=
                            (phase_data < reference_phase);

                        comparison_valid <= 1'b1;

                    end

                    previous_phase <= phase_data;

                end
            end
        end
    end

endmodule