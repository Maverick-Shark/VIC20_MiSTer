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

echo 'Pass 1 | CPU and embedded memory'
run_logged "$ghdl" -a "${vhdl[@]}" tests/gen_dpram_model.vhd \
    rtl/t65/{T65_Pack,T65_ALU,T65_MCode,T65}.vhd \
    rtl/{gen_rom,ram_conf_8192x8,ram_conf_2048x8,ram_conf_1024x8,ram_conf_1024x4,generic_rom}.vhd \
    rtl/{vic20_clocks,fpga64_keyboard,m6561,via6522,vic20}.vhd tests/tb_vic20_memory.vhd
"$ghdl" -r "${vhdl[@]}" tb_vic20_memory --ieee-asserts=disable --assert-level=error

echo 'Pass 2 | HPS DDR and TAP transfer'
run_logged "${ivl[@]}" -s tb_tape -o "$work/tape" tests/tb_tape.sv rtl/{vic20_tape,ddram}.sv
"$vvp" "$work/tape"

echo 'Pass 3 | Host loading, disk, video and board integration'
run_logged "${ivl[@]}" -s tb_loading -o "$work/loading" \
    tests/tb_loading.sv rtl/vic20_loader.sv rtl/iec_drive/{iecdrv_misc,c1541_track}.sv
"$vvp" "$work/loading"
run_logged "${ivl[@]}" -s tb_video -o "$work/video" \
    tests/tb_video.sv sys/{video_mixer,video_freezer,gamma_corr,hq2x}.sv sys/scandoubler.v
"$vvp" "$work/video"

# Icarus -i leaves VHDL and Intel primitive instances unresolved.
printf '`define BUILD_DATE "000000"\n' >"$work/build_id.v"
tclsh tests/project_sources.tcl VIC20_ch96 >"$work/ch96.f"
tclsh tests/project_sources.tcl VIC20 >"$work/mister.f"
run_logged "${ivl[@]}" -I "$work" -i -s ch96_top -D VIC20_CH96=1 -D MISTER_CHAMELEON96=1 -c "$work/ch96.f" -o "$work/ch96"
run_logged "${ivl[@]}" -I "$work" -i -s sys_top -c "$work/mister.f" -o "$work/mister"
echo 'PASS Quartus file lists and Verilog elaboration for both boards'
