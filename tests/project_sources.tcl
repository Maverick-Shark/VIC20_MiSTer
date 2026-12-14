# Check the HDL source and constraint paths as listed by Quartus.
# These stubs collect assignments while leaving Quartus-only operations out.
set quartus(version) 17.1
set quartus(qip_path) .
set pins {}
set targets {}
set constraints {}
set loaded {}
set revision [lindex $argv 0]

proc set_location_assignment {pin flag target} {
    global pins targets revision
    if {$revision eq "VIC20_ch96" && ($pin in $pins || $target in $targets)} {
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
    global quartus loaded constraints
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
                set quartus(qip_path) [file dirname $value]
                source $value
                set quartus(qip_path) $previous
            }
        }
        VERILOG_FILE - SYSTEMVERILOG_FILE { puts $value }
        SDC_FILE { lappend constraints $value }
    }
}

source ${revision}.qsf
if {$revision eq "VIC20_ch96"} {
    if {[llength $pins] != 28 || $constraints ne {VIC20_ch96.sdc}} {
        error "Unexpected Chameleon96 pin count or constraints"
    }
    if {[lsearch -glob $targets SDRAM*] >= 0} {
        error "An add-on SDRAM pin was assigned"
    }
}
