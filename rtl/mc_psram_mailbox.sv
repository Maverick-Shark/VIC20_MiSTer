// Single outstanding byte operation. Both clock domains share reset assertion;
// reset release is synchronized per domain. Bundled payloads are held until ACK.
module mc_psram_mailbox #(
    parameter integer SYS_TIMEOUT_BITS = 17
)(
    input wire sys_clk, ram_clk, sys_reset_n, ram_reset_n,
    input wire req_valid, req_write,
    input wire [22:0] req_addr,
    input wire [7:0] req_data,
    output wire req_ready,
    output reg rsp_valid, rsp_error,
    output reg [7:0] rsp_data,
    input wire allowed, p_ready,
    input wire [15:0] p_dout,
    output reg [22:0] p_addr,
    output reg [7:0] p_data,
    output wire p_rd, p_we,
    output reg fault, source_fault
);
    reg req_toggle, ack_toggle;
    reg [22:0] addr_hold;
    reg [7:0] data_hold, result_hold;
    reg write_hold, error_hold;
    (* async_reg = "true", preserve *) reg ack_meta, ack_sync;
    (* async_reg = "true", preserve *) reg req_meta, req_sync;
    reg ack_seen;
    reg [SYS_TIMEOUT_BITS-1:0] sys_timer;
    wire outstanding = req_toggle != ack_seen;
    assign req_ready = !outstanding && !rsp_valid && !source_fault;
    always @(posedge sys_clk or negedge sys_reset_n) begin
        if (!sys_reset_n) begin
            req_toggle <= 0; ack_meta <= 0; ack_sync <= 0; ack_seen <= 0;
            addr_hold <= 0; data_hold <= 0; write_hold <= 0;
            rsp_valid <= 0; rsp_error <= 0; rsp_data <= 0;
            sys_timer <= 0; source_fault <= 0;
        end else begin
            ack_meta <= ack_toggle;
            ack_sync <= ack_meta;
            rsp_valid <= 0;
            if (!source_fault) begin
                if (outstanding && ack_sync != ack_seen) begin
                    ack_seen <= ack_sync;
                    rsp_data <= result_hold; rsp_error <= error_hold;
                    rsp_valid <= 1; sys_timer <= 0;
                end else if (outstanding) begin
                    if (&sys_timer) begin
                        // Destination clock may have stopped. Never reuse this
                        // request slot or accept a late response until reset.
                        source_fault <= 1; rsp_error <= 1;
                        rsp_valid <= 1; rsp_data <= 0;
                    end else sys_timer <= sys_timer + 1'b1;
                end
                if (req_valid && req_ready) begin
                    addr_hold <= req_addr; data_hold <= req_data;
                    write_hold <= req_write; req_toggle <= ~req_toggle;
                    sys_timer <= 0;
                end
            end
        end
    end
    localparam IDLE=3'd0, CAPTURE=3'd1, ISSUE=3'd2,
               WAIT_LOW=3'd3, WAIT_HIGH=3'd4, ACK=3'd5;
    reg [2:0] state;
    reg write_q;
    reg [11:0] timer;
    assign p_we = (state == ISSUE) && allowed && p_ready && write_q && !fault;
    assign p_rd = (state == ISSUE) && allowed && p_ready && !write_q && !fault;
    always @(posedge ram_clk or negedge ram_reset_n) begin
        if (!ram_reset_n) begin
            req_meta <= 0; req_sync <= 0; ack_toggle <= 0;
            state <= IDLE; write_q <= 0; p_addr <= 0; p_data <= 0;
            result_hold <= 0; error_hold <= 0; timer <= 0; fault <= 0;
        end else begin
            req_meta <= req_toggle; req_sync <= req_meta;
            if (state != IDLE && state != ACK) timer <= timer + 1'b1;
            case (state)
                IDLE: if (req_sync != ack_toggle) begin
                    timer <= 0; error_hold <= 0; state <= CAPTURE;
                end
                CAPTURE: begin
                    p_addr <= addr_hold; p_data <= data_hold; write_q <= write_hold;
                    if (!allowed || fault) begin error_hold <= 1; state <= ACK; end
                    else state <= ISSUE;
                end
                ISSUE: begin
                    if (!allowed || fault) begin error_hold <= 1; state <= ACK; end
                    else if (p_ready) state <= WAIT_LOW;
                    else if (&timer) begin fault <= 1; error_hold <= 1; state <= ACK; end
                end
                WAIT_LOW: begin
                    if (!allowed || &timer) begin fault <= 1; error_hold <= 1; state <= ACK; end
                    else if (!p_ready) state <= WAIT_HIGH;
                end
                WAIT_HIGH: begin
                    if (!allowed || &timer) begin fault <= 1; error_hold <= 1; state <= ACK; end
                    else if (p_ready) begin result_hold <= p_dout[7:0]; state <= ACK; end
                end
                ACK: begin ack_toggle <= req_sync; state <= IDLE; end
                default: begin fault <= 1; error_hold <= 1; state <= ACK; end
            endcase
        end
    end
endmodule
