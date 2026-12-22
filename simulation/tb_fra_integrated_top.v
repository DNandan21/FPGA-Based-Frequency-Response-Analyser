`timescale 1ns / 1ps
// Integrated self-checking behavioral simulation; requires existing four Xilinx IPs.
module tb_fra_integrated_top;
    reg s_axi_aclk = 1'b0;

    always #5 s_axi_aclk = ~s_axi_aclk;

    reg s_axi_aresetn;


    // =========================================
    // AXI WRITE INTERFACE
    // =========================================

    reg [11:0] s_axi_awaddr;
    reg [2:0] s_axi_awprot;

    reg s_axi_awvalid;
    wire s_axi_awready;

    reg [31:0] s_axi_wdata;
    reg [3:0] s_axi_wstrb;

    reg s_axi_wvalid;
    wire s_axi_wready;

    wire [1:0] s_axi_bresp;

    wire s_axi_bvalid;
    reg s_axi_bready;


    // =========================================
    // AXI READ INTERFACE
    // =========================================

    reg [11:0] s_axi_araddr;
    reg [2:0] s_axi_arprot;

    reg s_axi_arvalid;
    wire s_axi_arready;

    wire [31:0] s_axi_rdata;
    wire [1:0] s_axi_rresp;

    wire s_axi_rvalid;
    reg s_axi_rready;


    // =========================================
    // PHYSICAL DAC INTERFACE
    // =========================================

    wire spi_sck;
    wire spi_mosi;
    wire spi_cs_n;

    reg spi_miso;

    wire dac_ldac_n;
    wire dac_clr_n;


    // =========================================
    // MAIN DEMONSTRATION SIGNALS
    // =========================================

    reg [3:0] demo_stage;
    reg [1:0] sweep_demo;
    reg [31:0] demo_start_hz, demo_stop_hz, demo_step_hz, demo_cycles;
    wire signed [31:0] dac_voltage_mv_int;


    wire [31:0] current_freq_mHz = dut.gen_freq_mhz;

    reg [15:0] amplitude_setting;

    reg [7:0] manual_write_address;
    reg [15:0] manual_write_data;

    reg [7:0] read_address;
    reg [15:0] read_data;

    reg [15:0] bytes_written;

    reg [23:0] spi_frame;

    reg [15:0] dac_output_code;

    wire signed [16:0] dac_output;

    reg sweep_active;
    reg all_tests_passed;


    assign dac_output =

        $signed({1'b0, dac_output_code})
        - 17'sd32768;


    // =========================================
    // DEVICE UNDER TEST
    // =========================================

    reg [7:0] awaddr=0, araddr=0;
    reg awvalid=0, wvalid=0, arvalid=0, bready=0, rready=0;
    reg [31:0] wdata=0;
    wire awready,wready,bvalid,arready,rvalid;
    wire [1:0] bresp,rresp;
    wire [31:0] rdata;
    wire clk = s_axi_aclk;
    wire rst_n = s_axi_aresetn;
    wire cs,sck,mosi,ready,fault,complete,freq_ready;
    reg miso=0,drdy=0;
    localparam PAIR_TICKS=3038;
    fra_integrated_top #(.BOOT_TICKS(20), .SETTLE_CYCLES(64),
        .DRDY_TIMEOUT(100000), .BEST_DEPTH(16), .CYCLE_DEPTH(16)) dut (
        .s_axi_aclk(s_axi_aclk),
        .s_axi_aresetn(s_axi_aresetn),
        .gen_s_axi_awaddr(s_axi_awaddr),
        .gen_s_axi_awprot(s_axi_awprot),
        .gen_s_axi_awvalid(s_axi_awvalid),
        .gen_s_axi_awready(s_axi_awready),
        .gen_s_axi_wdata(s_axi_wdata),
        .gen_s_axi_wstrb(s_axi_wstrb),
        .gen_s_axi_wvalid(s_axi_wvalid),
        .gen_s_axi_wready(s_axi_wready),
        .gen_s_axi_bresp(s_axi_bresp),
        .gen_s_axi_bvalid(s_axi_bvalid),
        .gen_s_axi_bready(s_axi_bready),
        .gen_s_axi_araddr(s_axi_araddr),
        .gen_s_axi_arprot(s_axi_arprot),
        .gen_s_axi_arvalid(s_axi_arvalid),
        .gen_s_axi_arready(s_axi_arready),
        .gen_s_axi_rdata(s_axi_rdata),
        .gen_s_axi_rresp(s_axi_rresp),
        .gen_s_axi_rvalid(s_axi_rvalid),
        .gen_s_axi_rready(s_axi_rready),
        .spi_sck(spi_sck),
        .spi_mosi(spi_mosi),
        .spi_cs_n(spi_cs_n),
        .spi_miso(spi_miso),
        .dac_ldac_n(dac_ldac_n),
        .dac_clr_n(dac_clr_n),
        .acq_s_axi_awaddr(awaddr),
        .acq_s_axi_awprot(3'b0),
        .acq_s_axi_awvalid(awvalid),
        .acq_s_axi_awready(awready),
        .acq_s_axi_wdata(wdata),
        .acq_s_axi_wstrb(4'hf),
        .acq_s_axi_wvalid(wvalid),
        .acq_s_axi_wready(wready),
        .acq_s_axi_bresp(bresp),
        .acq_s_axi_bvalid(bvalid),
        .acq_s_axi_bready(bready),
        .acq_s_axi_araddr(araddr),
        .acq_s_axi_arprot(3'b0),
        .acq_s_axi_arvalid(arvalid),
        .acq_s_axi_arready(arready),
        .acq_s_axi_rdata(rdata),
        .acq_s_axi_rresp(rresp),
        .acq_s_axi_rvalid(rvalid),
        .acq_s_axi_rready(rready),
        .adc_drdy(drdy),
        .adc_miso(miso),
        .adc_cs_n(cs),
        .adc_sck(sck),
        .adc_mosi(mosi),
        .sweep_complete(complete)
    );
    // SIMULATION ONLY: nominal 36 kSPS, 27.778 us per conversion.

    assign ready=dut.adc_ready;
    assign fault=dut.adc_fault;
    assign freq_ready=dut.frequency_ready;
    localparam [11:0]

        CONTROL = 12'h000,
        STATUS  = 12'h004,

        START_FREQ = 12'h008,
        STOP_FREQ  = 12'h00C,
        STEP_FREQ  = 12'h010,
        NUM_CYCLES = 12'h014,

        CURRENT_FREQ = 12'h018,

        DAC_READ_ADDR   = 12'h01C,
        DAC_READ_CTRL   = 12'h020,
        DAC_READ_STATUS = 12'h024,
        DAC_READ_DATA   = 12'h028,

        AMPLITUDE = 12'h02C,

        DAC_WRITE_ADDR       = 12'h030,
        DAC_WRITE_COUNT      = 12'h034,
        DAC_WRITE_CTRL       = 12'h038,
        DAC_WRITE_STATUS     = 12'h03C,
        DAC_WRITE_MODE       = 12'h040,
        DAC_WRITE_BYTES_DONE = 12'h044,

        DAC_RANGE = 12'h048,
        SPI_FREQ_SEL = 12'h04C,
        DAC_RANGE_STATUS = 12'h050,
        SPI_FREQ_STATUS = 12'h054,
        DAC_BUFFER_0 = 12'h100,
        DAC_BUFFER_1 = 12'h104;


    // =========================================
    // TESTBENCH VARIABLES
    // =========================================

    reg [31:0] status_value;
    integer spi_selection = 0;
    integer range_selection = 3;
    integer frame_total = 0;
    integer speed_frames [0:4];
    integer i, span_mv, expected_scale, expected_peak;
    integer requested_mv;
    realtime expected_period = 31.25;
    // Allow routed output rise/fall delay differences; not an STA constraint.
    localparam real SPI_TIMING_TOL_NS = 3.0;
    realtime rise_time, fall_time;
    reg [1:0] expected_bresp = 2'b00;
    reg [15:0] dac_config_register [0:7];
    real dac_output_mv;
    assign dac_voltage_mv_int = $rtoi(dac_output_mv);
    always @(*) begin
        case (dac_config_register[0][3:0])
            0: dac_output_mv = dac_output_code * 5000.0 / 65536.0;
            1: dac_output_mv = dac_output_code * 10000.0 / 65536.0;
            2: dac_output_mv = dac_output_code * 10000.0 / 65536.0 - 5000.0;
            3: dac_output_mv = dac_output_code * 20000.0 / 65536.0 - 10000.0;
            4: dac_output_mv = dac_output_code * 30000.0 / 65536.0 - 15000.0;
            default: dac_output_mv = 0.0;
        endcase
    end
    reg [31:0] read_value;

    reg [31:0] last_frequency;

    integer point_count;
    integer sample_total;

    integer peak_positive;
    integer peak_negative;

    integer manual_frame_count;


    // =========================================
    // FAILURE REPORTING TASK
    // =========================================

    task fail;

        input [1023:0] message;

        begin

            $display(
                "FAIL at %0t : %0s",
                $time,
                message
            );

            $fatal(1,"Generation check failed");

        end

    endtask


    // =========================================
    // AXI WRITE TASK
    // =========================================

    task axi_write;

        input [11:0] address;
        input [31:0] data;

        begin

            @(negedge s_axi_aclk);

            s_axi_awaddr  = address;
            s_axi_awvalid = 1'b1;

            s_axi_wdata  = data;
            s_axi_wstrb  = 4'hF;
            s_axi_wvalid = 1'b1;

            s_axi_bready = 1'b0;


            fork

                begin

                    @(posedge s_axi_aclk);

                    while (!s_axi_awready)
                        @(posedge s_axi_aclk);

                    @(negedge s_axi_aclk);

                    s_axi_awvalid = 1'b0;

                end


                begin

                    @(posedge s_axi_aclk);

                    while (!s_axi_wready)
                        @(posedge s_axi_aclk);

                    @(negedge s_axi_aclk);

                    s_axi_wvalid = 1'b0;

                end

            join


            wait (s_axi_bvalid == 1'b1);
            @(negedge s_axi_aclk);
            s_axi_bready = 1'b1;
            @(posedge s_axi_aclk);
            while (s_axi_bvalid !== 1'b1) @(posedge s_axi_aclk);
            if (s_axi_bresp !== expected_bresp) begin
                $display("AXI write error: addr=%h data=%h", address, data);
                fail("AXI write response error");
            end
            @(negedge s_axi_aclk);
            s_axi_bready = 1'b0;

        end

    endtask


    // =========================================
    // AXI READ TASK
    // =========================================

    task axi_read;

        input [11:0] address;

        output [31:0] data;

        begin

            @(negedge s_axi_aclk);

            s_axi_araddr  = address;
            s_axi_arvalid = 1'b1;

            s_axi_rready = 1'b0;


            @(posedge s_axi_aclk);

            while (!s_axi_arready)
                @(posedge s_axi_aclk);


            @(negedge s_axi_aclk);

            s_axi_arvalid = 1'b0;


            wait (s_axi_rvalid == 1'b1);
            @(negedge s_axi_aclk);
            s_axi_rready = 1'b1;
            @(posedge s_axi_aclk);
            while (s_axi_rvalid !== 1'b1) @(posedge s_axi_aclk);
            if (s_axi_rresp !== 2'b00)
                fail("AXI read response error");
            data = s_axi_rdata;
            @(negedge s_axi_aclk);
            s_axi_rready = 1'b0;

        end

    endtask


    // =========================================
    // WAIT FOR DAC INITIALIZATION
    // =========================================

    task wait_for_init;

        begin

            axi_read(STATUS, status_value);


            while (status_value[0] !== 1'b1) begin

                #1000;

                axi_read(STATUS, status_value);

            end

        end

    endtask


    // =========================================
    // DAC READBACK TASK
    // =========================================

    task dac_read_register;

        input [7:0] address;

        input [15:0] expected_data;

        begin

            read_address = address;


            // Wait until read operation is allowed

            axi_read(DAC_READ_STATUS, status_value);

            while (status_value[0] !== 1'b1) begin

                #200;

                axi_read(
                    DAC_READ_STATUS,
                    status_value
                );

            end


            // Clear previous read status

            axi_write(
                DAC_READ_CTRL,
                32'h00000002
            );


            // Specify read address

            axi_write(
                DAC_READ_ADDR,
                {24'd0, address}
            );


            // Start read operation

            axi_write(
                DAC_READ_CTRL,
                32'h00000001
            );


            // Wait for completion

            axi_read(DAC_READ_STATUS, status_value);

            while (status_value[2] !== 1'b1) begin

                #200;

                axi_read(
                    DAC_READ_STATUS,
                    status_value
                );

            end


            if (status_value[3] ||
                status_value[4])
                fail("DAC read operation failed");


            // Read returned DAC data

            axi_read(DAC_READ_DATA, read_value);

            read_data = read_value[15:0];


            if (read_data !== expected_data) begin

                $display(
                    "Expected=%h Received=%h",
                    expected_data,
                    read_data
                );

                fail("DAC readback mismatch");

            end


            $display(

                "PASS DAC READ: addr=%h data=%h",

                address,
                read_data

            );

        end

    endtask


    // =========================================
    // BEHAVIORAL LTC2686 DAC MODEL
    // =========================================

    // Simplified DAC input and output registers.

    reg [15:0] dac_input_register [0:7];

    reg [15:0] dac_code_register [0:7];




    // SPI receive and transmit registers

    reg [23:0] spi_rx_shift;

    reg [23:0] spi_tx_shift;

    reg [15:0] pending_read_data;


    integer spi_bit_count;

    integer channel_index;

    integer k;


    realtime previous_sck_edge;

    realtime measured_sck_period;


    // =========================================
    // SPI FRAME START
    // =========================================

    always @(negedge spi_cs_n) begin

        if (s_axi_aresetn) begin

            spi_rx_shift = 24'd0;

            spi_bit_count = 0;

            previous_sck_edge = 0.0;


            // Previous read command determines
            // the data returned in this frame.

            spi_tx_shift = {

                8'd0,

                pending_read_data

            };


            spi_miso <= spi_tx_shift[23];

        end

    end


    // =========================================
    // RECEIVE MOSI DATA
    // =========================================

    always @(posedge spi_sck) begin

        if (!spi_cs_n && s_axi_aresetn) begin

            spi_rx_shift = {

                spi_rx_shift[22:0],

                spi_mosi

            };


            // Verify selected SPI clock for every
            // read and write frame.

            if (spi_bit_count != 0) begin

                measured_sck_period =

                    $realtime -
                    previous_sck_edge;


                if (

                    measured_sck_period < expected_period - SPI_TIMING_TOL_NS ||

                    measured_sck_period > expected_period + SPI_TIMING_TOL_NS

                )

                    fail("SPI period mismatch");

            end


            if (spi_bit_count != 0 &&
                (($realtime - fall_time < expected_period/2.0 - SPI_TIMING_TOL_NS) ||
                 ($realtime - fall_time > expected_period/2.0 + SPI_TIMING_TOL_NS)))
                fail("SPI low pulse width mismatch");
            rise_time = $realtime;
            previous_sck_edge = $realtime;


            spi_bit_count = spi_bit_count + 1;

        end

    end


    // =========================================
    // TRANSMIT MISO DATA
    // =========================================

    always @(negedge spi_sck) begin

        if (!spi_cs_n && s_axi_aresetn) begin

            fall_time = $realtime;
            if ((fall_time - rise_time < expected_period/2.0 - SPI_TIMING_TOL_NS) ||
                (fall_time - rise_time > expected_period/2.0 + SPI_TIMING_TOL_NS))
                fail("SPI high pulse width mismatch");
            spi_tx_shift = {

                spi_tx_shift[22:0],

                1'b0

            };


            // Small modeled SDO propagation delay

            spi_miso <= #2 spi_tx_shift[23];

        end

    end


    // =========================================
    // DECODE COMPLETED SPI FRAME
    // =========================================

    always @(posedge spi_cs_n) begin

        if (s_axi_aresetn &&
            spi_bit_count != 0) begin


            if (spi_bit_count != 24)
                fail("Incorrect SPI frame length");


            spi_frame = spi_rx_shift;
            frame_total = frame_total + 1;
            speed_frames[spi_selection] = speed_frames[spi_selection] + 1;

            channel_index = spi_frame[19:17];


            case (spi_frame[23:20])


                // =============================
                // WRITE DAC INPUT CODE
                // =============================

                4'h0: begin

                    dac_input_register[
                        channel_index
                    ] = spi_frame[15:0];


                    if (demo_stage == 4'd2) begin

                        if (manual_frame_count == 0 &&
                            spi_frame !== 24'h021234)

                            fail("First manual frame mismatch");


                        if (manual_frame_count == 1 &&
                            spi_frame !== 24'h045678)

                            fail("Second manual frame mismatch");


                        manual_frame_count =

                            manual_frame_count + 1;


                        if (manual_frame_count > 2)
                            fail("Unexpected extra manual frame");


                        manual_write_address =
                            spi_frame[23:16];

                        manual_write_data =
                            spi_frame[15:0];


                        $display(

                            "PASS DAC WRITE: addr=%h data=%h",

                            manual_write_address,

                            manual_write_data

                        );

                    end

                end


                // =============================
                // WRITE CHANNEL CONFIGURATION
                // =============================

                4'h1: begin

                    dac_config_register[
                        channel_index
                    ] = spi_frame[15:0];

                end


                // =============================
                // WRITE AND UPDATE DAC
                // =============================

                4'h4: begin

                    dac_input_register[
                        channel_index
                    ] = spi_frame[15:0];


                    dac_code_register[
                        channel_index
                    ] = spi_frame[15:0];


                    if (channel_index == 0) begin
                        dac_output_code = spi_frame[15:0];
                        if(sweep_active) begin
                            sample_total=sample_total+1;
                            if(($signed({1'b0,dac_output_code})-17'sd32768)>peak_positive) peak_positive=$signed({1'b0,dac_output_code})-17'sd32768;
                            if(($signed({1'b0,dac_output_code})-17'sd32768)<peak_negative) peak_negative=$signed({1'b0,dac_output_code})-17'sd32768;
                        end
                    end

                end


                // =============================
                // DAC SOFTWARE RESET
                // =============================

                4'h7: begin

                    if (spi_frame == 24'h708000) begin

                        for (k = 0; k < 8; k = k + 1) begin

                            dac_input_register[k] = 16'd0;

                            dac_code_register[k] = 16'd0;

                            dac_config_register[k] = 16'd0;

                        end

                        pending_read_data = 16'd0;

                        dac_output_code = 16'd0;

                    end

                end


                // =============================
                // READ DAC CODE
                // =============================

                4'h8: begin

                    pending_read_data =

                        dac_input_register[
                            channel_index
                        ];

                end


                // =============================
                // READ CHANNEL CONFIGURATION
                // =============================

                4'h9: begin

                    pending_read_data =

                        dac_config_register[
                            channel_index
                        ];

                end


                // =============================
                // NOP / GLOBAL READ COMMANDS
                // =============================

                4'hF: begin

                    if (spi_frame[23:16] == 8'hFF)

                        pending_read_data = 16'd0;

                end


                default: begin

                end

            endcase


            spi_bit_count = 0;

        end

    end


    // =========================================
    // DAC OUTPUT UPDATE THROUGH LDAC
    // =========================================

    always @(negedge dac_ldac_n) begin

        if (s_axi_aresetn) begin

            for (k = 0; k < 8; k = k + 1) begin

                dac_code_register[k] =

                    dac_input_register[k];

            end


            dac_output_code = dac_code_register[0];


            // Monitor generated sine-wave amplitude

            if (sweep_active &&
                spi_frame[23:16] == 8'h00) begin

                sample_total = sample_total + 1;


                if (

                    ($signed({1'b0, dac_output_code})
                    - 17'sd32768) > peak_positive

                )

                    peak_positive =

                        $signed({1'b0, dac_output_code})
                        - 17'sd32768;


                if (

                    ($signed({1'b0, dac_output_code})
                    - 17'sd32768) < peak_negative

                )

                    peak_negative =

                        $signed({1'b0, dac_output_code})
                        - 17'sd32768;

            end

        end

    end


    // =========================================
    // MAIN TEST SEQUENCE
    // =========================================

    task reject_write;
        input [11:0] addr;
        input [31:0] value;
        begin
            expected_bresp = 2'b10;
            axi_write(addr,value);
            expected_bresp = 2'b00;
        end
    endtask

    task wait_ready;
        input [11:0] addr;
        reg [31:0] v;
        begin
            axi_read(addr,v);
            while (v[0] !== 1'b1) begin
                #200; axi_read(addr,v);
            end
        end
    endtask

    task configure_speed;
        input integer sel;
        integer before_frames;
        begin
            wait_ready(SPI_FREQ_STATUS);
            before_frames = frame_total;
            axi_write(SPI_FREQ_SEL,sel);
            axi_read(SPI_FREQ_STATUS,status_value);
            while (status_value[2] !== 1'b1) begin
                #100; axi_read(SPI_FREQ_STATUS,status_value);
            end
            if (status_value[4:3] !== 2'b00 || status_value[1] !== 1'b0)
                fail("SPI configuration error");
            if (frame_total != before_frames || spi_cs_n !== 1'b1 || spi_sck !== 1'b0)
                fail("SPI activity during clock switch");
            spi_selection = sel;
            case(sel)
                0: expected_period=31.25;
                1: expected_period=1000.0/24.0;
                2: expected_period=62.5;
                3: expected_period=100.0;
                4: expected_period=125.0;
            endcase
            axi_read(SPI_FREQ_SEL,read_value);
            if(read_value !== sel) fail("SPI selection readback mismatch");
            $display("PASS SPI speed selection %0d, period %0.3f ns",sel,expected_period);
        end
    endtask

    task configure_range;
        input integer sel;
        begin
            wait_ready(DAC_RANGE_STATUS);
            axi_write(DAC_RANGE,sel);
            axi_read(DAC_RANGE_STATUS,status_value);
            while(status_value[2] !== 1'b1) begin
                #200; axi_read(DAC_RANGE_STATUS,status_value);
            end
            if(status_value[4:3] !== 2'b00 || status_value[1] !== 1'b0)
                fail("DAC range configuration error");
            range_selection=sel;
            axi_read(DAC_RANGE,read_value);
            if(read_value !== sel) fail("DAC active range mismatch");
            if(dac_config_register[0] !== sel[15:0]) fail("DAC span frame mismatch");
            dac_read_register(8'h90,sel[15:0]);
            if(dac_output_code !== 16'h8000) fail("DAC range midscale mismatch");
            $display("PASS DAC range selection %0d",sel);
        end
    endtask

    integer nbits=0, ch=0;
    reg [63:0] received=0;
    reg [15:0] header=0;
    reg [31:0] response=0;
    reg [15:0] c0[0:15], c1[0:15], c2[0:15];
    reg [15:0] sys=0, enable_mask=0;
    reg mc_running=0; integer conv_ch=1;
    reg bad_boot_status, bad_boot_id;
    wire expect_boot_fault = bad_boot_status || bad_boot_id;
    integer adc_id_reads = 0;
    integer adc_boot_frames = 0;
    integer adc_boot_sel = 4;
    reg adc_boot_requested = 0;
    reg adc_boot_finished = 0;
    realtime adc_prev_rise;
    initial if ($test$plusargs("adc_boot_16mhz")) adc_boot_sel=2;
    always @(negedge cs) if(rst_n) begin
        if (!adc_boot_requested) $fatal(1,"ADC transaction before PS boot request");
        if (!adc_boot_finished) adc_boot_frames=adc_boot_frames+1;
        adc_prev_rise=0;
    end
    always @(posedge sck) if (!cs && !adc_boot_finished && adc_boot_requested) begin
        if (adc_prev_rise!=0 &&
            (($realtime-adc_prev_rise < (adc_boot_sel==4 ? 124.0 : 61.5)) ||
             ($realtime-adc_prev_rise > (adc_boot_sel==4 ? 126.0 : 63.5))))
            $fatal(1,"ADC boot SCK period mismatch: %0.3f ns",$realtime-adc_prev_rise);
        adc_prev_rise=$realtime;
    end
    initial begin
        bad_boot_status = $test$plusargs("adc_bad_status");
        bad_boot_id = $test$plusargs("adc_bad_id");
    end
    initial forever begin
      wait(mc_running); #27778;
      if(mc_running) begin
        if(conv_ch==2) begin sample_t=$signed(dac_output)*64; conv_ch=1; end
        else begin lag_us=(dut.gen_freq_mhz==0)?0:(83333333/dut.gen_freq_mhz); if(lag_us>2047) lag_us=2047; sample_f=$signed(dac_hist[(hist_idx+2048-lag_us)%2048])*32;conv_ch=2;end
      end
    end
    reg [23:0] sample_t=0, sample_f=0;
    integer ai, commands=0, pairs=0;
    time conversion_start=0;
    // Delay the actual DAC waveform by T/12 for a -30 degree DUT.
    integer hist_idx=0, lag_us=0, hidx;
    reg signed [16:0] dac_hist[0:2047];
    initial begin
        for(hidx=0;hidx<2048;hidx=hidx+1) dac_hist[hidx]=0;
        forever begin #1000; hist_idx=(hist_idx+1)%2048; dac_hist[hist_idx]=dac_output; end
    end
    initial for(ai=0;ai<16;ai=ai+1) begin c0[ai]=0;c1[ai]=0;c2[ai]=0;end
    // Native mode 1: sample MOSI on falling edges; drive MISO on rising edges.
    // Half-amplitude DUT with -30 degree delay, sequential conversions.
    always @(negedge cs) begin nbits=0;received=0;header=0;response=0;miso=0;end
    always @(negedge sck) if(!cs) begin
        received={received[62:0],mosi}; nbits=nbits+1;
        if(nbits==16) begin
            header=received[15:0];
            case(header)
                16'hc062: response=bad_boot_status ? 32'hffffffff :
                    (mc_running ? (32'h60000000 | (conv_ch<<20)) : 32'h20000000);
                16'hc0f8: begin
                    adc_id_reads=adc_id_reads+1;
                    response=bad_boot_id ? 32'h13380000 : 32'h73380000;
                end
                16'hc060: response={sys,16'd0};
                16'hc048: response={enable_mask,16'd0};
                16'hc040: response={c0[ch],16'd0};
                16'hc042: response={c1[ch],16'd0};
                16'hc044: response={c2[ch],16'd0};
                16'hc084: response={sample_t,8'd0};
                16'hc082: response={sample_f,8'd0};
                default: response=0;
            endcase
        end
    end
    always @(posedge sck) if(!cs && nbits>=16 && nbits<48)
        miso <= #14 response[47-nbits]; // NXP maximum MISO output transition delay
    always @(posedge cs) if(rst_n && nbits!=0) begin
        case(header)
            16'h8028: begin sys=0; enable_mask=0; commands=0; end
            16'h8002: begin ch=1; commands=0; end
            16'h8004: ch=2;
            16'h8060: sys=received[15:0];
            16'h8048: enable_mask=received[15:0];
            16'h8040: c0[ch]=received[15:0];
            16'h8042: c1[ch]=received[15:0];
            16'h8044: c2[ch]=received[15:0];
            16'hc006: begin
                if(nbits!=16 || sys!=16'h8000 || enable_mask!=6 || c0[2]!=16'h1171 || c0[1]!=16'h3371 || c1[2]!=16'h0020 || c1[1]!=16'h0020 || c2[2]!=0 || c2[1]!=0) $fatal(1,"ADC configuration mismatch");
                conv_ch=1;mc_running=1;
            end
            16'h8020: mc_running=0;
            16'hc084,16'hc082: begin
                if(nbits!=48) $fatal(1,"Wrong data frame length");
                if(header==16'hc082) pairs=pairs+1;
            end
        endcase
        if(header[15:14]==2'b11 && header!=16'hc006 && header!=16'hc084 && header!=16'hc082 && nbits!=40)
            $fatal(1,"Wrong ADC register read length");
    end
    task wr;
        input [7:0] a;input [31:0] d;input [1:0] expected;
        begin
            @(negedge clk);awaddr=a;wdata=d;awvalid=1;wvalid=1;bready=0;
            fork
                begin @(posedge clk);while(!awready) @(posedge clk);@(negedge clk);awvalid=0;end
                begin @(posedge clk);while(!wready) @(posedge clk);@(negedge clk);wvalid=0;end
            join
            wait(bvalid);if(bresp!==expected)$fatal(1,"AXI write %h response %h",a,bresp);
            @(negedge clk);bready=1;@(negedge clk);bready=0;
        end
    endtask
    task rd;
        input [7:0] a;output [31:0] d;
        begin
            @(negedge clk);araddr=a;arvalid=1;rready=0;
            @(posedge clk);while(!arready) @(posedge clk);
            @(negedge clk);arvalid=0;wait(rvalid);d=rdata;
            if(rresp!==0)$fatal(1,"AXI read %h",a);
            @(negedge clk);rready=1;@(negedge clk);rready=0;
        end
    endtask
    reg [31:0] v,flags;
    integer gain=0,phase=0;
    reg result_valid=0;
    reg [31:0] result_freq_mHz=0;
    reg [3:0] result_logN=0;
    reg signed [31:0] live_gain_mdB=0, live_phase_mdeg=0;
    reg [31:0] processing_ticks=0;
    reg [31:0] cycle_to_commit_ticks=0;
    reg [31:0] cycle_start_tick=0;
    reg [31:0] observed_count=0;
    reg [31:0] tb_ticks=0;
    wire signed [23:0] adc_tcmd = dut.u_acq.core.tcmd;
    wire signed [23:0] adc_feedback = dut.u_acq.core.feedback;
    wire adc_pair_valid = dut.u_acq.core.pair_valid;
    wire capture_active = dut.u_acq.core.capture_active;
    wire processing_busy = dut.u_acq.core.processing_busy;
    wire fft_done = dut.u_acq.core.fft_done;
    wire [31:0] result_count = dut.u_acq.core.cycle_count;
    wire [31:0] last_processing_ticks = dut.u_acq.core.last_processing_ticks;
    wire [31:0] max_processing_ticks = dut.u_acq.core.max_processing_ticks;
    reg was_busy=0;
    reg final_zero_seen=0;
    reg final_zero_requested=0;
    reg [31:0] final_zero_frame_count=0;
    wire zero_request = dut.u_gen.u_core.u_generator.zero_sample;
    always @(posedge clk) if (rst_n && zero_request) begin
        if (observed_count != 2) $fatal(1,"Zero requested before final result commit");
        final_zero_requested <= 1;
    end
    // Independent check at the physical SPI model, not a forced DAC value.
    always @(posedge spi_cs_n) begin
        #1;
        if (rst_n && sweep_active && final_zero_requested && observed_count==2 && spi_frame===24'h408000) begin
            final_zero_seen=1;
            final_zero_frame_count=frame_total;
        end
    end
    always @(posedge clk) if(rst_n) begin
        tb_ticks <= tb_ticks+1;
        result_valid <= 0;
        was_busy <= processing_busy;
        if(dut.gen_cycle_start) cycle_start_tick <= tb_ticks;
        if(dut.u_acq.core.push_cycle) begin
            result_freq_mHz <= dut.u_acq.core.cycle_data[31:0];
            live_gain_mdB <= $signed(dut.u_acq.core.cycle_data[63:32]);
            live_phase_mdeg <= $signed(dut.u_acq.core.cycle_data[95:64]);
            result_logN <= dut.u_acq.core.cycle_data[117:114];
        end
        // Processing_busy drops after result memory pipeline commits.
        if(was_busy && !processing_busy && result_count > observed_count) begin
            observed_count <= result_count;
            result_valid <= dut.u_acq.core.cycle_data[127];
            processing_ticks <= last_processing_ticks;
            cycle_to_commit_ticks <= tb_ticks-cycle_start_tick;
            $display("COMMIT freq=%0d mHz gain=%0d mdB phase=%0d mdeg frame_to_commit=%0.2f us cycle_start_to_commit=%0.2f us", result_freq_mHz, live_gain_mdB, live_phase_mdeg, last_processing_ticks/100.0, (tb_ticks-cycle_start_tick)/100.0);
        end
    end
    task manual;
        input [31:0] control_word;input [23:0] d;input check;input [23:0] expected;
        begin
            wr(8'h6c,control_word,0);wr(8'h70,{8'b0,d},0);wr(8'h74,1,0);
            rd(8'h74,v);while(!v[1])rd(8'h74,v);
            if(check)begin rd(8'h78,v);if(v[23:0]!==expected)$fatal(1,"Manual read %h != %h",v,expected);end
        end
    endtask
    task check_record;
        input [31:0] k;input [3:0] ln;input [31:0] expected_freq;
        begin
            wr(8'h10,k,0);rd(8'h14,v);if(v!==expected_freq)$fatal(1,"Wrong frequency %d",v);
            rd(8'h20,flags);rd(8'h18,v);gain=$signed(v);rd(8'h1c,v);phase=$signed(v);
            $display("Record %0d logN=%0d gain=%0d mdB phase=%0d mdeg flags=%h",k,flags[21:18],gain,phase,flags);
            if(!flags[31] || flags[21:18]!=ln)$fatal(1,"Invalid FFT record");
            if(gain < -6821 || gain > -5221 || phase < -38000 || phase > -22000)$fatal(1,"Gain/phase out of tolerance");
        end
    endtask
    integer start_count=0,end_count=0;
    always @(posedge clk) if(rst_n) begin
        if(fault && !expect_boot_fault) $fatal(1,"ADC fault @ %0t",$time);
        if(dut.gen_cycle_start) begin
            start_count=start_count+1;
            $display("CYCLE START %0d mHz",dut.gen_freq_mhz);
        end
        if(dut.gen_cycle_end) end_count=end_count+1;
    end
    initial begin


        // =====================================
        // STAGE 0: RESET
        // =====================================

        s_axi_aresetn = 1'b0;

        s_axi_awaddr  = 12'd0;
        s_axi_awprot  = 3'd0;
        s_axi_awvalid = 1'b0;

        s_axi_wdata  = 32'd0;
        s_axi_wstrb  = 4'd0;
        s_axi_wvalid = 1'b0;

        s_axi_bready = 1'b0;

        s_axi_araddr  = 12'd0;
        s_axi_arprot  = 3'd0;
        s_axi_arvalid = 1'b0;

        s_axi_rready = 1'b0;

        spi_miso = 1'b0;


        demo_stage = 4'd0;
        sweep_demo=0;
        demo_start_hz=0; demo_stop_hz=0; demo_step_hz=0; demo_cycles=0;
        expected_scale=0;

        // Current frequency is driven by the real DUT.

        amplitude_setting = 16'd1250;
        for (i=0; i<5; i=i+1) speed_frames[i]=0;

        manual_write_address = 8'd0;
        manual_write_data    = 16'd0;

        read_address = 8'd0;
        read_data    = 16'd0;

        bytes_written = 16'd0;

        spi_frame = 24'd0;

        dac_output_code = 16'd0;

        sweep_active = 1'b0;

        all_tests_passed = 1'b0;


        spi_rx_shift = 24'd0;
        spi_tx_shift = 24'd0;

        pending_read_data = 16'd0;

        spi_bit_count = 0;

        point_count = 0;

        sample_total = 0;

        peak_positive = 0;
        peak_negative = 0;

        manual_frame_count = 0;

        last_frequency = 32'd0;


        for (k = 0; k < 8; k = k + 1) begin

            dac_input_register[k] = 16'd0;

            dac_code_register[k] = 16'd0;

            dac_config_register[k] = 16'd0;

        end


        #200;

        @(negedge s_axi_aclk);

        s_axi_aresetn = 1'b1;

        // PS sets the requested speed BEFORE the first ADC frame.
        rd(8'h00,v); if(v!==32'h46524113) $fatal(1,"Wrong V2.3 register map ID");
        rd(8'h88,v); if(v!==1) $fatal(1,"ADC not awaiting PS boot");
        wr(8'h60,1,2); // Run must be rejected before verified boot.
        // Allow the MMCM/selected clock to stabilize first.
        rd(8'h84,v); while(v[2:0]!==3'b101) rd(8'h84,v);
        wr(8'h80,adc_boot_sel,0);
        rd(8'h84,v); while(v[2:0]!==3'b101) rd(8'h84,v);
        rd(8'h80,v); if(v!==adc_boot_sel) $fatal(1,"Preboot speed write failed");
        #500;
        if(adc_boot_frames!=0 || cs!==1) $fatal(1,"Unexpected ADC transaction before explicit start");
        adc_boot_requested=1;
        wr(8'h88,1,0);
        wr(8'h80,0,2); // Switching during boot must be rejected.
        if (expect_boot_fault) begin
            wait(fault === 1'b1);
            rd(8'h60,v);
            if (ready !== 1'b0 || v[2] !== 1'b0)
                $fatal(1,"ADC admitted acquisition or manual access after boot failure");
            if (adc_id_reads != (bad_boot_status ? 0 : 1))
                $fatal(1,"ADC boot reached the wrong validation stage");
            rd(8'h8c,v);
            if(!v[29] || v[15:0]!=(bad_boot_status ? 16'hc062 : 16'hc0f8))
                $fatal(1,"Incorrect diagnostic failure header %h",v);
            rd(8'h9c,v);
            if(v[18:16]!=(bad_boot_status ? 3'b011 : 3'b111))
                $fatal(1,"Incorrect diagnostic validation flags %h",v);
            rd(8'h90,v);
            if(v[23:8]!=(bad_boot_status ? 16'hffff : 16'h1338))
                $fatal(1,"Incorrect captured ADC failure word %h",v);
            $display("PASS ADC boot rejection and diagnostic capture: bad_status=%0d bad_id=%0d",
                     bad_boot_status, bad_boot_id);
            $finish;
        end


        // =====================================
        // STAGE 1: DAC INITIALIZATION
        // =====================================

        demo_stage = 4'd1;


        $display("");
        $display("STAGE 1: DAC INITIALIZATION");


        axi_read(STATUS,status_value);
        while(status_value[2] !== 1'b1) begin #1000; axi_read(STATUS,status_value); end
        if(dac_config_register[0]!==16'h0003 || dac_output_code!==16'h8000)
            $fatal(1,"DAC initialization mismatch");
        rd(8'h60,v); while(!v[2]) begin #500; rd(8'h60,v); end
        adc_boot_finished=1;
        rd(8'h88,v); if(v!==4) $fatal(1,"Verified boot status missing");
        rd(8'h98,v); if(v!==32'h20002000) $fatal(1,"Pre/post SYS_STATUS0 wrong %h",v);
        rd(8'h9c,v); if(v!==32'h00077338) $fatal(1,"PN2 word or validity wrong %h",v);
        if(adc_boot_frames<4) $fatal(1,"Missing boot frames");
        wr(8'h88,1,2); // No re-boot while configured; full reset required.
        $display("PASS 1 DAC initialization and ADC boot/idle at PS-selected speed %0d @ %0t",adc_boot_sel,$time);

        // Verify ADC selection is independent; return to 32 MHz for throughput test.
        wr(8'h80,2,0); rd(8'h84,v); while(!v[2]) rd(8'h84,v);
        rd(8'h80,v); if(v!=2) $fatal(1,"ADC speed select 16 MHz readback failed");
        axi_read(12'h04c,status_value); if(status_value!=0) $fatal(1,"DAC selection changed with ADC");
        wr(8'h80,0,0); rd(8'h84,v); while(!v[2]) rd(8'h84,v);
        rd(8'h80,v); if(v!=0) $fatal(1,"ADC speed select 32 MHz readback failed");
        // Restore the hardware application's selected speed. Optional original
        // 32 MHz sweep regression: add XSim plusarg adc_sweep_fast.
        if(!$test$plusargs("adc_sweep_fast")) begin
            wr(8'h80,adc_boot_sel,0); rd(8'h84,v); while(v[2:0]!==3'b101) rd(8'h84,v);
            rd(8'h80,v); if(v!==adc_boot_sel) $fatal(1,"ADC sweep speed restore failed");
        end
        $display("PASS independent ADC speed register selections");
        // Keep default DAC range and SPI speed; no optional configuration polling.
        demo_stage=3;
        amplitude_setting=1000;
        demo_start_hz=900; demo_stop_hz=1000; demo_step_hz=100; demo_cycles=1;
        axi_write(AMPLITUDE,1000);
        axi_write(START_FREQ,900000); axi_write(STOP_FREQ,1000000);
        axi_write(STEP_FREQ,100000); axi_write(NUM_CYCLES,1);
        wr(8'h60,1,0); wait(ready);
        rd(8'h4c,v);
        if(v<5000 || v>5950) $fatal(1,"Unexpected ADC pair period %0d",v);
        $display("PASS ADC configuration and sample pairs; period ticks=%0d",v);
        wait_ready(STATUS);
        demo_stage=4; sweep_active=1;
        axi_write(CONTROL,2); axi_write(CONTROL,1);
        wait(complete); @(negedge clk);
        if (!final_zero_seen || spi_frame !== 24'h408000 ||
            dac_output_code !== 16'h8000 || dac_voltage_mv_int !== 32'sd0 ||
            spi_cs_n !== 1'b1 || frame_total != final_zero_frame_count)
            $fatal(1,"Sweep completed without confirmed final DAC zero frame");
        $display("PASS final DAC zero before sweep_complete: frame=%h code=%h voltage=%0d mV",spi_frame,dac_output_code,dac_voltage_mv_int);
        sweep_active=0; demo_stage=5;
        if(start_count!=2 || end_count!=2) $fatal(1,"Cycle count mismatch");
        axi_read(STATUS,status_value);
        if(status_value[7:4]!=0 || !status_value[3]) $fatal(1,"Generator status %h",status_value);
        rd(8'h08,v); if(v!=2) $fatal(1,"Best result count %0d",v);
        for(i=0;i<2;i=i+1) begin
            wr(8'h10,i,0); rd(8'h14,v);
            if(v!=900000+i*100000) $fatal(1,"Wrong result frequency %d",v);
            rd(8'h20,flags); rd(8'h18,v); gain=$signed(v); rd(8'h1c,v); phase=$signed(v);
            $display("RESULT %0d: logN=%0d gain=%0d mdB phase=%0d mdeg flags=%h",i,flags[21:18],gain,phase,flags);
            if(!flags[31] || flags[21:18]!=4'd3 || gain < -7221 || gain > -4821 || phase < -42000 || phase > -18000)
                $fatal(1,"Invalid result or gain/phase outside smoke-test tolerance");
        end
        rd(8'h04,v); if(v[8] || v[5] || v[4]) $fatal(1,"Acquisition status fault %h",v);
        rd(8'h54,v); $display("Last frame-to-commit latency: %0.2f us",v/100.0);
        rd(8'h58,v); $display("Maximum frame-to-commit latency: %0.2f us",v/100.0);
        if(v>100000) $fatal(1,"Frame-to-commit deadline exceeded");
        $display("PASS nominal 36k integrated 900/1000 Hz sweep and FFT results");
        wr(8'h60,0,0);
        // Observe idle for 100 us: ten normal DAC sample intervals.
        #100000;
        if (dac_output_code !== 16'h8000 || dac_voltage_mv_int !== 32'sd0 ||
            frame_total != final_zero_frame_count || spi_cs_n !== 1'b1)
            $fatal(1,"DAC failed to remain at zero after sweep");
        $display("PASS DAC zero held for at least 100 us after sweep");
        demo_stage=6; all_tests_passed=1; #1000; $finish;
    end
    initial begin #20000000; $fatal(1,"Integrated watchdog timeout (20 ms)"); end
endmodule
