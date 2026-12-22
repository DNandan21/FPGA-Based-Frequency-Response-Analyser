
`timescale 1ns / 1ps

module phase_increment_calculator (

    input wire clk,
    input wire rst_n,

    input wire [31:0] current_freq,
    input wire freq_update,

    output reg [47:0] phase_increment,
    output reg pinc_valid

);

    // 100 MHz clock multiplied by 1000
    localparam [36:0] DENOMINATOR =
                       37'd100000000000;

    // Half denominator for rounding
    localparam [47:0] ROUNDING =
                       48'd50000000000;

    // Internal registers
    reg [79:0] dividend;
    reg [36:0] remainder;
    reg [47:0] quotient;
    reg [6:0] bit_count;
    reg busy;

    // Intermediate combinational signals
    wire [37:0] trial_remainder;
    wire [38:0] difference;
    wire quotient_bit;
    wire [36:0] next_remainder;
    wire [47:0] next_quotient;

    // Shift remainder and bring in next dividend bit
    assign trial_remainder =
        {remainder, dividend[79]};

    // Perform one subtraction
    assign difference =
        {1'b0, trial_remainder}
        - {2'b00, DENOMINATOR};

    // If subtraction is non-negative, quotient bit is 1
    assign quotient_bit = ~difference[38];

    // Select the new remainder
    assign next_remainder =
        quotient_bit ?
        difference[36:0] :
        trial_remainder[36:0];

    // Append newly calculated quotient bit
    assign next_quotient =
        {quotient[46:0], quotient_bit};

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            dividend        <= 80'd0;
            remainder       <= 37'd0;
            quotient        <= 48'd0;
            bit_count       <= 7'd0;
            busy            <= 1'b0;
            phase_increment <= 48'd0;
            pinc_valid      <= 1'b0;

        end else begin

            pinc_valid <= 1'b0;

            // Wait for frequency update
            if (!busy) begin

                if (freq_update) begin

                    // (frequency * 2^48) + rounding
                    dividend <= {current_freq, ROUNDING};

                    remainder <= 37'd0;
                    quotient  <= 48'd0;
                    bit_count <= 7'd0;
                    busy      <= 1'b1;

                end

            end else begin

                // Perform one division iteration
                remainder <= next_remainder;

                quotient <= next_quotient;

                dividend <= {dividend[78:0], 1'b0};

                // Check whether all 80 bits are processed
                if (bit_count == 7'd79) begin

                    phase_increment <= next_quotient;
                    pinc_valid      <= 1'b1;
                    busy            <= 1'b0;
                    bit_count       <= 7'd0;

                end else begin

                    bit_count <= bit_count + 1'b1;

                end

            end

        end

    end

endmodule
