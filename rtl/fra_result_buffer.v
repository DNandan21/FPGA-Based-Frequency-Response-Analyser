`timescale 1ns/1ps
// Best results retained until next sweep; per-cycle results form a bounded diagnostic ring.
module fra_result_buffer #(parameter BEST_DEPTH=10000,CYCLE_DEPTH=4096)(input clk,rst_n,clear,
    input push_cycle,push_best,input [159:0] cycle_data,best_data,
    output reg [31:0] best_count,cycle_count,output reg best_overflow,
    input [31:0] best_index,cycle_index,output reg [159:0] best_read,cycle_read,output reg best_read_valid,cycle_read_valid);
    // Page the memories into <=1024-word banks to localize write enable and address decoding.
    // Logical depths and 160-bit record format are unchanged.
    localparam CA=$clog2(CYCLE_DEPTH), BA=$clog2(BEST_DEPTH);
    localparam BRW=(BA<10)?BA:10, CRW=(CA<10)?CA:10;
    localparam BROWS=(1<<BRW), CROWS=(1<<CRW);
    localparam BN=(BEST_DEPTH+BROWS-1)/BROWS, CN=(CYCLE_DEPTH+CROWS-1)/CROWS;
    localparam BSEL=(BN>1)?$clog2(BN):1, CSEL=(CN>1)?$clog2(CN):1;
    reg [BN-1:0] best_we;
    reg [CN-1:0] cycle_we;
    reg best_pending,cycle_pending,best_full;
    reg [BRW-1:0] best_row_q;
    reg [CRW-1:0] cycle_row_q;
    reg [159:0] best_data_q,cycle_data_q;
    reg [BA:0] best_reserved;
    reg [CA-1:0] cycle_reserved;
    reg [BSEL-1:0] best_read_bank;
    reg [CSEL-1:0] cycle_read_bank;
    reg best_valid_q,cycle_valid_q;
    wire [159:0] best_page_data[0:BN-1],cycle_page_data[0:CN-1];
    wire best_ok=best_index<best_count && best_index<BEST_DEPTH;
    wire cycle_ok=cycle_index<cycle_count && cycle_count-cycle_index<=CYCLE_DEPTH;
    genvar g;
    generate for(g=0;g<BN;g=g+1) begin
            : best_pages
            (* ram_style="block" *) reg [159:0] mem[0:BROWS-1];
            reg [159:0] read_q;
            always @(posedge clk) begin
                if(best_we[g]) mem[best_row_q]<=best_data_q;
                read_q<=mem[best_index[BRW-1:0]];
            end
            assign best_page_data[g]=read_q;
        end
        for(g=0;g<CN;g=g+1) begin
            : cycle_pages
            (* ram_style="block" *) reg [159:0] mem[0:CROWS-1];
            reg [159:0] read_q;
            always @(posedge clk) begin
                if(cycle_we[g]) mem[cycle_row_q]<=cycle_data_q;
                read_q<=mem[cycle_index[CRW-1:0]];
            end
            assign cycle_page_data[g]=read_q;
        end
    endgenerate
    // A queued write at clear may physically occur, but the cleared counters hide it.
    // Read data and valid are both pipelined; AXI top already allows two read wait clocks.
    always @(posedge clk) begin
        if(!rst_n||clear) begin
            best_count<=0;
            cycle_count<=0;
            best_overflow<=0;
            best_read_valid<=0;
            cycle_read_valid<=0;
            best_valid_q<=0;
            cycle_valid_q<=0;
            best_read_bank<=0;
            cycle_read_bank<=0;
            best_read<=0;
            cycle_read<=0;
            best_pending<=0;
            cycle_pending<=0;
            best_full<=0;
            best_reserved<=0;
            cycle_reserved<=0;
            best_we<=0;
            cycle_we<=0;
            best_row_q<=0;
            cycle_row_q<=0;
            best_data_q<=0;
            cycle_data_q<=0;
        end
        else begin
            best_we<=0;
            cycle_we<=0;
            best_pending<=0;
            cycle_pending<=0;
            best_read_bank<=best_index>>BRW;
            cycle_read_bank<=cycle_index[CA-1:0]>>CRW;
            best_valid_q<=best_ok;
            cycle_valid_q<=cycle_ok;
            best_read_valid<=best_valid_q;
            cycle_read_valid<=cycle_valid_q;
            if(best_valid_q) best_read<=best_page_data[best_read_bank];
            else best_read<=0;
            if(cycle_valid_q) cycle_read<=cycle_page_data[cycle_read_bank];
            else cycle_read<=0;
            if(cycle_pending) cycle_count<=cycle_count+1'b1;
            if(best_pending) best_count<=best_count+1'b1;
            if(push_cycle) begin
                cycle_pending<=1;
                cycle_row_q<=cycle_reserved[CRW-1:0];
                cycle_data_q<=cycle_data;
                cycle_we[cycle_reserved>>CRW]<=1;
                cycle_reserved<=cycle_reserved+1'b1;
            end
            if(push_best) begin
                if(!best_full) begin
                    best_pending<=1;
                    best_row_q<=best_reserved[BRW-1:0];
                    best_data_q<=best_data;
                    best_we[best_reserved>>BRW]<=1;
                    best_reserved<=best_reserved+1'b1;
                    if(best_reserved==BEST_DEPTH-1) best_full<=1;
                end
                else best_overflow<=1;
            end
        end
    end
endmodule
