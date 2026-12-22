`timescale 1ns / 1ps
// Four registered stages; valid is asserted only for the current input pair.
// Q4.28 reciprocal coefficients give exactly the original rounded result
// for every supported integer-mV amplitude (verified exhaustively).
module amplitude_calculator (
    input wire clk, rst_n,
    input wire [15:0] amplitude_mv_pp,
    input wire [3:0] dac_range,
    output reg [15:0] amplitude_scale,
    output wire amplitude_valid
);
    reg [15:0] span_mv;
    reg [31:0] coefficient;
    always @* begin
        case (dac_range)
            4'd0: begin span_mv=16'd5000;  coefficient=32'hD1B71759; end
            4'd1,4'd2: begin span_mv=16'd10000; coefficient=32'h68DB8BAC; end
            4'd3: begin span_mv=16'd20000; coefficient=32'h346DC5D6; end
            4'd4: begin span_mv=16'd30000; coefficient=32'h22F3D939; end
            default: begin span_mv=0; coefficient=0; end
        endcase
    end
    reg [15:0] amp1, amp2, amp3, amp4;
    reg [3:0] range1, range2, range3, range4;
    reg valid1, valid2, valid3, valid4;
    reg [31:0] coeff1;
    (* use_dsp = "yes" *) reg [31:0] prod_lo, prod_hi;
    reg [47:0] product3;
    // Round to nearest integer, then saturate full scale to 65535.
    wire [20:0] rounded = {1'b0,product3[47:28]} + {20'd0,product3[27]};
    assign amplitude_valid = rst_n && valid4 &&
        (amp4 == amplitude_mv_pp) && (range4 == dac_range);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            amp1<=0; amp2<=0; amp3<=0; amp4<=0;
            range1<=0; range2<=0; range3<=0; range4<=0;
            valid1<=0; valid2<=0; valid3<=0; valid4<=0;
            coeff1<=0; prod_lo<=0; prod_hi<=0; product3<=0;
            amplitude_scale<=0;
        end else begin
            amp1<=amplitude_mv_pp; range1<=dac_range;
            valid1<=(dac_range<=4'd4) && (amplitude_mv_pp<=span_mv);
            coeff1<=coefficient;
            amp2<=amp1; range2<=range1; valid2<=valid1;
            prod_lo<=amp1*coeff1[15:0];
            prod_hi<=amp1*coeff1[31:16];
            amp3<=amp2; range3<=range2; valid3<=valid2;
            product3<={16'd0,prod_lo}+{prod_hi,16'd0};
            amp4<=amp3; range4<=range3; valid4<=valid3;
            if (!valid3) amplitude_scale<=16'd0;
            else if (rounded>21'd65535) amplitude_scale<=16'hFFFF;
            else amplitude_scale<=rounded[15:0];
        end
    end
endmodule
