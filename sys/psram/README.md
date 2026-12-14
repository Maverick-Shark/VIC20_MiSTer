# Chameleon96 PSRAM stack

Shared controller for the two **APS6404L** QSPI PSRAMs (8 MiB each) on the
Chameleon96 PSRAM add-on, for cores whose MiSTer original uses SDRAM. The core keeps
its own **bridge** (host ports -> per-chip scheduling); everything chip-level lives
here. Reference integration: `Amstrad_MiSTer_ch96` (`rtl/ram_bridge.sv`).

| file | role |
|---|---|
| `psram.sv` | one controller per chip: init (QPI reset, SPI reset, Enter QPI), QPI write `02h`, read `EBh`, read capture on the phase-stepped `clk_cap`, `ready` handshake (`rd`/`we` edge-detected, level `ready`) |
| `psram_cal3.sv` | calibration of both chips (or chip 1 only, `CHIPS=1`): write a pattern, sweep the capture phase, pick the centre of the common eye; owns both host ports while `busy` |
| `psram_dps.sv` | one-step driver for the PLL dynamic phase shift ports (scanclk domain) |
| `psram.qip` | the three files above, for Quartus |
| `psram_place.tcl` | `psram_place` procedure: fixed placement of the pad-facing registers (read capture and CE#/SIO/OE drivers) |
| `psram_place_check.tcl` | post-flow check of that placement (fails the compile if it did not apply) and read-capture skew report |
| `sim/aps6404l_model.sv` | behavioural chip model (SPI/QPI, reset, mode survives reload, pad delays, tSP/tHD monitors) |
| `diag/hex_overlay.sv` | optional on-screen hex dump (8 rows x 64 bit) for board diagnostics |

## Using it in a core

1. `<core>_ch96.qsf`: `set_global_assignment -name QIP_FILE template/sys/psram/psram.qip`
   (in the `_ch96.qsf`, not `files.qip`: the DE10 build must not see it). Delete any
   `rtl/psram*.sv` copies: duplicate module names break the build. The folder is
   opt-in on purpose; `pins_ch96.tcl` does not include it.
2. Pads: `template/sys/emu_ports.vh` already gives the core `PSRAM_*` / `PSRAM2_*`
   (`SCLK`, `CE_N`, `SIO_OUT[3:0]`, `SIO_OE[3:0]`, `SIO_IN[3:0]`). `SCLK` = `clk_ram`.
3. PLL (Cyclone V `altera_pll` with dynamic phase shift): C0 the core clock, C1
   `clk_ram` <= 144 MHz (ideally an integer multiple of C0), C2 `clk_cap` = C1 with a
   ~0.15 T start phase, stepped by `psram_dps`. `S` (steps per half period) =
   4 x Fvco / Fout (640/128 -> 20). `scanclk` = `CLK_50M`.
4. Bridge (per core): calibration owns the controller ports while busy (mux
   addr/wtbt/din/rd/we); `init = ~pll_locked`; retry init + calibration on a failed
   sweep; export `cal_done`. Byte writes `wtbt=2'b00`, word reads `2'b11`.
5. Top level: synchronise `cal_done` into the core clock and hold the core **reset**
   and **`ioctl_wait`** until it is set; hold `ioctl_wait` while a loader write is
   still outstanding if the bridge can back-pressure.
6. `.sdc`: false path from the capture clock C2 (pad sampling is untimed: calibration
   finds the eye); a synchronous bridge needs `set_multicycle_path -setup 2 / -hold 1`
   C0 -> C1 for its level-held strobes. Constraints stay per core: clock names differ
   between a shared core PLL (Amstrad) and a separate `psram_pll` (ZX, C64, ...).

7. Placement: in a Tcl file the `_ch96.qsf` sources (e.g. `files_ch96.qip` with
   `source files_ch96.qip`; a `.qsf` itself rejects calls to user procedures, and a
   `QIP_FILE` include is not plain Tcl either),
   ```
   source template/sys/psram/psram_place.tcl
   psram_place "<path of chip 1's psram instance>" "<path of chip 2's>"
   ```
   with full hierarchical names as Quartus prints them, e.g.
   `sys_top:sys_top|emu:emu|psram:psram1` (one path for `CHIPS=1`, `-neg_launch` with
   `NEG_LAUNCH=1`). See below.

## Placement of the pad-facing registers

The paths between the loan I/O pads and `psram.sv`'s registers are not timed (the loan
I/O has no clocked timing model, and TimeQuest ignores `set_max_delay` from
`loanio_in`), so without constraints the fitter places those registers anywhere and the
read eye changes from build to build. On PSRAMTest, one fit put the capture flops 15+
columns from the loan interface. The skew between SIO bits at the capture grew from 1.6
to 3.5 ns (slow corner), the common eye shrank from 0x18 to 0x14 steps, and the top
frequency fell from 192 to 176 MHz. Quartus Lite has no LogicLock, so `psram_place` uses
fixed locations: both chips' 16 capture flops (`pp`/`pn`) in LAB `X29_Y68`, the
CE#/SIO/OE drivers in the LABs around it.

