# Run Vivado XSim batch simulation for queue_prio_ip
set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/.."]
set sim_dir    "$root_dir/sim/xsim_work"

file mkdir $sim_dir
cd $sim_dir

puts "=== Compiling RTL and SystemVerilog Testbench ==="
exec xvlog --work work "$root_dir/queue_prio_ip/ip_repo/queue_prio_ip_1_0/hdl/queue_prio_core.v" \
                       "$root_dir/queue_prio_ip/ip_repo/queue_prio_ip_1_0/hdl/queue_prio_ip_S00_AXI.v" \
                       "$root_dir/queue_prio_ip/ip_repo/queue_prio_ip_1_0/hdl/queue_prio_ip.v"
exec xvlog --sv --work work "$root_dir/sim/tb_queue_prio_ip.sv"

puts "=== Elaborating tb_queue_prio_ip ==="
exec xelab -debug typical work.tb_queue_prio_ip -s tb_queue_prio_ip_sim

puts "=== Running Simulation ==="
set sim_out [exec xsim tb_queue_prio_ip_sim -R]
puts $sim_out

if {[string first "ALL TESTS PASSED!" $sim_out] < 0} {
    puts "ERROR: Simulation did not pass!"
    exit 1
}
puts "=== Simulation Completed Successfully ==="
