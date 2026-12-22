`timescale 1ns/1ps
// Two working frames and four-cycle circular archive. Archive contains resampled pairs, not all DRDY conversions.
module sample_buffer(input clk,input wr,input bank,input [9:0] addr,input [47:0] data,input [1:0] raw_slot,
    input rd,input rd_bank,input [9:0] rd_addr,output reg [47:0] rd_data,
    input [11:0] raw_addr,output reg [47:0] raw_data);
    (* ram_style="block" *) reg [47:0] work[0:2047];
    (* ram_style="block" *) reg [47:0] archive[0:4095];
    always @(posedge clk) begin
        if(wr) begin
            work[{bank,addr}]<=data;
            archive[{raw_slot,addr}]<=data;
        end
        if(rd) rd_data<=work[{rd_bank,rd_addr}];
        raw_data<=archive[raw_addr];
    end
endmodule
