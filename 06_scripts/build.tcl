# build.tcl - create the whole DME project from the sources, build the bitstream and export
# the hardware (.xsa) for Vitis. Nothing in the project is edited by hand.
#
#   cd <path-to>\Aircraft-DME
#   vivado -mode batch -source 06_scripts/build.tcl -tclargs zybo        (Zybo Z7-20)
#   vivado -mode batch -source 06_scripts/build.tcl -tclargs zed         (ZedBoard)
#   optional 2nd argument: GS input mode, 1 = square pulses (default), 0 = modulated
#
# Output: build/<board>/vivado/      the Vivado project (open it to use the ILA)
#         build/<board>/dme_<board>.xsa
#
# Block design, as in the professor's example (07_docs/gs_example_1.png):
#   ps7 (board preset, FCLK0 100 MHz, IRQ_F2P) --AXI--> dme_ac (01_rtl/dme_aircraft.v, module ref)
#   dme_ac tx_pulse / tx_data --> ATC --> o_gs_out --> dme_ac rxin
#   ATC = hierarchy: gs (professor's groundStation IP) + vio (sets every GS input; shows
#         o_distance and the GS error flags). The aircraft has no other connection to the GS.
#   ila watches both

set board  [expr {[llength $argv] > 0 ? [lindex $argv 0] : "zybo"}]
set gs_mod [expr {[llength $argv] > 1 ? [lindex $argv 1] : 1}]

switch -- $board {
    zybo { set part xc7z020clg400-1; set board_pat *zybo-z7-20* }
    zed  { set part xc7z020clg484-1; set board_pat *zedboard* }
    default { puts "ERROR: board must be zybo or zed"; exit 1 }
}

# Board files installed from the GUI's store live in AppData; batch mode does not look there.
set store [file join $::env(APPDATA) Xilinx Vivado [version -short] xhub board_store xilinx_board_store]
if {[file exists $store]} { set_param board.repoPaths [list $store] }
set board_part [lindex [lsort [get_board_parts -quiet $board_pat]] end]
if {$board_part eq ""} {
    puts "ERROR: no board files for $board. In Vivado: Tools > Vivado Store > Boards, install it."
    exit 1
}

set root [file normalize [file join [file dirname [info script]] ..]]
set out  [file join $root build $board]
set gs_repo [file join $root 04_ground_station_ip]
if {![file exists [file join $gs_repo component.xml]]} {
    puts "ERROR: ground-station IP not found in $gs_repo"
    exit 1
}
puts "=== DME build: board $board ($part), GS mod = $gs_mod"

# ---------------- project ----------------
create_project dme_$board [file join $out vivado] -part $part -force
set_property board_part $board_part [current_project]
set_property target_language Verilog [current_project]
set_property ip_repo_paths [list $gs_repo] [current_project]
update_ip_catalog

add_files -norecurse [list \
    [file join $root 01_rtl dme_aircraft.v] \
    [file join $root 01_rtl dme_tx.v] \
    [file join $root 01_rtl dme_rx.v] \
    [file join $root 01_rtl half_sine_1024.mem]]
update_compile_order -fileset sources_1

# timing exception for the GS IP (applied after synthesis, when its cells exist)
set xdc [file join $root 03_constraints gs_timing.xdc]
add_files -fileset constrs_1 -norecurse $xdc
set_property used_in_synthesis false [get_files $xdc]

# ---------------- block design ----------------
create_bd_design dme_bd

create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps7
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" apply_board_preset "1" Master "Disable" Slave "Disable"} \
    [get_bd_cells ps7]
set_property -dict [list \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
    CONFIG.PCW_USE_FABRIC_INTERRUPT {1} \
    CONFIG.PCW_IRQ_F2P_INTR {1}] [get_bd_cells ps7]

create_bd_cell -type module -reference dme_aircraft dme_ac

# ---- ATC: the ground station and the VIO that sets it ----
create_bd_cell -type hier ATC
create_bd_pin -dir I                ATC/clk_100
create_bd_pin -dir I                ATC/i_dme_pulse
create_bd_pin -dir I -from 11 -to 0 ATC/i_dme_data
create_bd_pin -dir O -from 11 -to 0 ATC/o_gs_out
create_bd_pin -dir O                ATC/o_gs_pulse
create_bd_pin -dir O -from 19 -to 0 ATC/o_distance
create_bd_pin -dir O                ATC/o_pulse_width_error
create_bd_pin -dir O                ATC/o_pulse_delay_error

create_bd_cell -type ip -vlnv xilinx.com:user:groundStation:1.0 ATC/gs
set_property CONFIG.mod $gs_mod [get_bd_cells ATC/gs]

# VIO outputs: name, width, start value, GS input. Widths and order as in the professor's VIO.
set vio_out {
    set_pulse_en      1   0x1    i_pulse_en
    set_distance_m    20  0x0    i_distance
    set_ident         1   0x0    i_ident
    set_away          1   0x0    i_direction
    set_efficiency    7   0x64   i_efficiency
    set_fly           1   0x0    i_var_distance
    set_squitter_on   1   0x0    i_squitter_en
    set_jitter        1   0x0    i_jitter_en
    set_squitter_pps  20  0x9C4  i_pulse_rate
    set_speed_mps     8   0xC8   i_speed
}
# VIO inputs (shown in the VIO dashboard): name, width, GS output
set vio_in {
    gs_distance_now   20  o_distance
    gs_width_error    1   o_pulse_width_error
    gs_delay_error    1   o_pulse_delay_error
}
create_bd_cell -type ip -vlnv xilinx.com:ip:vio:3.0 ATC/vio
set cfg [list CONFIG.C_NUM_PROBE_OUT [expr {[llength $vio_out] / 4}] \
              CONFIG.C_NUM_PROBE_IN  [expr {[llength $vio_in] / 3}] CONFIG.C_EN_PROBE_IN_ACTIVITY {0}]
