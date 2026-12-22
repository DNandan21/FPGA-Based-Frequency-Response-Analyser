`timescale 1ns / 1ps

module axis_sample_buffer (

    input  wire        gen_clk,
    input  wire        spi_clk,
    input  wire        rst_n,

    // AXI slave interface
    // 100 MHz clock domain

    input  wire [15:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,

    // AXI master interface
    // 64 MHz clock domain

    output wire [15:0] m_axis_tdata,
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready
);

    // AXI4-Stream asynchronous FIFO IP

    axis_data_fifo_0 fifo_inst (

        // Write side: 100 MHz

        .s_axis_aclk    (gen_clk),
        .s_axis_aresetn (rst_n),

        .s_axis_tdata   (s_axis_tdata),
        .s_axis_tvalid  (s_axis_tvalid),
        .s_axis_tready  (s_axis_tready),

        // Read side: 64 MHz

        .m_axis_aclk    (spi_clk),

        .m_axis_tdata   (m_axis_tdata),
        .m_axis_tvalid  (m_axis_tvalid),
        .m_axis_tready  (m_axis_tready)

    );

endmodule