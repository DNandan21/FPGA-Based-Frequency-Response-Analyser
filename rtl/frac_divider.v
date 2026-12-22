`timescale 1ns/1ps
// Fractional unsigned divide 0<=num<=den, Q16 output (65536 = 1).
module frac_divider(input clk,rst_n,start,input [31:0] num,den,output reg busy,done,output reg [16:0] q);
    reg [32:0] rem;
    reg [31:0] d;
    reg [15:0] acc;
    reg [4:0] count;
    wire [33:0] dbl={rem,1'b0};
    wire ge=dbl>={2'b0,d};
    always @(posedge clk) begin
        if(!rst_n) begin
            busy<=0;
            done<=0;
            q<=0;
            rem<=0;
            d<=0;
            acc<=0;
            count<=0;
        end
        else begin
            done<=0;
            if(start&&!busy) begin
                if(den==0||num>=den) begin
                    q<=17'd65536;
                    done<=1;
                end
                else begin
                    busy<=1;
                    rem<={1'b0,num};
                    d<=den;
                    acc<=0;
                    count<=0;
                end
            end
            else if(busy) begin
                rem<=ge?dbl-{2'b0,d}:dbl;
                acc<={acc[14:0],ge};
                count<=count+1'b1;
                if(count==15) begin
                    q<={1'b0,acc[14:0],ge};
                    busy<=0;
                    done<=1;
                end
            end
        end
    end
endmodule
