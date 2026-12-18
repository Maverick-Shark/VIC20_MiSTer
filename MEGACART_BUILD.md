# VIC-20 on Chameleon96 with Quartus 17.1

Use the dedicated projects introduced in [39ffa0e](https://github.com/Maverick-Shark/VIC20_MiSTer/commit/39ffa0e4d1f0873b1bcefcabfc7a9a8abf701b12). They include the macro selections and candidate DPS PLL. The earlier stage notes describe manual setup that these projects supersede. The PLL still needs a Quartus fit and hardware measurements.

## Run the three verification passes

From the checkout root run `bash tests/run.sh`. The tested tool versions are GHDL 5.0.1, Icarus Verilog 12.0, Verilator 5.032, Python 3.12 and pyslang 12.2.0. Install pyslang with `python3 -m pip install pyslang==12.2.0` in a virtual environment. The scripts also use Tcl, GNU patch, Make and a C++ compiler with coroutine support.

1. GHDL runs the CPU with embedded memory and with delayed external responses. Verilator exercises the entire 2 MiB ROM loader on a generated pattern, then corrupts the final read on a second run.
2. Icarus exercises TAP, the MegaCart mapper, runtime, NVRAM and the PSRAM transport. The host test drives the original `sys/hps_io.sv` through an 8 KiB load, a normal save and a wrong-direction transfer. Run `bash tests/megacart/run.sh` for the MegaCart portion alone.
3. Icarus checks host loading, disk and RGB output. Tcl verifies project assignments and exercises the MegaCart SDC with sample register names. Pyslang elaborates the SystemVerilog for the three Chameleon96 projects and the legacy DE10-Nano project. Intel primitives and VHDL units are black boxes in this step.

The QPI tests use a 32-byte image, four calibration words, one read pass, 3 ns simulated clock skew and a behavioral phase model. For the 5.5 ns clock-to-output cases, the runner applies `tests/megacart/model-release.patch` to a temporary model copy. This lets the simulated chip release its pads on deselection while a delayed output is pending.

The template stays unchanged. For the video test and SV elaboration, `tests/check_projects.py` prepares temporary copies to handle HQ2x table initialization, procedural outputs and generate-block scope in the video and PS/2 paths. Passing those checks leaves the original Quartus inputs to be verified by fitting and board tests.

### Check NVRAM synthesis

Quartus 17.1 error 10106 came from an 8,192-iteration power-up loop in `mc_nvram`. The runtime now uses its clocked clear for an empty save and a full sequential load for an existing save. Both paths finish before switching banks. Keep the default Quartus loop limit.

These optional checks reproduce the 5,000-iteration limit with YoWASP Yosys 0.72 and check Cyclone V memory mapping with native Yosys 0.52. They exercise only the NVRAM module.

```sh
yowasp-yosys -p 'read_slang -j 1 --unroll-limit 5000 --top mc_nvram rtl/mc_nvram.sv; hierarchy -check -top mc_nvram; check -assert'
yosys -p 'read_verilog -sv rtl/mc_nvram.sv; synth_intel_alm -family cyclonev -top mc_nvram -noiopad -noclkbuf; check -assert; select -assert-count 16 t:MISTRAL_M10K'
```

In the Quartus Analysis & Synthesis report for `VIC20_ch96_mc`, check that `nv_store` elaborates and that both 8 KiB banks infer block RAM.

### Check MegaCart timing constraints

The Quartus 17.1 Fitter report showed error 332000 (`Missing MegaCart CDC endpoint fail_meta`) followed by 332008 (`Read_sdc failed`) and 11802. The `fail_meta` and `fail_sync` registers feed only the `mc_failed` diagnostic. Synthesis can remove both when nothing observes it. If the pair survives, `megacart_ch96.sdc` applies a false path only to the first stage. A partial pair or a missing request, acknowledgement, calibration or DPS error synchronizer input still stops the build.

Run `tclsh tests/megacart/check_sdc.tcl` to check these cases. On the next Quartus build, confirm that both SDC files load successfully and check the actual exceptions in TimeQuest. If a probe requires `mc_failed`, select the signal before synthesis and check the resulting register names.

## Choose a project

Use the repository root with Quartus 17.1 and Cyclone V support installed. Run the desired command on its own. Build the standard target first, then test the diagnostic target before using the runtime target.

| Project | Command | Expected behavior |
| --- | --- | --- |
| Standard | `quartus_sh --flow compile VIC20_ch96` | Both PSRAM ports idle. Disk slots 0 and 1. |
| Diagnostic | `quartus_sh --flow compile VIC20_ch96_mc_diag` | Verify a raw 2 MiB ROM on PSRAM chip 1 using F2. Disk slots 0 and 1. |
| Runtime | `quartus_sh --flow compile VIC20_ch96_mc` | FS2 MegaCart, virtual disk 0 for the save, disks 1 and 2 for drives 8 and 9. |

All three select `ch96_top` and part `5CSEBA6U19I7`. RBF generation and `output_files` are selected by `VIC20_ch96.qsf`. Check the revision-specific build report and output timestamp before deploying anything. The project includes historical binaries.

## Memory and host setup

* The standard VIC-20 uses FPGA memory for the machine RAM, expansion blocks and ROM. The add-on SDRAM interface is tri-stated. TAP uses HPS DDR3 at `0x10000000` through `0x11ffffff`. Check the device tree reservation of `0x10000000` through `0x1fffffff` and the scaler base of `0x1e800000` against the installed system before testing.
* Both MegaCart targets require an APS6404L-compatible PSRAM on chip 1. The loader uses addresses `0x000000–0x1fffff`. Calibration uses scratch space at `0x7ff000`. The runtime mapper uses `0x40xxxx` for cartridge RAM. Chip 2 stays deselected.
* Use a raw image of exactly 2,097,152 bytes. The loader has no CRT container parser. It checks each write immediately and finishes with a full CRC sweep. CRC detects accidental corruption and provides no authentication.
* Back up saves. Runtime needs a slot 0 mount before download ends, with either zero bytes or exactly 8,192 bytes. Zero-length saves are assumed creatable. Existing read-only saves cannot be written. Two FPGA memory banks hold the active data and staging copy. Save before starting another upload, detaching or powering off. A completed transport does not confirm the filesystem write.
* A host write during a snapshot fetch is a protocol fault. The core retains the live data and dirty flag and blocks further storage requests until core reload. Reloading loses unsaved changes.
* Use status bit 28 for manual save, 29 for autosave on opening the OSD and 27 for reset and detach. The runtime user LED includes dirty status. The diagnostic LED includes verification status. Disk and download activity also drive the LED.

## Acceptance checks

1. Confirm that the standard build completes analysis, fitting, timing analysis and assembly. Check the resource report, generated clock names, temperature corners, unconstrained paths and all timing failures. Verify HDMI/OSD, fan, audio, keyboard, PAL/NTSC, expansion RAM, PRG, CRT, TAP and both drives.
2. On the diagnostic build, check `rtl/psram/pll_mc_psram.v` against the installed Intel primitive. The requested clocks are 50 MHz reference, 640 MHz VCO and 128 MHz for each output. Confirm the capture counter is C1, initial phase about 1.171 ns, step about 195 ps and 20 steps per half-period. Inspect phase direction, lock and phase completion in hardware.
3. Check that the post-flow script resolves all 14 chip 1 registers and reports placement and read skew. In TimeQuest, inspect `megacart_ch96.sdc` against actual names, including capture and synchronizer endpoints. Check the 8 ns request, 20 ns response and 8 ns direction limits remain effective after clock-group and false-path exceptions.
4. Capture `mc_cal_status`, `mc_calibrated`, `mc_active`, `mc_failed`, `mc_length` and `mc_verified`. Bits 9–0 give the eye length, 49–40 the margin, 54 the step timeout and 62–55 the phase detector toggle count. Measure cold power-on, reload from QPI, missing device, bad file sizes, retries after a core reload and both TV standards. Wait for verification to finish before starting another load.
5. On the runtime build, check the mapper, cartridge writes, NVRAM, save reload after power cycling, simultaneous disk activity, reset and detach. Inspect `mc_stall_count` at each TV rate. Verify the file contents on disk. Check invalid mounts and interrupted saves with disposable data. The storage interface can require a core reload after a fault.

No Quartus build, timing closure or hardware acceptance is claimed here.
