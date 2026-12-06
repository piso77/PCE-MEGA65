#!/bin/bash
# run_cd_pause.sh: xsim bench of the pause of the CD unit (tb_cd_pause.sv, CD1 S2): cd.vhd alone.
# CDU=<file> / SCSI=<file> WORK=<dir>: a mutant of cd.vhd / SCSI.vhd instead (mutate_cd_pause.sh).
# Runs with nice and a memory limit of 8 GB (ulimit -v).
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$SIM/.." && pwd)
UP=$CORE/TurboGrafx16_MiSTer/rtl
W=${WORK:-$SIM/work_cd_pause}
. /opt/amd/2025.2/Vivado/settings64.sh > /dev/null
mkdir -p "$W"; cd "$W"
ulimit -v 8000000
nice xvhdl --relax "$CORE/xilinx/dpram_xil.vhd" "$UP/CEGen.vhd" "$CORE/xilinx/cd_fifo_xil.vhd" "$UP/cd/MSM5205.vhd" \
    "${SCSI:-$UP/cd/SCSI.vhd}" "${CDU:-$UP/cd/cd.vhd}" > xvhdl.log 2>&1 || { grep ERROR xvhdl.log | head; exit 1; }
nice xvlog -sv --relax "$SIM/tb_cd_pause.sv" > xvlog.log 2>&1 || { grep ERROR xvlog.log | head; exit 1; }
nice xelab --relax -debug off -timescale 1ns/1ps tb_cd_pause -s tb_cd_pause > xelab.log 2>&1 || { grep ERROR xelab.log | head; exit 1; }
nice xsim tb_cd_pause -R > xsim.log 2>&1 || true
grep -E "tb_cd_pause|ERROR|  T[0-9]|  ok" xsim.log | head -40
