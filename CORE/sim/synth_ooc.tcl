# synth_ooc.tcl: out-of-context synthesis of main.vhd (the PC Engine core with the CD unit, cd_link
# and the backup RAM) for resources and timing before a full R6 build (CD1 S2). The file list is
# the one of the benches (core_files.sh).
# Usage: vivado -mode batch -source synth_ooc.tcl -tclargs <out dir> [top, default main]
# Clocks: clk_sys 42.954545 MHz (23.280 ns), the SDRAM clocks at twice that, QNICE 50 MHz. The
# QNICE clock is asynchronous to the others (cd_link and the backup RAM cross it; S3 gives the
# crossings set_max_delay -datapath_only in CORE.xdc); the DQ capture clock is left out of the
# timing (its phase is a board setting).
# done by Paolo Pisati in 2026 and licensed under GPL v3
set out [file normalize [lindex $argv 0]]
set top [expr {[llength $argv] > 1 ? [lindex $argv 1] : "main"}]
set sim [file dirname [file normalize [info script]]]
set core [file dirname $sim]
set m2m [file normalize $core/../M2M]
set part xc7a200tfbg484-2
set_param general.maxThreads 4
file mkdir $out
foreach line [split [exec $sim/core_files.sh] "\n"] {
  lassign $line kind f
  switch $kind {
    sv     { read_verilog -sv $f }
    v      { read_verilog $f }
    vhdl93 { read_vhdl $f }
    vhdl   { read_vhdl -vhdl2008 $f }
  }
}
read_vhdl -vhdl2008 [list $m2m/QNICE/vhdl/tools.vhd $m2m/vhdl/controllers/HDMI/types_pkg.vhd \
  $m2m/vhdl/av_pipeline/video_modes_pkg.vhd $m2m/vhdl/QNICE/qnice_globals.vhd $core/vhdl/globals.vhd \
  $core/vhdl/padkit/pad_pkg.vhd $core/vhdl/pce_load.vhd $m2m/vhdl/vdrives.vhd $core/vhdl/pce_bram_sd.vhd \
  $core/vhdl/pce_cd_link.vhd \
  $core/vhdl/main.vhd]
synth_design -top $top -part $part -mode out_of_context -flatten_hierarchy rebuilt
foreach {port name per} {clk_main_i clk_main 23.280 clk_sdram_i clk_sdram 11.640
                         clk_sdram_dq_i clk_sdram_dq 11.640 clk_qnice_i clk_qnice 20.000} {
  if {[llength [get_ports -quiet $port]]} { create_clock -period $per -name $name [get_ports $port] }
}
set_clock_groups -asynchronous -group [get_clocks -quiet clk_qnice] \
  -group [get_clocks -quiet {clk_main clk_sdram}] -group [get_clocks -quiet clk_sdram_dq]
report_utilization -file $out/util_$top.txt
report_utilization -hierarchical -hierarchical_depth 4 -file $out/util_hier_$top.txt
report_ram_utilization -file $out/ram_$top.txt
report_timing_summary -max_paths 10 -file $out/timing_$top.txt
puts "DONE $top"
