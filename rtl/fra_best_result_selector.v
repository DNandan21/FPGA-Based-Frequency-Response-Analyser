`timescale 1ns/1ps
// Record: quality[159:128], flags[127:96], phase[95:64], gain[63:32], frequency[31:0].
// Select best valid cycle using worst of reference/feedback spectral purity (higher is better).
module fra_best_result_selector(input clk,rst_n,clear,input push,input [159:0] record_in,input last_cycle,
    output reg push_best,output reg [159:0] best_data);
    reg [159:0] best;
    reg have_best;
    reg [31:0] freq;
    wire valid=record_in[127];
    wire same=have_best && freq==record_in[31:0];
    wire take_new=valid&&(!same||$signed(record_in[159:128])>$signed(best[159:128]));
    always @(posedge clk) begin
        if(!rst_n||clear) begin
            best<=0;
            have_best<=0;
            freq<=0;
            push_best<=0;
            best_data<=0;
        end
        else begin
            push_best<=0;
            if(push) begin
                freq<=record_in[31:0];
                if(last_cycle) begin
                    if(take_new) best_data<=record_in;
                    else if(same) best_data<=best;
                    else best_data<=record_in;
                    push_best<=1;
                    have_best<=0;
                end
                else if(take_new) begin
                    best<=record_in;
                    have_best<=1;
                end
                else if(!same) have_best<=0;
            end
        end
    end
endmodule
