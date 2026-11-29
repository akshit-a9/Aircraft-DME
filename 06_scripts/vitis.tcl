# vitis.tcl - build the C program for the hardware exported by build.tcl.
#
#   xsct 06_scripts/vitis.tcl zybo      (or zed)
#
# Makes build/<board>/vitis/ (a normal Vitis workspace: you can open it in the Vitis GUI)
# with a platform from build/<board>/dme_<board>.xsa and the app dme_app, whose sources are
# links to 05_sw/*.c and 05_sw/*.h, so edits in 05_sw/ are picked up by the next build.

set board [expr {[llength $argv] > 0 ? [lindex $argv 0] : "zybo"}]
set root  [file normalize [file join [file dirname [info script]] ..]]
set xsa   [file join $root build $board dme_$board.xsa]
set ws    [file join $root build $board vitis]

if {![file exists $xsa]} {
    puts "ERROR: $xsa not found. Run build.tcl first."
    exit 1
}
file delete -force $ws
setws $ws

platform create -name dme_pf -hw $xsa -proc ps7_cortexa9_0 -os standalone -out $ws
platform write
platform generate

app create -name dme_app -platform dme_pf -domain standalone_domain -template {Empty Application(C)}
foreach f [glob [file join $root 05_sw *.c] [file join $root 05_sw *.h]] {
    importsources -name dme_app -path $f -soft-link
}
app build -name dme_app

set elf [file join $ws dme_app Debug dme_app.elf]
if {![file exists $elf]} {
    puts "ERROR: build failed, no $elf"
    exit 1
}
puts "=== DONE: $elf"
