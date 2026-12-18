# Exercise the SDC's Tcl control flow with and without the diagnostic chain.
# This small fixture models register names, not TimeQuest timing or placement.
set required {transport|req_meta transport|ack_meta cal_meta dps_err_meta}
set payload {
    transport|addr_hold[0] transport|data_hold[0] transport|write_hold
    transport|p_addr[0] transport|p_data[0] transport|write_q
    transport|result_hold[0] transport|error_hold transport|rsp_data[0] transport|rsp_error
    psram1|sp1[0] psram1|mn[0] cal|det_q[0] cal|dd[0] dps|rq[0] cal|dps_req_up dps|updn
}
set capture {sys_top|emu|pll_mc_psram|altera_pll_i|cyclonev_pll|counter[1].output_counter|divclk}

proc matches {pattern node} {
    # Treat brackets around bus indices literally.
    string match [string map {{[} {\[} {]} {\]}} $pattern] $node
}
proc get_registers {args} {
    set found {}
    foreach pattern [lindex $args end] {
        foreach reg $::registers {
            if {[matches $pattern sys_top|emu|mc_test|$reg]} { lappend found $reg }
        }
    }
    return $found
}
proc get_collection_size {nodes} { llength $nodes }
proc get_clocks {pattern} {
    if {[matches $pattern $::capture]} { return [list $::capture] }
    return {}
}
proc set_false_path {args} {
    if {[lindex $args 0] eq "-to"} { lappend ::cuts {*}[lindex $args 1] }
}
proc set_max_delay {delay from src to dst} {
    if {![llength $src] || ![llength $dst]} { error "Empty delay endpoint" }
    lappend ::limits $delay
}
proc check_sdc {endpoints} {
    set ::registers [concat $endpoints $::payload]
    set ::cuts {}
    set ::limits {}
    source megacart_ch96.sdc
    set expected [concat $::required {cal|dd[0] dps|rq[0]}]
    if {"fail_meta" in $endpoints} { lappend expected fail_meta }
    if {[lsort $::cuts] ne [lsort $expected]} { error "Unexpected false paths: $::cuts" }
    if {$::limits ne {8.0 20.0 8.0}} { error "Unexpected delay limits: $::limits" }
}

check_sdc $required
check_sdc [concat $required {fail_meta fail_sync}]
foreach missing $required {
    set incomplete [lsearch -all -inline -not -exact $required $missing]
    if {![catch {check_sdc $incomplete} msg] || ![string match "Missing MegaCart CDC endpoint *$missing" $msg]} {
        error "Missing $missing was not rejected by the SDC: $msg"
    }
}
foreach survivor {fail_meta fail_sync} {
    if {![catch {check_sdc [concat $required $survivor]} msg] || ![string match "Incomplete MegaCart diagnostic*" $msg]} {
        error "Partial diagnostic chain ($survivor) was not rejected by the SDC: $msg"
    }
}
puts "PASS MegaCart SDC with retained, pruned and incomplete synchronizers"
