//============================================================================
//  VIC20
//
//  Port to MiSTer
//  Copyright (C) 2017-2019 Sorgelig
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;
 
assign LED_USER  = ioctl_download | |led_disk | tape_led;
assign LED_DISK  = 0;
assign LED_POWER = 0;
assign BUTTONS   = 0;
assign VGA_SCALER= 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

// Status Bit Map:
//              Upper                          Lower
// 0         1         2         3          4         5         6
// 01234567890123456789012345678901 23456789012345678901234567890123
// 0123456789ABCDEFGHIJKLMNOPQRSTUV 0123456789ABCDEFGHIJKLMNOPQRSTUV
// X XXX XXXXXXXXXXXXXXXXXXXXX

`include "build_id.v" 
parameter CONF_STR = {
	"VIC20;;",
	"S0,D64G64,Mount #8;",
	"S1,D64G64,Mount #9;",
	"-;",
	"F1,PRGCRTCT?TAP,Load;",
	"-;",
	"h3RG,Tape Play/Pause;",
	"h3RI,Tape Unload;",
	"h3OH,Tape Sound,Off,On;",
	"h3OM,Tape Autoplay,Yes,No;",
	"h3-;",
	"OJK,Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"O24,Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
	"OCD,Screen center,Both,None,Horz,Vert;",
	"OE,TV mode,PAL,NTSC;",
	"H2d1ON,Vertical Crop,No,Yes;",
	"h2d1ONO,Vertical Crop,No,270,216;",
	"OPQ,Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",
	"-;",
	"O6,ExtRAM $0400(3KB),Off,On;",
	"O7,ExtRAM $2000(8KB),Off,On;",
	"O8,ExtRAM $4000(8KB),Off,On;",
	"O9,ExtRAM $6000(8KB),Off,On;",
	"OA,ExtRAM $A000(8KB),Off,On;",
	"-;",
	"OL,External IEC,Disabled,Enabled;",
	"OB,Cart is writable,No,Yes;", 
	"-;",
	"OF,Kernal,Loadable,Standard;",
	"FC6,ROM,Load Kernal;",
	"-;",
	"R0,Reset;",
	"J,Fire;",
	"V,v",`BUILD_DATE
};

wire [4:0] extram = {status[10:6]};

