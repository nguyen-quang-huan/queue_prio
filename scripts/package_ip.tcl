# ============================================================================
# Script      : package_ip.tcl
# Description : Package queue_prio_ip (8-Entry Min-Priority Queue AXI4-Lite IP)
#               into standard Vivado 2022.2 IP-XACT repository with C driver
# ============================================================================
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/.."]
set ip_dir     "$root_dir/queue_prio_ip/ip_repo/queue_prio_ip_1_0"
set tmp_proj   "$root_dir/sim/tmp_pkg_proj"

file delete -force $tmp_proj
file mkdir $tmp_proj

puts "=== Creating temporary packaging project for queue_prio_ip ==="
create_project -force pkg_queue_prio $tmp_proj -part xc7a35ticsg324-1L

# Add RTL source files
add_files -norecurse [list \
    "$ip_dir/hdl/queue_prio_core.v" \
    "$ip_dir/hdl/queue_prio_ip_S00_AXI.v" \
    "$ip_dir/hdl/queue_prio_ip.v" \
]
set_property top queue_prio_ip [current_fileset]
update_compile_order -fileset sources_1

# Package the IP directly into ip_dir
puts "=== Packaging IP into $ip_dir ==="
ipx::package_project -root_dir $ip_dir \
                     -vendor user.org \
                     -library user \
                     -taxonomy /UserIP \
                     -set_current true \
                     -force

set core [ipx::current_core]
set_property name         queue_prio_ip $core
set_property version      1.0           $core
set_property display_name "queue_prio_ip_v1_0 (8-Entry Min-Priority Queue)" $core
set_property description  "8-Entry Hardware Min-Priority Queue (AXI4-Lite Slave) with single-cycle O(1) Push/Pop, FIFO tie-breaking, Signed/Unsigned modes, and hardware LED status outputs." $core
set_property vendor_display_name "User Custom IP" $core
set_property supported_families {artix7 Production kintex7 Production zynq Production virtex7 Production spartan7 Production} $core

# Configure AXI4-Lite memory map (inferred as lowercase 's00_axi') and BASEADDR/HIGHADDR parameters for Vitis BSP
set mms [ipx::get_memory_maps -of_objects $core]
if {[llength $mms] > 0} {
    set mm [lindex $mms 0]
    puts "=== Configuring memory map: [get_property name $mm] ==="
    set abs [ipx::get_address_blocks -of_objects $mm]
    if {[llength $abs] > 0} {
        set ab [lindex $abs 0]
        set_property name  S00_AXI_reg $ab
        set_property usage register    $ab
        set_property range 4096        $ab
        set_property width 32          $ab

        # Attach OFFSET_BASE_PARAM & OFFSET_HIGH_PARAM so Vitis HSI generates xparameters.h defines
        set p_base [ipx::get_address_block_parameters OFFSET_BASE_PARAM -of_objects $ab]
        if {$p_base eq ""} {
            set p_base [ipx::add_address_block_parameter OFFSET_BASE_PARAM $ab]
        }
        set_property value C_S00_AXI_BASEADDR $p_base

        set p_high [ipx::get_address_block_parameters OFFSET_HIGH_PARAM -of_objects $ab]
        if {$p_high eq ""} {
            set p_high [ipx::add_address_block_parameter OFFSET_HIGH_PARAM $ab]
        }
        set_property value C_S00_AXI_HIGHADDR $p_high
    }
}

# Add C_S00_AXI_BASEADDR and C_S00_AXI_HIGHADDR user metadata parameters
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

# Ensure clock & reset bus interface association matches inferred 's00_axi'
set clk_if [ipx::get_bus_interfaces s00_axi_aclk -of_objects $core]
if {$clk_if ne ""} {
    set assoc_bus [ipx::get_bus_parameters ASSOCIATED_BUSIF -of_objects $clk_if]
    if {$assoc_bus eq ""} {
        set assoc_bus [ipx::add_bus_parameter ASSOCIATED_BUSIF $clk_if]
    }
    set_property value s00_axi $assoc_bus

    set assoc_rst [ipx::get_bus_parameters ASSOCIATED_RESET -of_objects $clk_if]
    if {$assoc_rst eq ""} {
        set assoc_rst [ipx::add_bus_parameter ASSOCIATED_RESET $clk_if]
    }
    set_property value s00_axi_aresetn $assoc_rst
}

# Attach Vitis Software Driver file group
set drv_fg [ipx::get_file_groups xilinx_softwaredriver -of_objects $core]
if {$drv_fg eq ""} {
    set drv_fg [ipx::add_file_group -type software_driver "" $core]
}
foreach f {
    drivers/queue_prio_ip_v1_0/data/queue_prio_ip.mdd
    drivers/queue_prio_ip_v1_0/data/queue_prio_ip.tcl
    drivers/queue_prio_ip_v1_0/src/Makefile
    drivers/queue_prio_ip_v1_0/src/queue_prio_ip.h
    drivers/queue_prio_ip_v1_0/src/queue_prio_ip.c
} {
    if {[ipx::get_files $f -of_objects $drv_fg] eq ""} {
        ipx::add_file $f $drv_fg
    }
}

# Clean up any duplicate imported files inside ip_dir/src created by -import_files if HDL already in hdl/
ipx::create_xgui_files $core
ipx::update_checksums $core

puts "=== Checking IP-XACT Integrity ==="
ipx::check_integrity $core

ipx::save_core $core
close_project
file delete -force $tmp_proj

puts "=== IP Packaging Completed Successfully: $ip_dir/component.xml ==="
