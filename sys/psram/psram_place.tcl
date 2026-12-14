# psram_place -- fixed placement of the PSRAM pad-facing registers
# (Chameleon96, 5CSEBA6U19I7, APS6404L add-on on the HPS loan I/O).
#
# The paths between the loan I/O pads and psram.sv's registers are not timed:
# the loan I/O has no clocked timing model, and TimeQuest ignores
# set_max_delay from loanio_in. Left alone, the fitter can put these registers
# anywhere, and the read eye changes from build to build. Measured on
# PSRAMTest (Dec 2026): one fit put the capture flops 15+ columns away, with
# 3.5 ns of skew between SIO bits at the capture (slow corner) instead of
# 1.6 ns. The common eye shrank from 0x18 to 0x14 steps and the top frequency
# fell from 192 to 176 MHz. Quartus Lite has no LogicLock, hence fixed
# locations:
#   * the 8 capture flops of each chip (pp = clk_cap rising, pn = falling) all
#     in LAB X29_Y68, next to where the loan signals enter the fabric,
#   * the CE#/SIO/OE drivers in the LABs around it.
# The locations come from a fit that measured well. The read side is
# STA-checked; the output side cannot be measured (the loan outputs are not in
# the timing model).
#
# Usage, in a Tcl file that <core>_ch96.qsf sources (e.g. files_ch96.qip via
# `source files_ch96.qip`; the .qsf itself rejects calls to user procedures):
#   source template/sys/psram/psram_place.tcl
#   psram_place "sys_top:sys_top|emu:emu|psram:psram1" "sys_top:sys_top|emu:emu|psram:psram2"
# Paths are the full hierarchical instance names of the two psram.sv
# instances, chip 1 (SIO 33/19/17/34) first. CHIPS=1 cores pass one path.
# Add -neg_launch when the instances use NEG_LAUNCH=1: the pads are then driven
# by ce_neg/sio_neg/oe_neg.
#
# Calling it also registers psram_place_check.tcl as the post-flow script. It
# fails the compile if a pinned register is missing (wrong path, renamed
# register) or not where it was pinned, or if a psram instance is not pinned.
# It also reports the read-capture skew per chip.

set ::psram_place_dir [file dirname [info script]]

proc psram_place {args} {
	set neg 0
	set paths {}
	foreach a $args {
		if {$a eq "-neg_launch"} { set neg 1 } else { lappend paths $a }
	}
	if {[llength $paths] < 1 || [llength $paths] > 2} {
		error "psram_place: give one or two psram instance paths (chip 1 first)"
	}

	# capture flops: {register FF index in LAB X29_Y68}, per chip
	set cap {
		{pp[0] 16  pn[0] 34  pp[1] 4   pn[1] 7   pp[2] 1   pn[2] 22  pp[3] 13  pn[3] 31}
		{pp[0] 52  pn[0] 44  pp[1] 26  pn[1] 10  pp[2] 29  pn[2] 38  pp[3] 56  pn[3] 40}
	}
	# pad drivers (oe_q[3:1] merge into oe_q[0] in synthesis)
	set drv {
		{ce FF_X24_Y66_N44  oe[0] FF_X25_Y66_N32  sio[0] FF_X24_Y66_N50  sio[1] FF_X25_Y67_N38
		 sio[2] FF_X24_Y68_N38  sio[3] FF_X24_Y68_N44}
		{ce FF_X27_Y66_N32  oe[0] FF_X28_Y66_N20  sio[0] FF_X29_Y67_N20  sio[1] FF_X30_Y66_N38
		 sio[2] FF_X30_Y66_N2   sio[3] FF_X30_Y66_N56}
	}
	set sfx [expr {$neg ? "_neg" : "_q"}]

	for {set c 0} {$c < [llength $paths]} {incr c} {
		set p [lindex $paths $c]
		foreach {reg n} [lindex $cap $c] {
			set_location_assignment FF_X29_Y68_N$n -to "$p|$reg"
		}
		foreach {reg loc} [lindex $drv $c] {
			regexp {^(\w+)(.*)$} $reg -> base idx
			set_location_assignment $loc -to "$p|$base$sfx$idx"
		}
	}

	set_global_assignment -name POST_FLOW_SCRIPT_FILE \
		"quartus_sh:[file join $::psram_place_dir psram_place_check.tcl]"
}
