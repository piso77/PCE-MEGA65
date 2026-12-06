# update_xpr.tcl <xpr> <sv list> <v list> <vhdl-2008 list> <vhdl-93 list>: see update_xpr.sh
lassign $argv xpr sv_list v_list vhdl_list vhdl93_list
proc read_list {f} { set fh [open $f]; set l [split [string trim [read $fh]] "\n"]; close $fh; return [lsearch -all -inline -not -exact $l ""] }
proc add_typed {files type} {
    if {[llength $files]} {
        add_files -norecurse -fileset sources_1 $files
        set_property file_type $type [get_files $files]
    }
}
set sv     [read_list $sv_list]
set v      [read_list $v_list]
set vhdl   [read_list $vhdl_list]
set vhdl93 [read_list $vhdl93_list]
open_project $xpr
# the core sources (and the SMS ones of the project this one was made from)
set old [get_files -quiet -of_objects [get_filesets sources_1] -filter {NAME =~ */TurboGrafx16_MiSTer/* || NAME =~ */SMS_MiSTer/* || NAME =~ */xilinx/* || NAME =~ */CORE/rtl/* || NAME =~ */vhdl/sms_load.vhd || NAME =~ */vhdl/pce_load.vhd || NAME =~ */vhdl/pce_bram_sd.vhd || NAME =~ */vhdl/pce_cd_link.vhd || NAME =~ */M2M/vhdl/vdrives.vhd || NAME =~ */crtrom_loader.vhd}]
puts "removing [llength $old] files"
if {[llength $old]} { remove_files -fileset sources_1 $old }
add_typed $sv SystemVerilog
add_typed $v Verilog
add_typed $vhdl93 VHDL
add_typed $vhdl {VHDL 2008}
# packages first (HUC6280_PKG, the dpram of xilinx/): the VHDL files of the core before main.vhd, in order
set main [get_files -of_objects [get_filesets sources_1] */CORE/vhdl/main.vhd]
reorder_files -fileset sources_1 -before $main [concat $vhdl93 $vhdl]
set_property top mega65_r6 [get_filesets sources_1]
puts "sources_1: [llength [get_files -of_objects [get_filesets sources_1]]] files"
foreach f [get_files -of_objects [get_filesets sources_1] -filter {NAME =~ *SMS* || NAME =~ *sms*}] { puts "SMS LEFT: $f" }
close_project
