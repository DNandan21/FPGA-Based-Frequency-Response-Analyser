`timescale 1ns/1ps
// Focused selection-only test. Compile with fra_sync_controller.v and
// the existing frac_divider.v. Full capture/FFT still needs integrated TB.
module tb_fra_adaptive_n;
    reg clk=0;
    always #5 clk=~clk;
    reg rst_n=0, cycle_start=0;
    reg [31:0] period_ticks=0, pair_ticks=0, tick=0;
    always @(posedge clk) begin
        if(!rst_n) tick<=0;
        else tick<=tick+1;
    end

    fra_sync_controller dut(
        .clk(clk), .rst_n(rst_n),
        .gen_cycle_start(cycle_start), .gen_cycle_end(1'b0),
        .gen_freq_mhz(32'd0), .gen_period_ticks(period_ticks),
        .gen_cycle_index(16'd0), .gen_last_cycle(1'b0),
        .tick(tick), .pair_time(32'd0), .pair_period(pair_ticks),
        .pair_valid(1'b0), .adc_ready(1'b1), .adc_fault(1'b0),
        .tcmd(24'sd0), .feedback(24'sd0),
        .gain_t(3'd0), .gain_f(3'd0),
        .mode_t_diff(1'b0), .mode_f_diff(1'b0),
        .frame_take(1'b0), .frame_release(1'b0), .release_bank(1'b0)
    );

    task check;
        input [31:0] p, a;
        input [10:0] expected_n;
        input expected_possible;
        begin
            @(negedge clk); rst_n=0; cycle_start=0;
            repeat(3) @(negedge clk);
            period_ticks=p; pair_ticks=a; rst_n=1;
            @(negedge clk); cycle_start=1;
            @(negedge clk); cycle_start=0;
            repeat(7) @(negedge clk);
            if(dut.n!==expected_n || dut.possible!==expected_possible ||
               dut.step_ticks!==(p/expected_n))
                $fatal(1,"FAIL: period=%0d pair=%0d N=%0d expected=%0d possible=%b expected=%b",
                    p,a,dut.n,expected_n,dut.possible,expected_possible);
            $display("PASS period=%0d pair=%0d N=%0d possible=%b grid_step=%0d",
                p,a,dut.n,dut.possible,dut.step_ticks);
        end
    endtask

    initial begin
        // 53.44 us pair period, 3 us margin, all transition boundaries.
        // Check boundary -1 / boundary for each power of 2 above N=8.
        check(15411882,5344,512,1);
        check(15411883,5344,1024,1);
        check(7705941,5344,256,1);
        check(7705942,5344,512,1);
        check(3852970,5344,128,1);
        check(3852971,5344,256,1);
        check(1926485,5344,64,1);
        check(1926486,5344,128,1);
        check(963242,5344,32,1);
        check(963243,5344,64,1);
        check(481621,5344,16,1);
        check(481622,5344,32,1);
        check(240810,5344,8,1);
        check(240811,5344,16,1);
        // 1 kHz minimum-N fallback with both measured pair periods.
        check(100000,5344,8,1);
        check(100000,5857,8,1);
        check(100000,5950,8,1);
        check(100000,5951,8,0);
        check(100000,0,8,0);
        $display("PASS: 75 percent transitions and N=8 hard feasibility");
        $finish;
    end
endmodule
