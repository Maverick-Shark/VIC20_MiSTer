`timescale 1ns/1ps
`include "ch96/memory.vh"

module tb_tape;
	reg clk = 0;
	always #5 clk = !clk;

	reg reset = 1, eject = 0, finished = 0, no_autoplay = 0;
	reg download = 0, host_wr = 0, fifo_full = 0;
	reg [26:0] host_addr;
	reg [7:0] host_data;
	wire host_wait, restart, autoplay, loaded, fifo_wr;
	wire [1:0] version;
	wire [7:0] fifo_data, mem_din, mem_dout;
	wire mem_we, mem_rd, mem_ready;
	wire [24:0] mem_addr;

	vic20_tape tape (.*);
	wire [28:0] bus_addr;
	wire [63:0] bus_din;
	wire [7:0] be, burst;
	wire rd, wr;
	reg [63:0] memory [0:3];
	reg [63:0] response;
	reg response_valid = 0;
	reg hold_response = 0;
	reg force_busy = 0;
	integer cycle = 0;
	wire busy = force_busy || (cycle % 5 == 2) || response_valid;
	wire [28:0] word_offset = bus_addr - (`CH96_TAP_BASE >> 3);

	ddram #(.BASE(`CH96_TAP_BASE)) ddr (
		.reset(reset), .DDRAM_CLK(clk), .DDRAM_BUSY(busy),
		.DDRAM_BURSTCNT(burst), .DDRAM_ADDR(bus_addr), .DDRAM_DOUT(response),
		.DDRAM_DOUT_READY(response_valid && !hold_response), .DDRAM_RD(rd),
		.DDRAM_DIN(bus_din), .DDRAM_BE(be), .DDRAM_WE(wr),
		.addr(mem_addr), .dout(mem_dout), .din(mem_din),
		.we(mem_we), .rd(mem_rd), .ready(mem_ready)
	);

	integer writes = 0, reads = 0, consumed = 0;
	reg [7:0] received [0:63];
	always @(posedge clk) begin
		cycle <= cycle + 1;
		if (!hold_response) response_valid <= 0;
		if (rd || wr) begin
			if (burst !== 1 || (rd && wr) || word_offset > 29'h3fffff)
				$fatal(1, "invalid DDR transaction at %h", bus_addr);
		end
		if (!busy && wr) begin
			writes <= writes + 1;
			for (integer i = 0; i < 8; i++)
				if (be[i] && word_offset < 4)
					memory[word_offset][8*i+:8] <= bus_din[8*i+:8];
		end
		if (!busy && rd) begin
			if (be !== 8'hff || word_offset >= 4) $fatal(1, "unexpected DDR read");
			reads <= reads + 1;
			response <= memory[word_offset];
			response_valid <= 1;
		end
		if (fifo_wr) begin
			if (fifo_full || restart) $fatal(1, "write into unavailable FIFO");
			received[consumed] <= fifo_data;
			consumed <= consumed + 1;
		end
	end

	task send(input [26:0] addr, input [7:0] data);
		@(negedge clk);
		host_addr = addr;
		host_data = data;
		host_wr = 1;
		#1;
		if (!host_wait) $fatal(1, "missing host backpressure");
		@(negedge clk);
		host_wr = 0;
		while (host_wait) @(negedge clk);
	endtask

	task stop_download(input expected_loaded, input expected_autoplay);
		@(negedge clk);
		download = 0;
		@(negedge clk);
		if (loaded !== expected_loaded || autoplay !== expected_autoplay)
			$fatal(1, "bad mount or autoplay state");
	endtask

	initial begin
		repeat (3) @(negedge clk);
		reset = 0;
		download = 1;
		for (integer i = 0; i < 25; i++) send(i, i == 12 ? 2 : 8'h80 + i);
		fifo_full = 1;
		stop_download(1, 1);
		repeat (10) @(negedge clk);
		if (reads != 0 || version != 2 || writes != 25) $fatal(1, "incorrect load");
		fifo_full = 0;
		wait (consumed == 26);
		repeat (4) @(negedge clk);
		for (integer i = 0; i < 25; i++)
			if (received[i] !== (i == 12 ? 8'd2 : 8'(8'h80 + i))) $fatal(1, "payload mismatch at %0d", i);
		if (received[25] !== 0 || consumed != 26 || reads != 4)
			$fatal(1, "bad EOF, padding, or cache behavior");
		finished = 1;
		@(negedge clk);
		finished = 0;
		repeat (2) @(negedge clk);
		if (loaded) $fatal(1, "finished TAP left mounted");

		download = 1;
		send(0, 0);
		send(27'h2000000, 8'hff);
		send(1, 8'hdd);
		stop_download(0, 0);
		if (writes != 26) $fatal(1, "oversize offset wrapped into the TAP window");

		download = 1;
		send(0, 0);
		send(2, 8'hdd);
		stop_download(0, 0);
		if (writes != 27) $fatal(1, "sparse upload was accepted");

		download = 1;
		for (integer i = 0; i <= 12; i++) send(i, i == 12 ? 3 : 0);
		stop_download(0, 0);
		if (writes != 39) $fatal(1, "unsupported version was accepted");

		download = 1;
		no_autoplay = 1;
		for (integer i = 0; i < 21; i++) send(i, 0);
		hold_response = 1;
		stop_download(1, 0);
		wait (response_valid);
		@(negedge clk);
		eject = 1;
		@(negedge clk);
		eject = 0;
		download = 1;
		// Transfer begins while the previous tape's read is still pending.
		fork
			send(0, 8'h5a);
			begin
				repeat (8) @(negedge clk);
				hold_response = 0;
			end
		join
		stop_download(0, 0);
		if (consumed != 26 || memory[0][7:0] !== 8'h5a)
			$fatal(1, "stale tape byte or dropped write");

		$display("PASS TAP transfer, cache, EOF, backpressure, malformed files and eject");
		$finish;
	end

	initial begin
		#200000;
		$fatal(1, "timeout");
	end
endmodule
