`timescale 1ns/1ps
// Transaction-level mock, not a physical QPI or PLL simulation.
module tb_mc_stage12;
reg clk=0, ram_clk=0, run_ram=1, reset_n=0, available=1, allowed=1;
always #14.1 clk=~clk;
always #3.90625 if(run_ram) ram_clk=~ram_clk;
reg download=0, host_wr=0;
reg [26:0] host_addr=0;
reg [7:0] host_data=0;
wire host_wait, verified, failed, active;
wire [26:0] length;
wire req_valid, req_write, req_ready, rsp_valid, rsp_error;
wire [22:0] req_addr, p_addr;
wire [7:0] req_data, rsp_data, p_data;
reg p_ready=1;
reg [15:0] p_dout=0;
wire p_rd,p_we,fault,source_fault;
reg corrupt=0, stuck=0, alias_addr=0;
reg [7:0] mem[0:15];
integer delay_count=0, writes=0, reads=0;
reg [22:0] addr_q;
reg [7:0] data_q;
reg write_q;
mc_rom_loader #(.ROM_BYTES(27'd16)) loader (.*);
mc_psram_mailbox #(.SYS_TIMEOUT_BITS(12)) transport (
 .sys_clk(clk),.ram_clk(ram_clk),.sys_reset_n(reset_n),.ram_reset_n(reset_n),
 .req_valid(req_valid),.req_write(req_write),.req_addr(req_addr),.req_data(req_data),
 .req_ready(req_ready),.rsp_valid(rsp_valid),.rsp_error(rsp_error),.rsp_data(rsp_data),
 .allowed(allowed),.p_ready(p_ready),.p_dout(p_dout),.p_addr(p_addr),.p_data(p_data),
 .p_rd(p_rd),.p_we(p_we),.fault(fault),.source_fault(source_fault));
always @(posedge ram_clk) begin
 if(!reset_n) begin p_ready<=1; delay_count<=0; end
 else if(p_rd || p_we) begin
  if(!p_ready || (p_rd && p_we) || p_addr>=16) $fatal(1,"invalid physical command");
  p_ready<=0; delay_count<=p_rd?26:11;
  addr_q<=alias_addr ? {p_addr[22:1],1'b0} : p_addr; data_q<=p_data; write_q<=p_we;
 end else if(!p_ready && !stuck) begin
  if(delay_count==0) begin
   if(write_q) begin mem[addr_q]<=data_q; writes<=writes+1; end
   else begin p_dout<={8'b0,mem[addr_q]^{7'b0,corrupt}}; reads<=reads+1; end
   p_ready<=1;
  end else delay_count<=delay_count-1;
 end
end
task start_file;
 begin @(negedge clk); download=1; repeat(2) @(negedge clk); end
endtask
task send_byte(input integer a,input [7:0] d);
 integer guard;
 begin
  @(negedge clk); guard=0;
  while(host_wait) begin @(negedge clk); guard=guard+1; if(guard>6000) $fatal(1,"host timeout"); end
  host_addr=a; host_data=d; host_wr=1; @(negedge clk); host_wr=0;
 end
endtask
task finish_file;
 integer guard;
 begin
  @(negedge clk); download=0; guard=0;
  while(active) begin @(negedge clk); guard=guard+1; if(guard>6000) $fatal(1,"drain timeout"); end
  repeat(4) @(negedge clk);
 end
endtask
task reset_all;
 begin download=0; host_wr=0; reset_n=0; run_ram=1; repeat(5) @(negedge clk);
 reset_n=1; repeat(5) @(negedge clk); end
endtask
integer i;
initial begin
 reset_all();
 start_file(); for(i=0;i<16;i=i+1) send_byte(i,8'ha5^i); finish_file();
 if(!verified || failed || length!=16 || writes!=16 || reads!=32) $fatal(1,"valid image failed");
 for(i=0;i<16;i=i+1) if(mem[i] !== (8'ha5^i[7:0])) $fatal(1,"bad data");
 start_file(); send_byte(0,8'h11); finish_file();
 if(verified || !failed) $fatal(1,"short accepted");
 start_file(); for(i=0;i<16;i=i+1) send_byte(i,i); send_byte(16,8'hff); finish_file();
 if(verified || !failed) $fatal(1,"oversize accepted");
 start_file(); send_byte(3,8'h11); finish_file();
 if(verified || !failed) $fatal(1,"nonsequential accepted");
 corrupt=1; start_file(); send_byte(0,8'h55); finish_file(); corrupt=0;
 if(verified || !failed) $fatal(1,"readback mismatch missed");
 alias_addr=1; start_file(); for(i=0;i<16;i=i+1) send_byte(i,i); finish_file(); alias_addr=0;
 if(verified || !failed) $fatal(1,"address alias missed");
 available=0; start_file(); send_byte(0,8'h55); finish_file(); available=1;
 if(verified || !failed || host_wait) $fatal(1,"absent PSRAM accepted");
 start_file(); for(i=0;i<16;i=i+1) send_byte(i,i);
 @(negedge clk); download=0; repeat(30) @(negedge clk);
 if(!active) $fatal(1,"expected CRC in progress");
 download=1; repeat(5) @(negedge clk); send_byte(0,8'h55); finish_file();
 if(verified || !failed) $fatal(1,"overlap accepted");
 stuck=1; start_file(); send_byte(0,8'h55); finish_file();
 if(verified || !failed || !fault) $fatal(1,"destination timeout missed");
 stuck=0; reset_all();
 run_ram=0; start_file(); send_byte(0,8'h55); finish_file();
 if(verified || !failed || !source_fault || req_ready) $fatal(1,"source watchdog missed");
 run_ram=1; repeat(50) @(negedge clk);
 if(rsp_valid || req_ready) $fatal(1,"late ACK escaped quarantine");
 reset_all(); start_file(); send_byte(0,8'h55); reset_all();
 if(verified || host_wait) $fatal(1,"reset left stale result");
 $display("PASS: MegaCart loader and mailbox transaction tests"); $finish;
end
initial begin #4000000; $fatal(1,"global timeout"); end
endmodule
