#!/bin/bash
# mutate_core.sh: mutants of the whole core bench (tb_core.sv, P2). Every mutant runs the normal
# checks (no +bad) and must end in "RESULT: ... FAIL"; it is caught only then.
#
#   ./mutate_core.sh [name filter (grep -E)]
#
# A control (no fault, name control_*) must PASS with the same options.
# HuCard and board mutants share one snapshot (work_m_plain); a mutant of the HDL gets its own
# (work_m_<name>, compiled with SUBST, see run_core.sh). Needs the test HuCards in
# work/testcard (./run_core.sh compile). Verdicts in work/mut_<filter or all>.txt.
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$SIM/.." && pwd)
UP=$CORE/TurboGrafx16_MiSTer/rtl
TC=$SIM/work/testcard
FILTER=${1:-.}
OUT=$SIM/work/mut_$(echo "${1:-all}" | tr -c 'A-Za-z0-9_\n' '_').txt
: > "$OUT"

# name | substitution (file name @@ old text @@ new text) or "-" | plusargs | what is wrong
MUTANTS=(
"control_512k|-|+cart=$TC/testcard.pce|no fault (must PASS with the same options)"
"control_hdr|-|+cart=$TC/testcard_hdr.pce|no fault, the card with a header (must PASS)"
"rom_byte_512k|-|+cart=$TC/testcard_bad.pce|one byte of bank 37 of the 512 KB card changed"
"rom_byte_sf2|-|+cart=$TC/sf2card_bad.pce|one byte of bank 291 (SF2 page 3) of the 2.5 MB card changed"
"dq_stuck|-|+cart=$TC/testcard.pce +sd_dq_stuck=5|the read data: DQ5 stuck at 0 on the board"
"read_late|-|+cart=$TC/testcard.pce +sd_t_in=4.5|the read data 4.5 ns late at the FPGA (board timing)"
"sf2_bank_not_written|pce_top.vhd@@rombank <= CPU_A(1 downto 0);@@rombank <= rombank;|+cart=$TC/sf2card.pce|the SF2 bank register is never written"
"sf2_bank_bits_swapped|pce_top.vhd@@rombank <= CPU_A(1 downto 0);@@rombank <= CPU_A(0) & CPU_A(1);|+cart=$TC/sf2card.pce|the SF2 bank register takes A1 and A0 swapped"
"header_not_skipped|pce_core.sv@@rom_rdaddr + (romwr_a[9] ? 22'h200 : 22'h0)@@rom_rdaddr|+cart=$TC/testcard_hdr.pce|the 512-byte header is not skipped"
"rom_data_registered|pce_core.sv@@assign rom_data = ~card_loaded ? 8'hFF : rom_dout;@@reg [7:0] rom_q_m = 8'hFF; always @(posedge clk_sys) rom_q_m <= rom_dout; assign rom_data = ~card_loaded ? 8'hFF : rom_q_m;|+cart=$TC/testcard.pce|a clk_sys register between the controller and the CPU (the integration bug found in P2)"
"no_back_pressure|pce_core.sv@@			ioctl_wait_r <= 1'b1;@@			ioctl_wait_r <= 1'b0;|+cart=$TC/testcard.pce|ioctl_wait never holds the loader"
)

src_of() {   # the path of a source file of the core by its name
    "$SIM/core_files.sh" | awk -v n="/$1" '{ if (substr($2, length($2) - length(n) + 1) == n) print $2 }'
}

source /opt/amd/2025.2/Vivado/settings64.sh > /dev/null
caught=0; total=0
for m in "${MUTANTS[@]}"; do
    IFS='|' read -r name subst args what <<< "$m"
    echo "$name" | grep -qE "$FILTER" || continue
    total=$((total + 1))
    if [ "$subst" = "-" ]; then
        W=$SIM/work_m_plain
        if [ ! -f "$W/xsim.dir/tb_core/xsimk" ]; then
            WORK=$W NOCARDS=1 "$SIM/run_core.sh" compile > /dev/null 2>&1 || { echo "$name: compile failed"; exit 1; }
        fi
    else
        W=$SIM/work_m_$name
        mkdir -p "$W"
        file=${subst%%@@*}; rest=${subst#*@@}; old=${rest%%@@*}; new=${rest#*@@}
        orig=$(src_of "$file")
        [ -n "$orig" ] || { echo "$name: $file not found"; exit 1; }
        OLD="$old" NEW="$new" python3 -I -c '
import os, sys
s = open(sys.argv[1]).read()
o, n = os.environ["OLD"], os.environ["NEW"]
if s.count(o) != 1: sys.exit(f"pattern found {s.count(o)} times")
open(sys.argv[2], "w").write(s.replace(o, n))' "$orig" "$W/$file" || { echo "$name: no mutant"; exit 1; }
        WORK=$W NOCARDS=1 SUBST="$file=$W/$file" "$SIM/run_core.sh" compile > "$W/compile_mut.log" 2>&1 \
            || { echo "$name: compile failed, see $W/compile_mut.log"; exit 1; }
    fi
    START=$(date +%s)
    # check A only, the verdict within 30 frames (healthy runs show it after about 15)
    WORK=$W XSIM_LOG=mut_$name "$SIM/run_core.sh" run $args +only_a +verdict_frames=${VF:-30} +frames=mut_$name \
        > "$W/run_$name.out" 2>&1 || true
    res=$(grep -h "^RESULT" "$W/xsim_mut_$name.log" | tail -1)
    first=$(grep -h -m3 "ERROR" "$W/xsim_mut_$name.log" | sed 's/^/    /')
    rec=$(grep -h "^record in the backup RAM" "$W/xsim_mut_$name.log" | sed 's/^/    /')
    if [ "${name#control}" != "$name" ]; then
        if echo "$res" | grep -q "PASS$"; then v="control ok"; else v="CONTROL FAILED"; fi
        total=$((total - 1))
    elif echo "$res" | grep -q "FAIL$"; then v=caught; caught=$((caught + 1)); else v="NOT CAUGHT"; fi
    { echo "$v: $name: $what ($(( $(date +%s) - START )) s): ${res:-no result}"
      [ -n "$first" ] && echo "$first"
      [ -n "$rec" ] && echo "$rec"; } | tee -a "$OUT"
done
echo "$caught of $total mutants caught" | tee -a "$OUT"
