#!/bin/bash
# mutate_full.sh: mutants of main.vhd for the FULLPATH bench (tb_core.sv with main.vhd,
# pce_load.vhd, vdrives.vhd and pce_bram_sd.vhd; P2B). Each runs the whole bench with the test
# HuCard (A, the keys K1-K4, B, the 6-button and Turbo Tap phases, R with K5 and K6, U, eject) and
# must end in "RESULT: ... FAIL". What the core-alone mutants (mutate_core.sh) cannot see: the keys
# and joystick port 2 of main.vhd, and the reset hold of pce_bram_sd.vhd as main.vhd wires it.
# The mutants are those of main_mutants.sh that the full path must catch ("full").
#
#   ./mutate_full.sh [name filter (grep -E)]
#
# Every mutant gets its own work directory (work_fm_<name>) and runs with MAIN_VHD=<the mutant>
# (run_core.sh). Needs the test HuCards in work/testcard. Verdicts in work/mut_full_<filter>.txt.
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$SIM/.." && pwd)
TC=$SIM/work/testcard
. "$SIM/main_mutants.sh"
FILTER=${1:-.}
OUT=$SIM/work/mut_full_$(echo "${1:-all}" | tr -c 'A-Za-z0-9_\n' '_').txt
: > "$OUT"

caught=0; total=0
for m in "${MAIN_MUTANTS[@]}"; do
    IFS='|' read -r -d '' name benches subst what <<< "$m" || true
    what=${what%$'\n'}
    case " $benches " in *" full "*) ;; *) continue;; esac
    echo "$name" | grep -qE "$FILTER" || continue
    total=$((total + 1))
    W=$SIM/work_fm_$name
    mkdir -p "$W"
    make_main_mutant "$subst" "$CORE/vhdl/main.vhd" "$W/main.vhd" || { echo "$name: no mutant"; exit 1; }
    START=$(date +%s)
    rm -f "$W/xsim_mut_$name.log"                    # no result of an earlier run
    FULLPATH=1 WORK=$W NOCARDS=1 MAIN_VHD=$W/main.vhd XSIM_LOG=mut_$name "$SIM/run_core.sh" all \
        +cart=$TC/testcard.pce +frames=mut_$name > "$W/run_$name.out" 2>&1 || true
    res=$(grep -h "^RESULT" "$W/xsim_mut_$name.log" 2>/dev/null | tail -1)
    first=$(grep -h -m3 "ERROR" "$W/xsim_mut_$name.log" 2>/dev/null | sed 's/^/    /')
    if echo "$res" | grep -q "FAIL$"; then v=caught; caught=$((caught + 1)); else v="NOT CAUGHT"; fi
    { echo "$v: $name: $what ($(( $(date +%s) - START )) s): ${res:-no result}"
      [ -n "$first" ] && echo "$first"; } | tee -a "$OUT"
done
echo "$caught of $total mutants caught" | tee -a "$OUT"
