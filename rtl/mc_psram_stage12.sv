// Single-chip PSRAM backend: verified ROM loader and optional CPU client.
module mc_psram_stage12 #(
    parameter integer PHASE_STEPS = 20,
    parameter [26:0] ROM_BYTES = 27'h200000,
    parameter integer CAL_WORDS = 16,
    parameter integer CAL_PASSES = 4,
    parameter [4:0] CAP_COUNTER = 5'd1
)(
    input wire clk_sys, clk_ram, clk_cap, scanclk, pll_locked,
    input wire phase_done,
    output wire phase_en, updn,
    output wire [4:0] cntsel,
    output wire ce_n,
    output wire [3:0] sio_out, sio_oe,
    input wire [3:0] sio_in,
    input wire download, host_wr,
    input wire [26:0] host_addr,
    input wire [7:0] host_data,
    output wire host_wait,
    output wire calibrated, verified, failed, active,
    output wire [26:0] length,
    output wire [63:0] cal_status,
    input wire run_req_valid, run_req_write,
    input wire [22:0] run_req_addr,
    input wire [7:0] run_req_data,
    output wire run_req_ready, run_rsp_valid, run_rsp_error,
    output wire [7:0] run_rsp_data
);
    (* async_reg = "true", preserve *) reg [1:0] sys_release = 0, ram_release = 0;
    always @(posedge clk_sys or negedge pll_locked)
        if (!pll_locked) sys_release <= 0; else sys_release <= {sys_release[0],1'b1};
    always @(posedge clk_ram or negedge pll_locked)
        if (!pll_locked) ram_release <= 0; else ram_release <= {ram_release[0],1'b1};
    wire sys_reset_n = sys_release[1], ram_reset_n = ram_release[1];
    wire p_ready;
    wire [15:0] p_dout;
    wire [22:0] cal_addr, p_addr;
    wire [1:0] cal_wtbt;
    wire [15:0] cal_din;
    wire cal_rd, cal_we, p_rd, p_we;
    wire [7:0] p_data;
    wire cal_busy, cal_done, cal_fail, dps_err, port_fault, source_fault;
    wire [2:0] cap_c;
    wire dps_req, dps_up, dps_ack;
    (* async_reg = "true", preserve *) reg dps_err_meta, dps_err_sync;
    reg [26:0] cal_timer;
    reg cal_timeout;
    always @(posedge clk_ram or negedge ram_reset_n) begin
        if (!ram_reset_n) begin
            dps_err_meta <= 0; dps_err_sync <= 0; cal_timer <= 0; cal_timeout <= 0;
        end else begin
            dps_err_meta <= dps_err; dps_err_sync <= dps_err_meta;
            if (!cal_done && !cal_timeout) begin
                if (&cal_timer) cal_timeout <= 1;
                else cal_timer <= cal_timer + 1'b1;
            end
        end
    end
    // Template status bit 54 is the sticky phase-step timeout.
    wire cal_error = cal_fail || dps_err_sync || cal_status[54] || cal_timeout ||
                     (cal_done && cal_status[62:55] == 8'd0);
    wire usable = cal_done && !cal_busy && !cal_error && !port_fault;
    (* async_reg = "true", preserve *) reg cal_meta, cal_sync;
    (* async_reg = "true", preserve *) reg fail_meta, fail_sync;
    always @(posedge clk_sys or negedge sys_reset_n) begin
        if (!sys_reset_n) begin cal_meta<=0; cal_sync<=0; fail_meta<=0; fail_sync<=0; end
        else begin
            cal_meta <= usable; cal_sync <= cal_meta;
            fail_meta <= cal_error || port_fault; fail_sync <= fail_meta;
        end
    end
    assign calibrated = sys_reset_n && cal_sync && !source_fault;
    wire loader_failed;
    assign failed = fail_sync || loader_failed || source_fault;
    psram psram1 (
        .clk(clk_ram), .reset(!ram_reset_n), .init(!ram_reset_n),
        .ce_n(ce_n), .sio_out(sio_out), .sio_oe(sio_oe), .sio_in(sio_in),
        .clk_cap(clk_cap), .cap_sel(cap_c),
        .addr(cal_busy ? cal_addr : p_addr),
        .wtbt(cal_busy ? cal_wtbt : 2'b00),
        .rd(cal_busy ? cal_rd : p_rd), .we(cal_busy ? cal_we : p_we),
        .din(cal_busy ? cal_din : {8'b0,p_data}),
        .dout(p_dout), .ready(p_ready), .qvalid(), .qbyte()
    );
    reg clk_det = 0;
    always @(posedge clk_cap) clk_det <= clk_ram;
    psram_cal3 #(.CHIPS(1), .BASE_ADDR(23'h7ff000), .S(PHASE_STEPS), .N_WORDS(CAL_WORDS), .PASSES(CAL_PASSES)) cal (
        .clk(clk_ram), .rst_n(ram_reset_n), .recal(1'b0),
        .ready1(p_ready), .dout1(p_dout), .rd1(cal_rd), .we1(cal_we),
        .ready2(1'b0), .dout2(16'b0), .rd2(), .we2(),
        .addr(cal_addr), .wtbt(cal_wtbt), .din(cal_din), .cap_c(cap_c),
        .dps_req_tgl(dps_req), .dps_req_up(dps_up), .dps_done_tgl(dps_ack),
        .dps_err(dps_err_sync), .clk_det(clk_det), .busy(cal_busy),
        .done(cal_done), .fail(cal_fail), .status(cal_status)
    );
    psram_dps #(.CNTSEL(CAP_COUNTER)) dps (
        .scanclk(scanclk), .rst_n(ram_reset_n), .req_tgl(dps_req),
        .req_up(dps_up), .done_tgl(dps_ack), .err(dps_err),
        .phase_en(phase_en), .updn(updn), .cntsel(cntsel), .phase_done(phase_done)
    );
    wire req_valid, req_ready, req_write, rsp_valid, rsp_error;
    wire [22:0] req_addr;
    wire [7:0] req_data, rsp_data;
    wire load_req_valid, load_req_write;
    wire [22:0] load_req_addr;
    wire [7:0] load_req_data;
    wire select_run = run_req_valid && !download && !active && verified &&
                      calibrated && !load_req_valid;
    reg owner_run;
    always @(posedge clk_sys or negedge sys_reset_n)
        if (!sys_reset_n) owner_run <= 0;
        else if (req_valid && req_ready) owner_run <= select_run;
    assign req_valid = load_req_valid || select_run;
    assign req_write = select_run ? run_req_write : load_req_write;
    assign req_addr = select_run ? run_req_addr : load_req_addr;
    assign req_data = select_run ? run_req_data : load_req_data;
    assign run_req_ready = select_run && req_ready;
    assign run_rsp_valid = owner_run && rsp_valid;
    assign run_rsp_error = rsp_error;
    assign run_rsp_data = rsp_data;
    mc_psram_mailbox transport (
        .sys_clk(clk_sys), .ram_clk(clk_ram), .sys_reset_n(sys_reset_n),
        .ram_reset_n(ram_reset_n), .req_valid(req_valid), .req_write(req_write),
        .req_addr(req_addr), .req_data(req_data), .req_ready(req_ready),
        .rsp_valid(rsp_valid), .rsp_error(rsp_error), .rsp_data(rsp_data),
        .allowed(usable), .p_ready(p_ready), .p_dout(p_dout), .p_addr(p_addr),
        .p_data(p_data), .p_rd(p_rd), .p_we(p_we), .fault(port_fault), .source_fault(source_fault)
    );
    mc_rom_loader #(.ROM_BYTES(ROM_BYTES)) loader (
        .clk(clk_sys), .reset_n(sys_reset_n), .available(calibrated),
        .download(download), .host_wr(host_wr), .host_addr(host_addr),
        .host_data(host_data), .host_wait(host_wait), .verified(verified),
        .failed(loader_failed), .active(active), .length(length),
        .req_valid(load_req_valid), .req_write(load_req_write), .req_addr(load_req_addr),
        .req_data(load_req_data), .req_ready(req_ready && !select_run), .rsp_valid(rsp_valid && !owner_run),
        .rsp_error(rsp_error), .rsp_data(rsp_data)
    );
endmodule
