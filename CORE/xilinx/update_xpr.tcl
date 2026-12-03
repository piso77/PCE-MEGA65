# update_xpr.tcl <xpr> <sv list> <v list> <vhdl-2008 list> <vhdl-93 list>: see update_xpr.sh
lassign $argv xpr sv_list v_list vhdl_list vhdl93_list
proc read_list {f} { set fh [open $f]; set l [split [string trim [read $fh]] "\n"]; close $fh; return $l }
set sv     [read_list $sv_list]
set v      [read_list $v_list]
set vhdl   [read_list $vhdl_list]
set vhdl93 [read_list $vhdl93_list]
open_project $xpr
# the core sources (and the MSX ones of the project this one was made from)
set old [get_files -quiet -of_objects [get_filesets sources_1] -filter {NAME =~ */MSX_MiSTer/* || NAME =~ */SMS_MiSTer/* || NAME =~ */xilinx/* || NAME =~ */CORE/rtl/* || NAME =~ */vhdl/msx_stage.vhd || NAME =~ */vhdl/m65_to_ps2.vhd || NAME =~ */vhdl/sms_load.vhd || NAME =~ */crtrom_loader.vhd}]
puts "removing [llength $old] files"
if {[llength $old]} { remove_files -fileset sources_1 $old }
add_files -norecurse -fileset sources_1 $sv
set_property file_type SystemVerilog [get_files $sv]
add_files -norecurse -fileset sources_1 $v
set_property file_type Verilog [get_files $v]
add_files -norecurse -fileset sources_1 $vhdl93
set_property file_type VHDL [get_files $vhdl93]
add_files -norecurse -fileset sources_1 $vhdl
set_property file_type {VHDL 2008} [get_files $vhdl]
# packages first (VM2413 package, jt89_pkg): the VHDL files of the core before main.vhd, in order
set main [get_files -of_objects [get_filesets sources_1] */CORE/vhdl/main.vhd]
reorder_files -fileset sources_1 -before $main [concat $vhdl93 $vhdl]
set_property top mega65_r6 [get_filesets sources_1]
puts "sources_1: [llength [get_files -of_objects [get_filesets sources_1]]] files"
foreach f [get_files -of_objects [get_filesets sources_1] -filter {NAME =~ *MSX* || NAME =~ *msx*}] { puts "MSX LEFT: $f" }
close_project
