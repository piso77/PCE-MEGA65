#!/bin/bash
# run_bram_sd.sh: xsim bench of vhdl/pce_bram_sd.vhd with vdrives.vhd (tb_bram_sd.sv, P2B).
#
#   ./run_bram_sd.sh                 compile and run (work directory work_bram_sd)
#   BRAM_SD=<file> WORK=<dir> ./run_bram_sd.sh   a mutant of pce_bram_sd.vhd instead
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$SIM/.." && pwd)
M2M=$CORE/../M2M
WORK=${WORK:-$SIM/work_bram_sd}
source "${VIVADO_SETTINGS:-/opt/amd/2025.2/Vivado/settings64.sh}" > /dev/null
mkdir -p "$WORK"; cd "$WORK"
ulimit -v 8000000
nice xvhdl --2008 --relax "$M2M/QNICE/vhdl/tools.vhd" "$M2M/vhdl/controllers/HDMI/types_pkg.vhd" \
    "$M2M/vhdl/av_pipeline/video_modes_pkg.vhd" "$M2M/vhdl/QNICE/qnice_globals.vhd" \
    "$CORE/vhdl/globals.vhd" "$M2M/vhdl/vdrives.vhd" "${BRAM_SD:-$CORE/vhdl/pce_bram_sd.vhd}" \
    > xvhdl.log 2>&1 || { grep -E "ERROR" xvhdl.log | head -20; exit 1; }
nice xvlog -sv --relax "$CORE/TurboGrafx16_MiSTer/rtl/mb128.sv" "$CORE/xilinx/dpram_difclk_xil.sv" \
    "$SIM/tb_bram_sd.sv" "$XILINX_VIVADO/data/verilog/src/glbl.v" > xvlog.log 2>&1 \
    || { grep -E "ERROR" xvlog.log | head -20; exit 1; }
nice xelab --relax -debug off -timescale 1ns/1ps -L xpm tb_bram_sd glbl -s tb_bram_sd > xelab.log 2>&1 \
    || { grep -E "ERROR" xelab.log | head -20; exit 1; }
START=$(date +%s)
nice xsim tb_bram_sd -R > xsim_bram_sd.log 2>&1 || true
grep -v "^  ok:" xsim_bram_sd.log | grep -v "^INFO\|^#\|^source\|^Vivado\|^Time resolution\|^\*\*\*\*\|^ *\*\*\|^Copyright\|^Built\|^Start\|^Tool\|^$" || true
echo "xsim: $(( $(date +%s) - START )) s"
