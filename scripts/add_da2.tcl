# add_da2.tcl - add the Pmod DA2 interface to the dme_m1 block design
#
# Adds da2_interface.v and cons.xdc to the project, creates the da2_interface_0
# module reference, and wires it:
#   clk     <- processing_system7_0/FCLK_CLK0   (100 MHz)
#   rst     <- rst_ps7_0_100M/peripheral_reset  (active high)
#   waveout <- modulator_0/mod_out
#   ss/mosi/sclk -> external ports da2_sync / da2_dina / da2_sclk (see cons.xdc)
# Also turns off automatic incremental synthesis, whose checkpoint (.dcp) is gitignored.
#
# Safe to re-run: it skips anything that already exists.
#
# Usage (Vivado closed):
#   vivado -mode batch -source scripts/add_da2.tcl
# or, with the project open, in the Tcl console:
#   source <repo>/scripts/add_da2.tcl

set repo [file normalize [file join [file dirname [info script]] ..]]
set srcs $repo/vivado/dme_m1/dme_m1.srcs
set da2_v   $srcs/sources_1/new/da2_interface.v
set da2_xdc $srcs/constrs_1/new/cons.xdc

# Batch mode doesn't load boards installed from the Vivado Store (the GUI does),
# so point board.repoPaths at this user's store before opening the project.
if {[info exists ::env(APPDATA)]} {
    set store [file join $::env(APPDATA) Xilinx Vivado [version -short] xhub board_store xilinx_board_store]
    if {[file isdirectory $store] && [lsearch -exact [get_param board.repoPaths] $store] < 0} {
        set_param board.repoPaths [concat [get_param board.repoPaths] [list $store]]
    }
}

# Open the project unless one is already open (GUI use)
if {[catch {current_project}]} {
    open_project $repo/vivado/dme_m1/dme_m1.xpr
}

# If the ZedBoard board files didn't load, Vivado clears board_part and the
# first project save writes that into the .xpr. Stop before changing anything.
if {[get_property board_part [current_project]] eq ""} {
    error "add_da2.tcl: board_part is empty (board files not found) - aborting without changes"
}

# --- Sources and constraints -------------------------------------------------
if {[llength [get_files -quiet $da2_v]] == 0} {
    add_files -norecurse -fileset sources_1 $da2_v
}
if {[llength [get_files -quiet -of_objects [get_filesets constrs_1] $da2_xdc]] == 0} {
    add_files -norecurse -fileset constrs_1 $da2_xdc
}
set_property target_constrs_file $da2_xdc [get_filesets constrs_1]
update_compile_order -fileset sources_1

# --- Incremental synthesis off (its .dcp is not in git) -----------------------
set_property AUTO_INCREMENTAL_CHECKPOINT 0 [get_runs synth_1]
catch {set_property INCREMENTAL_CHECKPOINT "" [get_runs synth_1]}
set stale_dcp [get_files -quiet -of_objects [get_filesets utils_1] *dme_m1_bd_wrapper.dcp]
if {[llength $stale_dcp] > 0} {
    remove_files -fileset utils_1 $stale_dcp
}

# --- Block design ---------------------------------------------------------------
open_bd_design [get_files dme_m1_bd.bd]

# A locked IP blocks every edit to the block design. Typical causes: stale
# generated output in .gen/, or ip_repo re-packaged without the BD instance
# being upgraded. upgrade_ip is Vivado's recommended fix for both.
set locked [get_ips -quiet -filter {IS_LOCKED == 1}]
if {[llength $locked] > 0} {
    puts "add_da2.tcl: upgrading locked IPs: $locked"
    upgrade_ip $locked
}

if {[llength [get_bd_cells -quiet da2_interface_0]] == 0} {
    create_bd_cell -type module -reference da2_interface da2_interface_0
}

proc connect_if_free {src dst} {
    # connect dst to src's net unless dst is already driven
    if {[llength [get_bd_nets -quiet -of_objects $dst]] == 0} {
        connect_bd_net $src $dst
    }
}

connect_if_free [get_bd_pins processing_system7_0/FCLK_CLK0]  [get_bd_pins da2_interface_0/clk]
connect_if_free [get_bd_pins rst_ps7_0_100M/peripheral_reset] [get_bd_pins da2_interface_0/rst]
connect_if_free [get_bd_pins modulator_0/mod_out]             [get_bd_pins da2_interface_0/waveout]

foreach {pin port} {ss da2_sync  mosi da2_dina  sclk da2_sclk} {
    if {[llength [get_bd_ports -quiet $port]] == 0} {
        create_bd_port -dir O $port
    }
    connect_if_free [get_bd_pins da2_interface_0/$pin] [get_bd_ports $port]
}

validate_bd_design
save_bd_design

# da2_interface.v was added before the BD referenced it, so Vivado auto-disabled
# it as unused. Recompute the compile order now that the module reference exists.
update_compile_order -fileset sources_1
set da2_file [get_files $da2_v]
if {![get_property IS_ENABLED $da2_file]} {
    set_property IS_ENABLED true $da2_file
}
puts "add_da2.tcl: da2_interface.v enabled=[get_property IS_ENABLED $da2_file]"
puts "add_da2.tcl: done"
