## ============================================================================
## Constraints : arty_a7_35t_queue.xdc
## Board       : Digilent Arty A7-35T (xc7a35ticsg324-1L)
## Purpose     : Pin mapping for direct hardware LED status outputs of queue_prio_ip
##               (sys_clock, reset, usb_uart, dip_switches_4bits, push_buttons_4bits
##                are constrained automatically by the Arty A7-35 board_part preset)
## Pin numbers verified against:
##   D:/vivado/Vivado/2022.2/data/boards/board_files/arty-a7-35/E.0/1.1/part0_pins.xml
## ============================================================================

## 4 Standard Green LEDs (LD4..LD7) -> Queue Item Count in Binary (0000..1000 = 0..8)
set_property -dict { PACKAGE_PIN H5  IOSTANDARD LVCMOS33 } [get_ports { led_count[0] }]
set_property -dict { PACKAGE_PIN J5  IOSTANDARD LVCMOS33 } [get_ports { led_count[1] }]
set_property -dict { PACKAGE_PIN T9  IOSTANDARD LVCMOS33 } [get_ports { led_count[2] }]
set_property -dict { PACKAGE_PIN T10 IOSTANDARD LVCMOS33 } [get_ports { led_count[3] }]

## RGB LED 0 (LD0) -> Queue Status Indicator:
##   led_status_rgb[0] = LD0_B (Blue)  : EMPTY (0 items)
##   led_status_rgb[1] = LD0_G (Green) : ACTIVE (1..7 items)
##   led_status_rgb[2] = LD0_R (Red)   : FULL (8/8 items) or Error
set_property -dict { PACKAGE_PIN E1  IOSTANDARD LVCMOS33 } [get_ports { led_status_rgb[0] }]
set_property -dict { PACKAGE_PIN F6  IOSTANDARD LVCMOS33 } [get_ports { led_status_rgb[1] }]
set_property -dict { PACKAGE_PIN G6  IOSTANDARD LVCMOS33 } [get_ports { led_status_rgb[2] }]

## Configuration Bank 0 Voltage (Arty A7-35T uses 3.3V VCCO on Bank 0)
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
