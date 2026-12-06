#!/bin/bash
# mutate_pce_load.sh: mutants of vhdl/pce_load.vhd for the bench tb_pce_load.sv (CD1 S3: the third
# device, the System Card). Every mutant must end in "... FAIL"; the control (no fault) must PASS.
#
#   ./mutate_pce_load.sh [name filter (grep -E)]      verdicts in work_pce_load_mut/mut.txt
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
SRC=$SIM/../vhdl/pce_load.vhd
W=$SIM/work_pce_load_mut
FILTER=${1:-.}
mkdir -p "$W"
OUT=$W/mut.txt
: > "$OUT"

# name @@ old text @@ new text (old: exactly once in pce_load.vhd; "-": no change) @@ what is wrong
MUTANTS=(
"control@@-@@-@@no fault (must PASS)"
"dev2_not_idled@@                           for i in 0 to 2 loop@@                           for i in 0 to 1 loop@@a start of device 0 or 1 leaves the System Card loaded (device 2)"
"dev2_is_sgx@@                        if dev_v = \"01\" then@@                        if dev_v /= \"00\" then@@the System Card goes to the core as a SuperGrafx card (index 1)"
"active_dev0@@                        main_active   <= dev_v;@@                        main_active   <= \"00\";@@the bytes of devices 1 and 2 never reach the core"
"start_idles_self@@                              if i /= qnice_dev_i then@@                              if true then@@a start also idles its own device"
"no_dev_filter@@                        if main_download = '1' and dev_v = main_active then@@                        if main_download = '1' then@@a byte of another device reaches the active download"
)

caught=0; total=0
for m in "${MUTANTS[@]}"; do
    name=${m%%@@*}; rest=${m#*@@}; old=${rest%%@@*}; rest=${rest#*@@}; new=${rest%%@@*}; what=${rest#*@@}
    echo "$name" | grep -qE "$FILTER" || continue
    WM=$W/$name
    mkdir -p "$WM"
    if [ "$old" = "-" ]; then
        cp "$SRC" "$WM/pce_load.vhd"
    else
        OLD="$old" NEW="$new" python3 -I -c '
import os, sys
s = open(sys.argv[1]).read()
o, n = os.environ["OLD"], os.environ["NEW"]
if s.count(o) != 1: sys.exit(f"pattern found {s.count(o)} times")
open(sys.argv[2], "w").write(s.replace(o, n))' "$SRC" "$WM/pce_load.vhd" || { echo "$name: no mutant"; exit 1; }
    fi
    rm -f "$WM/xsim.log"                    # no result of an earlier run
    WORK=$WM LD=$WM/pce_load.vhd "$SIM/run_pce_load.sh" > "$WM/run.out" 2>&1 || true
    res=$(grep -h "checks, .* errors" "$WM/xsim.log" | tail -1)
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
