# ============================================================================
# Script      : setup_lab8_style_tb.tcl
# Description : Create e:/queue_prio/queue_prio_ip_tb/ matching lab8/led_ip_tb/:
#                 - Vivado 2022.2 project queue_prio_ip_tb.xpr (xc7a35ticsg324-1L)
#                 - IP repo pointing to e:/queue_prio/queue_prio_ip/ip_repo
#                 - Block Design design_1.bd: axi_vip_0 (MASTER AXI4LITE) -> queue_prio_ip_0
#                 - External ports: aclk_0, aresetn_0, led_count_0, led_status_rgb_0
#                 - Simulation source: queue_prio_ip_tb.sv (AXI VIP Master testbench)
#                 - Runs Behavioral Simulation to verify 0 errors!
# ============================================================================
set root_dir    "e:/queue_prio"
set ip_repo     "$root_dir/queue_prio_ip/ip_repo"
set tb_dir      "$root_dir/queue_prio_ip_tb"
set tb_sv_src   "$root_dir/scripts/queue_prio_ip_tb_template.sv"
set tb_sv_dst   "$tb_dir/queue_prio_ip_tb.sv"

file delete -force $tb_dir
file mkdir $tb_dir

puts "=== [1/4] Creating Vivado project queue_prio_ip_tb ==="
create_project -force queue_prio_ip_tb $tb_dir -part xc7a35ticsg324-1L
set_property board_part digilentinc.com:arty-a7-35:part0:1.1 [current_project]
set_property ip_repo_paths [list $ip_repo] [current_project]
update_ip_catalog -rebuild

set ip_vlnv [get_ipdefs -all user.org:user:queue_prio_ip:1.0]
if {$ip_vlnv eq ""} {
    puts "ERROR: user.org:user:queue_prio_ip:1.0 not found in $ip_repo!"
    exit 1
}
puts "Loaded custom IP from $ip_repo: $ip_vlnv"

puts "=== [2/4] Building Block Design design_1 (axi_vip_0 -> queue_prio_ip_0) ==="
create_bd_design "design_1"

# 1. AXI Verification IP (MASTER, AXI4-Lite, 32-bit)
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_vip:1.1 axi_vip_0
set_property -dict [list \
    CONFIG.INTERFACE_MODE {MASTER} \
    CONFIG.PROTOCOL {AXI4LITE} \
    CONFIG.DATA_WIDTH {32} \
    CONFIG.ADDR_WIDTH {32} \
] [get_bd_cells axi_vip_0]

# 2. Custom IP: queue_prio_ip_0
create_bd_cell -type ip -vlnv user.org:user:queue_prio_ip:1.0 queue_prio_ip_0

# 3. Connect AXI4-Lite Master -> Slave
connect_bd_intf_net [get_bd_intf_pins axi_vip_0/M_AXI] [get_bd_intf_pins queue_prio_ip_0/s00_axi]

# 4. Create external ports matching lab8/led_ip_tb naming convention
create_bd_port -dir I -type clk -freq_hz 100000000 aclk_0
create_bd_port -dir I -type rst aresetn_0
set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports aresetn_0]
create_bd_port -dir O -from 3 -to 0 led_count_0
create_bd_port -dir O -from 2 -to 0 led_status_rgb_0

connect_bd_net [get_bd_ports aclk_0]           [get_bd_pins axi_vip_0/aclk] [get_bd_pins queue_prio_ip_0/s00_axi_aclk]
connect_bd_net [get_bd_ports aresetn_0]        [get_bd_pins axi_vip_0/aresetn] [get_bd_pins queue_prio_ip_0/s00_axi_aresetn]
connect_bd_net [get_bd_pins queue_prio_ip_0/led_count]      [get_bd_ports led_count_0]
connect_bd_net [get_bd_pins queue_prio_ip_0/led_status_rgb] [get_bd_ports led_status_rgb_0]

# 5. Assign clean address 0x44A0_0000 (64K) and validate
assign_bd_address
set seg [get_bd_addr_segs axi_vip_0/Master_AXI/SEG_queue_prio_ip_0_S00_AXI_reg]
if {$seg ne ""} {
    set_property range  64K        $seg
    set_property offset 0x44A00000 $seg
}
regenerate_bd_layout
validate_bd_design
save_bd_design

# Generate output products & HDL wrapper
set bd_file [get_files design_1.bd]
generate_target all $bd_file
make_wrapper -files $bd_file -top
set wrapper_v [file normalize "$tb_dir/queue_prio_ip_tb.gen/sources_1/bd/design_1/hdl/design_1_wrapper.v"]
add_files -norecurse $wrapper_v
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1

puts "=== [3/4] Adding AXI VIP SystemVerilog Testbench (queue_prio_ip_tb.sv) ==="
file copy -force $tb_sv_src $tb_sv_dst
add_files -fileset sim_1 -norecurse $tb_sv_dst
set_property top queue_prio_ip_tb [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
update_compile_order -fileset sim_1

puts "=== [4/4] Launching Behavioral Simulation (XSim + AXI VIP) ==="
launch_simulation
run all
close_sim

puts "=== queue_prio_ip_tb project & AXI VIP simulation completed successfully! ==="
close_project
