`timescale 1ns/1ps

// Exercise the template hps_io byte pipeline using the runtime VDNUM/BLKSZ.
module tb_mc_hps;
    reg clk=0;
    always #5 clk=~clk;
    reg download=0, attached=0, save_request=0, cpu_wr=0;
    reg [12:0] cpu_addr=0;
    reg [7:0] cpu_din=0;
    wire [7:0] cpu_dout;
    wire cpu_wait, session_ready, dirty, fault, busy, writable;
    wire [2:0] ack, mounts;
    wire sd_rd,sd_wr,sd_buff_wr,readonly;
    wire [63:0] image_size;
    wire [13:0] sd_buff_addr;
    wire [7:0] sd_buff_dout, sd_buff_din;
    mc_nvram dut(.sd_ack(ack[0]),.sd_other_ack(|ack[2:1]),.mounted(mounts[0]),.*);

    wire [45:0] bus;
    reg enable=0,strobe=0;
    reg [15:0] data=0;
    assign bus[35:33]={1'b0,enable,strobe};
    assign bus[31:16]=data;
    wire [35:0] ext;
    assign ext[32]=0;
    wire [7:0] din[3];
    assign din[0]=sd_buff_din;
    assign din[1]=8'he1;
    assign din[2]=8'he2;
    hps_io #(.CONF_STR("VIC20;;"),.VDNUM(3),.BLKSZ(1)) host(
        .clk_sys(clk),.HPS_BUS(bus),.EXT_BUS(ext),
        .sd_rd({2'b0,sd_rd}),.sd_wr({2'b0,sd_wr}),.sd_ack(ack),
        .sd_buff_din(din),.sd_buff_dout(sd_buff_dout),
        .sd_buff_addr(sd_buff_addr),.sd_buff_wr(sd_buff_wr),
        .img_mounted(mounts),.img_readonly(readonly),.img_size(image_size));

    task automatic send(input [15:0] value);
        begin
            enable=1; data=value; strobe=1;
            @(negedge clk); strobe=0;
            repeat(3) @(negedge clk);
        end
    endtask
    task automatic deselect;
        begin enable=0; repeat(3) @(negedge clk); end
    endtask
    function automatic [7:0] pattern(input integer n);
        pattern=n[7:0] ^ {n[12:8],3'b101};
    endfunction
    integer i;
    initial begin
        #2000000; $fatal(1,"timeout in NVRAM state %0d, fault %b",dut.state,fault);
    end
    initial begin
        repeat (8) @(negedge clk);
        download=1;
        send('h1d); send(8192); send(0); send(0); send(0); deselect();
        send('h1c); send(1); deselect();
        download=0;
        wait(sd_rd); @(negedge clk);
        send('h117); send('hfe); deselect();
        if(sd_rd!==1 || fault!==0) $fatal(1,"slot 1 interfered with request");
        send('h17);
        for(i=0;i<8191;i=i+1) send(pattern(i));
        // Release immediately after the final word, before sd_buff_wr drains.
        strobe=1; data=pattern(8191);
        @(negedge clk); strobe=0; deselect();
        wait(session_ready || fault); @(negedge clk);
        if(session_ready!==1 || fault!==0 || !writable) $fatal(1,"load failed (%d)",dut.received);
        attached=1;
        for(i=0;i<8192;i=i+1) begin
            cpu_addr=i; @(negedge clk);
            if(cpu_dout!==pattern(i)) $fatal(1,"bad load at %d",i);
        end
        cpu_addr=8191; cpu_din=8'hab; cpu_wr=1;
        @(negedge clk); cpu_wr=0; save_request=1;
        @(negedge clk); save_request=0;
        wait(sd_wr); @(negedge clk);
        send('h218); send(0); deselect();
        if(sd_wr!==1 || fault!==0) $fatal(1,"slot 2 interfered with request");
        if ($test$plusargs("reverse")) begin
            // A host-to-core transfer can advance sd_buff_addr to 8192 too.
            // It must never be treated as confirmation of an FPGA-to-host save.
            send('h17);
            for(i=0;i<8192;i=i+1) send(0);
            deselect();
            if(dirty!==1 || fault!==1 || busy!==0 || writable!==0)
                $fatal(1,"wrong direction acknowledged as save: dirty=%b fault=%b addr=%d",dirty,fault,sd_buff_addr);
            save_request=1;
            repeat(4) @(negedge clk);
            if(cpu_dout!==8'hab || sd_wr!==0 || sd_rd!==0 || session_ready!==1)
                $fatal(1,"storage fault changed live data or allowed another request");
            $display("PASS wrong direction retains dirty data and quarantines storage");
        end else begin
            send('h18);
            for(i=0;i<8192;i=i+1) begin
                send(0);
                if(bus[7:0] !== (i==8191 ? 8'hab : pattern(i))) $fatal(1,"bad save at %d",i);
            end
            deselect();
            if(fault!==0 || busy!==0 || dirty!==0) $fatal(1,"save completion failure");
            $display("PASS hps_io 8 KiB load, final-byte drain, save and disk isolation");
        end
        $finish;
    end
endmodule
