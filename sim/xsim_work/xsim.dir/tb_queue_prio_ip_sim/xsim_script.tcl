set_param project.enableReportConfiguration 0
load_feature core
current_fileset
xsim {tb_queue_prio_ip_sim} -wdb {live_wave.wdb} -autoloadwcfg -tclbatch {gui_wave_setup.tcl}
