#!/bin/bash
# mutate_cd_pause.sh: mutants of the pause of the CD unit (cd.vhd, SCSI.vhd of the fork) for the
# bench tb_cd_pause.sv (CD1 S2). Every mutant must end in "... FAIL"; the control must PASS.
#
#   ./mutate_cd_pause.sh [name filter (grep -E)]      verdicts in work_cd_pause_mut/mut.txt
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
UP=$SIM/../TurboGrafx16_MiSTer/rtl/cd
W=$SIM/work_cd_pause_mut
FILTER=${1:-.}
mkdir -p "$W"
OUT=$W/mut.txt
: > "$OUT"

# name @@ file (cd.vhd / SCSI.vhd) @@ old text @@ new text (old: exactly once; "-": no change) @@ what is wrong
MUTANTS=(
"control@@cd.vhd@@-@@-@@no fault (must PASS)"
"scsi_not_paused@@cd.vhd@@CE				=> not PAUSE,@@CE				=> '1',@@the SCSI phases and their delays go on while paused (cd.vhd)"
"scsi_ce_ignored@@SCSI.vhd@@elsif CE = '1' then@@else@@SCSI.vhd ignores its CE"
"adpcm_ce_ungated@@cd.vhd@@ADPCM_CE <= ADPCM_CE_GEN and not PAUSE;@@ADPCM_CE <= ADPCM_CE_GEN;@@the MSM5205 clock goes on while paused"
"cdda_ce_ungated@@cd.vhd@@CDDA_CE <= CDDA_CE_GEN and not PAUSE;@@CDDA_CE <= CDDA_CE_GEN;@@CD-DA, subcode and fader go on while paused"
"dram_slots_ungated@@cd.vhd@@if PAUSE = '0' then		-- MEGA65: no ADPCM RAM slot while paused@@if true then@@the ADPCM RAM slots go on while paused (expected equivalent here: see NOTES)"
)

caught=0; total=0
for m in "${MUTANTS[@]}"; do
    name=${m%%@@*}; rest=${m#*@@}; file=${rest%%@@*}; rest=${rest#*@@}; old=${rest%%@@*}; rest=${rest#*@@}
    new=${rest%%@@*}; what=${rest#*@@}
    echo "$name" | grep -qE "$FILTER" || continue
    WM=$W/$name
    mkdir -p "$WM"
    cp "$UP/cd.vhd" "$WM/cd.vhd"; cp "$UP/SCSI.vhd" "$WM/SCSI.vhd"
    if [ "$old" != "-" ]; then
        OLD="$old" NEW="$new" python3 -I -c '
import os, sys
s = open(sys.argv[1], newline="").read()
o, n = os.environ["OLD"], os.environ["NEW"]
if s.count(o) != 1: sys.exit(f"pattern found {s.count(o)} times")
open(sys.argv[1], "w", newline="").write(s.replace(o, n))' "$WM/$file" || { echo "$name: no mutant"; exit 1; }
    fi
    rm -f "$WM/xsim.log"                    # no result of an earlier run
    WORK=$WM CDU=$WM/cd.vhd SCSI=$WM/SCSI.vhd "$SIM/run_cd_pause.sh" > "$WM/run.out" 2>&1 || true
    res=$(grep -h "^tb_cd_pause:" "$WM/xsim.log" | tail -1)
    first=$(grep -h -m2 "ERROR" "$WM/xsim.log" | sed 's/^/    /')
    if [ "$name" = control ]; then
        if echo "$res" | grep -q "PASS$"; then v="control ok"; else v="CONTROL FAILED"; fi
    else
        total=$((total + 1))
        if echo "$res" | grep -q "FAIL$"; then v=caught; caught=$((caught + 1)); else v="NOT CAUGHT"; fi
    fi
    { echo "$v: $name: $what: ${res:-no result}"; [ -n "$first" ] && echo "$first"; } | tee -a "$OUT"
done
echo "$caught of $total mutants caught" | tee -a "$OUT"
