`timescale 1ns/1ps

// Board timing and Intel PLL are modeled. Exercise the real controller,
// calibration, CDC and loader against the template APS6404L protocol model.
module tb_mc_qpi #(
    parameter START_QPI=0,
    parameter real TACLK=5.5,
    parameter real SKEW=3.0,
    parameter MISS=0
);
    localparam BYTES=32;
    reg clk_sys=0, clk_ram=0, clk_cap=0, scanclk=0, pll_locked=0;
    always #14.097 clk_sys=~clk_sys;
    always #3.906 clk_ram=~clk_ram;
    always #10 scanclk=~scanclk;

    wire phase_en, updn;
    wire [4:0] cntsel;
    reg phase_done=1;
    real step=0;
    initial begin
        #1.171;
        forever begin
            clk_cap <= #(3.906+step) ~clk_cap;
            step=0;
            @(clk_cap);
        end
    end
    always @(posedge phase_en) begin
        if (cntsel !== 1 || !phase_done) $fatal(1,"bad DPS request");
        phase_done=0;
        step=updn ? 0.195 : -0.195;
        repeat(5) @(posedge scanclk);
        phase_done=1;
    end
    wire ce_n;
    wire [3:0] sio_out, sio_oe;
    tri0 [3:0] sio_in;
    wire #(SKEW) sclk=clk_ram;
    // Keep an undriven pin high impedance, avoiding a strong idle driver
    // while the controller is sending the first command nibble.
    for (genvar n=0;n<4;n=n+1)
        assign sio_in[n]=sio_oe[n] ? sio_out[n] : 1'bz;
    aps6404l_model #(.START_QPI(START_QPI), .TACLK_NS(TACLK), .IDLE_NS(4'hz),
                     .MISS_35(MISS)) chip(.sclk(sclk),.ce_n(ce_n),.sio(sio_in));

    reg download=0, host_wr=0;
    reg [26:0] host_addr=0;
    reg [7:0] host_data=0;
    wire host_wait, calibrated, verified, failed, active;
    wire [26:0] length;
    wire [63:0] cal_status;
    reg run_req_valid=0, run_req_write=0;
    reg [22:0] run_req_addr=0;
    reg [7:0] run_req_data=0;
    wire run_req_ready, run_rsp_valid, run_rsp_error;
    wire [7:0] run_rsp_data;
    mc_psram_stage12 #(.ROM_BYTES(BYTES),.CAL_WORDS(4),.CAL_PASSES(1)) dut(.*);

    task automatic access_byte(input bit wr,input [22:0] addr,input [7:0] data);
        begin
            @(negedge clk_sys);
            run_req_valid=1; run_req_write=wr; run_req_addr=addr; run_req_data=data;
            do @(posedge clk_sys); while (!run_req_ready);
            @(negedge clk_sys); run_req_valid=0;
            do @(negedge clk_sys); while (!run_rsp_valid);
            if (run_rsp_error !== 0 || (!wr && run_rsp_data !== data))
                $fatal(1,"runtime access %h got %h expected %h",addr,run_rsp_data,data);
        end
    endtask
    initial begin
        #5000000;
        $fatal(1,"watchdog status %h length %d",cal_status,length);
    end
    integer i;
    initial begin
        #107; pll_locked=1;
        wait(calibrated || failed);
        $display("QPI start=%d tACLK=%0.1f status=%h reset=%0d enter=%0d",START_QPI,TACLK,cal_status,chip.n_reset,chip.n_qpien);
        if (MISS) begin
            if (calibrated !== 0 || failed !== 1) $fatal(1,"failed init accepted");
            @(negedge clk_sys); download=1; host_wr=1;
            repeat(5) @(negedge clk_sys);
            if (host_wait !== 0 || verified !== 0) $fatal(1,"failed init blocked host");
            $display("PASS failed QPI initialization");
            $finish;
        end
        if (calibrated !== 1 || failed !== 0 || !chip.qpi || !cal_status[9:0])
            $fatal(1,"calibration failed");
        @(negedge clk_sys); download=1;
        for(i=0;i<BYTES;i=i+1) begin
            @(negedge clk_sys); host_wr=1; host_addr=i; host_data=8'ha5 ^ i;
            @(negedge clk_sys); host_wr=0;
            while(host_wait) @(negedge clk_sys);
            if(failed !== 0 || chip.mem[i] !== host_data)
                $fatal(1,"byte %0d memory %h expected %h",i,chip.mem[i],host_data);
        end
        download=0;
        wait(verified || failed);
        if (verified !== 1 || length !== BYTES || failed !== 0) $fatal(1,"CRC failed");
        access_byte(0,0,8'ha5);
        access_byte(1,23'h400001,8'hca);
        access_byte(0,23'h400001,8'hca);
        access_byte(0,1,8'ha4);
        if (chip.tsp_fails || chip.thd_fails) $fatal(1,"setup or hold violation");
        @(negedge clk_sys); pll_locked=0;
        @(negedge clk_sys);
        if (verified !== 0 || calibrated !== 0 || run_req_ready !== 0) $fatal(1,"lock loss");
        $display("PASS QPI calibration, load, CRC, runtime RAM and lock loss");
        $finish;
    end
endmodule
