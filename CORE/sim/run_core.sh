#!/bin/bash
# xsim bench of pce_core alone (tb_core.sv): ioctl download into the SDRAM (P2: the chip model
# sdr_sdram_model.sv on a model of the R6 board), then the screen, audio and pad checks of the
# test HuCard (testcard/testcard.s, built into work/testcard by compile).
# Work directory CORE/sim/work (dpram_xil.vhd opens the .mif files two levels up from there).
#
#   ./run_core.sh [compile|run|all] [xsim plusargs ...]
#   ./run_core.sh run +cart=testcard/testcard_hdr.pce +frames=hdr
#   ./run_core.sh run +sgx=1 +frames=sgx              (loaded as SuperGrafx HuCard)
#   ./run_core.sh run +cart=testcard/testcard_bad.pce +bad=1 +frames=bad   (mutant)
#   ./run_core.sh run +cart=testcard/sf2card.pce +frames=sf2   (P2: 2.5 MB, SF2 mapper, record)
#   ./run_core.sh run +sd_dq_stuck=5 / +sd_t_in=4.5    (P2: board mutants, must FAIL)
#   FULLPATH=1 ./run_core.sh all +cart=../work/testcard/testcard.pce  (pce_load.vhd + main.vhd,
#                 QNICE bus like the Shell; own work directory work_full); +cart2=<file>: eject,
#                 then load the second HuCard (reload); P2B: with vdrives.vhd and pce_bram_sd.vhd
#                 (BRAM_SD=<file> / MAIN_VHD=<file>: a mutant of them instead)
#   SUBST="<name>=<file> ..."  compile <file> instead of the source file <name> (mutants, see
#                 mutate_core.sh)
#   BOARD=R3      (V1.0) the R3 path: the HuCard in 512 KB of BRAM (pce_core ROM_SDRAM 0, main.vhd
#                 G_ROM_SDRAM 0; tb_core.sv -d ROM_BRAM); give it its own WORK directory
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$SIM/work${FULLPATH:+_full}}
CORE=$(cd "$SIM/.." && pwd)
M2M=$CORE/../M2M
VIVADO_SETTINGS=${VIVADO_SETTINGS:-/opt/amd/2025.2/Vivado/settings64.sh}
MODE=${1:-all}; shift || true
source "$VIVADO_SETTINGS" > /dev/null
mkdir -p "$WORK/rtl"; cd "$WORK"
ulimit -v 8000000

if [ "$MODE" = compile ] || [ "$MODE" = all ]; then
    # NOCARDS=1: keep the test HuCards of work/testcard (other runs may be reading them)
    if [ -z "${NOCARDS:-}" ]; then
        OUT="$SIM/work/testcard" "$SIM/testcard/build.sh" > testcard_build.log 2>&1 || { tail -20 testcard_build.log; exit 1; }
    fi
    "$SIM/core_files.sh" > core_files.txt
    for s in ${SUBST:-}; do
        n=${s%%=*}; p=${s#*=}
        sed -i "s|^\([a-z0-9]*\) .*/$n\$|\1 $p|" core_files.txt
        grep -q " $p\$" core_files.txt || { echo "SUBST: $n is not in the file list"; exit 1; }
        echo "$n replaced by $p"
    done
    awk '$1=="sv" {print $2}' core_files.txt > sv_files.txt
    echo "$SIM/sdr_sdram_model.sv" >> sv_files.txt
    echo "${TB:-$SIM/tb_core.sv}" >> sv_files.txt
    awk '$1=="v" {print $2}' core_files.txt > v_files.txt
    echo "$XILINX_VIVADO/data/verilog/src/glbl.v" >> v_files.txt
    awk '$1=="vhdl" {print $2}' core_files.txt > vhdl_files.txt
    awk '$1=="vhdl93" {print $2}' core_files.txt > vhdl93_files.txt
    nice xvhdl --relax $(cat vhdl93_files.txt) > xvhdl93.log 2>&1 || { grep -E "ERROR" xvhdl93.log | head -20; exit 1; }
    if [ -s vhdl_files.txt ]; then
        nice xvhdl --2008 --relax $(cat vhdl_files.txt) > xvhdl.log 2>&1 || { grep -E "ERROR" xvhdl.log | head -20; exit 1; }
    fi
    nice xvlog --relax $(cat v_files.txt) > xvlog_v.log 2>&1 || { grep -E "ERROR" xvlog_v.log | head -20; exit 1; }
    if [ -n "$FULLPATH" ]; then
        nice xvhdl --2008 --relax "$M2M/QNICE/vhdl/tools.vhd" "$M2M/vhdl/controllers/HDMI/types_pkg.vhd" \
            "$M2M/vhdl/av_pipeline/video_modes_pkg.vhd" "$M2M/vhdl/QNICE/qnice_globals.vhd" \
            "$CORE/vhdl/globals.vhd" "$CORE/vhdl/padkit/pad_pkg.vhd" "$CORE/vhdl/pce_load.vhd" "$M2M/vhdl/vdrives.vhd" \
            "${BRAM_SD:-$CORE/vhdl/pce_bram_sd.vhd}" "$CORE/vhdl/pce_cd_link.vhd" "${MAIN_VHD:-$CORE/vhdl/main.vhd}" \
            > xvhdl_full.log 2>&1 || { grep -E "ERROR" xvhdl_full.log | head -20; exit 1; }
        DEF="-d FULLPATH"
    fi
    if [ "${BOARD:-R6}" = R3 ]; then DEF="${DEF:-} -d ROM_BRAM"; fi
    nice xvlog -sv --relax ${DEF:-} $(cat sv_files.txt) > xvlog_sv.log 2>&1 || { grep -E "ERROR" xvlog_sv.log | head -20; exit 1; }
    nice xelab --relax -debug ${XELAB_DEBUG:-off} -timescale 1ns/1ps -L unisims_ver -L xpm tb_core glbl -s tb_core \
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
