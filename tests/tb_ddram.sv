`timescale 1ns/1ps
// Run with -DMISTER_CHAMELEON96; without it, check the original MiSTer map.
// +strict additionally tests Avalon waitrequest/readvalid independence.
module tb_ddram;
`ifdef MISTER_CHAMELEON96
    localparam [28:0] BASE = 29'h03400000;
`else
    localparam [28:0] BASE = 29'h06000000;
`endif
    reg clk=0;
    always #5 clk=~clk;
    reg reset=1, stall=0, response=0, we=0, rd=0;
    reg [24:0] addr=0;
    reg [7:0] din=0;
    reg [63:0] data_out=0;
    wire [7:0] burst, be, dout;
    wire [28:0] address;
    wire [63:0] data_in;
    wire read_cmd, write_cmd, ready;
    wire busy = stall || (strict_mode && response);
    reg strict_mode=0;
    ddram #(.BASE_WORD_ADDR(BASE)) dut(.reset(reset),.DDRAM_CLK(clk),.DDRAM_BUSY(busy),
        .DDRAM_BURSTCNT(burst),.DDRAM_ADDR(address),.DDRAM_DOUT(data_out),
        .DDRAM_DOUT_READY(response),.DDRAM_RD(read_cmd),.DDRAM_DIN(data_in),
        .DDRAM_BE(be),.DDRAM_WE(write_cmd),.addr(addr),.dout(dout),
        .din(din),.we(we),.rd(rd),.ready(ready));

    reg [63:0] mem0=0, mem1=0, memlast=0;
    integer writes=0, reads=0, delay_count=0, i;
    reg [28:0] read_address;
    reg held=0;
    reg [28:0] held_address;
    reg [7:0] held_be;
    reg [63:0] held_data;
    reg held_rd, held_we;
    always @(posedge clk) begin
        response <= 0;
        if(!reset && held &&
           ({address,be,data_in,read_cmd,write_cmd} !==
            {held_address,held_be,held_data,held_rd,held_we}))
            $fatal(1,"Avalon command changed during waitrequest");
        held <= !reset && (read_cmd || write_cmd) && busy;
        held_address <= address; held_be <= be; held_data <= data_in;
        held_rd <= read_cmd; held_we <= write_cmd;
        if(!reset && (read_cmd || write_cmd) && !busy) begin
            if(burst !== 8'd1) $fatal(1,"Unexpected burst length");
            if(address != BASE && address != BASE+1 && address != BASE+29'h3fffff)
                $fatal(1,"Unexpected DDR word address %h",address);
            if(write_cmd) begin
                writes <= writes+1;
                for(i=0;i<8;i=i+1) if(be[i]) begin
                    if(address==BASE) mem0[i*8+:8] <= data_in[i*8+:8];
                    else if(address==BASE+1) mem1[i*8+:8] <= data_in[i*8+:8];
                    else memlast[i*8+:8] <= data_in[i*8+:8];
                end
            end
            if(read_cmd) begin
                if(delay_count != 0) $fatal(1,"Overlapping reads");
                reads <= reads+1;
                read_address <= address;
                delay_count <= 3;
            end
        end
        if(delay_count>0) begin
            delay_count <= delay_count-1;
            if(delay_count==1) begin
                case(read_address)
                    BASE: data_out <= mem0;
                    BASE+1: data_out <= mem1;
                    default: data_out <= memlast;
                endcase
                response <= 1;
            end
        end
    end

    task write_byte(input [24:0] a,input [7:0] b,input integer stalled);
        integer before_count;
        begin
            wait(ready===1'b1);
            @(negedge clk); before_count=writes; addr=a; din=b; stall=(stalled!=0); we=1;
            @(negedge clk); we=0;
            repeat(stalled) @(negedge clk);
            stall=0;
            repeat(8) @(negedge clk);
            if(writes != before_count+1 || ready!==1'b1)
                $fatal(1,"Write lost or did not complete: byte offset %h",a);
        end
    endtask
    task read_byte(input [24:0] a,input [7:0] b);
        begin
            wait(ready===1'b1);
            @(negedge clk); addr=a; rd=1;
            @(negedge clk); rd=0;
            repeat(10) @(negedge clk);
            if(ready!==1'b1 || dout!==b)
                $fatal(1,"Read failed at %h: expected %h got %h",a,b,dout);
        end
    endtask
    integer lane;
    initial begin
        strict_mode=$test$plusargs("strict");
        repeat(4) @(negedge clk);
        reset=0;
        repeat(5) @(negedge clk);
        for(lane=0;lane<8;lane=lane+1) write_byte(lane,8'h90+lane,0);
        write_byte(25'h0000008,8'hA5,0);
        write_byte(25'h1ffffff,8'h5A,0);
        if(mem0!==64'h9796959493929190 || mem1[7:0]!==8'hA5 || memlast[63:56]!==8'h5A)
            $fatal(1,"DDR byte lane/boundary failure");
        // Force cache misses, then reads from the same cached word.
        for(lane=0;lane<8;lane=lane+1) read_byte(lane,8'h90+lane);
        read_byte(25'h0000008,8'hA5);
        read_byte(25'h1ffffff,8'h5A);
        if(strict_mode) begin
            // The repaired bridge must accept a request while the slave stalls.
            write_byte(25'h0000008,8'hCC,4);
            read_byte(25'h0000008,8'hCC);
        end
        $display("PASS: DDR address map, eight byte lanes, cache, final byte, strict=%0d",strict_mode);
        $finish;
    end
    initial begin #20000; $fatal(1,"Timeout: bridge did not complete"); end
endmodule
