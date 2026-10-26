

proc generate {drv_handle} {
	xdefine_include_file $drv_handle "xparameters.h" "dme_pulse_pair_detector" "NUM_INSTANCES" "DEVICE_ID"  "C_S00_AXI_BASEADDR" "C_S00_AXI_HIGHADDR"
}
