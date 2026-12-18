# VIC-20 on Chameleon96

These are the original port notes. For the current projects, test dependencies
and hardware checks, see [MEGACART_BUILD.md](MEGACART_BUILD.md). The standard
project keeps both PSRAM ports idle. The two optional projects use chip 1.

The port starts at `d45bfb3a8a69b9333146bd5fea4c794c82ac55a7` of
Maverick-Shark/VIC20_MiSTer. At that revision, `VIC20.sv` drives the
add-on `SDRAM_*` signals high-impedance. The core instantiates `ddram` for
TAP data. The MiSTer system also uses the HPS DDR3 for the HDMI scaler and
optional host audio. The Chameleon96 target uses the onboard HPS DDR3 for TAP
and scaling. It has no add-on SDRAM or PSRAM controller.

## Memory map

| Memory | MiSTer at the pinned revision | Chameleon96 |
| --- | --- | --- |
| Base RAM and color RAM | Cyclone V block RAM, 5 KiB base RAM and 1,024 4-bit color cells | Same |
| Five expansion selections | Block RAM at $0400–$0FFF, $2000–$3FFF, $4000–$5FFF, $6000–$7FFF and $A000–$BFFF | Same |
| Character, BASIC and PAL/NTSC kernal ROM | Initialized block memory and configurable kernal ROM banks | Same |
| Virtual 1541 ROM, RAM and track buffers | Block memory | Same |
| TAP backing store | 64-bit F2SDRAM port at physical byte address `0x30000000` | `0x10000000` through `0x11FFFFFF`, up to 32 MiB including the file header |
| HDMI scaler framebuffers | 128-bit F2SDRAM port at `0x20000000` | `0x1E800000` through `0x1FFFFFFF`, three 8 MiB buffers |
| Host ALSA PCM | Separate 64-bit F2SDRAM port | ALSA disabled. Core I2S and inherited framebuffer palette reads are available. |

The CPU and VIC share block-memory access during different bus phases. The
loader has a separate configuration port, which also supplies cartridge data
to expansion RAM before the CPU applies the read-only mask. The $0400
expansion has 3 KiB of decoded space in an 8 KiB physical allocation. The base
and extension RAM keep their fixed cycle timing and never wait for DDR3.

The HPS bridge addresses words. The 64-bit TAP port uses byte address divided
by eight with individual byte enables. The 128-bit scaler port uses byte
address divided by sixteen. The Chameleon96 uses 512 MiB of DDR3 and its MiSTer
Linux device tree reserves the upper 256 MiB as `no-map`. The two allocations
fit within that reservation and do not overlap. A generic board Linux image
without this reservation can let Linux allocate pages in the FPGA's buffers.
Use the workbench-compatible device tree and confirm the reservation on the
target image before loading the core. The workbench DDR benchmark also uses
the TAP base and must run separately.

Board sources used for the device, pinout and HPS memory handoff:

- [Chameleon96 MiSTer board template](https://github.com/teiram/Template_MiSTer_ch96)
- [Osborne Chameleon96 reference at 7b1923f](https://github.com/shaeon/Osborne_MiSTer_ch96/tree/7b1923f3616187546cb8b27760d16f3d20f9fcce)
- [Maverick-Shark’s workbench at 6034e21](https://github.com/Maverick-Shark/chameleon96-workbench/tree/6034e21fab3c3b3e07babe884b5417b16675891b)
- [Chameleon96 MiSTer Linux device tree](https://github.com/teiram/linux-socfpga/blob/chameleon96/arch/arm/boot/dts/intel/socfpga/socfpga_cyclone5_chameleon96.dts)

## Quartus Prime Lite 17.1 and hardware bring-up

1. Install Quartus Prime Lite 17.1 with the Cyclone V device package. From the
   checkout root, run `quartus_sh --flow compile VIC20_ch96`. The target is
   `5CSEBA6U19I7` and the expected bitstream is
   `output_files/VIC20_ch96.rbf`. The DE10-Nano project remains available as
   `VIC20.qpf`.
2. Review Analysis & Synthesis for IP binding and ROM initialization. In
   Fitter and TimeQuest, verify the 1.8 V RGB565, I2S and I2C pin banks, the
   HPS I2C2 and UART locations, block-memory use, and timing for the HPS,
   HDMI, audio and core clocks. The base design includes Quartus 17.0 PLL IP.
   If 17.1 reports an IP upgrade requirement, preserve the core PAL/NTSC
   PLL counters and video phase, HDMI 74.25 MHz startup configuration and
   the audio clock when regenerating. Re-run fit and timing after regeneration.
3. Boot a Chameleon96 with the workbench-compatible HPS handoff and Linux
   image. The FPGA reference is HPS user clock 1 at 50 MHz. HPS user clock 0
   runs the scaler at 100 MHz. Linux initializes the TDA19988 via I2C2. Match
   the host video mode and transmitter configuration for 720p60 with scaled
   output during first bring-up. Verify I2S audio and the loan-I/O fan signal
   with the board handoff in use.
4. Test cold boot, warm reset, PAL/NTSC switching, all expansion modes,
   keyboard and joystick, PRG and multipart cartridges, both emulated disk
   drives and TAP v0/v1/v2. Include a short TAP, eject during activity, a TAP
   near 32 MiB, and simultaneous TAP playback and HDMI scaling. Check the
   DDR address reservation and the F2SDRAM reset/restart path on real silicon.

The board wrapper routes HDMI and I2S. The DE10-Nano analog tape input,
physical user-port IEC, secondary SD interface and analog outputs have no
board connections in this target. The port uses HPS SD and USB through the
MiSTer host.

## Original three review passes

The results below describe the initial port before the template synchronization.

1. **CPU, RAM and ROM.** GHDL boots a synthetic 6502 program through the
   actual VIC-20, VIA and T65 RTL with a functional block-RAM model. It checks
   base and color RAM, ROM download and boot, expansion enable, cartridge
   visibility and CPU write protection. Fixed the uninitialized divider
   state and made direct VHDL entity instantiation explicit.
2. **DDR and TAP.** Icarus models Avalon command stalls, independent read
   responses and byte enables. It checks response delivery while the bus is
   busy, cache reuse, FIFO backpressure, end padding, eject with a read in
   flight, and sparse, oversized and unsupported-version uploads. Reworked
   TAP length and DDR request tracking so end padding stays local and wider
   host offsets cannot wrap into the backing store.
3. **Host loading, disk and video.** Icarus checks PRG end pointers, malformed
   headers, cartridge region masks, ROM bounds, the 1541 memory write
   pipeline, out-of-range disk tracks and RGB propagation through the
   mixer. It also elaborates the Verilog portion of the Chameleon96 and
   MiSTer projects from the Quartus file lists with VHDL and Intel
   primitives unresolved. Fixed loader state leakage and address checking,
   delayed 1541 write data, out-of-range track selection and color signals
   that had been scoped inside a generate block. Cleaned up HDL constructs
   that stopped elaboration.

The functional tests pass with Icarus 12.0 and GHDL 5.0.1. Quartus fitting,
TimeQuest, HPS bridge resets, actual tape pulse timing and board I/O still
need hardware-toolchain or board verification. The existing source also
contains platform-specific licensing notices and Commodore ROM images.
Check the relevant permissions before distributing an RBF or packaged ROMs.
