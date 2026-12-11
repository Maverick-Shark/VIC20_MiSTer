`timescale 1ns/1ps

module tb_video;
	reg clk = 0;
	always #5 clk = !clk;

	reg ce_pix = 0, hblank = 1;
	reg [3:0] red = 4'hd, green = 4'h7, blue = 4'h2;
	wire [7:0] r, g, b;
	wire [21:0] gamma;
	assign gamma[20:0] = {clk, 20'd0};

	video_mixer #(.LINE_LENGTH(256), .HALF_DEPTH(1), .GAMMA(1)) dut (
		.CLK_VIDEO(clk), .ce_pix(ce_pix), .scandoubler(1'b0), .hq2x(1'b0),
		.gamma_bus(gamma), .R(red), .G(green), .B(blue),
		.HSync(hblank), .VSync(1'b0), .HBlank(hblank), .VBlank(1'b0),
		.HDMI_FREEZE(1'b0), .VGA_R(r), .VGA_G(g), .VGA_B(b)
	);

	initial begin
		repeat (24) begin
			repeat (3) @(negedge clk);
			ce_pix = 1;
			@(negedge clk);
			ce_pix = 0;
			hblank = 0;
		end
		if ({r,g,b} !== 24'hdd7722) $fatal(1, "wrong RGB output %h", {r,g,b});
		$display("PASS half-depth video mixer RGB expansion");
		$finish;
	end
endmodule
