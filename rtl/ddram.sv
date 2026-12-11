//
// ddram.v
//
// DE10-nano DDR3 memory interface
//
// Copyright (c) 2017 Sorgelig
//
//
// This source file is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published
// by the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version. 
//
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of 
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the 
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License 
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//
// ------------------------------------------
//

// Single outstanding byte access to a 64-bit Avalon-MM DDR port.
module ddram #(
	parameter [31:0] BASE = 32'h30000000
)(
	input         reset,
	input         DDRAM_CLK,
	input         DDRAM_BUSY,
	output  [7:0] DDRAM_BURSTCNT,
	output [28:0] DDRAM_ADDR,
	input  [63:0] DDRAM_DOUT,
	input         DDRAM_DOUT_READY,
	output        DDRAM_RD,
	output [63:0] DDRAM_DIN,
	output  [7:0] DDRAM_BE,
	output        DDRAM_WE,

	input  [24:0] addr,
	output reg [7:0] dout,
	input   [7:0] din,
	input         we,
	input         rd,
	output        ready
);

localparam [1:0] IDLE = 0, WRITE_CMD = 1, READ_CMD = 2, READ_DATA = 3;
reg [1:0] state = IDLE;
reg [24:0] request_addr;
reg  [7:0] request_data;

reg [21:0] cache_tag;
reg [63:0] cache_data;
reg        cache_valid = 0;

assign DDRAM_BURSTCNT = 1;
assign DDRAM_ADDR = BASE[31:3] + {7'd0, request_addr[24:3]};
assign DDRAM_BE = DDRAM_WE ? (8'd1 << request_addr[2:0]) : 8'hff;
assign DDRAM_RD = state == READ_CMD;
assign DDRAM_WE = state == WRITE_CMD;
assign DDRAM_DIN = {8{request_data}};
assign ready = state == IDLE;

always @(posedge DDRAM_CLK) begin
	if (reset) begin
		state <= IDLE;
		cache_valid <= 0;
	end else begin
		case (state)
			IDLE: begin
				if (we) begin
					request_addr <= addr;
					request_data <= din;
					cache_valid <= 0;
					state <= WRITE_CMD;
				end else if (rd) begin
					if (cache_valid && cache_tag == addr[24:3])
						dout <= cache_data[{addr[2:0], 3'b000} +: 8];
					else begin
						request_addr <= addr;
						state <= READ_CMD;
					end
				end
			end
			WRITE_CMD: if (!DDRAM_BUSY) state <= IDLE;
			READ_CMD: if (!DDRAM_BUSY) state <= READ_DATA;
			READ_DATA: ;
		endcase

		// Avalon read responses are independent of waitrequest and can
		// arrive in the command acceptance cycle.
		if (DDRAM_DOUT_READY && (state == READ_DATA || (state == READ_CMD && !DDRAM_BUSY))) begin
			dout <= DDRAM_DOUT[{request_addr[2:0], 3'b000} +: 8];
			cache_tag <= request_addr[24:3];
			cache_data <= DDRAM_DOUT;
			cache_valid <= 1;
			state <= IDLE;
		end
	end
end

endmodule
