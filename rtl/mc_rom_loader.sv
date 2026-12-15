// Stage 2: raw ROM download with immediate readback and final CRC sweep.
// Invalid or interrupted streams are drained and never marked verified.
module mc_rom_loader #(
    parameter [26:0] ROM_BYTES = 27'h200000
)(
    input wire clk, reset_n, available,
    input wire download, host_wr,
    input wire [26:0] host_addr,
    input wire [7:0] host_data,
    output wire host_wait,
    output reg verified, failed, active,
    output reg [26:0] length,
    output wire req_valid, req_write,
    output reg [22:0] req_addr,
    output reg [7:0] req_data,
    input wire req_ready, rsp_valid, rsp_error,
    input wire [7:0] rsp_data
);
    localparam IDLE=3'd0, SEND_WRITE=3'd1, WAIT_WRITE=3'd2,
               SEND_READ=3'd3, WAIT_READ=3'd4,
               VERIFY_SEND=3'd5, VERIFY_WAIT=3'd6;
    reg [2:0] state;
    reg armed, ended;
    reg [31:0] input_crc, scan_crc;
    function automatic [31:0] crc_byte(input [31:0] old_crc, input [7:0] value);
        reg [31:0] c;
        integer i;
        begin
            c = old_crc ^ {24'b0,value};
            for (i=0;i<8;i=i+1)
                c = c[0] ? (c >> 1) ^ 32'hedb88320 : (c >> 1);
            crc_byte = c;
        end
    endfunction
    wire start = download && !active && armed;
    wire incoming = download && host_wr && (active || start);
    wire overlap = active && ended && download;
    wire violation = incoming && state != IDLE;
    wire abort_now = failed || !available || overlap || violation;
    wire good_byte = host_addr < ROM_BYTES && host_addr < 27'h800000 &&
                     host_addr == (start ? 27'd0 : length);
    assign req_valid = !abort_now &&
                       (state == SEND_WRITE || state == SEND_READ || state == VERIFY_SEND);
    assign req_write = state == SEND_WRITE;
    // Backpressure applies only to the selected file. Rejected streams drain
    // without holding HPS/OSD; never wait for an uncalibrated or failed device.
    assign host_wait = download && available && (!failed || start) && !overlap &&
                       (host_wr || state != IDLE);
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            armed <= 0; ended <= 0; active <= 0; verified <= 0;
            failed <= 0; length <= 0; state <= IDLE;
            req_addr <= 0; req_data <= 0; input_crc <= 32'hffffffff; scan_crc <= 32'hffffffff;
        end else begin
            // Do not re-arm while an old stream or CRC pass is outstanding.
            if (!download && !active) armed <= 1;
            if (start) begin
                armed <= 0; ended <= 0; active <= 1; verified <= 0;
                failed <= !available; length <= 0; input_crc <= 32'hffffffff;
            end
            if (active && !download) ended <= 1;
            if (active && (!available || overlap || violation)) failed <= 1;
            case (state)
                IDLE: begin
                    if (active && (ended || !download)) begin
                        if (!abort_now && !download && length == ROM_BYTES) begin
                            req_addr <= 0; scan_crc <= 32'hffffffff; state <= VERIFY_SEND;
                        end else begin
                            verified <= 0; failed <= 1; active <= 0; ended <= 0;
                        end
                    end else if (incoming && available && (start || !failed)) begin
                        if (good_byte) begin
                            req_addr <= host_addr[22:0]; req_data <= host_data;
                            state <= SEND_WRITE;
                        end else failed <= 1;
                    end
                end
                SEND_WRITE: if (abort_now) state <= IDLE;
                            else if (req_ready) state <= WAIT_WRITE;
                WAIT_WRITE: if (rsp_valid) begin
                    if (rsp_error || abort_now) begin failed <= 1; state <= IDLE; end
                    else state <= SEND_READ;
                end
                SEND_READ: if (abort_now) state <= IDLE;
                           else if (req_ready) state <= WAIT_READ;
                WAIT_READ: if (rsp_valid) begin
                    if (!rsp_error && !abort_now && rsp_data == req_data) begin
                        length <= length + 1'b1; input_crc <= crc_byte(input_crc,req_data);
                    end else failed <= 1;
                    state <= IDLE;
                end
                VERIFY_SEND: if (abort_now) begin
                    failed <= 1; active <= 0; ended <= 0; state <= IDLE;
                end else if (req_ready) state <= VERIFY_WAIT;
                VERIFY_WAIT: if (rsp_valid) begin
                    if (rsp_error || abort_now || download) begin
                        failed <= 1; active <= 0; ended <= 0; state <= IDLE;
                    end else if ({4'b0,req_addr} == ROM_BYTES-1'b1) begin
                        if (crc_byte(scan_crc,rsp_data) == input_crc) begin
                            verified <= 1; failed <= 0;
                        end else begin verified <= 0; failed <= 1; end
                        active <= 0; ended <= 0; state <= IDLE;
                    end else begin
                        scan_crc <= crc_byte(scan_crc,rsp_data);
                        req_addr <= req_addr + 1'b1; state <= VERIFY_SEND;
                    end
                end
                default: begin failed <= 1; active <= 0; ended <= 0; state <= IDLE; end
            endcase
            if (!available) verified <= 0;
        end
    end
endmodule
