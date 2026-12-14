// hex_overlay -- draws eight 64-bit values as hex in a box at the top left of
// the picture (diagnostics). Each row shows 8 bytes, MSB first, as "hh " groups.
// Glyphs are 8x8, doubled in both directions (16x16 screen pixels per char).
// Counters follow the core's native timing (ce_pix, HBlank/VBlank), so the box
// is drawn before the scaler and works in every output mode.
module hex_overlay #(
    parameter integer X0 = 16,      // first text pixel (pixels after HBlank)
    parameter integer Y0 = 8        // first text line (lines after VBlank)
) (
    input             clk,
    input             ce_pix,
    input             enable,
    input             hblank,
    input             vblank,
    input      [63:0] row0,
    input      [63:0] row1,
    input      [63:0] row2,
    input      [63:0] row3,
    input      [63:0] row4,
    input      [63:0] row5,
    input      [63:0] row6,
    input      [63:0] row7,
    input       [7:0] r_in, g_in, b_in,
    output      [7:0] r_out, g_out, b_out
);
    reg [10:0] x;
    reg  [9:0] y;
    reg        old_hbl;

    always @(posedge clk) if (ce_pix) begin
        old_hbl <= hblank;
        if (hblank) x <= 11'd0;
        else if (~&x) x <= x + 11'd1;
        if (vblank) y <= 10'd0;
        else if (~old_hbl & hblank & ~&y) y <= y + 10'd1;
    end

    wire [10:0] dx = x - X0;
    wire  [9:0] dy = y - Y0;
    wire  [4:0] col  = dx[8:4];                 // 0..23 used
    wire  [2:0] fx   = dx[3:1];
    wire  [2:0] fy   = dy[3:1];
    wire  [2:0] row  = dy[6:4];
    wire        in_box = ~hblank & ~vblank & (x >= X0) & (dx < 11'd384) &
                         (y >= Y0) & (dy < 10'd128);

    // col -> byte (col/3) and position in the "hh " group
    wire  [8:0] c11  = col * 9'd11;
    wire  [2:0] byte_i = c11[7:5];
    wire  [4:0] pos  = col - {byte_i, 1'b0} - byte_i;   // col - 3*byte

    reg  [63:0] rv;
    always @* case (row)
        3'd0:    rv = row0;
        3'd1:    rv = row1;
        3'd2:    rv = row2;
        3'd3:    rv = row3;
        3'd4:    rv = row4;
        3'd5:    rv = row5;
        3'd6:    rv = row6;
        default: rv = row7;
    endcase
    wire  [7:0] bv  = rv[63 - 8*byte_i -: 8];
    wire  [3:0] nib = (pos == 5'd0) ? bv[7:4] : bv[3:0];
    wire        blank_ch = (pos == 5'd2);

    reg [7:0] glyph;
    always @* begin
        case ({nib, fy})
            // 0
            7'h00: glyph = 8'h3C; 7'h01: glyph = 8'h66; 7'h02: glyph = 8'h6E; 7'h03: glyph = 8'h76;
            7'h04: glyph = 8'h66; 7'h05: glyph = 8'h66; 7'h06: glyph = 8'h3C; 7'h07: glyph = 8'h00;
            // 1
            7'h08: glyph = 8'h18; 7'h09: glyph = 8'h38; 7'h0A: glyph = 8'h18; 7'h0B: glyph = 8'h18;
            7'h0C: glyph = 8'h18; 7'h0D: glyph = 8'h18; 7'h0E: glyph = 8'h7E; 7'h0F: glyph = 8'h00;
            // 2
            7'h10: glyph = 8'h3C; 7'h11: glyph = 8'h66; 7'h12: glyph = 8'h06; 7'h13: glyph = 8'h0C;
            7'h14: glyph = 8'h30; 7'h15: glyph = 8'h60; 7'h16: glyph = 8'h7E; 7'h17: glyph = 8'h00;
            // 3
            7'h18: glyph = 8'h3C; 7'h19: glyph = 8'h66; 7'h1A: glyph = 8'h06; 7'h1B: glyph = 8'h1C;
            7'h1C: glyph = 8'h06; 7'h1D: glyph = 8'h66; 7'h1E: glyph = 8'h3C; 7'h1F: glyph = 8'h00;
            // 4
            7'h20: glyph = 8'h0C; 7'h21: glyph = 8'h1C; 7'h22: glyph = 8'h3C; 7'h23: glyph = 8'h6C;
            7'h24: glyph = 8'h7E; 7'h25: glyph = 8'h0C; 7'h26: glyph = 8'h0C; 7'h27: glyph = 8'h00;
            // 5
            7'h28: glyph = 8'h7E; 7'h29: glyph = 8'h60; 7'h2A: glyph = 8'h7C; 7'h2B: glyph = 8'h06;
            7'h2C: glyph = 8'h06; 7'h2D: glyph = 8'h66; 7'h2E: glyph = 8'h3C; 7'h2F: glyph = 8'h00;
            // 6
            7'h30: glyph = 8'h3C; 7'h31: glyph = 8'h60; 7'h32: glyph = 8'h7C; 7'h33: glyph = 8'h66;
            7'h34: glyph = 8'h66; 7'h35: glyph = 8'h66; 7'h36: glyph = 8'h3C; 7'h37: glyph = 8'h00;
            // 7
            7'h38: glyph = 8'h7E; 7'h39: glyph = 8'h06; 7'h3A: glyph = 8'h0C; 7'h3B: glyph = 8'h18;
            7'h3C: glyph = 8'h30; 7'h3D: glyph = 8'h30; 7'h3E: glyph = 8'h30; 7'h3F: glyph = 8'h00;
            // 8
            7'h40: glyph = 8'h3C; 7'h41: glyph = 8'h66; 7'h42: glyph = 8'h66; 7'h43: glyph = 8'h3C;
            7'h44: glyph = 8'h66; 7'h45: glyph = 8'h66; 7'h46: glyph = 8'h3C; 7'h47: glyph = 8'h00;
            // 9
            7'h48: glyph = 8'h3C; 7'h49: glyph = 8'h66; 7'h4A: glyph = 8'h66; 7'h4B: glyph = 8'h3E;
            7'h4C: glyph = 8'h06; 7'h4D: glyph = 8'h0C; 7'h4E: glyph = 8'h38; 7'h4F: glyph = 8'h00;
            // A
            7'h50: glyph = 8'h18; 7'h51: glyph = 8'h3C; 7'h52: glyph = 8'h66; 7'h53: glyph = 8'h66;
            7'h54: glyph = 8'h7E; 7'h55: glyph = 8'h66; 7'h56: glyph = 8'h66; 7'h57: glyph = 8'h00;
            // b
            7'h58: glyph = 8'h60; 7'h59: glyph = 8'h60; 7'h5A: glyph = 8'h7C; 7'h5B: glyph = 8'h66;
            7'h5C: glyph = 8'h66; 7'h5D: glyph = 8'h66; 7'h5E: glyph = 8'h7C; 7'h5F: glyph = 8'h00;
            // C
            7'h60: glyph = 8'h3C; 7'h61: glyph = 8'h66; 7'h62: glyph = 8'h60; 7'h63: glyph = 8'h60;
            7'h64: glyph = 8'h60; 7'h65: glyph = 8'h66; 7'h66: glyph = 8'h3C; 7'h67: glyph = 8'h00;
            // d
            7'h68: glyph = 8'h06; 7'h69: glyph = 8'h06; 7'h6A: glyph = 8'h3E; 7'h6B: glyph = 8'h66;
            7'h6C: glyph = 8'h66; 7'h6D: glyph = 8'h66; 7'h6E: glyph = 8'h3E; 7'h6F: glyph = 8'h00;
            // E
            7'h70: glyph = 8'h7E; 7'h71: glyph = 8'h60; 7'h72: glyph = 8'h60; 7'h73: glyph = 8'h7C;
            7'h74: glyph = 8'h60; 7'h75: glyph = 8'h60; 7'h76: glyph = 8'h7E; 7'h77: glyph = 8'h00;
            // F
            7'h78: glyph = 8'h7E; 7'h79: glyph = 8'h60; 7'h7A: glyph = 8'h60; 7'h7B: glyph = 8'h7C;
            7'h7C: glyph = 8'h60; 7'h7D: glyph = 8'h60; 7'h7E: glyph = 8'h60; 7'h7F: glyph = 8'h00;
        endcase
    end

    wire fg   = ~blank_ch & glyph[3'd7 - fx];
    wire show = enable & in_box;
    assign r_out = show ? {8{fg}} : r_in;
    assign g_out = show ? {8{fg}} : g_in;
    assign b_out = show ? {8{fg}} : b_in;
endmodule
