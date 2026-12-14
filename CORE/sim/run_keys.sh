#!/bin/bash
# run_keys.sh: xsim bench of the keys of pad 1 in vhdl/main.vhd (tb_keys.sv: main.vhd with a stub
# of pce_core, P2B review 2026-12-04). Runs in seconds.
#
#   ./run_keys.sh                        compile and run (work directory work_keys)
#   MAIN_VHD=<file> WORK=<dir> ./run_keys.sh   a mutant of main.vhd instead (mutate_keys.sh)
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$SIM/.." && pwd)
M2M=$CORE/../M2M
WORK=${WORK:-$SIM/work_keys}
source "${VIVADO_SETTINGS:-/opt/amd/2025.2/Vivado/settings64.sh}" > /dev/null
mkdir -p "$WORK"; cd "$WORK"
ulimit -v 8000000
nice xvhdl --2008 --relax "$M2M/QNICE/vhdl/tools.vhd" "$M2M/vhdl/controllers/HDMI/types_pkg.vhd" \
    "$M2M/vhdl/av_pipeline/video_modes_pkg.vhd" "$M2M/vhdl/QNICE/qnice_globals.vhd" \
    "$CORE/vhdl/globals.vhd" "$CORE/vhdl/padkit/pad_pkg.vhd" "$M2M/vhdl/vdrives.vhd" \
    "$CORE/vhdl/pce_bram_sd.vhd" "$CORE/vhdl/pce_cd_link.vhd" \
    "${MAIN_VHD:-$CORE/vhdl/main.vhd}" > xvhdl.log 2>&1 || { grep -E "ERROR" xvhdl.log | head -20; exit 1; }
nice xvlog -sv --relax "$SIM/tb_keys.sv" "$XILINX_VIVADO/data/verilog/src/glbl.v" > xvlog.log 2>&1 \
    || { grep -E "ERROR" xvlog.log | head -20; exit 1; }
nice xelab --relax -debug off -timescale 1ns/1ps -L xpm -L unisims_ver tb_keys glbl -s tb_keys > xelab.log 2>&1 \
    || { grep -E "ERROR" xelab.log | head -20; exit 1; }
START=$(date +%s)
nice xsim tb_keys -R > xsim_keys.log 2>&1 || true
grep -E "^(ERROR|RESULT|[A-Z0-9-]+ ?.*:$|6-button)" xsim_keys.log || true
echo "xsim: $(( $(date +%s) - START )) s ($(grep -c '^  ok:' xsim_keys.log) ok lines in $WORK/xsim_keys.log)"
