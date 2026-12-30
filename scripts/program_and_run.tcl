# ============================================================================
# Script      : program_and_run.tcl
# Description : One-command JTAG FPGA programming (.bit) + ELF download (.elf)
#               for Digilent Arty A7-35T via Vitis 2022.2 XSCT
# Usage       : D:\vivado\Vitis\2022.2\bin\xsct.bat e:\queue_prio\scripts\program_and_run.tcl
# ============================================================================
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/.."]
set bit_file   "$root_dir/vivado_proj/queue_prio_soc.runs/impl_1/design_1_wrapper.bit"
set elf_file   "$root_dir/vitis_ws/queue_prio_app/Debug/queue_prio_app.elf"

puts "=== Connecting to Digilent Arty A7-35T over JTAG ==="
connect

puts "=== Programming FPGA Bitstream: $bit_file ==="
targets -set -filter {name =~ "*xc7a35t*"}
fpga -file $bit_file
after 500

puts "=== Downloading & Running MicroBlaze ELF: $elf_file ==="
targets -set -filter {name =~ "*MicroBlaze #0*"}
rst -processor
dow $elf_file
con

puts "=== Done! Open Serial Terminal at 115200 bps (8N1) on Arty USB-UART COM port. ==="
disconnect
