`timescale 1ns/1ps
module tb_mc_runtime;
reg clk=0; always #14 clk=~clk;
reg available=1,enable=0,access=0,write_enable=0,cpu_slot=0,cpu_step=0;
reg [22:0] address=23'h1fe000;
reg [7:0] write_data=8'h55;
wire wait_cpu,error,req_valid,req_write;
wire [7:0] read_data,req_data;
wire [22:0] req_addr;
wire [31:0] stall_count;
reg req_ready=1,rsp_valid=0,rsp_error=0;
reg [7:0] rsp_data=8'ha5;
mc_runtime dut(.*);
task tick; begin @(negedge clk); end endtask
initial begin
 tick(); enable=1; access=1;
 tick(); if(!req_valid || req_addr!=address || !wait_cpu) $fatal(1,"request");
 tick(); cpu_slot=1; tick(); cpu_slot=0;
 if(stall_count!=1 || !wait_cpu) $fatal(1,"stall");
 rsp_valid=1; tick(); rsp_valid=0;
 if(wait_cpu || read_data!=8'ha5) $fatal(1,"read response");
 repeat(4) begin tick(); if(req_valid) $fatal(1,"duplicate"); end
 cpu_step=1; tick(); cpu_step=0; address=23'h402000; write_enable=1;
 tick(); if(!req_valid || !req_write || req_addr!=address || req_data!=8'h55) $fatal(1,"write");
 tick(); enable=0; tick(); enable=1; rsp_valid=1; tick(); rsp_valid=0;
 if(!wait_cpu) $fatal(1,"cancelled response consumed");
 tick(); if(!req_valid) $fatal(1,"new request missing");
 tick(); rsp_error=1; rsp_valid=1; tick(); rsp_valid=0;
 if(!error || !wait_cpu) $fatal(1,"error not interlocked");
 enable=0; tick(); if(error || wait_cpu) $fatal(1,"detach");
 $display("PASS runtime transaction tests"); $finish;
end
initial begin #100000; $fatal(1,"timeout"); end
endmodule
