`timescale 1ns/1ps

module tb_loading;
	reg clk = 0;
	always #5 clk = !clk;

	reg reset = 1, download = 0, host_wr = 0;
	reg [15:0] file_index;
	reg [7:0] file_extension, host_data;
	reg [26:0] host_addr;
	wire [15:0] mem_addr;
	wire [7:0] mem_data;
	wire mem_wr;
	wire [4:0] cart_blocks;

	vic20_loader loader (.extension(file_extension), .*);

	integer writes = 0;
	reg [7:0] memory [0:65535];
	always @(posedge clk) if (mem_wr) begin
		writes <= writes + 1;
		memory[mem_addr] <= mem_data;
	end

	reg [3:0] addr_a = 0, addr_b = 0;
	reg [7:0] data_a = 0, data_b = 0;
	reg wren_a = 0, wren_b = 0;
	wire [7:0] q_a, q_b;
	iecdrv_mem #(8, 4) drive_ram (
		.clock_a(clk), .address_a(addr_a), .data_a(data_a), .wren_a(wren_a), .q_a(q_a),
		.clock_b(clk), .address_b(addr_b), .data_b(data_b), .wren_b(wren_b), .q_b(q_b)
	);

	reg disk_reset = 1, gcr_mode = 0, sd_ack = 0, save_track = 0;
	reg [6:0] track = 34;
	wire [31:0] sd_lba;
	wire [5:0] sd_blk_cnt;
	wire sd_rd, sd_wr, busy;
	c1541_track disk (.reset(disk_reset), .change(1'b0), .*);

	task send(input [26:0] addr, input [7:0] data);
		host_addr = addr;
		host_data = data;
		host_wr = 1;
		@(negedge clk);
	endtask

	task end_file;
		host_wr = 0;
		download = 0;
		repeat (20) @(negedge clk);
	endtask

	task ack;
		@(negedge clk);
		sd_ack = 1;
		repeat (2) @(negedge clk);
		sd_ack = 0;
		repeat (2) @(negedge clk);
	endtask

	initial begin
		repeat (6) @(negedge clk);
		reset = 0;
		file_index = 1;
		download = 1;
		send(0, 8'hfe);
		send(1, 8'h9f);
		send(2, 8'h11);
		send(3, 8'h23);
		send(4, 8'hff);
		end_file;
		if (writes != 10 || memory['h9ffe] !== 8'h11 || memory['h9fff] !== 8'h23 ||
		    memory['h2d] !== 0 || memory['h2e] !== 8'ha0 ||
		    memory['h2f] !== 0 || memory['h30] !== 8'ha0 ||
		    memory['h31] !== 0 || memory['h32] !== 8'ha0 ||
		    memory['hae] !== 0 || memory['haf] !== 8'ha0)
			$fatal(1, "PRG data, limit, or end pointers");

		download = 1;
		send(0, 8'h01);
		send(1, 8'h10);
		end_file;
		download = 1;
		send(1, 8'h20);
		send(2, 8'hbd);
		end_file;
		if (writes != 10) $fatal(1, "missing or empty PRG header");

		file_index = 16'h41;
		download = 1;
		send(0, 8'hff);
		send(1, 8'h03);
		send(2, 8'haa);
		send(3, 8'hbb);
		end_file;
		if (writes != 11 || cart_blocks !== 5'b00001 || memory['h0400] !== 8'hbb)
			$fatal(1, "CRT escaped cartridge mapping");

		file_index = 16'h81;
		file_extension = "b";
		download = 1;
		send(0, 8'h55);
		send(1, 8'h66);
		end_file;
		if (writes != 13 || cart_blocks !== 5'b10001 ||
		    memory['hb000] !== 8'h55 || memory['hb001] !== 8'h66)
			$fatal(1, "CTB load address or multipart enable mask");

		file_extension = "Q";
		download = 1;
		send(0, 8'hff);
		end_file;
		file_index = 16'h106;
		download = 1;
		send(27'h4000, 8'hff);
		end_file;
		if (writes != 13) $fatal(1, "invalid type wrote to memory");

		reset = 1;
		file_index = 16'h06;
		download = 1;
		send(27'h3fff, 8'hff);
		send(27'h4000, 8'hac);
		send(27'h7fff, 8'hdc);
		send(27'h8000, 8'hff);
		send(27'h2004000, 8'hff);
		end_file;
		if (writes != 15 || cart_blocks !== 0 ||
		    memory['hc000] !== 8'hac || memory['hffff] !== 8'hdc)
			$fatal(1, "ROM mapping or reset");

		// Adjacent cycles carry different data and addresses on both ports.
		addr_a = 1; data_a = 8'ha1; wren_a = 1;
		addr_b = 8; data_b = 8'hb8; wren_b = 1;
		@(negedge clk);
		addr_a = 2; data_a = 8'ha2;
		addr_b = 9; data_b = 8'hb9;
		@(negedge clk);
		wren_a = 0; wren_b = 0;
		addr_a = 8; addr_b = 1;
		data_a = 8'hff; data_b = 8'hee;
		repeat (2) @(negedge clk);
		if (q_a !== 8'hb8 || q_b !== 8'ha1) $fatal(1, "first dual-port write");
		addr_a = 9; addr_b = 2;
		repeat (2) @(negedge clk);
		if (q_a !== 8'hb9 || q_b !== 8'ha2) $fatal(1, "second dual-port write");

		disk_reset = 0;
		wait (sd_rd);
		#1;
		if (sd_lba !== 357 || sd_blk_cnt !== 18) $fatal(1, "D64 directory read");
		ack();
		track = 78;
		wait (sd_rd);
		#1;
		if (sd_lba !== 751 || sd_blk_cnt !== 16) $fatal(1, "last D64 track");
		ack();
		track = 80;
		repeat (12) @(negedge clk);
		save_track = 1;
		repeat (12) @(negedge clk);
		if (sd_rd !== 0 || sd_wr !== 0 || busy !== 0) $fatal(1, "D64 out-of-range I/O");
		disk_reset = 1;
		gcr_mode = 1;
		track = 83;
		repeat (8) @(negedge clk);
		disk_reset = 0;
		wait (sd_rd);
		#1;
		if (sd_lba !== 83 || sd_blk_cnt !== 31) $fatal(1, "last G64 half-track");
		ack();
		track = 84;
		repeat (12) @(negedge clk);
		if (sd_rd !== 0 || busy !== 0) $fatal(1, "G64 out-of-range read");

		$display("PASS PRG, CRT, CTB, ROM, 1541 write alignment and disk geometry");
		$finish;
	end

	initial begin
		#200000;
		$fatal(1, "timeout");
	end
endmodule
