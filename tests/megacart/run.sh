#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ivl=( "${IVERILOG:-iverilog}" -g2012 )
if [[ -n ${IVERILOG_LIBDIR:-} ]]; then
    ivl+=( -B "$IVERILOG_LIBDIR" )
fi
vvp=${VVP:-vvp}

compile() {
    local top=$1
    shift
    if ! "${ivl[@]}" -Wall -s "$top" -o "$work/$top" "$@" >"$work/compile.log" 2>&1; then
        cat "$work/compile.log"
        return 1
    fi
}

transport=( rtl/mc_rom_loader.sv rtl/mc_psram_mailbox.sv )
controller=( "${transport[@]}" rtl/mc_psram_stage12.sv sys/psram/{psram,psram_cal3,psram_dps}.sv )
compile tb_mc_stage12 "${transport[@]}" tests/megacart/tb_mc_stage12.sv
"$vvp" "$work/tb_mc_stage12"
compile mc_psram_stage12 "${controller[@]}"

for test in runtime mapper; do
    compile "tb_mc_$test" rtl/mc_runtime.sv rtl/megacart.v "tests/megacart/tb_mc_$test.sv"
    "$vvp" "$work/tb_mc_$test"
done

compile tb_mc_nvram rtl/mc_nvram.sv tests/megacart/tb_mc_nvram.sv
"$vvp" "$work/tb_mc_nvram"
compile tb_mc_hps rtl/mc_nvram.sv sys/hps_io.sv tests/megacart/tb_mc_hps.sv
"$vvp" "$work/tb_mc_hps"
"$vvp" "$work/tb_mc_hps" +reverse

# Use the original chip model for short delays. Its blocking output delay
# can miss CE rising at 5.5 ns, so release the pad independently in a copy.
chip=sys/psram/sim/aps6404l_model.sv
patch --batch --fuzz=0 -o "$work/chip.sv" "$chip" tests/megacart/model-release.patch
qpi() {
    compile tb_mc_qpi "-Ptb_mc_qpi.START_QPI=$1" "-Ptb_mc_qpi.TACLK=$2" \
        "-Ptb_mc_qpi.MISS=${4:-0}" "${controller[@]}" "$3" tests/megacart/tb_mc_qpi.sv
    "$vvp" "$work/tb_mc_qpi"
}
qpi 0 3.0 "$chip"
qpi 1 2.0 "$chip"
qpi 0 3.0 "$chip" 1
qpi 0 5.5 "$work/chip.sv"
qpi 1 5.5 "$work/chip.sv"
