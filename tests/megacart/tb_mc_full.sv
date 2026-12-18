// Full-size deterministic image, without a ROM file or a PSRAM timing model.
module tb_mc_full;
    localparam integer BYTES = 2**21;
    bit clk, reset_n, download, host_wr;
    always #1 clk=~clk;
    wire available=1, req_ready=1;
    wire host_wait, verified, failed, active, req_valid, req_write;
    wire [26:0] length;
    wire [22:0] req_addr;
    wire [7:0] req_data;
    bit [26:0] host_addr;
    bit [7:0] host_data, rsp_data;
    bit rsp_valid, rsp_error;
    mc_rom_loader dut(.*);

    bit [7:0] mem[0:BYTES-1];
    integer writes=0, reads=0;
    bit corrupt;
    always @(posedge clk) begin
        rsp_valid <= req_valid;
        if(req_valid) begin
            if (req_addr[22:21]!=0) $fatal(1,"address out of range");
            if(req_write) begin
                if(req_addr!==writes[22:0]) $fatal(1,"missing or duplicate write");
                mem[req_addr[20:0]] <= req_data;
                writes <= writes+1;
            end else begin
                rsp_data <= mem[req_addr[20:0]] ^
                    ((corrupt && reads==2*BYTES-1) ? 8'h01 : 8'h00);
                reads <= reads+1;
            end
        end
    end
    integer i;
    initial begin
        corrupt=$test$plusargs("corrupt");
        repeat(3) @(negedge clk);
        reset_n=1;
        @(negedge clk);
        download=1;
        for (i=0;i<BYTES;i=i+1) begin
            while(host_wait) @(negedge clk);
            host_addr=i[26:0]; host_data=i[7:0]^i[15:8]^i[23:16]; host_wr=1;
            @(negedge clk); host_wr=0;
        end
        download=0;
        while(active) @(negedge clk);
        // zlib.crc32 of the address pattern above, including the last byte.
        if (length!==27'h200000 || writes!=BYTES || reads!=2*BYTES ||
            ~dut.input_crc!==32'hc78684ed || verified!==!corrupt || failed!==corrupt)
            $fatal(1,"full scan failed: length %d writes %d reads %d crc %h",length,writes,reads,~dut.input_crc);
        $display("PASS 2 MiB ROM input CRC %h writes %0d reads %0d corrupt final read %b",~dut.input_crc,writes,reads,corrupt);
        $finish;
    end
    initial begin
        repeat (BYTES*12) @(negedge clk);
        $fatal(1,"timeout");
    end
endmodule
