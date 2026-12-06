#!/bin/bash
# run_cd_link.sh [+qphase=<ns>]: xsim bench of vhdl/pce_cd_link.vhd (tb_cd_link.sv, CD1 S2).
# CDL=<file> WORK=<dir>: a mutant of pce_cd_link.vhd instead (mutate_cd_link.sh). Runs with nice
# and a memory limit of 8 GB (ulimit -v).
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$SIM/.." && pwd)
W=${WORK:-$SIM/work_cd_link}
. /opt/amd/2025.2/Vivado/settings64.sh > /dev/null
mkdir -p "$W"; cd "$W"
ulimit -v 8000000
nice xvhdl --2008 --relax "${CDL:-$CORE/vhdl/pce_cd_link.vhd}" > xvhdl.log 2>&1 || { grep ERROR xvhdl.log | head; exit 1; }
nice xvlog -sv --relax "$SIM/tb_cd_link.sv" > xvlog.log 2>&1 || { grep ERROR xvlog.log | head; exit 1; }
nice xelab --relax -debug off -timescale 1ns/1ps tb_cd_link -s tb_cd_link > xelab.log 2>&1 || { grep ERROR xelab.log | head; exit 1; }
ARGS=()
for a in "$@"; do ARGS+=(--testplusarg "${a#+}"); done
nice xsim tb_cd_link -R "${ARGS[@]}" > xsim.log 2>&1 || true
grep -E "tb_cd_link|ERROR|  [BK]:" xsim.log | grep -v "^INFO" | head -40
