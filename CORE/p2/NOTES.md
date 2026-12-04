# PC Engine P2 (the HuCard ROM in the SDRAM of the R6 board): notes

Plan: port-studies/pcengine/NOTES.md (memory map in SDRAM, section 4 "R6 (SDRAM)", section 7,
P2 row, risk 2) and the SDRAM layer of MSX-MEGA65 P2 (build main-db6e2032, proven on the
board: CORE/p2/NOTES.md there). Done on 2026-12-03 by an agent while Paolo was away; every
decision that is Paolo's took the recommended option and is listed below. R6 only. Nothing
pushed anywhere.

## State

- Core fork CORE/TurboGrafx16_MiSTer, branch `mega65`: 350e87d rtl/sdram.v for the R6 (see
  "SDRAM controller" below). Nothing else in the fork changed.
- M2M/vhdl/top_mega65-r6.vhd: the SDRAM pins go into MEGA65_Core (marker "M2M-UPSTREAM
  sdram-pins", the framework tie-offs kept as comments), as in MSX-MEGA65. The R3/R4/R5 tops
  are not changed (the new MEGA65_Core ports are outputs and an inout: they stay open there;
  P2 builds R6 only).
- CORE/vhdl/clk.vhd: the MMCM of MSX-MEGA65 P2 (945 MHz VCO) with CLKOUT0 /11 = 85.909 MHz
  (clk_ram, BUFG), CLKOUT1 /22 = 42.954545 MHz (clk_sys, as P1), CLKOUT2 /11 at 200.455 degrees
  (the chip clock, USE_FINE_PS TRUE with PSEN tied to 0) and CLKOUT3 /11 at 270 degrees (the
  read data pad registers); an xpm_cdc_async_rst for the SDRAM reset. Identical to the MSX
  clk.vhd but CLKOUT1 (/22 instead of /44) and the phase shift port (no tester here).
- CORE/vhdl/mega65.vhd: the SDRAM ports, the ODDR i_sdram_clk (chip clock to the pin, as MSX),
  the clocks into main. main.vhd passes them to pce_core.
- CORE/CORE.xdc: the SDRAM section of MSX-MEGA65 (generated clocks, the clock on the pin,
  output delays 1.5 + 0.5 / -0.8 + 0.1 ns, input delays 6.0 + 1.0 / 2.5 + 0.2 ns, IOB TRUE,
  multicycle 2 from the pin clock to the read data clock), and one multicycle for the
  controller: main_clk -> rq_* (setup 2, hold 1; see below).
- CORE/rtl/pce_core.sv: the HuCard ROM in the SDRAM through rtl/sdram.v (parameters CLK_DDIO 0,
  DQ_CLK 1) on clk_ram. The download is put together into 16-bit words (as hps_io WIDE) and
  written with the we_req / we_ack toggle; ioctl_wait holds pce_load.vhd from the second byte
  of a word until the word is in the SDRAM. The file goes in as it is (header included) at
  byte address 0; reads add 200h when the size has the odd 512 bytes of a header, as
  upstream. ROM_SZ (the mappers of pce_top, the SF2 mapper at 280h) and the Populous check as
  in P1. The controller's dout goes to ROM_DO directly, as upstream (see "What the whole-core
  bench found"). 128 RAMB36 of P1's ROM are free.
- Shell (m2m-rom.asm): PREP_LOAD_IMAGE takes files up to 2.5 MB, or exactly 2.5 MB + the
  512-byte header (2,621,952 bytes); the message says "a HuCard has up to 2.5 MB". The same
  code as P1, only the constant changed (PCE_MAX_HI 0x0028).
- config.vhd: CORE_VERSION "P2" (welcome and help screens, the settings file
  /pce/pcemega65-P2.cfg), help text "up to 2.5 MB".
- CORE-R6.xpr: rtl/sdram.v added (xilinx/update_xpr.sh; check_units.py: no unit name twice).
- ~/builds/pce/build.sh copies the 2.5 MB test HuCards into sd/pce/test too;
  ~/builds/pce/tools/sdram_check.tcl (from ~/builds/msx/tools) reports the SDRAM pins, clocks
  and paths of a routed build.

### SDRAM controller (rtl/sdram.v of the fork)

IS42S16320F-6 at 85.909 MHz (11.64 ns), CL2, burst 1. One slot per CPU cycle, started by the
CPU's clkref (ce_rom); q is the slot counter (clk_ram edges):

| q | what | timing it meets |
|---|---|---|
| 0 | take the request (rd, address; a download word first, as upstream) | the clk_ram edge 2 clk_ram after the clk_sys edge that launched it (multicycle rq_*) |
| 1 | ACTIVE (row a[21:9], bank a[24:23]) | |
| 3 | READ / WRITE, column {a[22], a[8:1]}, A10 = 0, DQM | tRCD 23.3 >= 18 |
| 5 | PRECHARGE of the bank | tRAS 46.6 >= 42, tDPL 23.3 >= 12 |
| 6 | read data taken from the pad register (3 clk after the READ, as upstream) | |
| 7 | dout and rd_rdy (the CPU looks one clk_ram later), we_ack; AUTO REFRESH when due | tRP 23.3 >= 18; tRC: the next ACTIVE at least 69.8 ns later |

- Refresh: due every 500 clk (5.8 us) at q = 7 of a slot; overdue after 600 clk without a slot
  (CPU paused, stalled by the VDC, in reset): a slot of its own. The longest gap measured is
  7.14 us (613 clk; tb_sdram and every whole-core run), below 7.8125 us (8192 rows in 64 ms).
- Own slots (a download word, an overdue refresh): rd_rdy goes low for 4 clk first; a clkref
  edge in those 4 clk takes the chip as a CPU slot (it belongs to a CPU cycle that started
  before), else the own slot runs and rd_rdy comes back at its q = 7. A CPU access never meets
  the chip busy; the CPU can wait only when it was stopped before (at most one cycle).
- q stops at 15 (MiSTer wraps around: refreshes 2 or 4 clk before an ACTIVE, below tRC, and no
  refresh while the CPU reads the ROM in every cycle). A new CPU slot starts once q >= 8.
- Power-up: 12,096 clk (140.8 us) of NOP with nCS high, PRECHARGE ALL, 8 AUTO REFRESH, LOAD MODE
  (CL2, BL1); requests meanwhile get FFh with rd_rdy high (there is no HuCard yet).
- Pins: every output from an IOB register on clk_ram (command, address, DQM, write data, one
  output enable per DQ pin), DQML / DQMH from the byte masks (MiSTer: A11 / A12, which still
  carry them; this core makes no byte writes, so the masks are 0 and synthesis ties both pins
  low), read data in the ILOGIC pad registers on the 270-degree clock (DQ_CLK = 1), taken into
  data_reg on the clk_ram edge 2.91 ns later: the MSX structure, so the window that the SDRAM
  test of MSX-MEGA65 measured on the board applies.
- Download: 20 clk_ram per word in own slots (8.6 MB/s); the CPU is in reset during a download.

### What the whole-core bench found

The first whole-core runs from the SDRAM showed a black screen, though the download and the
SDRAM image were right (the bench compares the chip model with the file). A CPU trace against
P1 (BRAM) was the same until the CPU switched to 7.16 MHz (CSH), then the CPU used the data of
the read before. The cause was a clk_sys register (rom_q) between the controller's dout and the
CPU: HUC6280.vhd itself takes the data bus into its CPU_DI register on the clk_sys edge where it
checks ROM_RDY (CPU_CLK_CNT = 5), and the CPU core takes CPU_DI one clock later (EN). The
controller's dout is valid half a clk_sys before that check edge (q = 7), as on MiSTer, where
dout goes to ROM_DO directly; with rom_q in between, CPU_DI took the old value. At 1.79 MHz (24
clk_sys per cycle, the reset code) the extra clock did not matter. Fix: rom_data = rom_dout
(as upstream); the bench keeps this case as the mutant `rom_data_registered`. The path dout
(clk_ram) -> CPU_DI (clk_sys) has 11.64 ns (one clk_ram) in Vivado's default analysis, see
"R6 build".

A second finding, in the bench only: the full-path run (pce_load.vhd + main.vhd) hung after the
first byte. pce_core's ioctl_wait was an `output reg` with an initializer; xsim gives the VHDL
port of main.vhd no value from such a reg until it first changes, so pce_load.vhd saw X and
waited forever (the core-alone bench connects the port in Verilog and passed). Fix (583e116):
a register of its own drives the port. Synthesis makes the same netlist either way: the build
was repeated so that the bitstream matches the commit, and the two bitstreams differ only in
the build time of the header (see "R6 build").

## xsim results

All runs with nice and `ulimit -v 8000000`; evidence (logs as .txt, the last screen of a run as
.png) in CORE/p2/evidence.

### The controller alone (tb_sdram.sv, run_sdram.sh, mutate_sdram.py)

tb_sdram.sv: rtl/sdram.v against the chip model sdr_sdram_model.sv (from MSX-MEGA65 P2: written
from the IS42S16320F datasheet, read data X outside tAC..tOH, Z after tHZ, protocol and timing
checks: power-up, tMRD, tRCD, tRAS (auto precharge too), tRP, tRC, tRRD, tDPL, bank states,
refresh at most 9 x 7.8125 us apart, command / data setup and hold) on a model of the board
(chip clock 200.455 degrees + 3.5 ns, commands and write data 3.5 ns, read data back 1.0 ns,
stable 0.3 ns around the capture edge of the 270-degree clock). Traffic: a model of the HuC6280
bus (clkref, 6 or 24 clk_sys per cycle, ROM_RDY looked at on the edge where HUC6280.vhd does,
the data taken on the next one; speed changes, VDC stalls, pauses, reset), download words with
the toggle handshake (images at random places in the first 4 MB), CPU reads at random
addresses of the first 4 MB, CPU byte writes as the CD RAM would make them (an area at 16 MB;
the HuCard core itself makes none); a walking 1 / walking 0 test of the word address bits 1-24,
both bytes read back; a race test of clkref against the start of an own slot at every offset.
Checks: every CPU read against a reference, no clkref edge lost, the refresh gap (at most
7812.5 ns), DQ contention, the capture window.

| Run | Result |
|---|---|
| seeds 1, 2, default board, 8.8 ms simulated each (tb_sdram_run_1.txt, tb_sdram_run_2.txt) | PASS: 13,239 / 12,026 CPU cycles, 9,324 / 8,439 reads checked, 1,040 / 879 byte writes, 20,530 download words (20.00 clk per word back to back), 0 errors, 0 chip model errors; 1,433 / 1,426 refreshes, longest gap 7.14 us; 0 clkref edges lost; the CPU waited for rd_rdy only after its own stops (146 / 152 clk_sys in all, longest 6) |
| seed 3, fast board: clock out 1.3 ns, data back 0.35 ns (tb_sdram_run_3.txt) | PASS, the same counts |
| seed 4, read data 2 ns later (3.0 ns back; tb_sdram_run_4.txt) | PASS |
| chip clock at 300 degrees (tb_sdram_run_5.txt) | FAIL as it must: every read is caught by the capture check of the 270-degree edge (8,744 errors) |
| phase sweep 0 - 352.5 degrees in 7.5-degree steps, 300 us each (tb_sdram_phase_sweep.txt) | PASS from 67.5 to 292.5 degrees: 200.455 is 4.3 - 4.5 ns from the early edge (read hold, fails at 52.5 and 60) and 3.0 - 3.2 ns from the late edge (read setup, fails from 300); commands fail at 0 - 45 and 337.5 - 352.5 (tCMS / tCMH). This bench asks the read data to be stable 0.3 ns on both sides of the capture edge; the MSX tester bench (data only, finer steps) gave 4.76 / 3.40 ns with the same delays |

Mutants of the controller (mutate_sdram.py, evidence mutate_sdram.txt): both controls pass (the
board above, and a fast board: clock out 1.3 ns, data back 0.35 ns); **20 of 20 caught**:
precharge 1 clk early (tRAS), no precharge, auto precharge as on MiSTer, READ / WRITE 1 clk after
ACTIVE (tRCD), read data taken 1 clk early / late, the pad register on the falling edge of
clk_dq, no pad register (fast board), write byte masks swapped, no byte masks, write data not
driven, no refresh, refresh due after 700 clk, slot end 1 clk early (tRP), own slot without the
hold, a hold of 2 clk, rd_rdy high in the hold, q wrapping around as on MiSTer, clkref after an
own slot only at q = 15, the power-up without the 100 us wait.

### The whole core (tb_core.sv, run_core.sh)

pce_core (core alone, the ioctl download like hps_io) or main.vhd with pce_load.vhd and the
QNICE bus driven like the Shell (`FULLPATH=1`), with the chip model on the board model above.
Checks as P1 (every status block, the title, the background, the sprite, the 440 Hz tone, all 8
pad inputs) plus: the SDRAM image against the file after every download (white box), the SF2
row and the result record in backup RAM (core alone), the chip model's protocol and timing
checks, the capture window and the refresh gap of the whole run, no clkref edge lost (core
alone), and how long each CPU cycle that reads the ROM lasted (core alone: every clock above 6
or 24 is a wait for the SDRAM).

| Run | HuCard | Result | Evidence |
|---|---|---|---|
| core | testcard.pce (the P1 card, 512 KB) | 27 checks PASS; 1,540,841 ROM reads of the CPU, none waited | core_testcard.txt, core_testcard_B.png |
| core | sf2card.pce (2.5 MB, SF2 mapper) | 28 checks PASS; SF2 BANKS green, the record: 319 banks checked, 0 bad; 1,541,457 ROM reads, none waited | core_sf2card.txt, core_sf2card_B.png |
| core, SuperGrafx line (`+sgx=1`) | sf2card_hdr.pce (2.5 MB + 512-byte header) | 27 checks PASS; SUPERGRAFX and SF2 BANKS green, record right; 1,541,458 ROM reads, none waited | core_sf2card_hdr_sgx.txt, core_sf2card_hdr_sgx_B.png |
| full path (`FULLPATH=1`): load, eject, reload | sf2card_hdr.pce over the QNICE bus (windows 0 to 280h), Space = eject, then testcard.pce | 49 checks PASS: both SDRAM images right, the SF2 card all green, the device idle and the picture gone after the eject, the 512 KB card all green with no SF2 row | core_full_path.txt, core_full_path_B.png, core_full_path_D.png |
| controls of the mutant runs (check A, `+only_a`) | testcard.pce, testcard_hdr.pce | 23 checks PASS each | mutate_core.txt |

Every run: 0 protocol / timing errors of the chip model, 0 capture or board errors, 0 DQ
contentions, longest refresh gap 7.14 us (average 5.88 - 5.95 us). In every core-alone run no
clkref edge was lost and no ROM read of the CPU waited for the SDRAM (a check: every CPU cycle
that read the ROM lasted 6 or 24 clk_sys; the 2.5 MB run: 1,507,912 cycles at 7.16 MHz and
33,545 at 1.79 MHz). The 2.5 MB run made 1,310,720 word writes, 1,541,457 reads and 130,179
refreshes.
The too-big file never reaches the core: the Shell refuses it (pce_callbacks_test.py below).
Wall time on nasone (with three other agents' simulations): a core run 8 minutes (512 KB) to 12
minutes (2.5 MB), the full path 38 minutes.

### Mutants of the whole core (mutate_core.sh)

Each mutant runs check A (the screen after the load, the record for the 2.5 MB card) and the
SDRAM checks with a verdict within 30 frames, and must FAIL; the controls must PASS with the
same options. Evidence mutate_core.txt.

| Mutant | What is wrong | Result |
|---|---|---|
| dq_stuck | the board: DQ5 stuck at 0 on the way to the FPGA (testcard.pce) | caught: the image in the chip is right, the reads are not: no picture (19 of 23 checks fail) |
| header_not_skipped | pce_core.sv: reads do not skip the 512-byte header (testcard_hdr.pce) | caught: no picture (19 errors) |
| no_back_pressure | pce_core.sv: ioctl_wait never high (testcard.pce) | caught: the SDRAM image differs (all 524,288 bytes), no picture (20 errors) |
| read_late | the board: read data 4.5 ns late at the FPGA (testcard.pce) | caught: the capture check (data not stable 0.3 ns before the 270-degree edge), no picture (20 errors) |
| rom_byte_512k | the file: one byte of bank 37 of the 512 KB card (testcard_bad.pce) | caught: ROM BANKS red, verdict red (2 errors) |
| rom_byte_sf2 | the file: one byte of bank 291, SF2 page 3 (sf2card_bad.pce) | caught: SF2 BANKS red, verdict red, the record "1 bad, first bad 291" (3 errors) |
| rom_data_registered | pce_core.sv: a clk_sys register between dout and the CPU (the bug above) | caught: no picture (19 errors) |
| sf2_bank_bits_swapped | pce_top.vhd: the SF2 bank register takes A1 and A0 swapped (sf2card.pce) | caught: SF2 BANKS red, the record "128 bad, first bad 128" (3 errors) |
| sf2_bank_not_written | pce_top.vhd: the SF2 bank register never written (sf2card.pce) | caught: SF2 BANKS red, the record "192 bad, first bad 128" (3 errors) |

**9 of 9 caught**; the controls (testcard.pce, testcard_hdr.pce) PASS with the same options.

### Shell (QNICE emulator)

- `m2m-rom/tests/pce_callbacks_test.py`: 75 checks PASS, 18 of 18 mutants of m2m-rom.asm caught
  (among them the P1 limit, the limit one less, 2.5 MB not accepted exactly, the header case
  missing, any low word accepted). PREP_LOAD_IMAGE takes 21-27 QNICE instructions (P1 22-26:
  the same code, only the constant changed; the cases moved with the limit). Evidence
  pce_callbacks_test.txt.
- `m2m-rom/tests/pce_menu_check.py`: 63 checks PASS (the help text with "2.5 MB" fits).
  Evidence pce_menu_check.txt.

### Load rate

- Core side (core alone, the ioctl download like hps_io, back to back): **139.7 ns per byte**
  (6 clk_sys; ioctl_wait holds the loader 4 clk_sys per byte for the SDRAM word), so 7.16 MB/s:
  512 KB in 73.4 ms, 2.5 MB in 366 ms of simulated time. The controller alone takes a word at
  most every 20 clk_ram (233 ns: 4 clk of hold, the slot q = 0 .. 7 with ACTIVE, WRITE,
  PRECHARGE and the ack, then q runs out to 15, where the next own slot may start; tb_sdram
  measured 20.00 clk per word back to back).
- Over the QNICE bus (FULLPATH, the bus driven back to back as fast as the loader lets it):
  2,621,952 bytes (sf2card_hdr.pce) with 50,591,326 QNICE wait cycles, **19.30 per byte, 425.9
  ns per byte** (2.35 MB/s; P1: about 15 per byte, 338 ns, the xpm_cdc_handshake per byte). The
  4.3 more are the SDRAM word write (ioctl_wait) every second byte.
- The Shell's CRT/ROM loader reads the file byte by byte: the stock loop of M2M was measured on
  the C64 core at 97.6 KB/s (port-studies/neogeo/NOTES.md, risk 1), a byte every 10 us, 24
  times slower than what the loader takes over the QNICE bus: the handshake and the SDRAM write
  of a byte (0.43 us) are over before the Shell writes the next one, so the SDRAM adds no time:
  **about 27 s for 2.5 MB** (26.9 s), 5.4 s for 512 KB, 10.7 s for 1 MB. The study estimated
  10-17 s (it assumed 150-250 KB/s). A sector-wise copy (LI_COPY, 0.52 MB/s on the C64 core)
  would bring 2.5 MB to about 5 s: a later step (see "Decisions to review").

## R6 build `main-583e116a`

Commit 583e116 (fork 350e87d); ~/builds/pce/main-583e116a, 15 minutes from synthesis to
bitstream. Met timing on the first pass, no re-roll. The first build of P2, `main-9629d1e4`
(commit 9629d1e, before the bench-only fix of ioctl_wait), has the same netlist: every number
below is the same and the two bitstreams differ only in the 3 bytes of the build time in the
header. It is kept for reference; use `main-583e116a`.

| | P1 `main-83754243` | P2 `main-583e116a` |
|---|---|---|
| Block RAM tiles | 277.5 (76.0 %) | 149.5 (41.0 %) |
| Critical warnings (synthesis / implementation) | 3 / 0 | 3 / 4 |
| DSP | 66 | 66 |
| FF | 24,379 | 24,351 |
| LUT | 28,601 | 28,591 |
| main_clk (clk_sys) WNS / WHS | +4.035 / +0.052 | +4.445 / +0.053 |
| qnice_clk WNS / WHS | +0.615 / +0.092 | +0.504 / +0.036 |
| WNS / WHS | +0.301 / +0.052 | +0.366 / +0.014 |

- The SDRAM costs nothing in logic: the controller replaces the BRAM read muxes of P1 (-10 LUT,
  -28 FF), and the 128 RAMB36 of the ROM are free. WHS +0.014 is qnice_clk -> sdcard_clk of
  the framework (SD card controller), WNS +0.366 the HyperRAM read (hr_rwds -> hr_clk), as in
  P1 placement noise; neither path is near the SDRAM.
- SDRAM clocks (sdram_check.tcl on the routed checkpoint, evidence
  sdram_check_main-583e116a.txt): CLKOUT2 /11 at 200.455 degrees with USE_FINE_PS (PSEN 0),
  CLKOUT3 /11 at 270 degrees; sdram_chip_clk and sdram_clk_pin 6.481 / 12.302 ns,
  sdram_dq_clk 8.730 / 14.550 ns: the same waveforms as MSX-MEGA65 main-db6e2032. BUFG 13 + 1
  BUFGCTRL = 14, as in the MSX build.
- Every SDRAM pin with a register has it in the I/O cell (OLOGIC: A[12:0], BA0, nCS, nRAS,
  nCAS, nWE, the 16 write data; ILOGIC: the 16 read data pad registers on sdram_dq_clk; the
  chip clock from the ODDR) except the 16 output enables dq_oe, which stay in slices next to
  the pins and are timed (the worst output path: +2.271), as in the MSX build. CKE, BA1, DQML
  and DQMH have no register: they are constant (CKE high; BA1 low: pce_core gives the
  controller 24-bit addresses, banks 0 and 1, and the 2.5 MB ROM lies in bank 0; DQML / DQMH
  low: a HuCard core makes no byte writes, so the byte masks are always 0). These four are the
  4 critical warnings of placement (Place 30-722: IOB TRUE on a pin without a flop; the MSX
  build has the one for CKE).

SDRAM pins (worst case of all corners) next to the MSX build that runs on Paolo's board:

| Path | MSX `main-db6e2032` | PCE `main-583e116a` |
|---|---|---|
| commands / address / write data out: setup / hold | +2.274 / +3.629 | +2.271 / +3.629 |
| read data in (pin -> pad register): setup / hold | +1.751 / +1.382 | +1.751 / +1.382 |
| pad register -> controller (2.91 ns): setup / hold | +0.915 / +8.560 | +1.173 / +8.535 |

clk_sys <-> clk_ram paths of the controller (requirement in brackets):

| Path | Setup | Hold |
|---|---|---|
| clk_sys -> rq_* (multicycle 2: the CPU request, 23.28 ns) | +13.852 (CPU microcode -> rq_a CE) | +0.093 (word_in -> rq_data) |
| clk_sys -> other controller cells (11.64 ns) | +7.752 (CPU_CLKEN -> q) | +0.177 (CPU_CLKEN -> cpu_slot) |
| controller -> clk_sys (11.64 ns: dout -> CPU_DI, rd_rdy -> WAIT_N, we_ack) | +5.281 (we_ack -> populous) | +0.871 (rd_rdy -> CPU_CE) |
| clk_ram inside the controller (11.64 ns) | +5.203 (q -> SDRAM_A) | +0.130 |

- Synthesis: the 3 critical warnings of P1 (Synth 8-5550, the HuC6280 microcode table); Synth
  8-3848 10 and 8-7071 4 as in P1 (all in the framework); implicit nets (Synth 8-11241) none;
  check_units.py: 124 design units (P1 123 + sdram), none twice; sv_vhdl_defaults.sh OK. The
  IOB notes Constraints 18-5572 (16) and Shape Builder 18-132 (the dq_oe registers) as in the
  MSX build.

## Decisions to review (the recommended option was taken)

1. **The SDRAM layer of MSX-MEGA65 as it is:** the same pins, MMCM outputs (VCO 945 MHz,
   clk_ram /11, chip clock /11 at 200.455 degrees through the ODDR, read data clock /11 at 270
   degrees), IOB registers and pin constraints, so the window that the SDRAM test of the MSX
   core measured on Paolo's board (centred on 200.455 degrees, 12 steps = 5 ns of margin on
   each side) applies here without a measurement of its own. No SDRAM test item in the Help
   menu of this core; CLKOUT2 keeps USE_FINE_PS (PSEN tied to 0) so a tester can be added
   without moving the clock. If the board fails where xsim passes, a PCE build with the tester
   is the next step.
2. **The upstream controller (rtl/sdram.v) adapted, not the MSX one:** the PC Engine needs one
   channel and the upstream slot timing (data in dout before the CPU looks at ROM_RDY), so the
   MSX fixes were carried over into the PC Engine controller: explicit PRECHARGE (tRAS),
   guaranteed refresh, q stops at 15, own slots with a 4-clk hold, the power-up of the
   datasheet, IOB registers, DQ_CLK pad registers. The parameter CLK_DDIO keeps its default 1
   (MiSTer), pce_core sets 0.
3. **DQML / DQMH from their own registers** (the byte masks); A11 / A12 still carry them with
   READ / WRITE, as on MiSTer: A11 and A12 are not column address bits of this chip, so this is
   harmless. The HuCard core makes no byte writes, so the masks are 0 and synthesis ties both
   pins low (with CKE and BA1: 4 critical warnings Place 30-722, IOB TRUE without a flop). The
   constraints stay those of the MSX core; the CD RAM of a later phase would use the masks.
4. **The CPU never waits for the SDRAM while it runs** (as upstream, ROM_RDY high at every
   check). An own slot (a download word, or a refresh that is overdue because the CPU was
   stopped: paused by the menu, in reset, held by the VDC) holds the next CPU cycle for at most
   4 clk_ram once; in normal running the refresh rides on CPU slots.
5. **The download writes the SDRAM in place of the CPU:** the core is in reset during a load,
   so the ioctl words get own slots, 20 clk_ram each; ioctl_wait holds the loader from the
   second byte of a word until the word is written.
6. **CORE_VERSION "P2"**: the welcome screen and a new settings file `/pce/pcemega65-P2.cfg`
   (the P1 file is not read; build.sh puts the new one on the SD folder).
7. **Shell size check: up to 2.5 MB, or exactly 2.5 MB + the 512-byte header** (2,621,952
   bytes). Any size up to that loads, mapped as upstream: 128 / 256 / 512 KB repeated, the
   maps of 384 KB (3 Mbit, as in P1) and 768 KB (6 Mbit, new in P2), 1 MB straight, exactly
   2.5 MB (with or without the header) with the SF2 mapper; other sizes above 1 MB show their
   first 1 MB (as upstream; no such HuCards exist).
8. **The stock Shell byte loop for the load** (about 27 s for SF2, see "Load rate"). A faster
   loader (the sector copy LI_COPY of the C16 core, 0.52 MB/s on the C64 core: about 5 s) is a
   later step, not P2.
9. **R6 only.** The R3/R4/R5 top files are not changed; the new ports of MEGA65_Core stay
   open there (not built).
10. **The SF2 test HuCard is synthetic** (2.5 MB, a signature in every 8 KB bank, checked
    through MPR2 and the SF2 bank register; result on screen and as a 16-byte record in
    backup RAM). It is on the SD folder with the P1 test HuCard.

## Open issues and what is still unverified

- **Nothing of P2 ran on the board yet** (P1's main-83754243 neither). Every result above is
  xsim and Vivado.
- **The SDRAM window is borrowed:** the same pins, clocks, IOB registers and constraints as the
  MSX core, whose Help-menu test measured the window on Paolo's board; this build's STA at the
  pins is next to the MSX numbers (see "R6 build"), but this bitstream has no tester of its own.
- **Real HuCards above 512 KB** (Street Fighter II' with the real SF2 mapper, 768 KB and 1 MB
  cards, SuperGrafx titles of 1 MB) were never run; the SF2 mapper and the big maps are
  checked only with the synthetic test HuCard.
- **Load time** on the board (estimate about 27 s for 2.5 MB with the stock Shell loop).
- **R3 / R4 / R5:** not built; the R3 has no SDRAM (a HuCard core in BRAM there, as P1).
- The FULLPATH bench drives the QNICE bus as the Shell does, not the Shell code itself (that
  one runs in the QNICE emulator, pce_callbacks_test.py).
- A file of odd size loses its last byte (the words are written when their second byte comes,
  as in P1); no HuCard has an odd size.
- From P1: the license of the MiSTer core's machine HDL (no license statement; everything stays
  local), psg.vhd LFO check, one fire button on joysticks, no backup RAM saving.

## Hardware test list (P2, build main-583e116a)

Setup (the SD card in before loading the core; `sd/pce` holds the settings file
pcemega65-P2.cfg, 103 bytes of FFh, and in test/: testcard.pce, testcard_hdr.pce,
testcard.sgx (the 512 KB card of P1), sf2card.pce, sf2card_hdr.pce, sf2card_bad.pce and
sf2card_toobig.pce (the 2.5 MB card of the SF2 mapper)):

```
scp -r 'nasone:builds/pce/main-583e116a/sd/pce' /tmp/ && mkdir -p /media/flag/MEGA65FDISK/pce && cp -r /tmp/pce/* /media/flag/MEGA65FDISK/pce/
scp 'nasone:builds/pce/main-583e116a/pce-main-583e116a-r6.bit' /tmp/ && m65 -q /tmp/pce-main-583e116a-r6.bit
```

1. **Start:** the welcome screen says "PC Engine for MEGA65 P2"; the first help page says "up to
   2.5 MB". No hang without a HuCard (the SDRAM starts up in the first 141 us).
2. **Test HuCard from the SDRAM:** "HuCard" -> `test/testcard.pce`: as in P1 (green blocks on
   CPU ... VCE PALETTE, no block on SUPERGRAFX, yellow PAD, "ALL TESTS PASS", the magenta square,
   the 440 Hz tone); then the pad (PAD green) and `test/testcard_hdr.pce` (the same screen).
   This is the first test of the SDRAM in this core: if it fails, the rest needs not be done.
3. **SuperGrafx:** "SuperGrafx" -> `test/testcard.sgx`: as in 2 and SUPERGRAFX green.
4. **2.5 MB, SF2 mapper:** "HuCard" -> `test/sf2card.pce`: as in 2, plus a green block on row
   17 "SF2 BANKS 64-319" (256 banks through the SF2 bank register) and "ALL TESTS PASS". Please
   time the load (from Return in the file browser to the test screen): the estimate is
   about 27 s (the Shell reads the file byte by byte, about 100 KB/s; 512 KB: about 5 s).
5. **2.5 MB + header:** `test/sf2card_hdr.pce` (2,621,952 bytes, the largest file the Shell
   takes): as in 4.
6. **The test can fail:** `test/sf2card_bad.pce` (one byte of bank 291 changed): SF2 BANKS red,
   "TEST FAILED", the other blocks green.
7. **Too big:** `test/sf2card_toobig.pce` (2,621,953 bytes, one more than the file of 5): "The
   file is too big: a HuCard has up to 2.5 MB." and no hang.
8. **Eject and reload:** Space on the HuCard line: only the background color is left; load
   `test/sf2card.pce`, then `test/testcard.pce` again: both pass.
9. **Soak:** leave `test/sf2card.pce` running for 10 minutes with the menu closed, and 5 minutes
   with the menu open and "Pause when menu open" on (the CPU stopped: the SDRAM refreshes in
   slots of its own then). Then close the menu and press the reset button briefly: the core
   restarts the HuCard from the SDRAM without loading it again, and the test runs again over
   all 2.5 MB: all green, SF2 BANKS included (the SDRAM kept every byte).
10. **Your own HuCards above 512 KB:** Street Fighter II' Champion Edition (2.5 MB, the only
    HuCard with the SF2 mapper): the title, a fight with sound; any 6 Mbit (768 KB) or 8 Mbit
    (1 MB) card you have, and a SuperGrafx game above 512 KB if you have one (Daimakaimura is
    1 MB). Also a few 512 KB or smaller cards that ran in P1, as a check that nothing broke.
