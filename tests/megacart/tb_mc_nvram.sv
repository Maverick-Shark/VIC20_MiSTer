`timescale 1ns/1ps
module tb_mc_nvram;
reg clk=0; always #5 clk=~clk;
reg download=0,mounted=0,readonly=0,attached=0,save_request=0,cpu_wr=0;
reg [63:0] image_size=0;
reg [12:0] cpu_addr=0;
reg [7:0] cpu_din=0;
wire [7:0] cpu_dout,sd_buff_din;
wire cpu_wait,session_ready,dirty,fault,busy,writable,sd_rd,sd_wr;
reg sd_ack=0,sd_other_ack=0,sd_buff_wr=0;
reg [13:0] sd_buff_addr=0;
reg [7:0] sd_buff_dout=0;
mc_nvram #(.TIMEOUT_BITS(17)) dut(.*);
task tick; begin @(negedge clk); end endtask
task mount(input [63:0] size,input ro); begin
 download=1; tick(); image_size=size; readonly=ro; mounted=1; tick();
 mounted=0; tick(); download=0; tick();
end endtask
task put(input [12:0] a,input [7:0] d); begin
 cpu_addr=a; cpu_din=d; cpu_wr=1; tick(); cpu_wr=0; tick();
end endtask
task save; begin save_request=1; tick(); save_request=0; wait(sd_wr); tick(); end endtask
task finish_save; begin
 sd_ack=1; sd_buff_addr=0; tick();
 sd_buff_addr=14'd8192; tick(); sd_ack=0; tick(); tick();
end endtask
// Exercise the clocked clear on both unwritten and previously used banks.
task check_empty_mount;
 integer n;
 begin
  sd_buff_addr=14'd8191;
  mount(0,1);
  for(n=0;n<8192;n=n+1) begin
   if(session_ready!==0 || sd_rd!==0 || sd_wr!==0 || cpu_dout!==0 || sd_buff_din!==0)
    $fatal(1,"premature NVRAM access while clearing byte %0d",n);
   tick();
  end
  if(session_ready!==1 || writable!==1 || dirty!==0 || fault!==0 || cpu_dout!==0)
   $fatal(1,"empty mount did not complete cleanly");
  for(n=0;n<8192;n=n+1) begin
   cpu_addr=n; tick();
   if(cpu_dout!==8'd0 || sd_buff_din!==8'd0)
    $fatal(1,"uninitialized or stale NVRAM at byte %0d",n);
  end
 end
endtask
integer i;
initial begin
 repeat(3) tick();
 if(cpu_dout!==0 || sd_buff_din!==0 || session_ready!==0) $fatal(1,"power-up data exposed");
 check_empty_mount();
 attached=1; put(13'h400,8'h55); if(!dirty) $fatal(1,"dirty");
 save(); sd_ack=1; sd_buff_addr=13'h400; tick(); tick();
 if(sd_buff_din!==8'h55) $fatal(1,"snapshot data");
 put(13'h400,8'haa); if(sd_buff_din!==8'h55) $fatal(1,"snapshot changed");
 sd_buff_addr=14'd8192; tick(); sd_ack=0; tick(); tick();
 if(!dirty) $fatal(1,"concurrent modification lost");
 save(); finish_save(); if(dirty) $fatal(1,"clean save");
 attached=0; mount(8192,1); wait(sd_rd); tick(); sd_ack=1; tick();
 for(i=0;i<8192;i=i+1) begin
   sd_buff_addr=i; sd_buff_dout=i[7:0]^8'h5a; sd_buff_wr=1; tick();
 end
 sd_buff_wr=0; sd_ack=0; wait(session_ready); tick();
 cpu_addr=13'h456; tick(); tick();
 if(cpu_dout!==8'h0c || writable || dirty || fault) $fatal(1,"read-only load");
 check_empty_mount();
 mount(8192,0); wait(sd_rd); tick(); sd_ack=1; tick();
 sd_buff_addr=0; sd_buff_wr=1; tick(); sd_buff_wr=0; sd_ack=0;
 wait(fault); tick(); if(session_ready || writable) $fatal(1,"short load");
 $display("PASS NVRAM snapshot and load tests"); $finish;
end
initial begin #5000000; $fatal(1,"timeout"); end
endmodule
