// MegaCart 8 KiB NVRAM, MiSTer virtual disk 0 (32 x 256 byte blocks).
// Main mounts FS2's companion save before ending the ROM download.
// Two banks: one live, one staging/snapshot. A failed read never replaces live.
module mc_nvram #(
    parameter integer TIMEOUT_BITS=29
)(
    input wire clk, download, mounted, readonly,
    input wire [63:0] image_size,
    input wire attached, save_request,
    input wire [12:0] cpu_addr,
    input wire cpu_wr,
    input wire [7:0] cpu_din,
    output wire [7:0] cpu_dout,
    output wire cpu_wait,
    output reg session_ready=0,
    output reg dirty=0,
    output reg fault=0,
    output wire busy, writable,
    output wire sd_rd, sd_wr,
    input wire sd_ack, sd_other_ack, sd_buff_wr,
    input wire [13:0] sd_buff_addr,
    input wire [7:0] sd_buff_dout,
    output wire [7:0] sd_buff_din
);
    localparam IDLE=4'd0, ZERO=4'd1, LOAD_REQ=4'd2, LOAD_RX=4'd3,
               LOAD_END=4'd4, SNAP_READ=4'd5, SNAP_WRITE=4'd6,
               SAVE_REQ=4'd7, SAVE_TX=4'd8, FAULT=4'd9;
    reg [3:0] state=IDLE;
    // ZERO or LOAD_RX/LOAD_END fills the staging bank before it becomes live.
    // An 8192-iteration power-up loop exceeds Quartus 17.1's synthesis limit.
    reg [7:0] bank0[0:8191], bank1[0:8191];
    reg live=0;
    reg prev_download=0, prev_mounted=0;
    wire start_download=download && !prev_download;
    wire mount_edge=mounted && !prev_mounted;
    reg mount_seen=0, mount_ok=0, can_write=0, empty_file=0;
    reg [12:0] index=0;
    reg [13:0] received=0;
    reg bad_stream=0, changed_after_snapshot=0;
    wire [7:0] snapshot_byte;
    reg [7:0] bank0_q=0, bank1_q=0;
    assign snapshot_byte=live ? bank1_q : bank0_q;
    reg [2:0] drain=0;
    reg [TIMEOUT_BITS-1:0] timer=0;
    reg save_pending=0;
    reg snapshot_tail=0;
    wire snapshotting=state==SNAP_READ || state==SNAP_WRITE;
    wire loading=state==LOAD_RX || state==LOAD_END;
    wire receive_byte=loading && sd_buff_wr && !sd_other_ack;
    wire accept_byte=receive_byte && received<14'd8192 &&
                     sd_buff_addr==received;
    wire save_active=state==SAVE_REQ || state==SAVE_TX;
    wire host_busy=state==LOAD_REQ || state==LOAD_RX ||
                   state==LOAD_END || save_active;
    assign busy=state!=IDLE && state!=FAULT;
    assign writable=session_ready && can_write && !fault && !download;
    // The CPU is held only on NVRAM cycles during the short snapshot copy.
    assign cpu_wait=snapshotting || snapshot_tail;
    assign sd_rd=state==LOAD_REQ && !download && !mount_edge && !fault;
    assign sd_wr=state==SAVE_REQ && !download && !mount_edge && !fault;
    wire live_write=cpu_wr && attached && session_ready && !cpu_wait && !download;
    wire shadow_write=state==ZERO || state==SNAP_WRITE || accept_byte;
    wire [12:0] shadow_addr=accept_byte ? sd_buff_addr[12:0] : index;
    wire [7:0] shadow_data=accept_byte ? sd_buff_dout :
                           state==ZERO ? 8'd0 : snapshot_byte;
    wire [12:0] live_read_addr=snapshotting ? index : cpu_addr;
    // Qualify synchronous reads across bank switches and snapshot completion.
    // Neither port should expose unwritten RAM, even for an unsolicited read.
    reg cpu_valid=0, save_valid=0;
    assign cpu_dout=session_ready && cpu_valid ? snapshot_byte : 8'd0;
    assign sd_buff_din=save_active && save_valid ? (live ? bank0_q : bank1_q) : 8'd0;
    // One synchronous read and one write per bank; compatible with M10K
    // inference. Snapshot read shares the live CPU read port while stalled.
    always @(posedge clk) begin
        cpu_valid <= session_ready;
        save_valid <= save_active;
        bank0_q <= bank0[live ? sd_buff_addr[12:0] : live_read_addr];
        bank1_q <= bank1[live ? live_read_addr : sd_buff_addr[12:0]];
        if(!live && live_write) bank0[cpu_addr]<=cpu_din;
        else if(live && shadow_write && !start_download && !mount_edge) bank0[shadow_addr]<=shadow_data;
        if(live && live_write) bank1[cpu_addr]<=cpu_din;
        else if(!live && shadow_write && !start_download && !mount_edge) bank1[shadow_addr]<=shadow_data;
    end
    always @(posedge clk) begin
        prev_download<=download; prev_mounted<=mounted;
        snapshot_tail<=snapshotting;
        if(live_write) begin
            dirty<=1;
            if(save_active) changed_after_snapshot<=1;
        end
        if(save_request && writable) save_pending<=1;
        if(host_busy) timer<=timer+1'b1; else timer<=0;
        // Never allow an outstanding request to be redirected to another file.
        // On interruption quarantine storage until core reload.
        if((start_download || mount_edge) && host_busy) begin
            state<=FAULT; fault<=1; session_ready<=0; save_pending<=0;
        end else if(state==FAULT) begin
            if(start_download || mount_edge) session_ready<=0;
            save_pending<=0;
        end else if(start_download) begin
            state<=IDLE; session_ready<=0; mount_seen<=0; mount_ok<=0;
            can_write<=0; save_pending<=0;
        end else if(mount_edge) begin
            state<=IDLE; session_ready<=0; save_pending<=0;
            // Accept only the automatic mount associated with this ROM.
            mount_seen<=download;
            mount_ok<=download && (image_size==64'd8192 || image_size==0);
            empty_file<=image_size==0;
            // Main marks a nonexistent pre-created save read-only in SDSTAT,
            // but supports creation on the first write to LBA zero (FS2).
            can_write<=download && (image_size==0 || !readonly);
            if(!download || (image_size!=64'd8192 && image_size!=0)) begin
                fault<=1; state<=FAULT;
            end
        end else if(host_busy && (&timer)) begin
            state<=FAULT; fault<=1; save_pending<=0;
            // A stalled host must not freeze the CPU; preserve live contents.
            // Writes remain dirty, but no further file operations are allowed.
            if(state==LOAD_REQ || loading) session_ready<=0;
        end else begin
            case(state)
                IDLE: begin
                    if(!download && mount_seen && mount_ok && !session_ready && !fault) begin
                        index<=0; received<=0; bad_stream<=0;
                        if(empty_file) state<=ZERO; else state<=LOAD_REQ;
                    end else if(save_pending && writable && dirty && !sd_ack) begin
                        index<=0; save_pending<=0; state<=SNAP_READ;
                    end else if(save_pending && !dirty) save_pending<=0;
                end
                ZERO: begin
                    if(index==13'h1fff) begin
                        live<=~live; session_ready<=1; dirty<=0;
                        mount_seen<=0; state<=IDLE;
                    end else index<=index+1'b1;
                end
                LOAD_REQ: if(sd_ack) begin state<=LOAD_RX; timer<=0; end
                LOAD_RX: begin
                    if(receive_byte) begin
                        if(accept_byte) received<=received+1'b1;
                        else bad_stream<=1;
                    end
                    if(!sd_ack) begin state<=LOAD_END; drain<=0; end
                end
                LOAD_END: begin
                    // Allow hps_io's registered final-byte pipeline to drain.
                    if(receive_byte) begin
                        if(accept_byte) received<=received+1'b1;
                        else bad_stream<=1;
                        drain<=0;
                    end else if(drain==3'd4) begin
                        if(received==14'd8192 && !bad_stream) begin
                            live<=~live; session_ready<=1; dirty<=0;
                            mount_seen<=0; state<=IDLE;
                        end else begin state<=FAULT; fault<=1; session_ready<=0; end
                    end else drain<=drain+1'b1;
                end
                SNAP_READ: state<=SNAP_WRITE;
                SNAP_WRITE: begin
                    if(index==13'h1fff) begin
                        changed_after_snapshot<=0; state<=SAVE_REQ; timer<=0;
                    end else begin index<=index+1'b1; state<=SNAP_READ; end
                end
                SAVE_REQ: if(sd_ack) begin state<=SAVE_TX; timer<=0; end
                SAVE_TX: if(sd_ack && sd_buff_wr) begin
                    // Both sector commands assert sd_ack and advance the address.
                    // A host write cannot acknowledge a snapshot fetch.
                    state<=FAULT; fault<=1; save_pending<=0;
                end else if(!sd_ack) begin
                    // hps_io advances its buffer address once per byte fetched.
                    // This is transport completion, not a filesystem fsync ACK.
                    if(sd_buff_addr==14'd8192) begin
                        dirty<=changed_after_snapshot || live_write;
                        state<=IDLE;
                    end else begin state<=FAULT; fault<=1; end
                end
                default: begin state<=FAULT; fault<=1; end
            endcase
        end
    end
endmodule