set i 0
foreach {name w init pin} $vio_out {
    lappend cfg CONFIG.C_PROBE_OUT${i}_WIDTH $w CONFIG.C_PROBE_OUT${i}_INIT_VAL $init
    incr i
}
set i 0
foreach {name w pin} $vio_in { lappend cfg CONFIG.C_PROBE_IN${i}_WIDTH $w; incr i }
set_property -dict $cfg [get_bd_cells ATC/vio]

current_bd_instance ATC
connect_bd_net -net clk_100 [get_bd_pins clk_100] [get_bd_pins gs/i_clk_100] [get_bd_pins vio/clk]
connect_bd_net [get_bd_pins i_dme_pulse] [get_bd_pins gs/i_dme_pulse]
connect_bd_net [get_bd_pins i_dme_data]  [get_bd_pins gs/i_dme_data]
set i 0
foreach {name w init pin} $vio_out {
    connect_bd_net -net $name [get_bd_pins vio/probe_out$i] [get_bd_pins gs/$pin]
    incr i
}
set i 0
foreach {name w pin} $vio_in {
    connect_bd_net -net $name [get_bd_pins gs/$pin] [get_bd_pins vio/probe_in$i] [get_bd_pins $pin]
    incr i
}
connect_bd_net -net o_gs_out   [get_bd_pins gs/o_gs_out]   [get_bd_pins o_gs_out]
connect_bd_net -net o_gs_pulse [get_bd_pins gs/o_gs_pulse] [get_bd_pins o_gs_pulse]
current_bd_instance /

# AXI: PS GP0 -> interconnect -> dme_ac (also adds the reset block and clocks)
apply_bd_automation -rule xilinx.com:bd_rule:axi4 \
    -config {Clk_master {/ps7/FCLK_CLK0 (100 MHz)} Clk_slave {Auto} Clk_xbar {Auto} \
             Master {/ps7/M_AXI_GP0} Slave {/dme_ac/s_axi} ddr_seg {Auto} \
             intc_ip {New AXI Interconnect} master_apm {0}} \
    [get_bd_intf_pins dme_ac/s_axi]

connect_bd_net [get_bd_pins ps7/FCLK_CLK0] [get_bd_pins ATC/clk_100]
connect_bd_net [get_bd_pins dme_ac/irq]    [get_bd_pins ps7/IRQ_F2P]

# the radio link: aircraft tx -> ground station, ground station reply -> aircraft rxin
connect_bd_net [get_bd_pins dme_ac/tx_pulse] [get_bd_pins ATC/i_dme_pulse]
connect_bd_net [get_bd_pins dme_ac/tx_data]  [get_bd_pins ATC/i_dme_data]
connect_bd_net [get_bd_pins ATC/o_gs_out]    [get_bd_pins dme_ac/rxin]

# ILA: capture only when dbg_ila_cap = 1 (every ILA_DECIM cycles, plus each tx P1 and pair)
create_bd_cell -type ip -vlnv xilinx.com:ip:ila:6.2 ila
set probes {
    dme_ac/dbg_ila_cap     1
    dme_ac/dbg_tx_p1       1
    dme_ac/tx_pulse        1
    dme_ac/tx_data         12
    ATC/o_gs_pulse          1
    ATC/o_gs_out            12
    dme_ac/dbg_env          16
    dme_ac/dbg_pulse        1
    dme_ac/dbg_pair_valid   1
    dme_ac/dbg_win_open     1
    dme_ac/dbg_time_us      16
    ATC/o_distance          20
    ATC/o_pulse_width_error 1
    ATC/o_pulse_delay_error 1
}
set n [expr {[llength $probes] / 2}]
set cfg [list CONFIG.C_MONITOR_TYPE {Native} CONFIG.C_NUM_OF_PROBES $n \
              CONFIG.C_DATA_DEPTH {16384} CONFIG.C_EN_STRG_QUAL {1} CONFIG.ALL_PROBE_SAME_MU_CNT {2}]
set i 0
foreach {pin w} $probes {
    lappend cfg CONFIG.C_PROBE${i}_WIDTH $w
    incr i
}
set_property -dict $cfg [get_bd_cells ila]
connect_bd_net [get_bd_pins ps7/FCLK_CLK0] [get_bd_pins ila/clk]
set i 0
foreach {pin w} $probes {
    connect_bd_net [get_bd_pins $pin] [get_bd_pins ila/probe$i]
    incr i
}

# fixed address so the C code does not depend on generated names
assign_bd_address
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces ps7/Data]] {
    if {[string match "*dme_ac*" $seg]} {
        set_property range  4K         $seg
        set_property offset 0x43C00000 $seg
    }
}

regenerate_bd_layout
validate_bd_design
save_bd_design

set bd_file [get_files dme_bd.bd]
make_wrapper -files $bd_file -top
add_files -norecurse [file join $out vivado dme_$board.gen sources_1 bd dme_bd hdl dme_bd_wrapper.v]
set_property top dme_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1

# ---------------- build ----------------
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    puts "ERROR: implementation did not finish, see [file join $out vivado dme_$board.runs impl_1 runme.log]"
    exit 1
}
open_run impl_1
set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
report_utilization    -file [file join $out utilization.txt]
report_timing_summary -file [file join $out timing.txt]
write_hw_platform -fixed -include_bit -force -file [file join $out dme_$board.xsa]
puts "=== DONE: [file join $out dme_$board.xsa]   worst setup slack $wns ns"
if {$wns < 0} { puts "WARNING: timing not met (WNS $wns ns)" }
