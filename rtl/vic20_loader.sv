// Configuration-port writes for PRG, CRT, CTn and VIC-20 boot ROM downloads.
module vic20_loader (
	input clk,
	input reset,
	input download,
	input [15:0] file_index,
	input [7:0] extension,
	input host_wr,
	input [26:0] host_addr,
	input [7:0] host_data,
	output reg [15:0] mem_addr,
	output reg [7:0] mem_data,
	output reg mem_wr = 0,
	output reg [4:0] cart_blocks = 0
);

wire prg = file_index == 16'h01;
wire crt = file_index == 16'h41;
wire raw_cart = file_index == 16'h81;
wire rom = file_index == 16'h06;

reg active = 0;
reg rejected = 0;
reg [26:0] expected = 0;
reg [15:0] address = 0;
reg has_prg_data = 0;
reg [3:0] pointer_step = 0;

wire [7:0] suffix = extension & 8'hdf;
wire numeric_cart = extension >= "2" && extension <= "9";
wire letter_cart = suffix == "A" || suffix == "B";
wire [3:0] raw_bank = letter_cart ? suffix[3:0] + 4'd9 : extension[3:0];
wire [15:0] target = active ? address : {raw_bank, 12'd0};
wire [15:0] limit = prg ? 16'ha000 : 16'hc000;

function [4:0] cartridge_block(input [15:0] addr);
	case (addr[15:13])
		0: cartridge_block = (addr >= 16'h0400 && addr < 16'h1000) ? 5'b00001 : 5'b0;
		1: cartridge_block = 5'b00010;
		2: cartridge_block = 5'b00100;
		3: cartridge_block = 5'b01000;
		5: cartridge_block = 5'b10000;
		default: cartridge_block = 0;
	endcase
endfunction

always @(posedge clk) begin
	active <= download;
	mem_wr <= 0;

	if (reset) begin
		rejected <= download;
		cart_blocks <= 0;
		pointer_step <= 0;
	end else if (download) begin
		pointer_step <= 0;
		if (!active) begin
			rejected <= raw_cart && !(numeric_cart || letter_cart);
			expected <= 0;
			has_prg_data <= 0;
			if (raw_cart) address <= {raw_bank, 12'd0};
		end

		if (host_wr && (!active || !rejected) && (prg || crt || raw_cart)) begin
			if (host_addr != (active ? expected : 27'd0) ||
			    (raw_cart && !(numeric_cart || letter_cart))) begin
				rejected <= 1;
			end else begin
				expected <= host_addr + 1'b1;
				if (!raw_cart && host_addr == 0) address[7:0] <= host_data;
				else if (!raw_cart && host_addr == 1) address[15:8] <= host_data;
				else if (target < limit) begin
					address <= target + 1'b1;
					if (prg || |cartridge_block(target)) begin
						mem_addr <= target;
						mem_data <= host_data;
						mem_wr <= 1;
						if (prg) has_prg_data <= 1;
						else cart_blocks <= cart_blocks | cartridge_block(target);
					end
				end
			end
		end
	end else if (active && prg && !rejected && has_prg_data) begin
		pointer_step <= 1;
	end else if (pointer_step != 0) begin
		pointer_step <= pointer_step + 1'b1;
		mem_data <= pointer_step[1] ? address[15:8] : address[7:0];
		mem_wr <= pointer_step[0];
		case (pointer_step)
			1:  mem_addr <= 16'h002d;
			3:  mem_addr <= 16'h002e;
			5:  mem_addr <= 16'h002f;
			7:  mem_addr <= 16'h0030;
			9:  mem_addr <= 16'h0031;
			11: mem_addr <= 16'h0032;
			13: mem_addr <= 16'h00ae;
			15: mem_addr <= 16'h00af;
			default: ;
		endcase
	end

	// The host can load the system ROM during startup reset.
	if (download && rom && host_wr && host_addr >= 27'h4000 && host_addr < 27'h8000) begin
		mem_addr <= host_addr[15:0] + 16'h8000;
		mem_data <= host_data;
		mem_wr <= 1;
	end
end

endmodule
