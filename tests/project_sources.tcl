# Check the HDL source and constraint paths as listed by Quartus.
# These stubs collect assignments while leaving Quartus-only operations out.
set quartus(version) 17.1
set quartus(qip_path) .
set pins {}
set targets {}
set constraints {}
set loaded {}
set macros {}
set hooks {}
set sources {}
set top {}
set revision [lindex $argv 0]

proc set_location_assignment {pin flag target} {
    global pins targets revision
    if {[string match VIC20_ch96* $revision] && ($pin in $pins || $target in $targets)} {
        error "Duplicate board assignment: $pin -> $target"
    }
    lappend pins $pin
    lappend targets $target
}

# Some legacy DE10-Nano pin scripts pass bracketed indices without braces.
proc unknown {name args} {
    if {[llength $args] == 0 && [regexp {^([0-9]+|\*)$} $name]} {
        return "\[$name\]"
    }
    error "Unknown command: $name"
}

proc set_instance_assignment {args} {}
proc set_global_assignment {args} {
    global quartus loaded constraints macros hooks sources top
    set index [lsearch -exact $args -name]
    set name [lindex $args [expr {$index + 1}]]
    set value [lindex $args [expr {$index + 2}]]
    if {$name in {QIP_FILE SYSTEMVERILOG_FILE VERILOG_FILE VHDL_FILE SDC_FILE} && ![file isfile $value]} {
        error "Missing $name $value"
    }
    switch -- $name {
        QIP_FILE {
            if {$value ni $loaded} {
                lappend loaded $value
                set previous $quartus(qip_path)
                # sys.qip concatenates the directory and pll_q17.qip directly.
                set quartus(qip_path) [file dirname $value]/
                source $value
                set quartus(qip_path) $previous
            }
        }
        VERILOG_FILE - SYSTEMVERILOG_FILE { lappend sources $value; puts $value }
        TOP_LEVEL_ENTITY { set top $value }
        VERILOG_MACRO { lappend macros $value; puts "+define+$value" }
        POST_FLOW_SCRIPT_FILE {
            set hook [string range $value [string length "quartus_sh:"] end]
            if {![string match quartus_sh:* $value] || ![file isfile $hook]} {
                error "Invalid Quartus post-flow script $value"
            }
            lappend hooks $hook
        }
        SDC_FILE { lappend constraints $value }
    }
}

source ${revision}.qsf
if {$top ne [expr {[string match VIC20_ch96* $revision] ? "ch96_top" : "sys_top"}]} {
    error "Unexpected top level $top in $revision"
}
if {[string match VIC20_ch96* $revision]} {
    set mega [expr {$revision in {VIC20_ch96_mc_diag VIC20_ch96_mc}}]
    set runtime [expr {$revision eq "VIC20_ch96_mc"}]
    set board [lsearch -all -inline -glob $pins PIN_*]
    set placement [lsearch -all -inline -glob $pins FF_*]
    if {[llength $board] != 28 || [llength $placement] != 14*$mega ||
        [llength $pins] != 28 + 14*$mega} {
        error "Unexpected board pins or PSRAM placements in $revision"
    }
    if {[lsearch -glob $targets SDRAM*] >= 0} {
        error "An add-on SDRAM pin was assigned"
    }
    set expected_sdc {VIC20_ch96.sdc}
    set expected_hooks {}
    if {$mega} {
        lappend expected_sdc megacart_ch96.sdc
        lappend expected_hooks sys/psram/psram_place_check.tcl
        set path {sys_top:sys_top|emu:emu|mc_psram_stage12:mc_test|psram:psram1}
        if {[llength [lsearch -all -glob $targets "$path|*"]] != 14} {
            error "Unexpected PSRAM instance path"
        }
    }
    if {$constraints ne $expected_sdc || $hooks ne $expected_hooks} {
        error "Unexpected SDC or post-flow script in $revision"
    }
    if {"MISTER_CHAMELEON96=1" ni $macros || "VIC20_CH96=1" ni $macros ||
        ("VIC20_MC_PSRAM=1" in $macros) != $mega ||
        ("VIC20_MC_RUNTIME=1" in $macros) != $runtime} {
        error "Unexpected feature selection in $revision"
    }
    foreach file {rtl/psram/pll_mc_psram.v sys/psram/psram.sv sys/psram/psram_cal3.sv
                  sys/psram/psram_dps.sv rtl/mc_psram_stage12.sv rtl/mc_psram_mailbox.sv
                  rtl/mc_rom_loader.sv rtl/mc_runtime.sv rtl/mc_nvram.sv rtl/megacart.v} {
        if {[llength [lsearch -all -exact $sources $file]] != $mega} {
            error "Unexpected inclusion count for $file in $revision"
        }
    }
    puts stderr "PASS $revision ([llength $board] pins, [llength $placement] FFs, $constraints)"
}
