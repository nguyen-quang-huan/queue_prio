# ============================================================================
# Script      : setup_lab8_style_ip.tcl
# Description : Create e:/queue_prio/queue_prio_ip/ matching lab8/led_ip/ layout:
#                 - ip_repo/queue_prio_ip_1_0/  (packaged IP-XACT + C driver)
#                 - edit_queue_prio_ip/         (Vivado IP editing project)
#                 - managed_ip_project/         (Vivado managed IP project)
# ============================================================================
set root_dir    "e:/queue_prio"
set dst_root    "$root_dir/queue_prio_ip"
set ip_repo     "$dst_root/ip_repo"
set ip_dir      "$ip_repo/queue_prio_ip_1_0"
set edit_dir    "$dst_root/edit_queue_prio_ip"
set mgmt_dir    "$dst_root/managed_ip_project"
set src_ip_dir  "$root_dir/ip_repo/queue_prio_ip_1.0"

file delete -force $dst_root
file mkdir $ip_dir/hdl
file mkdir $ip_dir/drivers/queue_prio_ip_v1_0/data
file mkdir $ip_dir/drivers/queue_prio_ip_v1_0/src
file mkdir $edit_dir
file mkdir $mgmt_dir

# Copy RTL and Vitis driver files cleanly into queue_prio_ip/ip_repo/queue_prio_ip_1_0
foreach f {queue_prio_core.v queue_prio_ip_S00_AXI.v queue_prio_ip.v} {
    file copy -force "$src_ip_dir/hdl/$f" "$ip_dir/hdl/$f"
}
foreach f {queue_prio_ip.mdd queue_prio_ip.tcl} {
    file copy -force "$src_ip_dir/drivers/queue_prio_ip_v1_0/data/$f" "$ip_dir/drivers/queue_prio_ip_v1_0/data/$f"
}
foreach f {Makefile queue_prio_ip.h queue_prio_ip.c} {
    file copy -force "$src_ip_dir/drivers/queue_prio_ip_v1_0/src/$f" "$ip_dir/drivers/queue_prio_ip_v1_0/src/$f"
}

puts "=== [1/2] Creating edit_queue_prio_ip & packaging IP into ip_repo/queue_prio_ip_1_0 ==="
create_project -force edit_queue_prio_ip $edit_dir -part xc7a35ticsg324-1L
set_property board_part digilentinc.com:arty-a7-35:part0:1.1 [current_project]

add_files -norecurse [list \
    "$ip_dir/hdl/queue_prio_core.v" \
    "$ip_dir/hdl/queue_prio_ip_S00_AXI.v" \
    "$ip_dir/hdl/queue_prio_ip.v" \
]
set_property top queue_prio_ip [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $ip_dir \
                     -vendor user.org \
                     -library user \
                     -taxonomy /UserIP \
                     -set_current true \
                     -force

set core [ipx::current_core]
set_property name                queue_prio_ip $core
set_property version             1.0           $core
set_property display_name        "queue_prio_ip_v1_0 (8-Entry Min-Priority Queue)" $core
set_property description         "8-Entry Hardware Min-Priority Queue (AXI4-Lite Slave) with single-cycle O(1) Push/Pop, FIFO tie-breaking, Signed/Unsigned modes, and hardware LED status outputs." $core
set_property vendor_display_name "User Custom IP" $core
set_property supported_families  {artix7 Production kintex7 Production zynq Production virtex7 Production spartan7 Production} $core

# Configure memory map s00_axi -> S00_AXI_reg
set mms [ipx::get_memory_maps -of_objects $core]
if {[llength $mms] > 0} {
    set mm  [lindex $mms 0]
    set abs [ipx::get_address_blocks -of_objects $mm]
    if {[llength $abs] > 0} {
        set ab [lindex $abs 0]
        set_property name  S00_AXI_reg $ab
        set_property usage register    $ab
        set_property range 4096        $ab
        set_property width 32          $ab

        set p_base [ipx::get_address_block_parameters OFFSET_BASE_PARAM -of_objects $ab]
        if {$p_base eq ""} { set p_base [ipx::add_address_block_parameter OFFSET_BASE_PARAM $ab] }
        set_property value C_S00_AXI_BASEADDR $p_base

        set p_high [ipx::get_address_block_parameters OFFSET_HIGH_PARAM -of_objects $ab]
        if {$p_high eq ""} { set p_high [ipx::add_address_block_parameter OFFSET_HIGH_PARAM $ab] }
        set_property value C_S00_AXI_HIGHADDR $p_high
    }
}

foreach {pname pval} {C_S00_AXI_BASEADDR 0xFFFFFFFF C_S00_AXI_HIGHADDR 0x00000000} {
    if {[ipx::get_user_parameters $pname -of_objects $core] eq ""} {
        set up [ipx::add_user_parameter $pname $core]
        set_property value $pval $up
        set_property value_format bitString $up
        set_property value_bit_string_length 32 $up
        set_property value_resolve_type user $up
        set_property enablement_value false $up
    }
}

set clk_if [ipx::get_bus_interfaces s00_axi_aclk -of_objects $core]
if {$clk_if ne ""} {
    set assoc_bus [ipx::get_bus_parameters ASSOCIATED_BUSIF -of_objects $clk_if]
    if {$assoc_bus eq ""} { set assoc_bus [ipx::add_bus_parameter ASSOCIATED_BUSIF $clk_if] }
    set_property value s00_axi $assoc_bus

    set assoc_rst [ipx::get_bus_parameters ASSOCIATED_RESET -of_objects $clk_if]
    if {$assoc_rst eq ""} { set assoc_rst [ipx::add_bus_parameter ASSOCIATED_RESET $clk_if] }
    set_property value s00_axi_aresetn $assoc_rst
}

set drv_fg [ipx::get_file_groups xilinx_softwaredriver -of_objects $core]
if {$drv_fg eq ""} { set drv_fg [ipx::add_file_group -type software_driver "" $core] }
foreach f {
    drivers/queue_prio_ip_v1_0/data/queue_prio_ip.mdd
    drivers/queue_prio_ip_v1_0/data/queue_prio_ip.tcl
    drivers/queue_prio_ip_v1_0/src/Makefile
    drivers/queue_prio_ip_v1_0/src/queue_prio_ip.h
    drivers/queue_prio_ip_v1_0/src/queue_prio_ip.c
} {
    if {[ipx::get_files $f -of_objects $drv_fg] eq ""} { ipx::add_file $f $drv_fg }
}

ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity $core
ipx::save_core $core

# Also add component.xml to edit_queue_prio_ip so Package IP tab opens directly in Vivado GUI
add_files -norecurse "$ip_dir/component.xml"
update_compile_order -fileset sources_1
close_project

puts "=== [2/2] Creating managed_ip_project ==="
create_project -force -ip managed_ip_project $mgmt_dir -part xc7a35ticsg324-1L
set_property board_part digilentinc.com:arty-a7-35:part0:1.1 [current_project]
set_property ip_repo_paths [list $ip_repo] [current_project]
update_ip_catalog -rebuild
close_project

puts "=== queue_prio_ip folder packaged successfully at $dst_root ==="
