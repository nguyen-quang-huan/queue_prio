log_wave -r /*
add_wave -radix bin      /tb_queue_prio_ip/aresetn
add_wave -radix bin      /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/cmd_push
add_wave -radix bin      /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/cmd_pop
add_wave -radix bin      /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/empty
add_wave -radix bin      /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/full
add_wave -radix bin      /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/err_underflow
add_wave -radix bin      /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/err_overflow
add_wave -radix unsigned /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/count
add_wave -radix hex      /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/valid_mask
add_wave -radix unsigned /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/peek_key
add_wave -radix bin      /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/pop_valid
add_wave -radix unsigned /tb_queue_prio_ip/dut/queue_prio_ip_S00_AXI_inst/u_queue_prio_core/pop_key
add_wave -radix unsigned /tb_queue_prio_ip/led_count
add_wave -radix bin      /tb_queue_prio_ip/led_status_rgb
run 10 us
