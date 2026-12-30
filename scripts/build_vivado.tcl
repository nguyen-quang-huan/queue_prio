# ============================================================================
# Script      : build_vivado.tcl
# Description : Create Arty A7-35T MicroBlaze + queue_prio_ip SoC in Vivado 2022.2,
#               validate BD, synthesize, implement, verify timing/utilization,
#               generate bitstream (.bit), and export hardware platform (.xsa)
# ============================================================================
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/.."]
set proj_dir   "$root_dir/vivado_proj"
set ip_repo    "$root_dir/queue_prio_ip/ip_repo"
set xdc_file   "$root_dir/constraints/arty_a7_35t_queue.xdc"
set rpt_dir    "$proj_dir/reports"

file delete -force $proj_dir
file mkdir $proj_dir
file mkdir $rpt_dir

puts "=== [1/7] Creating Vivado 2022.2 Project for Digilent Arty A7-35T ==="
create_project -force queue_prio_soc $proj_dir -part xc7a35ticsg324-1L
set_property board_part digilentinc.com:arty-a7-35:part0:1.1 [current_project]

# Register custom IP repository
set_property ip_repo_paths [list $ip_repo] [current_project]
update_ip_catalog -rebuild

# Verify queue_prio_ip is visible in catalog
set ip_vlnv [get_ipdefs -all user.org:user:queue_prio_ip:1.0]
if {$ip_vlnv eq ""} {
    puts "ERROR: user.org:user:queue_prio_ip:1.0 not found in IP catalog!"
    exit 1
}
puts "Found custom IP in catalog: $ip_vlnv"

# Add XDC constraints for direct LED outputs
add_files -fileset constrs_1 -norecurse $xdc_file

puts "=== [2/7] Building Block Design (design_1) ==="
create_bd_design "design_1"

# 1. Clocking Wizard (100 MHz input from Arty sys_clock -> 100 MHz system clock)
create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0
set_property -dict [list \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {100.000} \
    CONFIG.USE_LOCKED {true} \
    CONFIG.USE_RESET {true} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
] [get_bd_cells clk_wiz_0]
apply_bd_automation -rule xilinx.com:bd_rule:board \
    -config { Board_Interface {sys_clock ( System Clock ) } Manual_Source {New External Port (ACTIVE_LOW)}} \
    [get_bd_pins clk_wiz_0/clk_in1]
apply_bd_automation -rule xilinx.com:bd_rule:board \
    -config { Board_Interface {reset ( System Reset ) } Manual_Source {New External Port (ACTIVE_LOW)}} \
    [get_bd_pins clk_wiz_0/resetn]

# 2. MicroBlaze Soft Processor with 64 KB Local Memory (LMB BRAM) + MDM Debug
create_bd_cell -type ip -vlnv xilinx.com:ip:microblaze:11.0 microblaze_0
apply_bd_automation -rule xilinx.com:bd_rule:microblaze \
    -config { axi_intc {0} axi_periph {Enabled} cache {None} clk {/clk_wiz_0/clk_out1 (100 MHz)} cores {1} debug_module {Debug Only} ecc {None} local_mem {64KB} preset {None}} \
    [get_bd_cells microblaze_0]

# Connect external active-low reset port to rst_clk_wiz_0_100M if not already connected
if {[get_bd_nets -quiet -of_objects [get_bd_pins rst_clk_wiz_0_100M/ext_reset_in]] eq ""} {
    connect_bd_net [get_bd_ports reset] [get_bd_pins rst_clk_wiz_0_100M/ext_reset_in]
}

# 3. AXI UARTLite (115200 bps over USB-UART)
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_uartlite:2.0 axi_uartlite_0
apply_bd_automation -rule xilinx.com:bd_rule:board \
    -config { Board_Interface {usb_uart ( USB UART ) } Manual_Source {Auto}} \
    [get_bd_intf_pins axi_uartlite_0/UART]
set_property -dict [list CONFIG.C_BAUDRATE {115200}] [get_bd_cells axi_uartlite_0]
apply_bd_automation -rule xilinx.com:bd_rule:axi4 \
    -config { Clk_master {/clk_wiz_0/clk_out1 (100 MHz)} Clk_slave {Auto} Clk_xbar {Auto} Master {/microblaze_0 (Periph)} Slave {/axi_uartlite_0/S_AXI} ddr_seg {Auto} intc_ip {Auto} master_apm {0}} \
    [get_bd_intf_pins axi_uartlite_0/S_AXI]

# 4. AXI GPIO (Channel 1 = 4 DIP Switches, Channel 2 = 4 Push Buttons)
create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 axi_gpio_0
set_property -dict [list CONFIG.C_IS_DUAL {1}] [get_bd_cells axi_gpio_0]
apply_bd_automation -rule xilinx.com:bd_rule:board \
    -config { Board_Interface {dip_switches_4bits ( 4 Switches ) } Manual_Source {Auto}} \
    [get_bd_intf_pins axi_gpio_0/GPIO]
