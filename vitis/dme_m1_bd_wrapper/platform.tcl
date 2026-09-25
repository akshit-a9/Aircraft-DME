# 
# Usage: To re-create this platform project launch xsct with below options.
# xsct D:\Source_Codes\01_Ongoing\Aircraft-DME\vitis\dme_m1_bd_wrapper\platform.tcl
# 
# OR launch xsct and run below command.
# source D:\Source_Codes\01_Ongoing\Aircraft-DME\vitis\dme_m1_bd_wrapper\platform.tcl
# 
# To create the platform in a different location, modify the -out option of "platform create" command.
# -out option specifies the output directory of the platform project.

platform create -name {dme_m1_bd_wrapper}\
-hw {D:\Source_Codes\01_Ongoing\Aircraft-DME\sw\dme_m1_bd_wrapper.xsa}\
-out {D:/Source_Codes/01_Ongoing/Aircraft-DME/vitis}

platform write
domain create -name {standalone_ps7_cortexa9_0} -display-name {standalone_ps7_cortexa9_0} -os {standalone} -proc {ps7_cortexa9_0} -runtime {cpp} -arch {32-bit} -support-app {empty_application}
platform generate -domains 
platform active {dme_m1_bd_wrapper}
domain active {zynq_fsbl}
domain active {standalone_ps7_cortexa9_0}
platform generate -quick
platform generate
platform active {dme_m1_bd_wrapper}
platform config -updatehw {D:/Source_Codes/01_Ongoing/Aircraft-DME/sw/dme_m1_bd_wrapper.xsa}
platform generate
platform active {dme_m1_bd_wrapper}
platform config -updatehw {D:/Source_Codes/01_Ongoing/Aircraft-DME/sw/dme_m1_bd_wrapper.xsa}
platform generate -domains 
platform active {dme_m1_bd_wrapper}
platform config -updatehw {D:/Source_Codes/01_Ongoing/Aircraft-DME/sw/dme_m1_bd_wrapper.xsa}
platform generate -domains 
platform config -updatehw {D:/Source_Codes/01_Ongoing/Aircraft-DME/sw/dme_m1_bd_wrapper.xsa}
platform generate -domains 
