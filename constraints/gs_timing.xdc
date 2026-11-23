# gs_timing.xdc - two timing exceptions around the professor's groundStation IP (its RTL is unchanged).
# Without them the design misses 100 MHz by 0.7 ns on paths that, by design, have 2 cycles.
# Zybo build (GS set by our registers): -0.716 ns without these, +0.943 ns with them.
# ZedBoard build (GS set by the VIO): +1.211 ns with them; hold +0.032 ns.

# 1. delayModel.v loads delayCounter from a one-cycle multiply of the distance:
#        if (sendReply & ~sendReply_d) delayCounter <= (i_dist_m*334*33)/32768 ...;
#    After the distance changes, restart pulses and the state machine passes through IDLE before
#    sendReply rises, so the multiply's inputs are stable for at least 3 clocks before the load.
#    Only paths from the multiplier (DSP "delayCounter2") are relaxed; the counter's own
#    decrement (delayCounter_reg -> delayCounter_reg) stays at 1 cycle.
set_multicycle_path -setup 2 -from [get_cells -hier -filter {NAME =~ "*gs/inst/dm*/delayCounter2*"}] -to [get_cells -hier -filter {NAME =~ "*gs/inst/dm*/delayCounter_reg*" && IS_SEQUENTIAL}]
set_multicycle_path -hold  1 -from [get_cells -hier -filter {NAME =~ "*gs/inst/dm*/delayCounter2*"}] -to [get_cells -hier -filter {NAME =~ "*gs/inst/dm*/delayCounter_reg*" && IS_SEQUENTIAL}]

# 2. The GS settings (distance, speed, flags, efficiency, squitter rate) come from the VIO in the
#    ATC hierarchy. They change only when someone types a new value in Vivado's VIO dashboard;
#    a setting that reaches the GS one clock later changes nothing. Only VIO -> GS paths.
set_multicycle_path -setup 2 -from [get_cells -hier -filter {NAME =~ "*ATC/vio/*" && IS_SEQUENTIAL}] -to [get_cells -hier -filter {NAME =~ "*ATC/gs/*" && IS_SEQUENTIAL}]
set_multicycle_path -hold  1 -from [get_cells -hier -filter {NAME =~ "*ATC/vio/*" && IS_SEQUENTIAL}] -to [get_cells -hier -filter {NAME =~ "*ATC/gs/*" && IS_SEQUENTIAL}]
