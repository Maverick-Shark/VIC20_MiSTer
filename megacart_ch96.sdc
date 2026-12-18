# Only the first stage of each functional synchronizer is asynchronous.
foreach mc_path {transport|req_meta transport|ack_meta cal_meta dps_err_meta} {
    set mc_dst [get_registers *|mc_test|$mc_path]
    if {[get_collection_size $mc_dst] == 0} { error "Missing MegaCart CDC endpoint $mc_path" }
    set_false_path -to $mc_dst
}

# The fail chain only drives the mc_failed diagnostic. Quartus may remove
# both stages when it is unobserved. Keep the second stage timed if retained.
set mc_fail_meta [get_registers -nowarn {*|mc_test|fail_meta}]
set mc_fail_sync [get_registers -nowarn {*|mc_test|fail_sync}]
if {([get_collection_size $mc_fail_meta] > 0) != ([get_collection_size $mc_fail_sync] > 0)} {
    error "Incomplete MegaCart diagnostic synchronizer (fail_meta, fail_sync)"
}
if {[get_collection_size $mc_fail_meta] > 0} {
    set_false_path -to $mc_fail_meta
}

set mc_req_src [get_registers {*|mc_test|transport|addr_hold[*] *|mc_test|transport|data_hold[*] *|mc_test|transport|write_hold}]
set mc_req_dst [get_registers {*|mc_test|transport|p_addr[*] *|mc_test|transport|p_data[*] *|mc_test|transport|write_q}]
set mc_rsp_src [get_registers {*|mc_test|transport|result_hold[*] *|mc_test|transport|error_hold}]
set mc_rsp_dst [get_registers {*|mc_test|transport|rsp_data[*] *|mc_test|transport|rsp_error}]
foreach name {mc_req_src mc_req_dst mc_rsp_src mc_rsp_dst} {
    if {[get_collection_size [set $name]] == 0} { error "Missing MegaCart payload $name" }
}
set_max_delay 8.0 -from $mc_req_src -to $mc_req_dst
set_max_delay 20.0 -from $mc_rsp_src -to $mc_rsp_dst
set mc_capture [get_clocks {*|pll_mc_psram|*|counter[1].output_counter|divclk}]
if {[get_collection_size $mc_capture] == 0} { error "Missing MegaCart capture PLL clock; inspect report_clocks" }
set mc_cap_dst [get_registers {*|mc_test|psram1|sp1[*] *|mc_test|psram1|mn[*] *|mc_test|cal|det_q[0]}]
if {[get_collection_size $mc_cap_dst] == 0} { error "Missing MegaCart capture retiming registers" }
# Dynamic capture phase is characterized by calibration, not fixed STA.
set_false_path -from $mc_capture -to $mc_cap_dst
# Single-bit phase handshake synchronizer first stages only.
set_false_path -to [get_registers {*|mc_test|cal|dd[0] *|mc_test|dps|rq[0]}]
# DPS direction is held before/after request; constrain the bundled bit.
set_max_delay 8.0 -from [get_registers {*|mc_test|cal|dps_req_up}] -to [get_registers {*|mc_test|dps|updn}]
# Verify no clock-group exception masks the bundled data max-delay constraints.