11. If 2 to 10 fail on the board but pass in xsim: the SDRAM window. The MSX core's Help menu
    SDRAM test measured it on this board with the same pins, clocks and constraints; a PCE
    build with that tester is the next step (see "Decisions to review").

## Real HuCards for the hardware test (2026-12-04)

Picked from Paolo's local HuCard collection and copied
to `~/builds/pce/main-583e116a/sd/pce/games/` with short names; the files stay out of git.
`games/README.txt` on the card lists them. 22 files, 16 MB, each checked after the copy (MD5)
and by its reset vector (E000-FFFF in bank 0: the US files are in the normal byte order, so
"ROM Data Swap" stays off).

- SF2 mapper: Street Fighter II' Champion Edition (2.5 MB).
- 1 MB: Bomberman '94, Parodius Da!, Bonk III (US); with a copier header: the plain
  PC Engine hack of 1941 Counter Attack (1 MB + 512 bytes).
- 768 KB (6 Mbit layout): Raiden, Darius Plus, Neutopia II (US).
- 512 KB: Soldier Blade (US), Populous (the card RAM detection).
- 384 KB (3 Mbit layout): Blazing Lazers (US), Neutopia (US). 256 KB: Alien Crush (US),
  Gradius.
- SuperGrafx: Daimakaimura, 1941 Counter Attack, Aldynes (1 MB each), Battle Ace (512 KB),
  Darius Plus SuperGrafx enhanced (768 KB).
- Tools: 240p Test Suite 1.04, PadTest, Color test (with a copier header).

## Hardware result (2026-12-04): every test passed

Paolo ran the P2 list on the board with build `main-583e116a`: tests 1 to 10 passed, the
synthetic cards (SDRAM, SuperGrafx, SF2 mapper, header, the failing and the too-big card,
eject and reload, the soak with "Pause when menu open" and the reset that restarts the card
from the SDRAM) and all 22 files of `games/` (Street Fighter II' Champion Edition with the SF2
mapper, the 1 MB, 768 KB and 384 KB layouts, Populous with its card RAM, the copier header,
the five SuperGrafx games, the 240p Test Suite, PadTest, Color test). The SDRAM settings
borrowed from the MSX core (85.909 MHz, chip clock 200 degrees, read clock 270 degrees) work
in this core too. The load time of the 2.5 MB card was not reported.
