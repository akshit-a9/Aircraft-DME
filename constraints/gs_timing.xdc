# gs_timing.xdc - two timing exceptions around the professor's groundStation IP (its RTL is unchanged).
# Without them the design misses 100 MHz by 0.7 ns on paths that, by design, have 2 cycles.
# Zybo build: worst setup slack -0.716 ns without these, +0.943 ns with them; hold +0.025 ns.

# 1. delayModel.v loads delayCounter from a one-cycle multiply of the distance:
#        if (sendReply & ~sendReply_d) delayCounter <= (i_dist_m*334*33)/32768 ...;
#    After the distance changes, restart pulses and the state machine passes through IDLE before
#    sendReply rises, so the multiply's inputs are stable for at least 3 clocks before the load.
#    Only paths from the multiplier (DSP "delayCounter2") are relaxed; the counter's own
#    decrement (delayCounter_reg -> delayCounter_reg) stays at 1 cycle.
set_multicycle_path -setup 2 -from [get_cells -hier -filter {NAME =~ "*gs/inst/dm*/delayCounter2*"}] -to [get_cells -hier -filter {NAME =~ "*gs/inst/dm*/delayCounter_reg*" && IS_SEQUENTIAL}]
set_multicycle_path -hold  1 -from [get_cells -hier -filter {NAME =~ "*gs/inst/dm*/delayCounter2*"}] -to [get_cells -hier -filter {NAME =~ "*gs/inst/dm*/delayCounter_reg*" && IS_SEQUENTIAL}]

# 2. The GS settings (distance, speed, flags, efficiency, squitter rate) come from software-written
#    registers in dme_aircraft. They change only on an AXI write, a few times a minute at most;
#    a setting that reaches the GS one clock later changes nothing.
set_multicycle_path -setup 2 -from [get_cells -hier -filter {NAME =~ "*dme_ac/inst/gs_*_r_reg*" || NAME =~ "*dme_ac/inst/gs_flags_reg*"}]
set_multicycle_path -hold  1 -from [get_cells -hier -filter {NAME =~ "*dme_ac/inst/gs_*_r_reg*" || NAME =~ "*dme_ac/inst/gs_flags_reg*"}]
