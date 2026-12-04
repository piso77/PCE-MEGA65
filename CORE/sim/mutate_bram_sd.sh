#!/bin/bash
# mutate_bram_sd.sh: mutants of vhdl/pce_bram_sd.vhd for the bench tb_bram_sd.sv (P2B). Every
# mutant must end in "RESULT: ... FAIL"; the control (no fault) must PASS.
#
#   ./mutate_bram_sd.sh [name filter (grep -E)]      verdicts in work_bram_sd_mut/mut.txt
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
SRC=$SIM/../vhdl/pce_bram_sd.vhd
W=$SIM/work_bram_sd_mut
FILTER=${1:-.}
mkdir -p "$W"
OUT=$W/mut.txt
: > "$OUT"

# name @@ old text @@ new text (old: exactly once in pce_bram_sd.vhd; "-": no change) @@ what is wrong
MUTANTS=(
"control@@-@@-@@no fault (must PASS)"
"quiet_not_restarted@@            quiet   <= (others => '1');@@            null;@@a write of the CPU does not start the quiet time again"
"pending_kept@@                  pending <= '0';      -- a write of the CPU from now on makes the next save@@                  null;@@pending stays set after a save: saves without end"
"no_hold@@               hold    <= '1';@@               hold    <= '0';@@the PC Engine is not held in reset while a file loads"
"rd_kept@@                  sd_rd <= '0';@@                  null;@@sd_rd is not taken back at the acknowledge: the file loads again and again"
"no_port_b_write@@   buff_we  <= buff_wr and vd_ack(0) when state = S_LOAD else '0';@@   buff_we  <= '0';@@the Shell cannot write into the backup RAM: nothing loads"
"any_size@@            if unsigned(img_size) = C_SIZE then@@            if unsigned(img_size) /= 0 then@@a file of any size is loaded and saved"
"saves_unmounted@@               if mounted = '1' and pending = '1' and quiet = 0@@               if pending = '1' and quiet = 0@@saves without a mounted file"
"led_never_yellow@@                 '1' when state = S_SAVE or (mounted = '1' and pending = '1') or cache_dirty(0) = '1' else@@                 '0' when state = S_SAVE or (mounted = '1' and pending = '1') or cache_dirty(0) = '1' else@@the drive LED is never yellow"
"led_yellow_loading@@   led_yellow <= '0' when state = S_LOAD else@@   led_yellow <= '1' when state = S_LOAD else@@the drive LED is yellow while a file loads"
"reset_ignored@@         if rst_qnice_i = '1' then@@         if false then@@the QNICE reset leaves a waiting save"
"writes_not_seen@@         if wr_tgl /= wr_tgl_d then@@         if false then@@the writes of the CPU do not reach the QNICE clock domain"
"mount_keeps_pending@@            sd_wr   <= '0';
            pending <= '0';@@            sd_wr   <= '0';@@a new file keeps the waiting write of the old one"
"mount_keeps_wr@@            sd_wr   <= '0';
            pending <= '0';@@            pending <= '0';@@a new file does not withdraw a waiting sd_wr"
"hold_released_early@@                  sd_rd <= '0';@@                  sd_rd <= '0';
                  hold  <= '0';@@the PC Engine is released at the start of the copy"
"not_formatted@@      r(0) := x\"48\";  r(1) := x\"55\";  r(2) := x\"42\";  r(3) := x\"4D\";   -- \"HUBM\"@@      null;@@the backup RAM starts without the HUBM header (pce_bram_sd_ram)"
"cpu_writes_lost@@         wren_a    => bram_wr_i,@@         wren_a    => '0',@@the writes of the CPU do not reach the RAM (pce_bram_sd_ram port A)"
"port_b_no_enable@@         clen_b    => '1',@@         clen_b    => '0',@@port B of the RAM is never enabled: the Shell can neither load nor save"
)

caught=0; total=0
for m in "${MUTANTS[@]}"; do
    name=${m%%@@*}; rest=${m#*@@}; old=${rest%%@@*}; rest=${rest#*@@}; new=${rest%%@@*}; what=${rest#*@@}
    echo "$name" | grep -qE "$FILTER" || continue
    WM=$W/$name
    mkdir -p "$WM"
    if [ "$old" = "-" ]; then
        cp "$SRC" "$WM/pce_bram_sd.vhd"
    else
        OLD="$old" NEW="$new" python3 -I -c '
import os, sys
s = open(sys.argv[1]).read()
o, n = os.environ["OLD"], os.environ["NEW"]
if s.count(o) != 1: sys.exit(f"pattern found {s.count(o)} times")
open(sys.argv[2], "w").write(s.replace(o, n))' "$SRC" "$WM/pce_bram_sd.vhd" || { echo "$name: no mutant"; exit 1; }
    fi
    WORK=$WM BRAM_SD=$WM/pce_bram_sd.vhd "$SIM/run_bram_sd.sh" > "$WM/run.out" 2>&1 || true
    res=$(grep -h "^RESULT" "$WM/xsim_bram_sd.log" | tail -1)
    first=$(grep -h -m2 "ERROR" "$WM/xsim_bram_sd.log" | sed 's/^/    /')
    if [ "$name" = control ]; then
        if echo "$res" | grep -q "PASS$"; then v="control ok"; else v="CONTROL FAILED"; fi
    else
        total=$((total + 1))
        if echo "$res" | grep -q "FAIL$"; then v=caught; caught=$((caught + 1)); else v="NOT CAUGHT"; fi
    fi
    { echo "$v: $name: $what: ${res:-no result}"; [ -n "$first" ] && echo "$first"; } | tee -a "$OUT"
done
echo "$caught of $total mutants caught" | tee -a "$OUT"
