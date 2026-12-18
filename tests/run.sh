#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ivl=( "${IVERILOG:-iverilog}" -g2012 )
if [[ -n ${IVERILOG_LIBDIR:-} ]]; then
    ivl+=( -B "$IVERILOG_LIBDIR" )
fi
vvp=${VVP:-vvp}
ghdl=${GHDL:-ghdl}
vhdl=( --std=08 -frelaxed -fsynopsys --workdir="$work" )

run_logged() {
    if ! "$@" >"$work/compile.log" 2>&1; then
        cat "$work/compile.log"
        return 1
    fi
}

echo 'Pass 1 | CPU, embedded memory and full-size MegaCart ROM'
run_logged "$ghdl" -a "${vhdl[@]}" tests/gen_dpram_model.vhd \
    rtl/t65/{T65_Pack,T65_ALU,T65_MCode,T65}.vhd \
    rtl/{gen_rom,ram_conf_8192x8,ram_conf_2048x8,ram_conf_1024x8,ram_conf_1024x4,generic_rom}.vhd \
    rtl/{vic20_clocks,fpga64_keyboard,m6561,via6522,vic20}.vhd \
    tests/tb_vic20_memory.vhd tests/megacart/tb_mc_cpu.vhd
for test in tb_vic20_memory tb_mc_cpu; do
    "$ghdl" -r "${vhdl[@]}" "$test" --ieee-asserts=disable --assert-level=error
done
run_logged "${VERILATOR:-verilator}" --binary --timing -j 2 --top-module tb_mc_full \
    --Mdir "$work/full" rtl/mc_rom_loader.sv tests/megacart/tb_mc_full.sv
"$work/full/Vtb_mc_full"
"$work/full/Vtb_mc_full" +corrupt

echo 'Pass 2 | HPS DDR, TAP, MegaCart storage and PSRAM'
run_logged "${ivl[@]}" -s tb_tape -o "$work/tape" tests/tb_tape.sv rtl/{vic20_tape,ddram}.sv
"$vvp" "$work/tape"
bash tests/megacart/run.sh

echo 'Pass 3 | Host loading, disk, video and board integration'
run_logged "${ivl[@]}" -s tb_loading -o "$work/loading" \
    tests/tb_loading.sv rtl/vic20_loader.sv rtl/iec_drive/{iecdrv_misc,c1541_track}.sv
"$vvp" "$work/loading"
tclsh tests/megacart/check_sdc.tcl
echo 'Checking SV project sources and video with simulation-only template copies'
python3 tests/check_projects.py "$work/compat"
run_logged "${ivl[@]}" -s tb_video -o "$work/video" \
    tests/tb_video.sv "$work"/compat/{video_mixer,hq2x}.sv sys/{video_freezer,gamma_corr}.sv sys/scandoubler.v
"$vvp" "$work/video"
