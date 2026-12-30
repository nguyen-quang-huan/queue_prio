# ============================================================================
# Script      : build_vitis.tcl
# Description : Create Vitis 2022.2 Workspace, Hardware Platform from .xsa,
#               Standalone MicroBlaze BSP (with queue_prio_ip driver),
#               and build queue_prio_app.elf
# ============================================================================
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/.."]
set ws_dir     "$root_dir/vitis_ws"
set xsa_file   "$root_dir/vivado_proj/design_1_wrapper.xsa"
set sw_src_dir "$root_dir/sw_src"

if {![file exists $xsa_file]} {
    puts "ERROR: Hardware platform XSA not found: $xsa_file"
    exit 1
}

file delete -force $ws_dir
file mkdir $ws_dir

puts "=== [1/4] Setting Vitis Workspace: $ws_dir ==="
setws $ws_dir
repo -set "$root_dir/queue_prio_ip/ip_repo"

puts "=== [2/4] Creating Platform Project (queue_prio_plat) from XSA ==="
platform create -name queue_prio_plat \
                -hw $xsa_file \
                -proc microblaze_0 \
                -os standalone \
                -out $ws_dir

platform active queue_prio_plat
domain active standalone_domain
bsp config stdin  axi_uartlite_0
bsp config stdout axi_uartlite_0
bsp regenerate
platform generate

puts "=== [3/4] Creating Application Project (queue_prio_app) ==="
app create -name queue_prio_app \
           -platform queue_prio_plat \
           -domain standalone_domain \
           -template "Empty Application(C)"

importsources -name queue_prio_app -path "$sw_src_dir/main.c"

# Enable strict warnings & size optimization (-Os) so ELF fits comfortably in 64 KB BRAM
app config -name queue_prio_app -set compiler-optimization "Optimize for size (-Os)"

puts "=== [4/4] Building queue_prio_app.elf ==="
app build -name queue_prio_app

set elf_file "$ws_dir/queue_prio_app/Debug/queue_prio_app.elf"
if {![file exists $elf_file]} {
    puts "ERROR: ELF file was not generated at $elf_file"
    exit 1
}
puts "=== Vitis Build Completed Successfully: $elf_file ==="
