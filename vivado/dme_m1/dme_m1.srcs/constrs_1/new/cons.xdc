set_property IOSTANDARD LVCMOS33 [get_ports da2_dina]
set_property C_CLK_INPUT_FREQ_HZ 300000000 [get_debug_cores dbg_hub]
set_property C_ENABLE_CLK_DIVIDER false [get_debug_cores dbg_hub]
set_property C_USER_SCAN_CHAIN 1 [get_debug_cores dbg_hub]
connect_debug_port dbg_hub/clk [get_nets clk]

# PMOD DA2 (JA, bottom row)
#JA7
set_property PACKAGE_PIN AB11 [get_ports da2_sync]
set_property IOSTANDARD LVCMOS33 [get_ports da2_sync]

#JA8
set_property PACKAGE_PIN AB10 [get_ports da2_dina]
set_property IOSTANDARD LVCMOS33 [get_ports da2_dina]

#JA10
set_property PACKAGE_PIN AA8 [get_ports da2_sclk]
set_property IOSTANDARD LVCMOS33 [get_ports da2_sclk]