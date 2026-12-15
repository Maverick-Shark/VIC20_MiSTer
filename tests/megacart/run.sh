#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
iverilog -g2012 -Wall -s tb_mc_stage12 -o "$work/tb" rtl/mc_rom_loader.sv rtl/mc_psram_mailbox.sv tests/megacart/tb_mc_stage12.sv
vvp "$work/tb"
iverilog -g2012 -Wall -s mc_psram_stage12 -o "$work/elab" rtl/mc_rom_loader.sv rtl/mc_psram_mailbox.sv rtl/mc_psram_stage12.sv sys/psram/{psram,psram_cal3,psram_dps}.sv
