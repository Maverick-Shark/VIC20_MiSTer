#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
iverilog -g2012 -Wall -s tb_mc_stage12 -o "$work/tb" rtl/mc_rom_loader.sv rtl/mc_psram_mailbox.sv tests/megacart/tb_mc_stage12.sv
vvp "$work/tb"
iverilog -g2012 -Wall -s mc_psram_stage12 -o "$work/elab" rtl/mc_rom_loader.sv rtl/mc_psram_mailbox.sv rtl/mc_psram_stage12.sv sys/psram/{psram,psram_cal3,psram_dps}.sv

for test in runtime mapper; do
  iverilog -g2012 -Wall -s tb_mc_$test -o "$work/$test" rtl/mc_runtime.sv rtl/megacart.v tests/megacart/tb_mc_$test.sv
  vvp "$work/$test"
done

iverilog -g2012 -Wall -s tb_mc_nvram -o "$work/nvram" rtl/mc_nvram.sv tests/megacart/tb_mc_nvram.sv
vvp "$work/nvram"
