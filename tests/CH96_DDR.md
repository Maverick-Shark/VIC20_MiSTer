# Chameleon96 VIC20: 512 MiB DDR and video recovery

Baseline VIC20 d45bfb3a8a69b9333146bd5fea4c794c82ac55a7, no external SDR SDRAM.
Physical HPS DDR3L: 0x00000000–0x1FFFFFFF (512 MiB).
The matching distribution DTS reserves 0x10000000–0x1FFFFFFF (256 MiB,
no-map). Verify the running DTB before accessing these addresses.

| Region | Physical byte addresses |
|---|---|
| Linux | 0x00000000–0x0FFFFFFF |
| Other reserved space (not assumed free) | 0x10000000–0x19FFFFFF |
| VIC20 TAP (32 MiB) | 0x1A000000–0x1BFFFFFF |
| Gap | 0x1C000000–0x1CFFFFFF |
| Host framebuffer allocation | 0x1D000000–0x1E7FFFFF |
| Scaler allocation (maximum triple buffer) | 0x1E800000–0x1FFFFFFF |

TAP uses F2SDRAM port 1, 64-bit words 0x03400000–0x037FFFFF.
Scaler uses port 0, 128-bit words 0x01E80000–0x01FFFFFF.
VIC20 CPU/VIC-I RAM, ROM and drive RAM stay in FPGA block memory.
No expansion to the full 512 MiB address space is needed.
Main video.cpp maps 3*1920*1080*4 bytes starting at 0x1D000000,
ending at 0x1E7BAFFF inclusive. The DTS comment also identifies a
boot flags page at 0x1FFFF000; maximum scaler allocation overlaps that
page, but actual VIC20 capture writes may be much smaller. Confirm
flags location in the running bootloader/Main (DTS also declares OCRAM
flags). Do not change the common framework memory map without checking
the other cores and host ABI. Optional MISTER_SMALL_VBUF gives 3*2 MiB
instead of 3*8 MiB for scaler capture buffers.

## Black screen / no OSD

C16 recovery notes at 1ce3155374cbd7e7becad2f89ea48a783c7cc6c2 report similar symptoms after a TAP
refactor, not proof of a shared root cause. The matching sys/ framework
is unchanged. VIC20 commit 6f287a191a3303c752aca121a10f307452bdad85 addresses PLL reset, lock and
pixel divider initialization. Use one experimental variable at a time
and clean-compile VIC20_ch96 (Quartus 17.1).

1. Normal build (no optional macros) for baseline if not yet tested.
2. CH96_NO_TAP: removes cassette bridge and player and drives ioctl_wait
   low. Leaves scaler DDR enabled, all core clocks, CPU and video intact.
3. Add CH96_FIXED_PAL: prevents dynamic PAL/NTSC PLL reconfiguration.
4. Instead of CH96_FIXED_PAL, select CH96_VIDEO_TEST together with
   CH96_NO_TAP: independent PAL raster through mixer, scaler and OSD.
5. If no video, separately test MISTER_SMALL_VBUF to reduce scaler DDR
   footprint; it does not bypass the scaler or validate the HPS bridge.
6. If all fail, inspect LCD_PIXEL_CLK, HS, VS, DE, core PLL lock,
   HPS reset_req, io_wait and video DDR transactions using SignalTap or
   oscilloscope. Check Main log and /proc/iomem, monitor no-signal vs
   black with sync, and Quartus map/fit/sta reports.

All optional macros are commented out by default. No normal-mode
hardware changes are introduced by this diagnostic commit.
No Quartus or simulator was available in the review environment.

## DDR unit regression

```sh
iverilog -g2012 -Wall -DMISTER_CHAMELEON96 -s tb_ddram -o tb_ddram.vvp rtl/ddram.sv tests/tb_ddram.sv
vvp tb_ddram.vvp +strict
```

Bench adapted from C16 for the 25-bit offset and parameterized base.
Tests byte lanes, first/last word, cache, stalls, and read response
while waitrequest is asserted. Not executed here, not a full HPS model.

Sources:
- https://github.com/shaeon/Distribution_MiSTer_ch96/blob/main/ch96/socfpga_cyclone5_chameleon96_mister.dts
- https://github.com/Maverick-Shark/Main_MiSTer_ch96/blob/master/video.cpp
- https://github.com/Maverick-Shark/C16_MiSTer/blob/1ce3155374cbd7e7becad2f89ea48a783c7cc6c2/tests/CH96_DDR.md
