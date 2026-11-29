# run.tcl - program the board and start the DME program over JTAG.
#
#   xsct 06_scripts/run.tcl zybo      (or zed)
#
# Needs: board in JTAG boot mode, PROG/UART USB connected, a serial terminal open at 115200.
# Same as Vitis "Run As > Launch Hardware" with "Program FPGA" ticked.

set board [expr {[llength $argv] > 0 ? [lindex $argv 0] : "zybo"}]
set root  [file normalize [file join [file dirname [info script]] ..]]
set ws    [file join $root build $board vitis]
set bit   [file join $root build $board vivado dme_$board.runs impl_1 dme_bd_wrapper.bit]
set elf   [file join $ws dme_app Debug dme_app.elf]
set init  [lindex [glob -nocomplain [file join $ws dme_pf hw ps7_init.tcl] \
                                    [file join $ws dme_pf export dme_pf hw ps7_init.tcl]] 0]

foreach f [list $bit $elf $init] {
    if {$f eq "" || ![file exists $f]} { puts "ERROR: missing $f (run build.tcl and vitis.tcl first)"; exit 1 }
}

connect
targets -set -nocase -filter {name =~ "*APU*"}
rst -system
after 1000
targets -set -nocase -filter {name =~ "xc7z*"}
fpga -file $bit
targets -set -nocase -filter {name =~ "*APU*"}
source $init
ps7_init
ps7_post_config
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}
dow $elf
con
puts "=== running: watch the serial terminal (115200 baud)"
