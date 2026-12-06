#!/bin/bash
# run_pce_load.sh: xsim bench of vhdl/pce_load.vhd (tb_pce_load.sv, CD1 S3: three devices).
# LD=<file> WORK=<dir>: a mutant of pce_load.vhd instead (mutate_pce_load.sh). Runs with nice and a
# memory limit of 8 GB (ulimit -v).
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$SIM/.." && pwd)
W=${WORK:-$SIM/work_pce_load}
. /opt/amd/2025.2/Vivado/settings64.sh > /dev/null
mkdir -p "$W"; cd "$W"
ulimit -v 8000000
nice xvhdl --2008 --relax "${LD:-$CORE/vhdl/pce_load.vhd}" > xvhdl.log 2>&1 || { grep ERROR xvhdl.log | head; exit 1; }
nice xvlog --relax "$XILINX_VIVADO/data/verilog/src/glbl.v" > xvlog_glbl.log 2>&1 || { grep ERROR xvlog_glbl.log | head; exit 1; }
nice xvlog -sv --relax "$SIM/tb_pce_load.sv" > xvlog.log 2>&1 || { grep ERROR xvlog.log | head; exit 1; }
nice xelab --relax -debug off -timescale 1ns/1ps -L unisims_ver -L xpm tb_pce_load glbl -s tb_pce_load > xelab.log 2>&1 || { grep ERROR xelab.log | head; exit 1; }
nice xsim tb_pce_load -R > xsim.log 2>&1 || true
grep -E "tb_pce_load|ERROR" xsim.log | grep -v "^INFO" | head -40
