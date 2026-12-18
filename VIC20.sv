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

`ifdef VIC20_CH96
	`include "sys/memory.vh"
`endif

module emu
(
	`include "sys/emu_ports.vh"
);

assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;
 
`ifdef VIC20_MC_RUNTIME
assign LED_USER = ioctl_download | |led_disk | tape_led | nv_dirty;
`else
assign LED_USER = ioctl_download | |led_disk | tape_led | mc_verified;
`endif
assign LED_DISK  = 0;
assign LED_POWER = 0;
assign BUTTONS   = 0;
assign VGA_SCALER= 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 1'b0;
assign HDMI_BOB_DEINT = 1'b0;

// Chip 1 is enabled only in the experimental MegaCart diagnostic build.
`ifndef VIC20_MC_PSRAM
assign PSRAM_SCLK = 1'b0;
assign PSRAM_CE_N = 1'b1;
assign PSRAM_SIO_OUT = 4'b0;
assign PSRAM_SIO_OE = 4'b0;
`endif
assign PSRAM2_SCLK = 1'b0;
assign PSRAM2_CE_N = 1'b1;
assign PSRAM2_SIO_OUT = 4'b0;
assign PSRAM2_SIO_OE = 4'b0;
`ifdef MISTER_FB
assign FB_EN = 1'b0;
assign {FB_FORMAT,FB_WIDTH,FB_HEIGHT,FB_BASE,FB_STRIDE} = '0;
`ifdef MISTER_FB_PALETTE
assign {FB_PAL_CLK,FB_PAL_ADDR,FB_PAL_DOUT,FB_PAL_WR} = '0;
`endif
`endif

// Status Bit Map:
//              Upper                          Lower
// 0         1         2         3          4         5         6
// 01234567890123456789012345678901 23456789012345678901234567890123
// 0123456789ABCDEFGHIJKLMNOPQRSTUV 0123456789ABCDEFGHIJKLMNOPQRSTUV
// X XXX XXXXXXXXXXXXXXXXXXXXX

`include "build_id.v" 
parameter CONF_STR = {
	"VIC20;;",
`ifdef VIC20_MC_RUNTIME
	"S1,D64G64,Mount #8;",
	"S2,D64G64,Mount #9;",
`else
	"S0,D64G64,Mount #8;",
	"S1,D64G64,Mount #9;",
`endif
	"-;",
	"F1,PRGCRTCT?TAP,Load;",
`ifdef VIC20_MC_PSRAM
	`ifdef VIC20_MC_RUNTIME
	"h4FS2,CRTROM,Load MegaCart;",
	"h5RS,Save NVRAM;",
	"h5OT,Autosave,Off,On;",
	"RR,Reset & Detach Cartridge;",
`else
	"h4F2,ROM,Verify MegaCart ROM;",
`endif
`endif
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
`ifndef VIC20_CH96
	"OL,External IEC,Disabled,Enabled;",
`endif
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

wire load_tap = (ioctl_index == 'hC1);
wire load_rom = (ioctl_index == 'h06);

/////////////////  CLOCKS  ////////////////////////

wire pal = ~status[14];

wire clk_sys;
pll pll
(
	.refclk(CLK_50M),
	.rst(1'b0),
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll),
	.outclk_0(clk_sys),
	.outclk_1(CLK_VIDEO)
);

wire [63:0] reconfig_to_pll;
wire [63:0] reconfig_from_pll;
wire        cfg_waitrequest;
reg         cfg_write;
reg   [5:0] cfg_address;
reg  [31:0] cfg_data;

pll_cfg pll_cfg
(
	.mgmt_clk(CLK_50M),
	.mgmt_reset(0),
	.mgmt_waitrequest(cfg_waitrequest),
	.mgmt_read(0),
	.mgmt_readdata(),
	.mgmt_write(cfg_write),
	.mgmt_address(cfg_address),
	.mgmt_writedata(cfg_data),
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll)
);

reg tv_reset = 0;
always @(posedge CLK_50M) begin
	reg pald = 0, pald2 = 0;
	reg [2:0] state = 0;

	pald  <= pal;
	pald2 <= pald;

	cfg_write <= 0;
	if(pald2 != pald) state <= 1;

	if(!cfg_waitrequest) begin
		if(state) state<=state+1'd1;
		case(state)
			0: tv_reset <= 0;
			1: begin
					tv_reset <= 1;
					cfg_address <= 0;
					cfg_data <= 0;
					cfg_write <= 1;
				end
			3: begin
					cfg_address <= 7;
					cfg_data <= pald2 ? 32'd3999921597 : 32'd702796321;
					cfg_write <= 1;
				end
			5: begin
					cfg_address <= 2;
					cfg_data <= 0;
					cfg_write <= 1;
				end
		endcase
	end
end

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
wire tape_ioctl_wait, mc_ioctl_wait, mc_calibrated, mc_verified;
wire mc_attached, mc_cpu_wait, mc_soft_reset;
wire [7:0] mc_cpu_data;
wire mc_bus_sel, mc_bus_read, mc_cpu_slot, mc_cpu_step;
wire [15:0] mc_bus_addr;
wire [7:0] mc_bus_data;
assign ioctl_wait = tape_ioctl_wait | mc_ioctl_wait;
wire [26:0] ioctl_addr;
wire  [7:0] ioctl_dout;
wire [31:0] ioctl_file_ext;
wire        forced_scandoubler;

// Keep the normal core's two-disk ABI. Runtime builds reserve slot 0 for FS2.
`ifdef VIC20_MC_RUNTIME
localparam integer DRIVE_BASE=1, VDNUM=3;
`else
localparam integer DRIVE_BASE=0, VDNUM=2;
`endif
wire [31:0] sd_lba[VDNUM];
wire  [5:0] sd_blk_cnt[VDNUM];
wire [VDNUM-1:0] sd_rd, sd_wr, sd_ack;
wire [31:0] drive_lba[2];
wire [5:0] drive_blk_cnt[2];
wire [1:0] drive_rd, drive_wr, drive_ack;
wire [7:0] drive_buff_din[2];
wire [1:0] drive_img_mounted;
wire nv_dirty, nv_writable;

wire [13:0] sd_buff_addr;
wire  [7:0] sd_buff_dout;
wire  [7:0] sd_buff_din[VDNUM];
wire        sd_buff_wr;
wire [VDNUM-1:0] img_mounted;
wire        img_readonly;
wire [63:0] img_size;
wire [31:0] drive_img_size = (|img_size[63:32]) ? 32'd0 : img_size[31:0];
genvar drive_idx;
generate for(drive_idx=0;drive_idx<2;drive_idx=drive_idx+1) begin: drive_slots
    assign sd_lba[DRIVE_BASE+drive_idx]=drive_lba[drive_idx];
    assign sd_blk_cnt[DRIVE_BASE+drive_idx]=drive_blk_cnt[drive_idx];
    assign sd_rd[DRIVE_BASE+drive_idx]=drive_rd[drive_idx];
    assign sd_wr[DRIVE_BASE+drive_idx]=drive_wr[drive_idx];
    assign drive_ack[drive_idx]=sd_ack[DRIVE_BASE+drive_idx];
    assign sd_buff_din[DRIVE_BASE+drive_idx]=drive_buff_din[drive_idx];
    assign drive_img_mounted[drive_idx]=img_mounted[DRIVE_BASE+drive_idx];
end endgenerate

wire [21:0] gamma_bus;
wire [35:0] ext_bus;
assign ext_bus[32] = 1'b0;
assign ext_bus[15:0] = 16'd0;

hps_io #(.CONF_STR(CONF_STR), .VDNUM(VDNUM), .BLKSZ(1)) hps_io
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
	.status_menumask({10'd0,nv_writable,mc_calibrated,tap_loaded,en1080p,|vcrop,1'b0}),
	.forced_scandoubler(forced_scandoubler),
	.gamma_bus(gamma_bus),

	.ps2_key(ps2_key),

	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_file_ext(ioctl_file_ext),
	.ioctl_wait(ioctl_wait),
	.ioctl_upload_req(1'b0),
	.ioctl_upload_index(8'd0),
	.ioctl_din(8'd0),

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

// Dedicated PSRAM PLL; independent of the VIC20 PAL/NTSC PLL.
`ifdef VIC20_MC_PSRAM
wire mc_clk_ram, mc_clk_cap, mc_pll_locked;
wire run_req_valid, run_req_write, run_req_ready, run_rsp_valid, run_rsp_error;
wire [22:0] run_req_addr;
wire [7:0] run_req_data, run_rsp_data;
wire mc_phase_en, mc_phase_done, mc_updn;
wire [4:0] mc_cntsel;
(* keep *) wire mc_failed, mc_active;
(* keep *) wire [26:0] mc_length;
(* keep *) wire [63:0] mc_cal_status;
pll_mc_psram pll_mc_psram (
    .refclk(CLK_50M), .rst(1'b0), .locked(mc_pll_locked),
    .outclk_0(mc_clk_ram), .outclk_1(mc_clk_cap),
    .scanclk(CLK_50M), .phase_en(mc_phase_en), .phase_done(mc_phase_done),
    .updn(mc_updn), .cntsel(mc_cntsel)
);
assign PSRAM_SCLK = mc_clk_ram;
mc_psram_stage12 #(.PHASE_STEPS(20), .CAP_COUNTER(5'd1)) mc_test (
    .clk_sys(clk_sys), .clk_ram(mc_clk_ram), .clk_cap(mc_clk_cap),
    .scanclk(CLK_50M), .pll_locked(mc_pll_locked),
    .phase_done(mc_phase_done), .phase_en(mc_phase_en), .updn(mc_updn), .cntsel(mc_cntsel),
    .ce_n(PSRAM_CE_N), .sio_out(PSRAM_SIO_OUT), .sio_oe(PSRAM_SIO_OE), .sio_in(PSRAM_SIO_IN),
    .download(ioctl_download && ioctl_index[4:0] == 5'd2),
    .host_wr(ioctl_wr), .host_addr(ioctl_addr), .host_data(ioctl_dout),
    .host_wait(mc_ioctl_wait), .calibrated(mc_calibrated), .verified(mc_verified),
    .failed(mc_failed), .active(mc_active), .length(mc_length), .cal_status(mc_cal_status),
    .run_req_valid(run_req_valid), .run_req_write(run_req_write), .run_req_addr(run_req_addr),
    .run_req_data(run_req_data), .run_req_ready(run_req_ready), .run_rsp_valid(run_rsp_valid),
    .run_rsp_error(run_rsp_error), .run_rsp_data(run_rsp_data)
);
`else
assign mc_ioctl_wait = 1'b0;
assign mc_calibrated = 1'b0;
assign mc_verified = 1'b0;
`endif

/////////////////  RESET  /////////////////////////

wire sys_reset = RESET | status[0] | buttons[1];
wire reset = sys_reset;
wire mc_attach_reset;
`ifdef VIC20_MC_RUNTIME
`ifdef VIC20_MC_PSRAM
reg attached = 0, attach_reset = 0, attach_pending = 0;
wire nv_session_ready, nv_wait, runtime_wait;
(* keep *) wire nv_fault, nv_busy;
reg old_save=0, old_osd=0;
wire save_request = (status[28] && !old_save) || (status[29] && OSD_STATUS && !old_osd);
always @(posedge clk_sys) begin old_save<=status[28]; old_osd<=OSD_STATUS; end
wire mc_download = ioctl_download && ioctl_index[4:0] == 5'd2;
wire other_cart = ioctl_download && (ioctl_index == 16'h41 || ioctl_index == 16'h81);
wire runtime_error;
always @(posedge clk_sys) begin
    attach_reset <= 0;
    if (mc_download) attach_pending <= 1;
    if (RESET || status[27] || other_cart || runtime_error) attach_pending <= 0;
    if (RESET || status[27] || other_cart || mc_download || !mc_verified ||
        !mc_calibrated || runtime_error || !nv_session_ready) begin
        attached <= 0;
        if (attached) attach_reset <= 1;
    end else if (attach_pending && mc_verified && nv_session_ready && !mc_download) begin
        attached <= 1;
        attach_pending <= 0;
        attach_reset <= 1;
    end
end
assign mc_attached = attached && mc_verified && mc_calibrated && nv_session_ready &&
                     !mc_download && !other_cart && !status[27] && !runtime_error;
assign mc_attach_reset = attach_reset;
wire [22:0] mapped_addr;
wire mapped_wr_n, nvram_sel;
wire mapper_reset_n = mc_attached && !sys_reset && !attach_reset && !tv_reset;
// Soft reset intentionally does not reset mapper bank registers.
wire io2 = mc_bus_addr[15:10] == 6'b100110;
wire io3 = mc_bus_addr[15:10] == 6'b100111;
wire blk123 = !mc_bus_addr[15] && (mc_bus_addr[14] || mc_bus_addr[13]);
wire blk5 = mc_bus_addr[15:13] == 3'b101;
wire ram123 = mc_bus_addr[15:12] == 0 && mc_bus_addr[11:10] != 0;
megacart mc_mapper (
    .clk(clk_sys), .reset_n(mapper_reset_n),
    .vic_commit(mc_cpu_step && mc_bus_sel),
    .vic_addr(mc_bus_addr), .vic_wr_n(mc_bus_read),
    .vic_io2_sel(io2), .vic_io3_sel(io3), .vic_blk123_sel(blk123),
    .vic_blk5_sel(blk5), .vic_ram123_sel(ram123), .vic_data(mc_bus_data),
    .mc_addr(mapped_addr), .mc_wr_n(mapped_wr_n), .mc_nvram_sel(nvram_sel),
    .mc_soft_reset(mc_soft_reset)
);
wire [7:0] nvram_data;
assign sd_lba[0]=32'd0;
assign sd_blk_cnt[0]=6'd31;
mc_nvram nv_store (
    .clk(clk_sys), .download(mc_download), .mounted(img_mounted[0]),
    .readonly(img_readonly), .image_size(img_size),
    .attached(mc_attached), .save_request(save_request),
    .cpu_addr(mc_bus_addr[12:0]), .cpu_din(mc_bus_data),
    .cpu_wr(mapper_reset_n && mc_cpu_step && mc_bus_sel && nvram_sel && !mapped_wr_n),
    .cpu_dout(nvram_data), .cpu_wait(nv_wait), .session_ready(nv_session_ready),
    .dirty(nv_dirty), .fault(nv_fault), .busy(nv_busy), .writable(nv_writable),
    .sd_rd(sd_rd[0]), .sd_wr(sd_wr[0]), .sd_ack(sd_ack[0]),
    .sd_other_ack(|drive_ack), .sd_buff_wr(sd_buff_wr),
    .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din[0])
);
assign mc_cpu_wait=runtime_wait || (nvram_sel && nv_wait);
wire ram_access = mc_bus_sel && !nvram_sel &&
                  (mc_bus_read || !mapped_wr_n);
wire [7:0] runtime_data;
(* keep *) wire [31:0] mc_stall_count;
mc_runtime runtime_access (
    .clk(clk_sys), .available(mc_calibrated), 
    .enable(mapper_reset_n && !mc_soft_reset && !mc_download && !other_cart && !status[27]),
    .access(ram_access), .write_enable(!mapped_wr_n),
    .address(mapped_addr), .write_data(mc_bus_data),
    .cpu_slot(mc_cpu_slot), .cpu_step(mc_cpu_step), .wait_cpu(runtime_wait),
    .read_data(runtime_data), .error(runtime_error), .stall_count(mc_stall_count),
    .req_valid(run_req_valid), .req_write(run_req_write), .req_addr(run_req_addr),
    .req_data(run_req_data), .req_ready(run_req_ready),
    .rsp_valid(run_rsp_valid), .rsp_error(run_rsp_error), .rsp_data(run_rsp_data)
);
assign mc_cpu_data = nvram_sel ? nvram_data : runtime_data;
`endif
`endif
`ifndef VIC20_MC_RUNTIME
assign mc_attached = 0;
assign mc_attach_reset = 0;
assign mc_soft_reset = 0;
assign mc_cpu_wait = 0;
assign mc_cpu_data = 8'hff;
assign nv_dirty=1'b0;
assign nv_writable=1'b0;
`ifdef VIC20_MC_PSRAM
assign run_req_valid = 0;
assign run_req_write = 0;
assign run_req_addr = 0;
assign run_req_data = 0;
`endif
`endif

////////////////  LOADING  ////////////////////////

wire [15:0] dl_addr;
wire [7:0] dl_data;
wire dl_wr;
wire [4:0] cart_blk;

vic20_loader loader
(
	.clk(clk_sys),
	.reset(sys_reset),
	.download(ioctl_download),
	.file_index(ioctl_index),
	.extension(ioctl_file_ext[7:0]),
	.host_wr(ioctl_wr),
	.host_addr(ioctl_addr),
	.host_data(ioctl_dout),
	.mem_addr(dl_addr),
	.mem_data(dl_data),
	.mem_wr(dl_wr),
	.cart_blocks(cart_blk)
);

///////////////////////////////////////////////////

wire [15:0] joy = joya[15:0] | joyb[15:0];

reg [10:0] v20_key;
always @(posedge clk_sys) begin
	reg [10:0] key;
	
	key <= ps2_key;
	v20_key <= key;
end

reg rom_std;
always @(posedge clk_sys) if(reset) rom_std <= status[15];

VIC20 VIC20
(
	.i_sysclk(clk_sys),
	.i_sysclk_en(v20_en),
	.i_reset(reset|tv_reset|mc_attach_reset|mc_soft_reset),
	.i_extmem_en(mc_attached), .i_extmem_wait(mc_cpu_wait), .i_extmem_data(mc_cpu_data),
	.o_extmem_sel(mc_bus_sel), .o_extmem_r_wn(mc_bus_read), .o_extmem_addr(mc_bus_addr),
	.o_extmem_data(mc_bus_data), .o_cpu_slot(mc_cpu_slot), .o_cpu_step(mc_cpu_step),

	//IEC
	.atn_o(v20_iec_atn_o),
	.clk_o(v20_iec_clk_o),
	.data_o(v20_iec_data_o),
	.clk_i(c1541_iec_clk_o & ext_iec_clk),
	.data_i(c1541_iec_data_o & ext_iec_data),

	.i_joy(~{joy[0],joy[1],joy[2],joy[3]}),
	.i_fire(~joy[4]),

	.i_ram_ext_ro(cart_blk & ~{5{status[11]}}),
	.i_ram_ext(mc_attached ? 5'b0 : (extram|cart_blk)),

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
	.cass_write(cass_write),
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

reg ce_pix;
always @(posedge CLK_VIDEO) begin
	reg old_ce;
	
	old_ce <= i_ce_pix;
	ce_pix <= ~old_ce & i_ce_pix;
end


wire [7:0] clean_r,clean_g,clean_b;
wire [3:0] R = clean_r[7:4], G = clean_g[7:4], B = clean_b[7:4];
wire VSync,HSync,HBlank,VBlank;

reg hs_o, vs_o;
always @(posedge CLK_VIDEO) begin
	if(ce_pix) begin
		hs_o <= ~hs;
		if(~hs_o & ~hs) vs_o <= ~vs;
	end
end

video_cleaner video_cleaner
(
	.clk_vid(CLK_VIDEO),
	.ce_pix(ce_pix),

	.R({r,r}),
	.G({g,g}),
	.B({b,b}),
	.DE_in(~(hblank | vblank)),
	.interlace(1'b0),
	.f1(1'b0),

	.HSync(hs_o),
	.VSync(vs_o),
	.HBlank(hblank),
	.VBlank(vblank),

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

reg [9:0] vcrop;
reg wide;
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

reg en1080p;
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
	.*,
	.hq2x(scale == 1),
	.scandoubler(scale || forced_scandoubler),
	.freeze_sync(),
	.VGA_DE(vga_de)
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

	.img_mounted(drive_img_mounted),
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

	.sd_lba(drive_lba),
	.sd_blk_cnt(drive_blk_cnt),
	.sd_rd(drive_rd),
	.sd_wr(drive_wr),
	.sd_ack(drive_ack),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(drive_buff_din),
	.sd_buff_wr(sd_buff_wr),
	
	.rom_addr(ioctl_addr[13:0]),
	.rom_data(ioctl_dout),
	.rom_wr(ioctl_download && ioctl_wr && (ioctl_addr[26:14] == 0) && load_rom),
	.rom_std(rom_std)
);

reg [1:0] drive_mounted = 0;
always @(posedge clk_sys) begin 
	if(drive_img_mounted[0]) drive_mounted[0] <= |drive_img_size;
	if(drive_img_mounted[1]) drive_mounted[1] <= |drive_img_size;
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

`ifdef VIC20_CH96
wire ext_iec_en   = 1'b0;
`else
`ifdef VIC20_CH96
wire ext_iec_en = 1'b0;
`else
wire ext_iec_en = status[21];
`endif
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
wire [24:0] tap_mem_addr;
wire [7:0] tap_mem_din, tap_mem_dout;
wire tap_mem_rd, tap_mem_we, tap_mem_ready;
wire tap_reset, tap_finish, tap_loaded, tap_autoplay;
wire tap_wrreq, tap_wrfull;
wire [7:0] tap_data;
wire [1:0] tap_version;
wire cass_sense, key_play;

`ifdef VIC20_CH96
ddram #(.BASE(`CH96_TAP_BASE)) ddram
`else
ddram ddram
`endif
(
	.*,
	.reset(RESET),
	.addr(tap_mem_addr),
	.dout(tap_mem_dout),
	.din(tap_mem_din),
	.we(tap_mem_we),
	.rd(tap_mem_rd),
	.ready(tap_mem_ready)
);

vic20_tape tape
(
	.clk(clk_sys),
	.reset(reset),
	.eject(status[18]),
	.finished(tap_finish),
	.no_autoplay(status[22]),
	.download(ioctl_download && load_tap),
	.host_wr(ioctl_wr),
	.host_addr(ioctl_addr),
	.host_data(ioctl_dout),
	.host_wait(tape_ioctl_wait),
	.version(tap_version),
	.restart(tap_reset),
	.autoplay(tap_autoplay),
	.loaded(tap_loaded),
	.mem_we(tap_mem_we),
	.mem_rd(tap_mem_rd),
	.mem_addr(tap_mem_addr),
	.mem_din(tap_mem_din),
	.mem_dout(tap_mem_dout),
	.mem_ready(tap_mem_ready),
	.fifo_full(tap_wrfull),
	.fifo_wr(tap_wrreq),
	.fifo_data(tap_data)
);

reg [26:0] act_cnt = 0;
always @(posedge clk_sys) act_cnt <= act_cnt + (cass_sense ? 4'd1 : 4'd8);
wire tape_led = tap_loaded && (act_cnt[26] ? ((cass_sense | ~cass_motor) && act_cnt[25:18] > act_cnt[7:0]) : act_cnt[25:18] <= act_cnt[7:0]);

wire cass_motor, cass_write;
wire cass_read;
wire cass_aud = cass_read & status[17] & ~cass_sense & ~cass_motor;

c1530 c1530
(
	.clk32(clk_sys),
	.restart_tape(tap_reset),
	
	.wav_mode(1'b0),
	.tap_version(tap_version),

	.host_tap_in(tap_data),
	.host_tap_wrreq(tap_wrreq),
	.tap_fifo_wrfull(tap_wrfull),
	.tap_fifo_error(tap_finish),

	.osd_play_stop_toggle(status[16]|key_play|tap_autoplay),
	.cass_motor(cass_motor),
	.cass_write(cass_write),
	.cass_sense(cass_sense),
	.cass_read(cass_read),
	.cass_run(),
	.ear_input(1'b0)
);

wire tape_adc, tape_adc_act;
`ifdef VIC20_CH96
assign {tape_adc, tape_adc_act} = 0;
assign ADC_BUS = 'z;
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
