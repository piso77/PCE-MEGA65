#!/bin/bash
# mutate_core.sh: mutants of the whole core bench (tb_core.sv, P2). Every mutant runs the normal
# checks (no +bad) and must end in "RESULT: ... FAIL"; it is caught only then.
#
#   ./mutate_core.sh [name filter (grep -E)]
#
# A control (no fault, name control_*) must PASS with the same options.
# Mutants with +full in their plusargs run the whole bench (P2B: the 6-button and Turbo Tap
# phases), the others check A only.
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
# (the fields are split at "|": no "|" in the texts, so Verilog's "|" cannot be in a pattern)
MUTANTS=(
"control_512k|-|+cart=$TC/testcard.pce|no fault (must PASS with the same options)"
"control_hdr|-|+cart=$TC/testcard_hdr.pce|no fault, the card with a header (must PASS)"
"control_sf2|-|+cart=$TC/sf2card.pce|P2B: no fault, the 2.5 MB card (must PASS; the control of the SF2 mutants)"
"rom_byte_512k|-|+cart=$TC/testcard_bad.pce|one byte of bank 37 of the 512 KB card changed"
"rom_byte_sf2|-|+cart=$TC/sf2card_bad.pce|one byte of bank 291 (SF2 page 3) of the 2.5 MB card changed"
"dq_stuck|-|+cart=$TC/testcard.pce +sd_dq_stuck=5|the read data: DQ5 stuck at 0 on the board"
"read_late|-|+cart=$TC/testcard.pce +sd_t_in=4.5|the read data 4.5 ns late at the FPGA (board timing)"
"sf2_bank_not_written|pce_top.vhd@@rombank <= CPU_A(1 downto 0);@@rombank <= rombank;|+cart=$TC/sf2card.pce|the SF2 bank register is never written"
"sf2_bank_bits_swapped|pce_top.vhd@@rombank <= CPU_A(1 downto 0);@@rombank <= CPU_A(0) & CPU_A(1);|+cart=$TC/sf2card.pce|the SF2 bank register takes A1 and A0 swapped"
"header_not_skipped|pce_core.sv@@rom_rdaddr + (romwr_a[9] ? 22'h200 : 22'h0)@@rom_rdaddr|+cart=$TC/testcard_hdr.pce|the 512-byte header is not skipped"
"rom_data_registered|pce_core.sv@@assign rom_data = ~card_loaded ? 8'hFF : rom_dout;@@reg [7:0] rom_q_m = 8'hFF; always @(posedge clk_sys) rom_q_m <= rom_dout; assign rom_data = ~card_loaded ? 8'hFF : rom_q_m;|+cart=$TC/testcard.pce|a clk_sys register between the controller and the CPU (the integration bug found in P2)"
"no_back_pressure|pce_core.sv@@			ioctl_wait_r <= 1'b1;@@			ioctl_wait_r <= 1'b0;|+cart=$TC/testcard.pce|ioctl_wait never holds the loader"
"bram_no_write|pce_core.sv@@	.BRM_WE(bram_wr),@@	.BRM_WE(),|+cart=$TC/testcard.pce|P2B: the writes of the CPU never reach the backup RAM"
"bram_q_zero|pce_core.sv@@	.BRM_DO(bram_q),@@	.BRM_DO(8'h00),|+cart=$TC/testcard.pce|P2B: the CPU reads 00 from the backup RAM"
"control_full|-|+cart=$TC/testcard.pce +full|P2B: no fault, the whole bench (must PASS)"
"six_no_toggle|pce_core.sv@@			high_buttons <= ~high_buttons;@@			high_buttons <= high_buttons;|+cart=$TC/testcard.pce +full|P2B: a 6-button pad never shows its second half"
"six_iii_iv_swapped|pce_core.sv@@		3'd0:    joy_data = ~{4'hF, joy_0[11:8],@@		3'd0:    joy_data = ~{4'hF, joy_0[11:10], joy_0[8], joy_0[9],|+cart=$TC/testcard.pce +full|P2B: III and IV of pad 1 swapped"
"six_no_id|pce_core.sv@@		3'd0:    joy_data = ~{4'hF, joy_0[11:8],@@		3'd0:    joy_data = ~{4'h0, joy_0[11:8],|+cart=$TC/testcard.pce +full|P2B: the second half of the 6-button pad 1 without its ID (all four directions low)"
"tap_no_step|pce_core.sv@@		joy_port <= joy_port + 3'd1;@@		joy_port <= joy_port;|+cart=$TC/testcard.pce +full|P2B: the Turbo Tap never goes to the next pad"
"tap_always|pce_core.sv@@	end else if (joy_out[0] && ~last_gp[0] && turbotap)@@	end else if (joy_out[0] && ~last_gp[0])|+cart=$TC/testcard.pce +full|P2B: a Turbo Tap also with the option off"
"tap_both_edges|pce_core.sv@@	end else if (joy_out[0] && ~last_gp[0] && turbotap)@@	end else if (joy_out[0] != last_gp[0] && turbotap)|+cart=$TC/testcard.pce +full|P2B: the Turbo Tap steps on both edges of SEL"
"pad2_is_pad1|pce_core.sv@@		3'd1:    joy_data = ~{4'hF, joy_1[11:8], joy_1[1], joy_1[2], joy_1[0], joy_1[3], joy_1[7:6], joy_1[5:4]};@@		3'd1:    joy_data = ~{4'hF, joy_0[11:8], joy_0[1], joy_0[2], joy_0[0], joy_0[3], joy_0[7:6], joy_0[5:4]};|+cart=$TC/testcard.pce +full|P2B: the Turbo Tap shows pad 1 as pad 2"
"control_auto_512k|-|+cart=$TC/testcard.pce +full +auto=1|P3: no fault, Auto with the 512 KB card: never the second half (must PASS)"
"control_auto_sf2|-|+cart=$TC/sf2card.pce +full +auto=1|P3: no fault, Auto with the 2.5 MB card: III-VI seen (must PASS)"
"auto_ignored|pce_core.sv@@(six_auto & sf2_card);@@1'b0;|+cart=$TC/sf2card.pce +full +auto=1|P3: Auto never turns the protocol on (as Off)"
"auto_always|pce_core.sv@@(six_auto & sf2_card);@@six_auto;|+cart=$TC/testcard.pce +full +auto=1|P3: Auto turns the protocol on for every HuCard (as On)"
"auto_size_2m|pce_core.sv@@(romwr_a[23:12] == 12'h280)@@(romwr_a[23:12] >= 12'h080)|+cart=$TC/testcard.pce +full +auto=1|P3: Auto for every HuCard of 512 KB or more instead of 2.5 MB only"
"six_half_kept|pce_core.sv@@~six_button)@@1'b0)|+cart=$TC/testcard.pce +full|review 2026-12-04: the second half of the 6-button pad 1 kept when the option goes off (upstream: until a reset)"
"control_mb128|-|+cart=$TC/testcard.pce +mb128=1|P3: no fault, the MB128 on and empty (must PASS)"
"control_mb128_file|-|+cart=$TC/testcard.pce +mb128=1 +mb128_in=$TC/mb128_rec5.sav +mb128_count=6|P3: no fault, the MB128 loaded with a record of count 5 (must PASS: count 6)"
"mb128_not_read|pce_core.sv@@assign joy_in = (mb128_ena & mb128_active) ? mb128_data : joy_latch;@@assign joy_in = joy_latch;|+cart=$TC/testcard.pce +mb128=1|P3: the pad port never reads the MB128"
"mb128_data_inverted|pce_core.sv@@(mb128_ena & mb128_active) ? mb128_data : joy_latch;@@(mb128_ena & mb128_active) ? {mb128_data[3:1], ~mb128_data[0]} : joy_latch;|+cart=$TC/testcard.pce +mb128=1|P3: the data bit of the MB128 inverted"
"mb128_file_not_loaded|pce_core.sv@@	.bk_we      (mb128_we),@@	.bk_we      (1'b0),|+cart=$TC/testcard.pce +mb128=1 +mb128_in=$TC/mb128_rec5.sav +mb128_count=6|P3: the file never reaches the RAM of the MB128"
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
    # check A only (unless +full), the verdict within 30 frames (healthy runs show it after about 15)
    case " $args " in *" +full "*) only=;; *) only=+only_a;; esac
    rm -f "$W/xsim_mut_$name.log"                    # no result of an earlier run
    WORK=$W XSIM_LOG=mut_$name "$SIM/run_core.sh" run $args $only +verdict_frames=${VF:-30} +frames=mut_$name \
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