apply_bd_automation -rule xilinx.com:bd_rule:board \
    -config { Board_Interface {push_buttons_4bits ( 4 Push Buttons ) } Manual_Source {Auto}} \
    [get_bd_intf_pins axi_gpio_0/GPIO2]
apply_bd_automation -rule xilinx.com:bd_rule:axi4 \
    -config { Clk_master {/clk_wiz_0/clk_out1 (100 MHz)} Clk_slave {Auto} Clk_xbar {Auto} Master {/microblaze_0 (Periph)} Slave {/axi_gpio_0/S_AXI} ddr_seg {Auto} intc_ip {Auto} master_apm {0}} \
    [get_bd_intf_pins axi_gpio_0/S_AXI]

# 5. Custom IP: queue_prio_ip_0 (8-Entry Min-Priority Queue)
create_bd_cell -type ip -vlnv user.org:user:queue_prio_ip:1.0 queue_prio_ip_0
apply_bd_automation -rule xilinx.com:bd_rule:axi4 \
    -config { Clk_master {/clk_wiz_0/clk_out1 (100 MHz)} Clk_slave {Auto} Clk_xbar {Auto} Master {/microblaze_0 (Periph)} Slave {/queue_prio_ip_0/s00_axi} ddr_seg {Auto} intc_ip {Auto} master_apm {0}} \
    [get_bd_intf_pins queue_prio_ip_0/s00_axi]

# Expose direct hardware LED status pins from queue_prio_ip_0 as top-level ports
create_bd_port -dir O -from 3 -to 0 led_count
create_bd_port -dir O -from 2 -to 0 led_status_rgb
connect_bd_net [get_bd_pins queue_prio_ip_0/led_count]      [get_bd_ports led_count]
connect_bd_net [get_bd_pins queue_prio_ip_0/led_status_rgb] [get_bd_ports led_status_rgb]

# Layout & Validate Block Design (assign clean standard MicroBlaze address 0x44A00000 for queue_prio_ip_0)
regenerate_bd_layout
assign_bd_address
set qp_seg [get_bd_addr_segs microblaze_0/Data/SEG_queue_prio_ip_0_S00_AXI_reg]
if {$qp_seg ne ""} {
    set_property range  64K        $qp_seg
    set_property offset 0x44A00000 $qp_seg
}
validate_bd_design
save_bd_design

# Print assigned AXI address map for verification
puts "=== Assigned Address Segments ==="
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces microblaze_0/Data]] {
    puts [format "  %-48s  Offset=%s  Range=%s" \
        [get_property NAME $seg] \
        [get_property OFFSET $seg] \
        [get_property RANGE $seg]]
}

puts "=== [3/7] Generating HDL Wrapper and Output Products ==="
set bd_file [get_files design_1.bd]
make_wrapper -files $bd_file -top
set wrapper_file [file normalize "$proj_dir/queue_prio_soc.gen/sources_1/bd/design_1/hdl/design_1_wrapper.v"]
add_files -norecurse $wrapper_file
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1

puts "=== [4/7] Running Synthesis (synth_1) ==="
launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    puts "ERROR: Synthesis failed!"
    exit 1
}
set synth_status [get_property STATUS [get_runs synth_1]]
puts "Synthesis status: $synth_status"

puts "=== [5/7] Running Implementation & Bitstream Generation (impl_1) ==="
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    puts "ERROR: Implementation / Bitstream generation failed!"
    exit 1
}
set impl_status [get_property STATUS [get_runs impl_1]]
puts "Implementation status: $impl_status"

puts "=== [6/7] Checking Timing, Utilization & DRC Reports ==="
open_run impl_1
report_timing_summary -file "$rpt_dir/timing_summary.rpt" -max_paths 10
report_utilization    -file "$rpt_dir/utilization.rpt"
report_utilization    -hierarchical -file "$rpt_dir/utilization_hier.rpt"
report_drc            -file "$rpt_dir/drc.rpt"

set wns [get_property STATS.WNS [get_runs impl_1]]
set tns [get_property STATS.TNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
set ths [get_property STATS.THS [get_runs impl_1]]
puts "TIMING METRICS: WNS=$wns ns, TNS=$tns ns, WHS=$whs ns, THS=$ths ns"
if {$wns < 0.0 || $whs < 0.0} {
    puts "ERROR: Timing violation detected (WNS=$wns, WHS=$whs)!"
    exit 1
}

puts "=== [7/7] Exporting Hardware Platform (.xsa with Bitstream) ==="
set xsa_path "$proj_dir/design_1_wrapper.xsa"
write_hw_platform -fixed -include_bit -force -file $xsa_path

if {![file exists $xsa_path]} {
    puts "ERROR: XSA export failed!"
    exit 1
}
puts "=== Vivado Build Completed Successfully ==="
puts "  Project  : $proj_dir/queue_prio_soc.xpr"
puts "  Bitstream: $proj_dir/queue_prio_soc.runs/impl_1/design_1_wrapper.bit"
puts "  XSA      : $xsa_path"
close_project
