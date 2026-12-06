#!/bin/bash
# mutate_cd_link.sh: mutants of vhdl/pce_cd_link.vhd for the bench tb_cd_link.sv (CD1 S2). Every
# mutant must end in "... FAIL"; the control (no fault) must PASS.
#
#   ./mutate_cd_link.sh [name filter (grep -E)]      verdicts in work_cd_link_mut/mut.txt
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
SRC=$SIM/../vhdl/pce_cd_link.vhd
W=$SIM/work_cd_link_mut
FILTER=${1:-.}
mkdir -p "$W"
OUT=$W/mut.txt
: > "$OUT"

# name @@ old text @@ new text (old: exactly once in pce_cd_link.vhd; "-": no change) @@ what is wrong
MUTANTS=(
"control@@-@@-@@no fault (must PASS)"
"ack_clears_all@@            ev_clr := qnice_data_i(3 downto 0);@@            ev_clr := \"1111\";@@ACK clears every event, not only the bits written"
"ack_wins@@         events <= (events and not ev_clr) or ev_set;@@         events <= (events or ev_set) and not ev_clr;@@an event at the clock of its ACK is lost (ACK wins)"
"level_not_edge@@            if src(i) = '1' and s_src_d(i) = '0' then@@            if src(i) = '1' then@@a source high for many clocks (CD_RESET) toggles its event at every clock"
"comm_live@@         if src(0) = '1' and s_src_d(0) = '0' then
            s_comm@@         if true then
            s_comm@@the command bytes follow CD_COMM instead of being latched at the command"
"comm_early@@         if ev_set(0) = '1' then
            comm_q <= s_comm;@@         if ev_set(1) = '1' then
            comm_q <= s_comm;@@the command bytes are taken at the wrong event"
"fast_seek_lost@@            s_comm <= fast_seek_i & \"0000000\"@@            s_comm <= '0' & \"0000000\"@@byte 13 bit 7 is never the fast seek option"
"ms_no_pause@@         if q_pause_s2 = '0' then@@         if true then@@the milliseconds go on while the core is paused"
"ms_rate@@            if ms_sub = C_MS_CLOCKS - 1 then@@            if ms_sub = C_MS_CLOCKS - 2 then@@a millisecond is one QNICE clock short"
"busy_never@@   busy <= req_t xor q_ack_s2;@@   busy <= '0';@@BUSY is never set"
"busy_ignored@@                  if busy = '0' then@@                  if true then@@STATUS, DREQ and DATA are taken while BUSY is set"
"kind_status@@                     req_kind <= q_a(1 downto 0);@@                     req_kind <= \"00\";@@every request is a status"
"stat_no_pulse@@                     s_stat_get <= '1';@@                     s_stat_get <= '0';@@a status never reaches the CD unit"
"dm_ignored@@                     s_dm   <= s_val(15);@@                     s_dm   <= '1';@@DATA bit 15 (DM) is ignored"
"no_clamp@@                        if n > 2048 then@@                        if false then@@a length above 2048 is not clamped"
"zero_streams@@                     if n = 0 then@@                     if false then@@a length of 0 streams 2048 bytes"
"one_more@@                        n      := n - 1;@@                        null;@@one byte more than asked"
"pulse_long@@               s_data_wr <= '0';
               if s_addr = s_last then@@               if s_addr = s_last then@@CD_DATA_WR stays high between bytes (no edge for the SCSI)"
"no_wait_read@@            when S_RD =>                   -- s_buf_q takes the byte of s_addr
               s_state <= S_WR;@@            when S_RD =>                   -- s_buf_q takes the byte of s_addr
               s_state <= S_LOW;@@a byte of the stream is skipped"
"rst_first_version@@            s_seen    <= s_req_s2;
            s_ack_t   <= s_req_s2;@@            s_ack_t   <= s_seen;@@the first version: a request that comes at the clock of a core reset leaves BUSY set for ever"
"rst_no_ack@@            s_ack_t   <= s_req_s2;@@            null;@@a core reset during a stream leaves BUSY set for ever"
"qrst_ignored@@         if rst_qnice_i = '1' then@@         if false then@@the QNICE reset clears neither the events nor CTRL"
"buf_any_window@@   q_buf <= '1' when q_win = x\"0000\" and q_a(11) = '1' else '0';@@   q_buf <= q_a(11);@@the buffer in every window (over the tables at 800-FFF of window 1)"
"regs_window0_only@@   q_reg <= '1' when q_a(11 downto 5) = \"0000000\" and q_csr = '0' else '0';       -- every window but the CSR@@   q_reg <= '1' when q_win = x\"0000\" and q_a(11 downto 5) = \"0000000\" else '0';@@the registers only in window 0"
"tab_not_written@@         if q_wr = '1' and q_tab = '1' then@@         if false then@@the tables are never written"
"tab_any_window@@   q_tab <= '1' when q_win = x\"0001\" and q_reg = '0' else '0';@@   q_tab <= '1' when q_win /= x\"0000\" and q_reg = '0' else '0';@@the tables in windows 2 and up too"
"tab_in_window0@@   q_tab <= '1' when q_win = x\"0001\" and q_reg = '0' else '0';@@   q_tab <= '1' when q_reg = '0' and q_a(11) = '0' else '0';@@the tables at 020-7FF of every window (window 0 too)"
"mode_never@@   cd_mode_o     <= s_ctrl_s2;@@   cd_mode_o     <= '0';@@CTRL bit 0 never reaches the core"
"csr_regs_visible@@   q_reg <= '1' when q_a(11 downto 5) = \"0000000\" and q_csr = '0' else '0';@@   q_reg <= '1' when q_a(11 downto 5) = \"0000000\" else '0';@@S3: the registers also answer in the CSR window 0xFFFF"
"csr_not_written@@            csr_status <= qnice_data_i(3 downto 0);@@            null;@@S3: a write to the CSR STATUS is lost"
"csr_no_reset@@            csr_status <= (others => '0');
         end if;@@         end if;@@S3: the QNICE reset leaves the CSR STATUS"
"csr_any_offset@@         if q_a = x\"000\" then
            qnice_data_o <= x\"000\" & csr_status;@@         if true then
            qnice_data_o <= x\"000\" & csr_status;@@S3: every offset of window 0xFFFF reads the CSR STATUS"
"csr_in_window0@@   q_csr <= '1' when q_win = x\"FFFF\" else '0';@@   q_csr <= '1' when q_win = x\"FFFF\" or q_win = x\"0000\" else '0';@@S3: the CSR also in window 0 (the drive would read it instead of the events)"
)

caught=0; total=0
for m in "${MUTANTS[@]}"; do
    name=${m%%@@*}; rest=${m#*@@}; old=${rest%%@@*}; rest=${rest#*@@}; new=${rest%%@@*}; what=${rest#*@@}
    echo "$name" | grep -qE "$FILTER" || continue
    WM=$W/$name
    mkdir -p "$WM"
    if [ "$old" = "-" ]; then
        cp "$SRC" "$WM/pce_cd_link.vhd"
    else
        OLD="$old" NEW="$new" python3 -I -c '
import os, sys
s = open(sys.argv[1]).read()
o, n = os.environ["OLD"], os.environ["NEW"]
if s.count(o) != 1: sys.exit(f"pattern found {s.count(o)} times")
open(sys.argv[2], "w").write(s.replace(o, n))' "$SRC" "$WM/pce_cd_link.vhd" || { echo "$name: no mutant"; exit 1; }
    fi
    rm -f "$WM/xsim.log"                    # no result of an earlier run
    WORK=$WM CDL=$WM/pce_cd_link.vhd "$SIM/run_cd_link.sh" > "$WM/run.out" 2>&1 || true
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
