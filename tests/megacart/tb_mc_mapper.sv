`timescale 1ns/1ps
module tb_mc_mapper;
reg clk=0; always #5 clk=~clk;
reg reset_n=0,vic_commit=0,vic_wr_n=1,vic_io2_sel=0,vic_io3_sel=0,vic_blk123_sel=0,vic_blk5_sel=0,vic_ram123_sel=0;
reg [15:0] vic_addr=0; reg [7:0] vic_data=0;
wire [22:0] mc_addr; wire mc_wr_n,mc_nvram_sel,mc_soft_reset;
megacart dut(.*);
task wr(input [15:0] a,input [7:0] d); begin
 @(negedge clk); vic_addr=a; vic_data=d; vic_io3_sel=1; vic_wr_n=0; vic_commit=1;
 @(negedge clk); vic_commit=0;
 repeat(4) @(negedge clk);
 vic_wr_n=1; vic_io3_sel=0;
end endtask
initial begin
 repeat(3) @(negedge clk); reset_n=1;
 vic_addr=16'ha000; vic_blk5_sel=1; #1;
 if(mc_addr!=23'h1fe000) $fatal(1,"boot bank");
 vic_blk5_sel=0; wr(16'h9c80,8'h03); wr(16'h9d00,8'h05); wr(16'h9e00,0);
 vic_addr=16'ha000; vic_blk5_sel=1; #1;
 if(mc_addr!=23'h106000) $fatal(1,"high bank/soft reset toggle");
 vic_blk5_sel=0; vic_blk123_sel=1; vic_addr=16'h2000; #1;
 if(mc_addr!=23'h00a000) $fatal(1,"low bank");
 vic_blk123_sel=0; wr(16'h9c80,8'hc0); wr(16'h9d00,8'h80);
 vic_blk123_sel=1; vic_addr=16'h2000; vic_wr_n=0; #1;
 if(mc_addr!=23'h402000 || mc_wr_n) $fatal(1,"RAM write");
 vic_blk123_sel=0; vic_wr_n=1; wr(16'h9c80,8'h80);
 vic_blk123_sel=1; vic_addr=16'h2000; vic_wr_n=0; #1;
 if(!mc_wr_n) $fatal(1,"RAM protection");
 $display("PASS mapper tests"); $finish;
end
endmodule
