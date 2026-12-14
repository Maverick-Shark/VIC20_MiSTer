# psram_place_check -- post-fit check of psram_place.tcl (see there).
#
# Registered by psram_place as the POST_FLOW_SCRIPT_FILE. Quartus runs it in
# quartus_sh with argv = {<flow> <project> <revision>}; it then runs itself in
# quartus_sta, which has the placed netlist:
#   * every LOCATION assignment on a psram pad-facing register must name an
#     existing register, which must be at that location;
#   * every psram instance in the design (pp[0] of module psram) must be pinned;
#   * report the read-capture skew per chip: spread of (data arrival from the
#     loan pad - clock arrival) over its pp/pn flops, slow corner.
# Any failure is an error and fails the compile.
#
# By hand, after a compile:
#   quartus_sta -t template/sys/psram/psram_place_check.tcl <flow> <project> <revision>

set project  [lindex $quartus(args) 1]
set revision [lindex $quartus(args) 2]

if {![string match "*quartus_sta*" [info nameofexecutable]]} {
	# ---- quartus_sh (post-flow): run the check in quartus_sta
	if {[lindex $quartus(args) 0] ne "compile"} { return }
	set sta [file join $quartus(binpath) quartus_sta]
	set failed [catch {exec $sta -t [info script] {*}$quartus(args) 2>@1} out]
	# re-post the check's messages (plain output of a post-flow script is not logged)
	foreach l [split $out "\n"] {
		if {[regexp {^\s*(Info|Warning|Critical Warning|Error)[^:]*: (PSRAM_PLACE: .*)$} $l -> t m]} {
			switch -- $t {
				Error   { post_message -type error $m }
				Warning { post_message -type warning $m }
				"Critical Warning" { post_message -type critical_warning $m }
				default { post_message -type info $m }
			}
		}
	}
	if {$failed} {
		post_message -type error "PSRAM_PLACE: placement check failed, see the messages above"
		qexit -error
	}
	return
}

# ---- quartus_sta: the check
project_open $project -revision $revision
create_timing_netlist
read_sdc
update_timing_netlist

set errors 0
proc fail {msg} {
	global errors
	incr errors
	post_message -type error "PSRAM_PLACE: $msg"
}

set pad_regs {(pp|pn|ce_q|sio_q|oe_q|ce_neg|sio_neg|oe_neg)(\[[0-9]+\])?$}
set pinned {}
foreach_in_collection a [get_all_assignments -type instance -name LOCATION] {
	set to  [get_assignment_info $a -to]
	set loc [get_assignment_info $a -value]
	if {![regexp "\\|psram:\[^|\]+\\|$pad_regs" $to]} { continue }
	set r [get_registers -nowarn $to]
	if {[get_collection_size $r] == 0} {
		fail "$to is pinned to $loc but is not in the netlist (wrong instance path or renamed register)"
		continue
	}
	foreach_in_collection x $r {
		set at [get_cell_info -location [get_node_info -cell $x]]
		if {$at ne $loc} { fail "$to is at $at, pinned to $loc" }
	}
	lappend pinned $to
}

# every psram instance pinned; skew report
set loan [get_pins -compatibility_mode -nowarn {loan_io_inst|loanio_in[*]}]
foreach_in_collection r0 [get_registers -nowarn {*|psram:*|pp[0]}] {
	set inst [string range [get_node_info -name $r0] 0 end-6]
	if {[lsearch -exact $pinned "$inst|pp\[0\]"] < 0} {
		fail "$inst is not pinned (call psram_place with its path)"
		continue
	}
	set off {}
	foreach reg {pp pn} {
		for {set b 0} {$b < 4} {incr b} {
			set r [get_registers "$inst|$reg\[$b\]"]
			set d ""
			foreach_in_collection p [get_path -from $loan -to $r -npaths 1] { set d [get_path_info $p -arrival_time] }
			set c ""
			foreach_in_collection p [get_timing_paths -from $r -setup -npaths 1] {
				set c [expr {[get_path_info $p -arrival_time] - [get_path_info $p -data_delay] - [get_path_info $p -launch_time]}]
			}
			if {$d ne "" && $c ne ""} { lappend off [expr {$d - $c}] }
		}
	}
	if {[llength $off] == 8} {
		set s [expr {[tcl::mathfunc::max {*}$off] - [tcl::mathfunc::min {*}$off]}]
		post_message -type info [format "PSRAM_PLACE: %s read-capture skew %.3f ns (slow corner, 8 flops)" $inst $s]
	} else {
		post_message -type warning "PSRAM_PLACE: $inst read-capture skew not measured"
	}
}

post_message -type info "PSRAM_PLACE: [llength $pinned] registers pinned, $errors error(s)"
project_close
if {$errors} { qexit -error }
