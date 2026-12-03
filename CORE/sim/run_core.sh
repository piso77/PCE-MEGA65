#!/bin/bash
# xsim bench of sms_core alone (tb_core.sv): ioctl download, then the screen checks of the
# test cartridge. Work directory CORE/sim/work (the core opens rtl/mboot.mif there).
#
#   ./run_core.sh [compile|run|all] [xsim plusargs ...]
#   ./run_core.sh run +cart=testcart.gg +gg=1 +frames=gg
#   FULLPATH=1 ./run_core.sh all +cart=../work/testcart.sms   (sms_load.vhd + main.vhd, QNICE
#                 bus like the Shell; own work directory work_full)
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$SIM/work${FULLPATH:+_full}}
CORE=$(cd "$SIM/.." && pwd)
M2M=$CORE/../M2M
VIVADO_SETTINGS=${VIVADO_SETTINGS:-/opt/amd/2025.2/Vivado/settings64.sh}
MODE=${1:-all}; shift || true
source "$VIVADO_SETTINGS" > /dev/null
mkdir -p "$WORK/rtl"; cd "$WORK"
cp "$SIM/../SMS_MiSTer/rtl/mboot.mif" "$SIM/../SMS_MiSTer/rtl/nvram_ff.mif" rtl/
ulimit -v 8000000

if [ "$MODE" = compile ] || [ "$MODE" = all ]; then
    "$SIM/core_files.sh" > core_files.txt
    awk '$1=="sv" {print $2}' core_files.txt > sv_files.txt
    echo "$SIM/tb_core.sv" >> sv_files.txt
    awk '$1=="v" {print $2}' core_files.txt > v_files.txt
    echo "$XILINX_VIVADO/data/verilog/src/glbl.v" >> v_files.txt
    awk '$1=="vhdl" {print $2}' core_files.txt > vhdl_files.txt
    awk '$1=="vhdl93" {print $2}' core_files.txt > vhdl93_files.txt
    nice xvhdl --relax $(cat vhdl93_files.txt) > xvhdl93.log 2>&1 || { grep -E "ERROR" xvhdl93.log | head -20; exit 1; }
    nice xvhdl --2008 --relax $(cat vhdl_files.txt) > xvhdl.log 2>&1 || { grep -E "ERROR" xvhdl.log | head -20; exit 1; }
    nice xvlog --relax $(cat v_files.txt) > xvlog_v.log 2>&1 || { grep -E "ERROR" xvlog_v.log | head -20; exit 1; }
    if [ -n "$FULLPATH" ]; then
        nice xvhdl --2008 --relax "$M2M/QNICE/vhdl/tools.vhd" "$M2M/vhdl/controllers/HDMI/types_pkg.vhd" \
            "$M2M/vhdl/av_pipeline/video_modes_pkg.vhd" "$M2M/vhdl/QNICE/qnice_globals.vhd" \
            "$CORE/vhdl/globals.vhd" "$CORE/vhdl/sms_load.vhd" "$CORE/vhdl/main.vhd" \
            > xvhdl_full.log 2>&1 || { grep -E "ERROR" xvhdl_full.log | head -20; exit 1; }
        DEF="-d FULLPATH"
    fi
    nice xvlog -sv --relax ${DEF:-} $(cat sv_files.txt) > xvlog_sv.log 2>&1 || { grep -E "ERROR" xvlog_sv.log | head -20; exit 1; }
    nice xelab --relax -debug off -timescale 1ns/1ps -L unisims_ver -L xpm tb_core glbl -s tb_core \
        > xelab_core.log 2>&1 || { grep -E "ERROR" xelab_core.log | head -20; exit 1; }
    echo "xelab warnings: $(grep -c WARNING xelab_core.log)"
fi

if [ "$MODE" = run ] || [ "$MODE" = all ]; then
    ARGS=()
    for a in "$@"; do ARGS+=(--testplusarg "${a#+}"); done
    START=$(date +%s)
    nice xsim tb_core -R "${ARGS[@]}" 2>&1 | tee xsim_${XSIM_LOG:-core}.log | grep -v "^  ok:"
    echo "xsim: $(( $(date +%s) - START )) s"
    for f in *.ppm; do [ -f "$f" ] && python3 -I "$SIM/ppm2png.py" "$f" "${f%.ppm}.png" && rm -f "$f"; done
fi
