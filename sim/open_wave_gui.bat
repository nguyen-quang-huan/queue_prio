@echo off
cd /d e:\queue_prio\sim\xsim_work
del /q live_wave.wdb 2>nul
D:\vivado\Vivado\2022.2\bin\xsim.bat tb_queue_prio_ip_sim -gui -wdb live_wave.wdb -tclbatch gui_wave_setup.tcl
