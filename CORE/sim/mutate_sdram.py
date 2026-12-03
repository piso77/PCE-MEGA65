#!/usr/bin/env python3
# mutate_sdram.py: mutation check of tb_sdram.sv. Each mutant is a copy of the controller
# (TurboGrafx16_MiSTer rtl/sdram.v, MEGA65 version) with one fault (one or more text
# replacements); the test bench must fail every one. A mutant can bring its own board delays
# (plusargs); the controller without a fault runs first with every set of them and must pass.
#   mutate_sdram.py [run_us] [name filter]
# Runs with nice and ulimit -v 8000000, one simulation at a time, in CORE/sim/work/sdram_mut.
import os, subprocess, sys
SIM = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(SIM, '..', 'TurboGrafx16_MiSTer', 'rtl', 'sdram.v')
WORK = os.path.join(SIM, 'work', 'sdram_mut')
VIV = '. /opt/amd/2025.2/Vivado/settings64.sh'
# a fast board (the hold corner of the timing analysis): the clock and the read data come back
# early, the read data ends 2.5 ns (tOH) + 1.65 ns after the chip clock edge
FAST = ['t_clk_out=1.3', 't_in=0.35']
DOUT = "else dout <= rq_a[0] ? data_reg[15:8] : data_reg[7:0];"
MUTANTS = [
    ('precharge one clk early (tRAS)',
     [("localparam STATE_PRE   = 4'd5;", "localparam STATE_PRE   = 4'd4;")]),
    ('no precharge (bank left open)',
     [("command <= CMD_PRECHARGE;             // the bank of the slot", "command <= CMD_NOP;             // the bank of the slot")]),
    ('auto precharge as on MiSTer (A10 = 1, no PRECHARGE)',
     [("2'b00, rq_a[22], rq_a[8:1]}", "2'b10, rq_a[22], rq_a[8:1]}"),
      ("command <= CMD_PRECHARGE;             // the bank of the slot", "command <= CMD_NOP;             // the bank of the slot")]),
    ('READ / WRITE one clk after ACTIVE (tRCD)',
     [("localparam STATE_CONT  = 4'd3;", "localparam STATE_CONT  = 4'd2;")]),
    ('read data taken one clk early',
     [("reg [15:0] data_reg;", "reg [15:0] data_reg;\nreg [15:0] data_old;"),
      ("data_reg <= dq_in;", "data_reg <= dq_in;\n\tdata_old <= data_reg;"),
      (DOUT, DOUT.replace('data_reg', 'data_old'))]),
    ('read data taken one clk late',
     [(DOUT, DOUT.replace('data_reg', 'dq_in'))]),
    ('read data pad register on the falling edge of clk_dq',
     [("always @(posedge clk_dq) dq_pad <= SDRAM_DQ;", "always @(negedge clk_dq) dq_pad <= SDRAM_DQ;")]),
    ('read data without the pad register (on clk, 2.91 ns later), fast board',
     [("assign dq_in = dq_pad;", "assign dq_in = SDRAM_DQ;")], FAST),
    ('write byte masks swapped',
     [("dqm     <= {~rq_a[0]&rq_wr&rq_b, rq_a[0]&rq_wr&rq_b};", "dqm     <= {rq_a[0]&rq_wr&rq_b, ~rq_a[0]&rq_wr&rq_b};")]),
    ('no write byte masks (DQM low)',
     [("dqm     <= {~rq_a[0]&rq_wr&rq_b, rq_a[0]&rq_wr&rq_b};", "dqm     <= 2'b00;")]),
    ('write data not driven',
     [("dq_oe   <= 16'hFFFF;", "dq_oe   <= 16'h0000;")]),
    ('no refresh',
     [("if (rfsh_cnt >= RFSH_DUE) begin", "if (1'b0) begin")]),
    ('refresh due after 700 clk (8.1 us)',
     [("localparam  [9:0] RFSH_DUE     = 10'd500;", "localparam  [9:0] RFSH_DUE     = 10'd700;")]),
    ('slot end one clk early: refresh after the precharge (tRP), data early',
     [("localparam STATE_READY = 4'd7;", "localparam STATE_READY = 4'd6;")]),
    ('own slot without the hold',
     [("else if (hold == 3'd4) begin", "else if (hold == 3'd1) begin")]),
    ('hold of 2 clk',
     [("else if (hold == 3'd4) begin", "else if (hold == 3'd2) begin")]),
    ('the CPU is not held (rd_rdy high in the hold)',
     [("\t\t\thold   <= 3'd1;\n\t\t\trd_rdy <= 1'b0;", "\t\t\thold   <= 3'd1;")]),
    ('q wraps around (as on MiSTer)',
     [("if (q != STATE_FREE) q <= q + 1'd1;", "q <= q + 1'd1;")]),
    ('clkref after an own slot only at q = 15',
     [("wire slot_open = q[3];", "wire slot_open = q == STATE_FREE || cpu_slot;")]),
    ('power-up without the 100 us wait (3 us, as on MiSTer)',
     [("localparam [13:0] INIT_PRE  = 14'd12096;", "localparam [13:0] INIT_PRE  = 14'd256;")]),
]
run_us = sys.argv[1] if len(sys.argv) > 1 else '3000'
src = open(SRC).read()
os.makedirs(WORK, exist_ok=True)
only = sys.argv[2] if len(sys.argv) > 2 else ''
MUTANTS = [m if len(m) == 3 else m + ([],) for m in MUTANTS if only in m[0]]

