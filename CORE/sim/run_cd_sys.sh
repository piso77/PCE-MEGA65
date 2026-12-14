#!/bin/bash
# run_cd_sys.sh: the CD-ROM² system in xsim (tb_cd_sys.sv, PC Engine CD1 S2): the System Card,
# the CD unit and cd_link on the full path (main.vhd), the drive of the Shell as the reference
# model (cd_cosim.py) over two named pipes.
#
#   ./run_cd_sys.sh compile                        compile only (work directory work_cd_sys)
#   ./run_cd_sys.sh run <cue> <out dir> [members key] [+plusargs]
#                                                  one run: the bench and cd_cosim.py, their logs
#                                                  in <out dir>; then cd_sys_check.py
#   BIOS=<file>: the System Card, needed by run (the benches used the Super CD-ROM System 3.0, Japan)
#   WORK=<dir>: the work directory (default work_cd_sys; one per running xsim; it must be a
#               folder of CORE/sim: dpram_xil.vhd opens the .mif files two levels up)
#   DEBUG=wave: compile with the signals visible to the simulator (the ADPCM bench needs it)
#
# S3: bench (a), the synthetic disc (the cheap regression), and the ADPCM bench:
#   python3 -I make_cd_disc.py "$BIOS" <dir>/disc_a; ./run_cd_sys.sh run <dir>/disc_a/disc.cue \
#       <dir>/sys_a +marker=1 +ms=4000 +run_first=400 +run_every=400
#   python3 -I make_cd_disc.py "$BIOS" <dir>/disc_adpcm adpcm; ./run_cd_sys.sh run \
#       <dir>/disc_adpcm/disc.cue <dir>/sys_adpcm +marker=1 +adpcm=1 +ms=5000 +run_first=400 +run_every=400
#   (then adpcm_check.py on adpcm.vcd and adpcm.txt; compile with DEBUG=wave first)
#
# The material (System Card, games) is read only; nothing of it goes into git.
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$SIM/work_cd_sys}
CORE=$(cd "$SIM/.." && pwd)
M2M=$CORE/../M2M
source /opt/amd/2025.2/Vivado/settings64.sh > /dev/null
[ -n "${BIOS:-}" ] || [ "${1:-compile}" = compile ] || { echo "run_cd_sys.sh: set BIOS=<file>, the System Card" >&2; exit 1; }
MODE=${1:-compile}; shift || true
mkdir -p "$WORK"; cd "$WORK"
ulimit -v 8000000

if [ "$MODE" = compile ]; then
    "$SIM/core_files.sh" > core_files.txt
    awk '$1=="sv" {print $2}' core_files.txt > sv_files.txt
    echo "$SIM/sdr_sdram_model.sv" >> sv_files.txt
    echo "$SIM/tb_cd_sys.sv" >> sv_files.txt
    awk '$1=="v" {print $2}' core_files.txt > v_files.txt
    echo "$XILINX_VIVADO/data/verilog/src/glbl.v" >> v_files.txt
    awk '$1=="vhdl" {print $2}' core_files.txt > vhdl_files.txt
    awk '$1=="vhdl93" {print $2}' core_files.txt > vhdl93_files.txt
    nice xvhdl --relax $(cat vhdl93_files.txt) > xvhdl93.log 2>&1 || { grep -E "ERROR" xvhdl93.log | head -20; exit 1; }
    if [ -s vhdl_files.txt ]; then
        nice xvhdl --2008 --relax $(cat vhdl_files.txt) > xvhdl.log 2>&1 || { grep -E "ERROR" xvhdl.log | head -20; exit 1; }
    fi
    nice xvlog --relax $(cat v_files.txt) > xvlog_v.log 2>&1 || { grep -E "ERROR" xvlog_v.log | head -20; exit 1; }
    nice xvhdl --2008 --relax "$M2M/QNICE/vhdl/tools.vhd" "$M2M/vhdl/controllers/HDMI/types_pkg.vhd" \
        "$M2M/vhdl/av_pipeline/video_modes_pkg.vhd" "$M2M/vhdl/QNICE/qnice_globals.vhd" \
        "$CORE/vhdl/globals.vhd" "$CORE/vhdl/padkit/pad_pkg.vhd" "$CORE/vhdl/pce_load.vhd" "$M2M/vhdl/vdrives.vhd" \
        "$CORE/vhdl/pce_bram_sd.vhd" "$CORE/vhdl/pce_cd_link.vhd" "$CORE/vhdl/main.vhd" \
        > xvhdl_full.log 2>&1 || { grep -E "ERROR" xvhdl_full.log | head -20; exit 1; }
    nice xvlog -sv --relax -d FULLPATH $(cat sv_files.txt) > xvlog_sv.log 2>&1 || { grep -E "ERROR" xvlog_sv.log | head -20; exit 1; }
    nice xelab --relax -debug "${DEBUG:-off}" -timescale 1ns/1ps -L unisims_ver -L xpm tb_cd_sys glbl -s tb_cd_sys \
        > xelab.log 2>&1 || { grep -E "ERROR" xelab.log | head -20; exit 1; }
    echo "xelab warnings: $(grep -c WARNING xelab.log)"
    exit 0
fi

CUE=$1; OUT=$2; KEY=${3:-}; shift 2; [ -n "$KEY" ] && shift
case "$KEY" in +*) set -- "$KEY" "$@"; KEY="";; esac
mkdir -p "$OUT"
rm -f "$OUT/to_py" "$OUT/from_py"
mkfifo "$OUT/to_py" "$OUT/from_py"
python3 -I "$SIM/cd_cosim.py" "$CUE" "$OUT/to_py" "$OUT/from_py" "$OUT" ${KEY:+"$KEY"} > "$OUT/cosim.out" 2>&1 &
PY=$!
ln -sfn "$BIOS" "$OUT/bios.pce"        # xsim takes no blanks or brackets in a plusarg
ARGS=(--testplusarg "bios=$OUT/bios.pce" --testplusarg "to_py=$OUT/to_py" --testplusarg "from_py=$OUT/from_py"
      --testplusarg "work=$OUT")
for a in "$@"; do ARGS+=(--testplusarg "${a#+}"); done
START=$(date +%s)
if printf '%s\n' "$@" | grep -q '^+adpcm=1$'; then   # S3: the signals of the MSM5205 into adpcm.vcd
    ADPCM_VCD="$OUT/adpcm.vcd" nice xsim tb_cd_sys -tclbatch "$SIM/cd_adpcm.tcl" "${ARGS[@]}" > "$OUT/xsim.log" 2>&1 || true
else
    nice xsim tb_cd_sys -R "${ARGS[@]}" > "$OUT/xsim.log" 2>&1 || true
fi
wait $PY || true
echo "xsim: $(( $(date +%s) - START )) s" >> "$OUT/xsim.log"
for p in "$OUT"/cd_sys_*.ppm; do                # the screen every 500 ms and at the end
    [ -f "$p" ] && python3 -I "$SIM/ppm2png.py" "$p" "${p%.ppm}.png" && rm -f "$p"
done
python3 -I "$SIM/cd_sys_check.py" "$CUE" "$OUT" ${KEY:+"$KEY"} | tee "$OUT/check.txt"
if [ -f "$OUT/adpcm.vcd" ]; then                # S3: the ADPCM test (+adpcm=1)
    python3 -I "$SIM/adpcm_check.py" "$CUE" "$OUT" | tee "$OUT/adpcm_check.txt"
fi
grep -h "^tb_cd_sys:" "$OUT/xsim.log"
