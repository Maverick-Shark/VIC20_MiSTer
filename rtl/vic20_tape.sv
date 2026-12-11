// Transfers one TAP image at a time between the host, DDR and the cassette FIFO.
module vic20_tape (
	input clk,
	input reset,
	input eject,
	input finished,
	input no_autoplay,
	input download,
	input host_wr,
	input [26:0] host_addr,
	input [7:0] host_data,
	output host_wait,
	output reg [1:0] version = 0,
	output restart,
	output reg autoplay = 0,
	output reg loaded = 0,
	output mem_we,
	output mem_rd,
	output [24:0] mem_addr,
	output reg [7:0] mem_din,
	input [7:0] mem_dout,
	input mem_ready,
	input fifo_full,
	output fifo_wr,
	output [7:0] fifo_data
);

localparam [26:0] CAPACITY = 27'h2000000;
reg was_downloading = 0;
reg rejected = 0;
reg [25:0] length = 0;
reg [25:0] position = 0;
reg pending_write = 0;
reg writing = 0;
reg pending_read = 0;
reg padded = 0;
reg end_of_tape = 0;

assign restart = reset || eject || download || end_of_tape;
assign host_wait = download && (host_wr || pending_write || writing);
assign mem_we = download && !reset && !eject && pending_write && mem_ready;
assign mem_rd = !restart && loaded && !pending_read && !fifo_full &&
                position < length && mem_ready;
assign mem_addr = download ? length[24:0] : position[24:0];

// The non-showahead FIFO feeds the decoder's current byte. One extra
// FIFO byte lets it consume the final real byte without reading past EOF.
wire padding = !pending_read && position == length && !padded;
assign fifo_wr = !restart && loaded && !fifo_full &&
                 ((pending_read && mem_ready) || padding);
assign fifo_data = padding ? 8'h00 : mem_dout;

always @(posedge clk) begin
	was_downloading <= download;
	autoplay <= 0;
	end_of_tape <= finished;

	if (reset || eject || end_of_tape) begin
		loaded <= 0;
		pending_write <= 0;
		writing <= 0;
		pending_read <= 0;
		position <= 0;
		padded <= 0;
		rejected <= download;
	end else if (download) begin
		loaded <= 0;
		position <= 0;
		pending_read <= 0;
		padded <= 0;

		if (!was_downloading) begin
			rejected <= 0;
			length <= 0;
			version <= 0;
		end
		if (host_wr && (!was_downloading || !rejected)) begin
			if (host_addr >= CAPACITY ||
			    host_addr != (was_downloading ? {1'b0, length} : 27'd0) ||
			    pending_write || writing || (host_addr == 12 && host_data > 2))
				rejected <= 1;
			else begin
				mem_din <= host_data;
				pending_write <= 1;
				if (host_addr == 12) version <= host_data[1:0];
			end
		end
		if (mem_we) begin
			pending_write <= 0;
			writing <= 1;
			length <= length + 1'b1;
		end
		if (writing && mem_ready) writing <= 0;
	end else if (was_downloading) begin
		loaded <= !rejected && !pending_write && !writing && length > 20;
		autoplay <= !rejected && !pending_write && !writing && length > 20 && !no_autoplay;
		pending_write <= 0;
		writing <= 0;
	end else begin
		if (mem_rd) pending_read <= 1;
		if (fifo_wr) begin
			if (padding) padded <= 1;
			else begin
				position <= position + 1'b1;
				pending_read <= 0;
			end
		end
	end
end

endmodule