def run(code, args):
    open(os.path.join(WORK, 'sdram.v'), 'w').write(code)
    plus = ' '.join(f"--testplusarg {a}" for a in [f"run_us={run_us}"] + args)
    cmd = (f"{VIV} && cd {WORK} && rm -f xsim.log && ulimit -v 8000000 && "
           f"nice xvlog -sv --relax sdram.v {SIM}/sdr_sdram_model.sv {SIM}/tb_sdram.sv > xvlog.log 2>&1 && "
           f"nice xelab --relax -debug off -timescale 1ns/1ps tb_sdram -s mut > xelab.log 2>&1 && "
           f"nice xsim mut -R --sv_seed 1 {plus} > xsim.log 2>&1")
    subprocess.run(['bash', '-c', cmd])
    p = os.path.join(WORK, 'xsim.log')
    log = open(p).read() if os.path.exists(p) else ''
    verdict = 'PASS' if 'tb_sdram: PASS' in log else ('FAIL' if 'tb_sdram: FAIL' in log else 'NO RESULT')
    summary = [l for l in log.splitlines() if 'errors, ' in l and 'chip model' in l]
    first = [l for l in log.splitlines() if 'ERROR' in l][:1]
    return verdict, (summary[0] if summary else verdict), (first[0][:170] if first else '')

controls_ok = True
for args in sorted({tuple(m[2]) for m in MUTANTS} | {()}):
    verdict, summary, first = run(src, list(args))
    print(f"{'control' if verdict == 'PASS' else 'CONTROL FAILED'}: no fault, board {' '.join(args) or 'default'}: {summary}", flush=True)
    if first: print('    ' + first)
    controls_ok &= verdict == 'PASS'
caught = 0
for name, reps, args in MUTANTS:
    code = src
    for a, b in reps:
        assert code.count(a) == 1, (name, a, code.count(a))
        code = code.replace(a, b)
    verdict, summary, first = run(code, args)
    print(f"{'caught' if verdict == 'FAIL' else verdict if verdict != 'PASS' else 'MISSED'}: {name}: {summary}", flush=True)
    if first: print('    ' + first)
    caught += verdict == 'FAIL'
print(f"{caught} of {len(MUTANTS)} mutants caught" + ("" if controls_ok else ", but a control failed"))
