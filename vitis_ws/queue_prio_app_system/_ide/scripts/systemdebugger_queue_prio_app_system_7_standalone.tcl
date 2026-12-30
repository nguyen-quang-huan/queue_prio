# Usage with Vitis IDE:
# In Vitis IDE create a Single Application Debug launch configuration,
# change the debug type to 'Attach to running target' and provide this 
# tcl script in 'Execute Script' option.
# Path of this script: E:\queue_prio\vitis_ws\queue_prio_app_system\_ide\scripts\systemdebugger_queue_prio_app_system_7_standalone.tcl
# 
# 
# Usage with xsct:
# To debug using xsct, launch xsct and run below command
# source E:\queue_prio\vitis_ws\queue_prio_app_system\_ide\scripts\systemdebugger_queue_prio_app_system_7_standalone.tcl
# 
connect -url tcp:127.0.0.1:3121
targets -set -filter {jtag_cable_name =~ "Digilent Arty 210319A27924A" && level==0 && jtag_device_ctx=="jsn-Arty-210319A27924A-0362d093-0"}
fpga -file E:/queue_prio/vitis_ws/queue_prio_app/_ide/bitstream/design_1_wrapper.bit
targets -set -nocase -filter {name =~ "*microblaze*#0" && bscan=="USER2" }
loadhw -hw E:/queue_prio/vitis_ws/queue_prio_plat/export/queue_prio_plat/hw/design_1_wrapper.xsa -regs
configparams mdm-detect-bscan-mask 2
targets -set -nocase -filter {name =~ "*microblaze*#0" && bscan=="USER2" }
rst -system
after 3000
targets -set -nocase -filter {name =~ "*microblaze*#0" && bscan=="USER2" }
dow E:/queue_prio/vitis_ws/queue_prio_app/Debug/queue_prio_app.elf
targets -set -nocase -filter {name =~ "*microblaze*#0" && bscan=="USER2" }
con