The post-flow check (`psram_place_check.tcl`, registered by `psram_place`) fails the
compile if a pinned register is missing (wrong path, register renamed in `psram.sv`) or
not where it was pinned, or if a `psram` instance is not pinned. It prints the
read-capture skew per chip (`PSRAM_PLACE:` lines; ~1.2-1.3 ns per chip when pinned).
Renaming `pp`, `pn`, `ce_q`, `sio_q` or `oe_q` in `psram.sv` needs the same change in
`psram_place.tcl`. The locations come from one good fit: the read side is STA-checked,
the output side cannot be measured (the loan outputs are not in the timing model).

Cores using it: PSRAMTest. Moving a core to it: compare its eye and `C` on the board
before and after, and re-check its slack.

## Parameters that change behaviour (`psram.sv`)

Defaults keep the original behaviour. Opt in per core and re-simulate.

| parameter | default | effect |
|---|---|---|
| `LEAN` | 0 | 1: lean drain; 2: pick stage bypassed (Amstrad: byte read 26 -> 20 clk with its `FAST_PATH` bridge) |
| `NEG_LAUNCH` | 0 | re-register CE#/SIO on the falling edge (experimental, loses calibration in sim) |
| outputs `qvalid`/`qbyte` | - | early byte result, the cycle its last nibble is captured; leave unconnected if unused |

`psram_cal3.sv`: `CHIPS` = 2 (both chips) or 1 (chip 1 only).

## Rules learned on the board

* Every client sharing the CPU's chip (tape, disk DMA, ...) must start its ops only
  where no CPU read can arrive before they end, or prefetch, so it never delays a CPU
  read past the point where the CPU samples it.
* Any bridge maintenance that takes the chips (self-check, clear) must hold the core in
  reset until it ends. OSD resets are short pulses.
* The chip mode (SPI/QPI) survives a core reload; only a cold power-on runs the SPI
  path. Test cold power-on loads, reloads, resets and every memory client.
* Keep the core's non-memory RTL identical to the stock core (CPU WAIT gating,
  timings): drift there looks like an emulation bug and no PSRAM test catches it.

Changes here reach every migrated core at its next nightly build (the CI moves the
`template` submodule). Keep defaults backward compatible, and before pushing run the PSRAM
simulation of **every** migrated core against the changed files:

| core | testbench |
|---|---|
| Amstrad | `sim/tb_ram_bridge.sh`, `sim/tb_ram_bridge_init.sh` |
| TI-99/4A | `sim/tb_psram_bridge.sh` |
| SVI-328 | `sim/tb_psram_sdram_svi.sh` |
| ZX-Spectrum | `sim/tb_psram_sdram_zx.sh` |
| Atari 800 | `sim/tb_psram_sdram.sh` |
| C64 | `sim/tb_ram_bridge.sh`, `sim/tb_base_bram.sh`, `sim/tb_no_stall.sh` |

To also check a reload (chips left in QPI mode by the previous core), set the model's
`START_QPI = 1` with a `defparam` on each `aps6404l_model` instance.
