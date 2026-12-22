`timescale 1ns / 1ps

module fra_clock_reset (

    input wire gen_clk,
    input wire rst_n,

    // Active SPI frequency selection
    input wire [2:0] spi_freq_sel,

    output wire spi_clk,
    output wire clk_locked,
    output wire clk_64mhz, clk_48mhz, clk_40mhz,

    output reg subsystem_rst_n

);

    // =========================================
    // MMCM OUTPUT CLOCKS
    // =========================================



    clk_wiz_0 u_clk_wiz (

        .clk_in1(gen_clk),

        .reset(~rst_n),

        .clk_out1(clk_64mhz),
        .clk_out2(clk_48mhz),
        .clk_out3(clk_40mhz),

        .locked(clk_locked)

    );


    // =========================================
    // SPI CLOCK SELECTION
    // =========================================

    // Selection    Fabric clock    SPI SCK
    //
    //     0           64 MHz        32 MHz
    //     1           48 MHz        24 MHz
    //     2           64 MHz        16 MHz
    //     3           40 MHz        10 MHz
    //     4           64 MHz         8 MHz

    wire select_48mhz;
    wire select_40mhz;

    assign select_48mhz =
        (spi_freq_sel == 3'd1);

    assign select_40mhz =
        (spi_freq_sel == 3'd3);


    // =========================================
    // GLITCH-FREE CLOCK MULTIPLEXERS
    // =========================================

    wire clk_selected_64_48;

    BUFGMUX_CTRL u_clk_mux_1 (

        .I0(clk_64mhz),
        .I1(clk_48mhz),

        .S(select_48mhz),

        .O(clk_selected_64_48)

    );


    BUFGMUX_CTRL u_clk_mux_2 (

        .I0(clk_selected_64_48),
        .I1(clk_40mhz),

        .S(select_40mhz),

        .O(spi_clk)

    );


    // =========================================
    // MMCM LOCK SYNCHRONIZATION
    // =========================================

    wire clocks_ok_n;

    assign clocks_ok_n =
        rst_n && clk_locked;


    (* ASYNC_REG = "TRUE" *)
    reg [2:0] lock_sync;


    always @(posedge gen_clk or
             negedge clocks_ok_n) begin

        if (!clocks_ok_n) begin

            lock_sync <= 3'b000;

        end else begin

            lock_sync <= {
                lock_sync[1:0],
                1'b1
            };

        end

    end


    // =========================================
    // SUBSYSTEM RESET GENERATION
    // =========================================

    reg [6:0] reset_count;


    always @(posedge gen_clk or
             negedge lock_sync[2]) begin

        if (!lock_sync[2]) begin

            reset_count     <= 7'd0;
            subsystem_rst_n <= 1'b0;

        end else if (!subsystem_rst_n) begin

            if (reset_count == 7'd99) begin

                subsystem_rst_n <= 1'b1;

            end else begin

                reset_count <=
                    reset_count + 7'd1;

            end

        end

    end

endmodule