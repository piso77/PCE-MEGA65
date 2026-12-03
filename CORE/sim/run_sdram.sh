#!/bin/bash
# run_sdram.sh compile | run [+plusargs]: unit test of the PC Engine core's SDRAM controller
# (TurboGrafx16_MiSTer rtl/sdram.v, MEGA65 version) against the chip model, see tb_sdram.sv.
# Work directory CORE/sim/work/sdram (WORK=<dir> to change it). Runs with nice and a memory limit
# of 8 GB (ulimit -v).
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
UP=$SIM/../TurboGrafx16_MiSTer
W=${WORK:-$SIM/work/sdram}
. /opt/amd/2025.2/Vivado/settings64.sh
mkdir -p "$W"
cd "$W"
ulimit -v 8000000
case "$1" in
compile)
    nice xvlog -sv --relax "$UP/rtl/sdram.v" "$SIM/sdr_sdram_model.sv" "$SIM/tb_sdram.sv" \
        > xvlog.log 2>&1 || { grep -E "ERROR" xvlog.log | head -20; exit 1; }
    nice xelab --relax -debug off -timescale 1ns/1ps tb_sdram -s tb_sdram > xelab.log 2>&1 \
        || { grep -E "ERROR" xelab.log | head -20; exit 1; }
    echo "xelab: $(grep -c WARNING xelab.log) warnings"
    ;;
run)
    shift
    ARGS=()
    for a in "$@"; do
        ARGS+=(--testplusarg "${a#+}")
        case "$a" in +seed=*) ARGS+=(--sv_seed "${a#+seed=}");; esac
    done
    START=$(date +%s)
    nice xsim tb_sdram -R "${ARGS[@]}" > xsim.log 2>&1 || true
    grep "tb_sdram\|sdram:" xsim.log | grep -v "^INFO"
    echo "xsim: $(( $(date +%s) - START )) s"
    ;;
*)
    echo "usage: run_sdram.sh compile | run [+plusargs]" >&2
    exit 2
    ;;
esac
