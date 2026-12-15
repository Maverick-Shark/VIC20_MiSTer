# Opt-in diagnostic build; do not modify template modules.
if {![file isfile rtl/psram/pll_mc_psram.qip]} {
    error "Generate the MegaCart DPS PLL with Quartus 17.1 first (MEGACART_STAGE12.md)"
}
set_global_assignment -name VERILOG_MACRO "VIC20_MC_PSRAM=1"
# Enable CPU attachment only after the stage 1/2 diagnostic passes.
#set_global_assignment -name VERILOG_MACRO "VIC20_MC_RUNTIME=1"
set_global_assignment -name VERILOG_FILE rtl/megacart.v
set_global_assignment -name SYSTEMVERILOG_FILE rtl/mc_runtime.sv
set_global_assignment -name SYSTEMVERILOG_FILE rtl/mc_nvram.sv
set_global_assignment -name QIP_FILE sys/psram/psram.qip
set_global_assignment -name QIP_FILE rtl/psram/pll_mc_psram.qip
set_global_assignment -name SYSTEMVERILOG_FILE rtl/mc_psram_mailbox.sv
set_global_assignment -name SYSTEMVERILOG_FILE rtl/mc_rom_loader.sv
set_global_assignment -name SYSTEMVERILOG_FILE rtl/mc_psram_stage12.sv
set_global_assignment -name SDC_FILE megacart_ch96.sdc
source sys/psram/psram_place.tcl
psram_place "sys_top:sys_top|emu:emu|mc_psram_stage12:mc_test|psram:psram1"
