// SPDX-License-Identifier: GPL-3.0-or-later
// Commodore TAP upload/prefetch. One outstanding memory transaction at a time.
// The upstream c1530 uses a normal (non-show-ahead) FIFO. Its 21 header
// reads prime the first payload byte; one synthetic byte at EOF lets it
// finish the final real pulse without reading uninitialized DDR memory.
module tap_buffer
(
	input         clk,
	input         reset,
	input         unload,
	input         download,
	input         host_wr,
	input  [26:0] host_addr,
	input   [7:0] host_data,
	output        host_wait,
	input         autoplay_enable,
	output reg    autoplay = 0,
	output reg [1:0] tap_version = 0,
	output        loaded,
	output [24:0] mem_addr,
	output  [7:0] mem_din,
	output        mem_we,
	output        mem_rd,
	input   [7:0] mem_dout,
	input         mem_ready,
	output        fifo_reset,
	input         fifo_full,
	input         fifo_error,
	output reg [7:0] fifo_data = 0,
	output reg    fifo_wrreq = 0
);

localparam [26:0] CAPACITY = 27'h2000000; // 32 MiB
localparam [25:0] HEADER_BYTES = 26'd20;
reg [25:0] tape_size = 0;
reg [25:0] play_addr = 0; // includes locally generated EOF byte
reg download_d = 0;
reg loading_d = 0;
reg bad_image = 0;
reg pending = 0;
reg inflight = 0;
reg read_pending = 0;
reg [24:0] write_addr = 0;
reg [7:0] write_data = 0;
reg fifo_error_q = 0;

wire loading = download || pending || inflight;
wire new_download = download && !download_d;
wire can_prefetch = !fifo_reset && loaded && !fifo_full &&
                    !read_pending && !fifo_wrreq;
wire [25:0] expected_addr = new_download ? 26'd0 : tape_size;

// Rejected bytes are acknowledged to the host but never sent to DDR.
// Do not overwrite an outstanding host byte or alias an out-of-range file.
assign host_wait = pending || inflight || (download && host_wr);
assign mem_we = pending && !inflight && mem_ready && !reset && !unload;
assign mem_rd = can_prefetch && mem_ready && (play_addr < tape_size);
assign mem_addr = mem_we ? write_addr : play_addr[24:0];
assign mem_din = write_data;
assign loaded = !reset && !unload && !loading && !bad_image &&
                !fifo_error_q && (tape_size > HEADER_BYTES);
// Register the sticky player error before applying asynchronous FIFO reset.
assign fifo_reset = reset || unload || loading || bad_image || fifo_error_q;

always @(posedge clk) begin
	download_d <= download;
	loading_d <= loading;
	fifo_error_q <= fifo_error && !reset;
	autoplay <= 0;
	fifo_wrreq <= 0;

	if(reset || unload) begin
		tape_size <= 0;
		tap_version <= 0;
		bad_image <= 0;
		pending <= 0;
		inflight <= 0;
		loading_d <= 0;
	end
	else begin
		if(new_download) begin
			tape_size <= 0;
			tap_version <= 0;
			bad_image <= 0;
		end
		else if(fifo_error_q && !loading) begin
			tape_size <= 0;
		end

		if(mem_we) begin
			pending <= 0;
			inflight <= 1;
		end
		if(inflight && mem_ready) inflight <= 0;

		if(download && host_wr && (!bad_image || new_download)) begin
			if(host_addr >= CAPACITY || host_addr != {1'b0,expected_addr} ||
			   pending || inflight || (host_addr == 27'd12 && host_data > 8'd2)) begin
				bad_image <= 1;
			end
			else begin
				write_addr <= host_addr[24:0];
				write_data <= host_data;
				pending <= 1;
				tape_size <= {1'b0,host_addr[24:0]} + 26'd1;
				if(host_addr == 27'd12) tap_version <= host_data[1:0];
			end
		end

		// Start playback only after the final DDR write has completed.
		if(loading_d && !loading && loaded && autoplay_enable) autoplay <= 1;
	end

	if(fifo_reset) begin
		play_addr <= 0;
		read_pending <= 0;
	end
	else if(read_pending) begin
		if(mem_ready && !fifo_full) begin
			fifo_data <= mem_dout;
			fifo_wrreq <= 1;
			play_addr <= play_addr + 26'd1;
			read_pending <= 0;
		end
	end
	else if(mem_rd) begin
		read_pending <= 1;
	end
	else if(can_prefetch && play_addr == tape_size) begin
		// Local look-ahead byte, including at the full 32 MiB boundary.
		fifo_data <= 0;
		fifo_wrreq <= 1;
		play_addr <= play_addr + 26'd1;
	end
end

endmodule
