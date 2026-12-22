
`timescale 1ns / 1ps

module axis_output_controller #(
    parameter DATA_WIDTH = 16
)(
    input  wire                  clk,
    input  wire                  rst_n,

    // Input from sine wave generator
    input  wire [DATA_WIDTH-1:0] sample_data,
    input  wire                  sample_valid,

    // AXI4-Stream master interface
    output reg  [DATA_WIDTH-1:0] m_axis_tdata,
    output reg                   m_axis_tvalid,
    input  wire                  m_axis_tready,

    // Error indication
    output reg                   overflow
);

    // Indicates whether a new sample can be stored
    wire slot_available;

    assign slot_available = !m_axis_tvalid ||
                            m_axis_tready;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            m_axis_tdata  <= {DATA_WIDTH{1'b0}};
            m_axis_tvalid <= 1'b0;
            overflow      <= 1'b0;

        end else begin

            if (slot_available) begin

                m_axis_tvalid <= sample_valid;

                if (sample_valid)
                    m_axis_tdata <= sample_data;

            end else if (sample_valid) begin

                // Previous sample is still pending.
                // Preserve it and report the lost sample.
                overflow <= 1'b1;

            end
        end
    end

endmodule