wire load_prg = (ioctl_index == 'h01);
wire load_crt = (ioctl_index == 'h41);
wire load_ct  = (ioctl_index == 'h81);
wire load_tap = (ioctl_index == 'hC1);
wire load_rom = (ioctl_index == 'h06);

/////////////////  CLOCKS  ////////////////////////

// The generated PLL starts in PAL. Do not reprogram it during power-up
// merely because the HPS status register has not yet been received.
wire clk_sys;
wire pll_locked;
wire [63:0] reconfig_to_pll, reconfig_from_pll;
pll pll
(
    .refclk(CLK_50M),
    .rst(1'b0), // keep HPS communication clock independent of core RESET
    .locked(pll_locked),
    .reconfig_to_pll(reconfig_to_pll),
    .reconfig_from_pll(reconfig_from_pll),
    .outclk_0(clk_sys),
    .outclk_1(CLK_VIDEO)
);

wire cfg_waitrequest;
localparam [2:0] CFG_IDLE=0, CFG_MODE=1, CFG_FRAC=2,
                 CFG_START=3, CFG_SETTLE=4;
reg [2:0] cfg_state = CFG_IDLE;
reg target_pal = 1'b1;
reg active_pal = 1'b1;
reg [15:0] settle_count = 0;
reg req_pal_meta = 1'b1, req_pal_sync = 1'b1;
reg lock_meta = 1'b0, lock_sync = 1'b0;

`ifdef CH96_VIDEO_TEST
wire requested_pal = 1'b1;
`elsif CH96_FIXED_PAL
wire requested_pal = 1'b1;
`else
wire requested_pal = ~status[14];
`endif

wire cfg_write = (cfg_state == CFG_MODE) || (cfg_state == CFG_FRAC) ||
                 (cfg_state == CFG_START);
wire [5:0] cfg_address = (cfg_state == CFG_FRAC) ? 6'd7 :
                        (cfg_state == CFG_START) ? 6'd2 : 6'd0;
wire [31:0] cfg_data = (cfg_state == CFG_FRAC) ?
                      (target_pal ? 32'd3999921597 : 32'd702796321) : 32'd0;

pll_cfg pll_cfg
(
    .mgmt_clk(CLK_50M),
    .mgmt_reset(1'b0),
    .mgmt_waitrequest(cfg_waitrequest),
    .mgmt_read(1'b0),
    .mgmt_readdata(),
    .mgmt_write(cfg_write),
    .mgmt_address(cfg_address),
    .mgmt_writedata(cfg_data),
    .reconfig_to_pll(reconfig_to_pll),
    .reconfig_from_pll(reconfig_from_pll)
);

always @(posedge CLK_50M) begin
    req_pal_meta <= requested_pal;
    req_pal_sync <= req_pal_meta;
    lock_meta <= pll_locked;
    lock_sync <= lock_meta;

    case (cfg_state)
        CFG_IDLE: if (lock_sync && req_pal_sync != active_pal) begin
            target_pal <= req_pal_sync;
            cfg_state <= CFG_MODE;
        end
        CFG_MODE:  if (!cfg_waitrequest) cfg_state <= CFG_FRAC;
        CFG_FRAC:  if (!cfg_waitrequest) cfg_state <= CFG_START;
        CFG_START: if (!cfg_waitrequest) begin
            settle_count <= 0;
            cfg_state <= CFG_SETTLE;
        end
        CFG_SETTLE: begin
            if (!lock_sync || cfg_waitrequest) settle_count <= 0;
            else if (&settle_count) begin
                active_pal <= target_pal;
                cfg_state <= CFG_IDLE;
            end else settle_count <= settle_count + 1'b1;
        end
        default: cfg_state <= CFG_IDLE;
    endcase
end

// Release the emulated machine only after its clock is stable. This
// does not reset hps_io or gate the HPS bus clock.
wire clock_unstable = !pll_locked || (cfg_state != CFG_IDLE);
reg [9:0] boot_count = 0;
reg pal_meta = 1'b1, pal = 1'b1;
always @(posedge clk_sys) begin
    pal_meta <= active_pal;
    pal <= pal_meta;
end
always @(posedge clk_sys or posedge clock_unstable) begin
    if (clock_unstable) boot_count <= 0;
    else if (!(&boot_count)) boot_count <= boot_count + 1'b1;
end
wire tv_reset = !(&boot_count);

reg v20_en = 0;
always @(negedge clk_sys) begin
	reg [1:0] div = 0;

	div <= div + 1'd1;
	v20_en <= !div;
end


/////////////////  HPS  ///////////////////////////

wire [127:0] status;
wire  [1:0] buttons;

wire [31:0] joya, joyb;
wire [10:0] ps2_key;

wire        ioctl_download;
wire [15:0] ioctl_index;
wire        ioctl_wr;
wire        ioctl_wait;
wire [26:0] ioctl_addr; // preserve range checks before narrowing
wire  [7:0] ioctl_dout;
wire [31:0] ioctl_file_ext;
wire        forced_scandoubler;

wire [31:0] sd_lba[2];
wire  [5:0] sd_blk_cnt[2];
wire  [1:0] sd_rd;
wire  [1:0] sd_wr;
wire  [1:0] sd_ack;
wire [13:0] sd_buff_addr;
wire  [7:0] sd_buff_dout;
wire  [7:0] sd_buff_din[2];
wire        sd_buff_wr;
wire  [1:0] img_mounted;
wire        img_readonly;
wire [63:0] img_size;
wire [31:0] drive_img_size = (|img_size[63:32]) ? 32'd0 : img_size[31:0];

wire [21:0] gamma_bus;
wire [35:0] ext_bus;
assign ext_bus[32] = 1'b0;
assign ext_bus[15:0] = 16'd0;

hps_io #(.CONF_STR(CONF_STR), .VDNUM(2), .BLKSZ(1)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),

	.buttons(buttons),
	.status(status),
	.status_in(128'd0),
	.status_set(1'b0),
	.info_req(1'b0),
	.info(8'd0),
	.video_rotated(1'b0),
	.new_vmode(1'b0),
	.EXT_BUS(ext_bus),
	.status_menumask({12'd0,tap_loaded,en1080p,|vcrop,1'b0}),
	.forced_scandoubler(forced_scandoubler),
	.gamma_bus(gamma_bus),

	.ps2_key(ps2_key),

	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_upload_req(1'b0),
	.ioctl_upload_index(8'd0),
	.ioctl_din(8'd0),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_file_ext(ioctl_file_ext),
	.ioctl_wait(ioctl_wait),

	.sd_lba(sd_lba),
	.sd_blk_cnt(sd_blk_cnt),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(sd_buff_din),
	.sd_buff_wr(sd_buff_wr),
	.img_mounted(img_mounted),
	.img_readonly(img_readonly),
	.img_size(img_size),

	.joystick_0(joya),
	.joystick_1(joyb)
);

/////////////////  RESET  /////////////////////////

wire sys_reset = RESET | status[0] | buttons[1] | tv_reset;
wire reset = sys_reset | cart_reset;

////////////////  LOADING  ////////////////////////

reg  [15:0] dl_addr;
reg   [7:0] dl_data;
reg         dl_wr;
reg         cart_reset = 0;
reg   [4:0] cart_blk = 0;

always @(posedge clk_sys) begin
	reg        old_download = 0;
	reg  [3:0] state = 0;
	reg [15:0] addr;

	dl_wr <= 0;
	old_download <= ioctl_download;

	if(ioctl_download && load_prg) begin
		state <= 0;
		if(ioctl_wr) begin
			     if(ioctl_addr == 0) addr[7:0]  <= ioctl_dout;
			else if(ioctl_addr == 1) addr[15:8] <= ioctl_dout;
			else begin
				if(addr<'hA000) begin
					dl_addr <= addr;
					dl_data <= ioctl_dout;
					dl_wr   <= 1;
					addr    <= addr + 1'd1;
				end
			end
		end
	end

	if(old_download && ~ioctl_download && load_prg) state <= 1;
	if(state) state <= state + 1'd1;

	case(state)
		 1: begin dl_addr <= 16'h2d; dl_data <= addr[7:0];  dl_wr <= 1; end
		 3: begin dl_addr <= 16'h2e; dl_data <= addr[15:8]; dl_wr <= 1; end
		 5: begin dl_addr <= 16'h2f; dl_data <= addr[7:0];  dl_wr <= 1; end
		 7: begin dl_addr <= 16'h30; dl_data <= addr[15:8]; dl_wr <= 1; end
		 9: begin dl_addr <= 16'h31; dl_data <= addr[7:0];  dl_wr <= 1; end
		11: begin dl_addr <= 16'h32; dl_data <= addr[15:8]; dl_wr <= 1; end
		13: begin dl_addr <= 16'hae; dl_data <= addr[7:0];  dl_wr <= 1; end
		15: begin dl_addr <= 16'haf; dl_data <= addr[15:8]; dl_wr <= 1; end
	endcase

	if(ioctl_download && load_rom) begin
		state <= 0;
		if(ioctl_wr) begin
			if(ioctl_addr>='h4000 && ioctl_addr<'h8000) begin
				dl_addr <= ioctl_addr[15:0] + 16'h8000;
				dl_data <= ioctl_dout;
				dl_wr   <= 1;
			end
		end
	end

	if(ioctl_download && (load_crt || load_ct)) begin
		if(ioctl_wr) begin
				  if(ioctl_addr == 0 && load_crt) addr[7:0]  <= ioctl_dout;
			else if(ioctl_addr == 1 && load_crt) addr[15:8] <= ioctl_dout;
			else if(addr < 'hC000) begin
				if(addr[15:13] == 3'b000) cart_blk[0] <= 1;
				if(addr[15:13] == 3'b001) cart_blk[1] <= 1;
				if(addr[15:13] == 3'b010) cart_blk[2] <= 1;
				if(addr[15:13] == 3'b011) cart_blk[3] <= 1;
				if(addr[15:13] == 3'b101) cart_blk[4] <= 1;
				dl_addr <= addr;
				dl_data <= ioctl_dout;
				dl_wr   <= 1;
				addr    <= addr + 1'd1;
			end
		end
	end

	if(old_download && ~ioctl_download && load_crt) cart_reset <= 0;
	if(sys_reset) {cart_reset, cart_blk} <= 0;

	if(~old_download & ioctl_download & load_ct) begin
		if(ioctl_file_ext[7:0] >= "2" && ioctl_file_ext[7:0] <= "9") addr <= {ioctl_file_ext[3:0],     12'h000};
		if(ioctl_file_ext[7:0] >= "A" && ioctl_file_ext[7:0] <= "B") addr <= {ioctl_file_ext[3:0]+4'd9,12'h000};
	end
end


///////////////////////////////////////////////////

wire [15:0] joy = joya[15:0] | joyb[15:0];

reg [10:0] v20_key;
always @(posedge clk_sys) begin
	reg [10:0] key;
	
	key <= ps2_key;
	v20_key <= key;
end

reg rom_std = 1'b1;
always @(posedge clk_sys) if(reset) rom_std <= status[15];

VIC20 VIC20
(
	.i_sysclk(clk_sys),
	.i_sysclk_en(v20_en),
	.i_reset(reset|tv_reset),

	//IEC
	.atn_o(v20_iec_atn_o),
	.clk_o(v20_iec_clk_o),
	.data_o(v20_iec_data_o),
	.clk_i(c1541_iec_clk_o & ext_iec_clk),
	.data_i(c1541_iec_data_o & ext_iec_data),

	.i_joy(~{joy[0],joy[1],joy[2],joy[3]}),
	.i_fire(~joy[4]),

	.i_ram_ext_ro(cart_blk & ~{5{status[11]}}),
	.i_ram_ext(extram|cart_blk),

	.o_ce_pix(i_ce_pix),
	.o_video_r(r),
	.o_video_g(g),
	.o_video_b(b),
	.o_hsync(hs),
	.o_vsync(vs),
	.o_hblank(hblank),
	.o_vblank(vblank),
	.i_center(status[13:12]+2'b11),
	.i_pal(pal),
	.i_wide(wide),

	.ps2_key(v20_key),
	.tape_play(key_play),

	.o_audio(audio),

	.cass_read(tape_adc_act ? ~tape_adc : cass_read),
	.cass_motor(cass_motor),
	.cass_sw(~tape_adc_act & cass_sense),

	.rom_std(rom_std),
	.conf_clk(clk_sys),
	.conf_ai(dl_addr),
	.conf_di(dl_data),
	.conf_wr(dl_wr)
);

wire v20_iec_atn_o;
wire v20_iec_data_o;
wire v20_iec_clk_o;

wire [5:0] audio;

assign AUDIO_L = {1'b0,audio, 9'd0} + {cass_aud,10'd0};
assign AUDIO_R = AUDIO_L;
assign AUDIO_MIX = 0;
assign AUDIO_S = 0;

wire hs, vs, hblank, vblank, i_ce_pix;
wire [3:0] r,g,b;

wire [2:0] scale = status[4:2];
wire [2:0] sl = scale ? scale - 1'd1 : 3'd0;

wire ce_sd;
assign VGA_F1 = 0;
assign VGA_SL = sl[1:0];

// Sample the related PLL clock's pixel enable. The original VIC-I
// supplies a one-clk_sys enable, wide enough for the 2x video clock.
wire source_ce, source_hs, source_vs, source_hblank, source_vblank;
wire [3:0] source_r, source_g, source_b;
`ifdef CH96_VIDEO_TEST
// Independent 284x312 PAL raster, 4.433618 MHz pixel rate.
// Uses the same video mixer, scaler, HPS and OSD as normal operation.
reg [3:0] test_div = 0;
reg [8:0] test_x = 0, test_y = 0;
always @(posedge CLK_VIDEO) begin
    test_div <= test_div + 1'b1;
    if (&test_div) begin
        if (test_x == 9'd283) begin
            test_x <= 0;
            test_y <= (test_y == 9'd311) ? 9'd0 : test_y + 1'b1;
        end else test_x <= test_x + 1'b1;
    end
end
assign source_ce = &test_div;
assign source_hs = (test_x >= 9'd20); // active low like VIC20 outputs
assign source_vs = (test_y >= 9'd4);
assign source_hblank = (test_x < 9'd44 || test_x >= 9'd272);
assign source_vblank = (test_y < 9'd28 || test_y >= 9'd308);
assign source_r = {4{test_x[7]}};
assign source_g = {4{test_x[6]}};
assign source_b = {4{test_x[5]}};
`else
assign {source_ce,source_hs,source_vs,source_hblank,source_vblank} =
       {i_ce_pix,hs,vs,hblank,vblank};
assign {source_r,source_g,source_b} = {r,g,b};
`endif
reg ce_pix = 0;
reg old_ce = 0;
always @(posedge CLK_VIDEO) begin
    old_ce <= source_ce;
    ce_pix <= ~old_ce & source_ce;
end


wire [7:0] clean_r,clean_g,clean_b;
wire [3:0] R = clean_r[7:4], G = clean_g[7:4], B = clean_b[7:4];
wire VSync,HSync,HBlank,VBlank;

reg hs_o = 0, vs_o = 0;
always @(posedge CLK_VIDEO) begin
	if(ce_pix) begin
		hs_o <= ~source_hs;
		if(~hs_o & ~source_hs) vs_o <= ~source_vs;
	end
end

video_cleaner video_cleaner
(
	.clk_vid(CLK_VIDEO),
	.ce_pix(ce_pix),

	.R({source_r,source_r}),
	.G({source_g,source_g}),
	.B({source_b,source_b}),
	.DE_in(~(source_hblank | source_vblank)),
	.interlace(1'b0),
	.f1(1'b0),

	.HSync(hs_o),
	.VSync(vs_o),
	.HBlank(source_hblank),
	.VBlank(source_vblank),

	// video output signals
	.VGA_R(clean_r),
	.VGA_G(clean_g),
	.VGA_B(clean_b),
	.VGA_VS(VSync),
	.VGA_HS(HSync),

	// optional aligned blank
	.HBlank_out(HBlank),
	.VBlank_out(VBlank)
); 

reg [9:0] vcrop = 0;
reg wide = 0;
always @(posedge CLK_VIDEO) begin
	vcrop <= 0;
	wide <= 0;
	if(HDMI_WIDTH >= (HDMI_HEIGHT + HDMI_HEIGHT[11:1]) && !forced_scandoubler && !scale) begin
		if(HDMI_HEIGHT == 480)  vcrop <= 240;
		if(HDMI_HEIGHT == 600)  begin vcrop <= 200; wide <= vcrop_en; end
		if(HDMI_HEIGHT == 720)  vcrop <= 240;
		if(HDMI_HEIGHT == 768)  vcrop <= 256; // NTSC mode has 245 visible lines only!
		if(HDMI_HEIGHT == 800)  begin vcrop <= 200; wide <= vcrop_en; end
		if(HDMI_HEIGHT == 1080) vcrop <= (~pal | status[24]) ? 10'd216 : 10'd270;
		if(HDMI_HEIGHT == 1200) vcrop <= 240;
	end
end

reg en1080p = 0;
always @(posedge CLK_VIDEO) en1080p <= (HDMI_WIDTH == 1920) && (HDMI_HEIGHT == 1080);

wire [1:0] ar = status[20:19];
wire vcrop_en = en1080p ? |status[24:23] : status[23];
wire vga_de;
video_freak video_freak
(
	.*,
	.VGA_DE_IN(vga_de),
	.ARX((!ar) ? ((wide & pal) ? 12'd330 : (wide & ~pal) ? 12'd390 : 12'd400) : (ar - 1'd1)),
	.ARY((!ar) ? 12'd300 : 12'd0),
	.CROP_SIZE(vcrop_en ? {2'b0,vcrop} : 12'd0),
	.CROP_OFF(5'd0),
	.SCALE({1'b0,status[26:25]})
);

video_mixer #(256, 1, 1) mixer
(
    .CLK_VIDEO(CLK_VIDEO),
    .ce_pix(ce_pix),
    .CE_PIXEL(CE_PIXEL),
    .R(R), .G(G), .B(B),
    .HSync(HSync), .VSync(VSync),
    .HBlank(HBlank), .VBlank(VBlank),
    .gamma_bus(gamma_bus),
    .hq2x(scale == 1),
    .scandoubler(scale || forced_scandoubler),
    .HDMI_FREEZE(HDMI_FREEZE),
    .freeze_sync(),
    .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B),
    .VGA_HS(VGA_HS), .VGA_VS(VGA_VS), .VGA_DE(vga_de)
);

///////////////////////////////////////////////////

wire [1:0] led_disk;

wire c1541_iec_data_o;
wire c1541_iec_clk_o;

c1541_multi #(.PARPORT(0)) c1541
(
	.clk(clk_sys),
	.reset({reset|tv_reset | ~drive_mounted[1], reset|tv_reset | ~drive_mounted[0]}),
	.ce(ce_c1541),

	.img_mounted(img_mounted),
	.img_readonly(img_readonly),
	.img_size(drive_img_size),

	.gcr_mode(2'b11),

	.led(led_disk),

	.iec_atn_i(v20_iec_atn_o),
	.iec_data_i(v20_iec_data_o & ext_iec_data),
	.iec_clk_i(v20_iec_clk_o & ext_iec_clk),
	.iec_data_o(c1541_iec_data_o),
	.iec_clk_o(c1541_iec_clk_o),

	.clk_sys(clk_sys),

	.sd_lba(sd_lba),
	.sd_blk_cnt(sd_blk_cnt),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(sd_buff_din),
	.sd_buff_wr(sd_buff_wr),
	
	.rom_addr(ioctl_addr[13:0]),
	.rom_data(ioctl_dout),
	.rom_wr(ioctl_wr && (ioctl_addr[26:14] == 0) && load_rom),
	.rom_std(rom_std)
);

reg [1:0] drive_mounted = 0;
always @(posedge clk_sys) begin 
	if(img_mounted[0]) drive_mounted[0] <= |drive_img_size;
	if(img_mounted[1]) drive_mounted[1] <= |drive_img_size;
end

reg ce_c1541;
always @(negedge clk_sys) begin
	int sum = 0;
	int msum;
	
	msum <= pal ? 35468944 : 32727260;

	ce_c1541 <= 0;
	sum = sum + 16000000;
	if(sum >= msum) begin
		sum = sum - msum;
		ce_c1541 <= 1;
	end
end

`ifdef MISTER_CHAMELEON96
wire ext_iec_en   = 1'b0; // board has no external IEC pins
`else
wire ext_iec_en   = status[21];
`endif
wire ext_iec_clk  = USER_IN[2] | ~ext_iec_en;
wire ext_iec_data = USER_IN[4] | ~ext_iec_en;

assign USER_OUT[0] = 1;
assign USER_OUT[1] = 1;
assign USER_OUT[2] = (v20_iec_clk_o & c1541_iec_clk_o)  | ~ext_iec_en;
assign USER_OUT[3] = ~(reset|tv_reset) | ~ext_iec_en;
assign USER_OUT[4] = (v20_iec_data_o & c1541_iec_data_o) | ~ext_iec_en;
assign USER_OUT[5] = v20_iec_atn_o | ~ext_iec_en;
assign USER_OUT[6] = 1;

/////////////////////////////////////////////////

assign DDRAM_CLK = clk_sys;
`ifdef MISTER_CHAMELEON96
// 32 MiB reserved TAP region; verify the Chameleon96 Linux no-map layout.
localparam [28:0] TAP_DDR_BASE = 29'h03400000; // physical 0x1A000000
`else
localparam [28:0] TAP_DDR_BASE = 29'h06000000; // MiSTer 0x30000000
`endif

wire [24:0] tap_mem_addr;
wire [7:0] tap_mem_din, tap_data, tap_fifo_data;
wire tap_wr, tap_rd, tap_data_ready;
wire tap_reset, tap_wrreq, tap_wrfull, tap_finish, tap_loaded;
wire tap_autoplay;
wire [1:0] tap_version;
wire cass_sense, key_play;
wire cass_motor, cass_read, cass_aud, tape_led;

// Recovery diagnostic: remove the cassette transport and its HPS wait
// signal from the synthesized netlist; the scaler still uses HPS DDR.
`ifdef CH96_NO_TAP
assign DDRAM_BURSTCNT = 8'd1;
assign DDRAM_ADDR = TAP_DDR_BASE;
assign DDRAM_RD = 1'b0;
assign DDRAM_WE = 1'b0;
assign DDRAM_DIN = 64'd0;
assign DDRAM_BE = 8'd0;
assign ioctl_wait = 1'b0;
assign tap_loaded = 1'b0;
assign tape_led = 1'b0;
assign cass_sense = 1'b1;
assign cass_read = 1'b1;
assign cass_aud = 1'b0;
`else
ddram #(.BASE_WORD_ADDR(TAP_DDR_BASE)) ddram
(
    .*,
    .addr(tap_mem_addr),
    .dout(tap_data),
    .din(tap_mem_din),
    .we(tap_wr),
    .rd(tap_rd),
    .ready(tap_data_ready)
);

tap_buffer tap_buffer
(
    .clk(clk_sys),
    .reset(reset),
    .unload(status[18]),
    .download(ioctl_download & load_tap),
    .host_wr(ioctl_wr),
    .host_addr(ioctl_addr),
    .host_data(ioctl_dout),
    .host_wait(ioctl_wait),
    .autoplay_enable(~status[22]),
    .autoplay(tap_autoplay),
    .tap_version(tap_version),
    .loaded(tap_loaded),
    .mem_addr(tap_mem_addr),
    .mem_din(tap_mem_din),
    .mem_we(tap_wr),
    .mem_rd(tap_rd),
    .mem_dout(tap_data),
    .mem_ready(tap_data_ready),
    .fifo_reset(tap_reset),
    .fifo_full(tap_wrfull),
    .fifo_error(tap_finish),
    .fifo_data(tap_fifo_data),
    .fifo_wrreq(tap_wrreq)
);

reg [26:0] act_cnt = 0;
always @(posedge clk_sys) act_cnt <= act_cnt + (cass_sense ? 4'd1 : 4'd8);
assign tape_led = tap_loaded && (act_cnt[26] ? ((cass_sense | ~cass_motor) && act_cnt[25:18] > act_cnt[7:0]) : act_cnt[25:18] <= act_cnt[7:0]);

wire cass_run;
assign cass_aud = cass_read & status[17] & ~cass_sense & ~cass_motor;

c1530 c1530
(
	.clk32(clk_sys),
	.restart_tape(tap_reset),
	
	.wav_mode(1'b0),
	.tap_version(tap_version),

	.host_tap_in(tap_fifo_data),
	.host_tap_wrreq(tap_wrreq),
	.tap_fifo_wrfull(tap_wrfull),
	.tap_fifo_error(tap_finish),

	.osd_play_stop_toggle(status[16]|key_play|tap_autoplay),
	.cass_motor(cass_motor),
	.cass_write(1'b0),
	.cass_sense(cass_sense),
	.cass_read(cass_read),
	.cass_run(cass_run),
	.ear_input(1'b0)
);

`endif // CH96_NO_TAP

wire tape_adc, tape_adc_act;
`ifdef MISTER_CHAMELEON96
assign tape_adc = 1'b0;
assign tape_adc_act = 1'b0;
`else
ltc2308_tape #(.CLK_RATE(35468944)) ltc2308_tape
(
  .clk(clk_sys),
  .ADC_BUS(ADC_BUS),
  .dout(tape_adc),
  .active(tape_adc_act)
);
`endif

endmodule
