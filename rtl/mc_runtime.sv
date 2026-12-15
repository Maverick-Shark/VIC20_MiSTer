// CPU requests are issued early and retired only at a real T65 enable.
// A late response holds the CPU (not the VIC clock); cancelled requests drain.
module mc_runtime (
    input wire clk, available, enable, access, write_enable,
    input wire [22:0] address,
    input wire [7:0] write_data,
    input wire cpu_slot, cpu_step,
    output wire wait_cpu,
    output reg [7:0] read_data = 8'hff,
    output reg error = 0,
    output reg [31:0] stall_count = 0,
    output wire req_valid,
    output reg req_write = 0,
    output reg [22:0] req_addr = 0,
    output reg [7:0] req_data = 0,
    input wire req_ready, rsp_valid, rsp_error,
    input wire [7:0] rsp_data
);
    localparam IDLE=2'd0, SEND=2'd1, WAIT_RSP=2'd2, DONE=2'd3;
    reg [1:0] state = IDLE;
    reg cancelled = 0;
    assign req_valid = state == SEND && enable && available;
    assign wait_cpu = enable && access && (state != DONE || error);
    always @(posedge clk) begin
        if (!available) begin
            state <= IDLE; cancelled <= 0; read_data <= 8'hff; error <= 0;
        end else begin
            if (cpu_slot && wait_cpu && !(&stall_count)) stall_count <= stall_count + 1'b1;
            if (!enable) error <= 0;
            case (state)
                IDLE: if (enable && access && !error) begin
                    req_addr <= address; req_data <= write_data;
                    req_write <= write_enable; cancelled <= 0; state <= SEND;
                end
                SEND: if (!enable) state <= IDLE;
                      else if (req_ready) state <= WAIT_RSP;
                WAIT_RSP: begin
                    if (!enable) cancelled <= 1;
                    if (rsp_valid) begin
                        if (!enable || cancelled) state <= IDLE;
                        else begin
                            error <= rsp_error;
                            read_data <= rsp_error ? 8'hff : rsp_data;
                            state <= DONE;
                        end
                    end
                end
                DONE: if (!enable || cpu_step) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule
