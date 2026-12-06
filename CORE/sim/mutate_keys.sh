#!/bin/bash
# mutate_keys.sh: the mutants of main.vhd (main_mutants.sh) that tb_keys.sv must catch, each
# with run_keys.sh in its own work directory (work_km_<name>). A control (main.vhd as it is) must
# PASS first; every mutant must end in "RESULT: ... FAIL". Seconds per mutant.
#
#   ./mutate_keys.sh [name filter (grep -E)]
#
# Verdicts in work_keys/mut_keys_<filter or all>.txt.
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$SIM/.." && pwd)
. "$SIM/main_mutants.sh"
FILTER=${1:-.}
mkdir -p "$SIM/work_keys"
OUT=$SIM/work_keys/mut_keys_$(echo "${1:-all}" | tr -c 'A-Za-z0-9_\n' '_').txt
: > "$OUT"

W=$SIM/work_km_control
mkdir -p "$W"
rm -f "$W/xsim_keys.log"                    # no result of an earlier run
WORK=$W "$SIM/run_keys.sh" > "$W/run_control.out" 2>&1 || true
res=$(grep -h "^RESULT" "$W/xsim_keys.log" 2>/dev/null | tail -1)
if echo "$res" | grep -q "PASS$"; then v="control ok"; else v="CONTROL FAILED"; fi
echo "$v: control: main.vhd as it is: ${res:-no result}" | tee -a "$OUT"

caught=0; total=0
for m in "${MAIN_MUTANTS[@]}"; do
    IFS='|' read -r -d '' name benches subst what <<< "$m" || true
    what=${what%$'\n'}
    case " $benches " in *" keys "*) ;; *) continue;; esac
    echo "$name" | grep -qE "$FILTER" || continue
    total=$((total + 1))
    W=$SIM/work_km_$name
    mkdir -p "$W"
    make_main_mutant "$subst" "$CORE/vhdl/main.vhd" "$W/main.vhd" || { echo "$name: no mutant"; exit 1; }
    START=$(date +%s)
    rm -f "$W/xsim_keys.log"
    MAIN_VHD=$W/main.vhd WORK=$W "$SIM/run_keys.sh" > "$W/run_$name.out" 2>&1 || true
    res=$(grep -h "^RESULT" "$W/xsim_keys.log" 2>/dev/null | tail -1)
    first=$(grep -h -m3 "ERROR" "$W/xsim_keys.log" 2>/dev/null | sed 's/^/    /')
    [ -n "$first" ] || first=$(grep -h -m3 "ERROR" "$W/run_$name.out" 2>/dev/null | sed 's/^/    /')
    if echo "$res" | grep -q "FAIL$"; then v=caught; caught=$((caught + 1)); else v="NOT CAUGHT"; fi
    { echo "$v: $name: $what ($(( $(date +%s) - START )) s): ${res:-no result}"
      [ -n "$first" ] && echo "$first"; } | tee -a "$OUT"
done
echo "$caught of $total mutants caught" | tee -a "$OUT"
