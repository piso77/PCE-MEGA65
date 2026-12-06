# PC Engine P3 (6-button Auto, HuCard load, MB128): notes

Plan: Paolo's decision at the end of p2b/NOTES.md ("Paolo's decision for the next PCE build: Off /
Auto / On") and the P3 brief of 2026-12-05: three parts, one R6 build, a hardware test list. Done
on 2026-12-05 by an agent, after P2B (`main-6c06b264`) had passed every hardware test; every
decision that is Paolo's took the recommended option and is listed under "Decisions to review".
R6 only. Nothing pushed anywhere.

## State

- Commits: 25f1124 (Part 2: the proof test of the load), a7aaa29 (Parts 1 and 3: RTL, Shell,
  benches, Shell tests), e031271 (the timing constraint of bk_written, the MB128 record of the
  test HuCard out of the zero page), and these notes in the commit after them.
- **Plan change (2026-12-05, Paolo through the coordinator):** CD1 (data CDs, ADPCM, Redump
  BIN/CUE, the System Card loaded automatically) is now part of P3 and is done by another agent
  in this repo after these parts. P3 ends with one R6 build and one hardware test list; the
  items of parts 1-3 are the draft section at the end.
- Build `main-e031271e` is a **checkpoint, not a build for Paolo** (numbers under "Vivado").
  `main-a7aaa292` missed timing (see there). The checkpoint SD folder
  ~/builds/pce/main-e031271e/sd/pce (P2B games/ copied, 25 files identical by MD5; blank
  mb128.sav; test/ with the new test HuCards, mb128_count5.sav and a README) is not for Paolo
  either. `CORE_VERSION` is "P3": a new settings file `pcemega65-P3.cfg` (115 bytes).
- **CD1 done (2026-12-06):** S1 (the Shell drive), S2 (the HDL in xsim) and S3 (the
  integration), see "CD1" below. **The P3 build for Paolo is `main-69155f29`**: the "Hardware
  test list (P3 with CD1)" and its SD folder ~/builds/pce/main-69155f29/sd/pce replace the
  checkpoint e031271e and the draft list of parts 1-3.
- The fork CORE/TurboGrafx16_MiSTer (branch mega65): parts 1-3 left it at 350e87d (mb128.sv is
  its `rtl/mb128.sv` as it is; only its Xilinx RAM `CORE/xilinx/dpram_difclk_xil.sv` is new);
  CD1 S2 added bc39956 and ab799b8, S3 9e8404e (the MSM5205 fix, Paolo's decision).
- **A slip in the order of work:** Part 3 was started before Part 1 had its own commit, and both
  touch the same files (pce_core.sv, main.vhd, config.vhd, mega65.vhd, the benches). Parts 1 and
  3 are therefore one commit, tested together; Part 2 (a test only) has its own.

### Part 1: "6-button pad": Off / Auto / On (Auto the default)

- The menu line is now a submenu "6-button pad: %s" with Off / Auto / On (group 12, Auto the
  STDSEL). `C_MENU_SIX_OFF/AUTO/ON` = 23/24/25 in mega65.vhd; every `C_MENU_*` after them moved.
- pce_core.sv: `six_on`, `six_auto` in, `six_active` out.
  `sf2_card = card_loaded & (romwr_a[23:12] == 12'h280)`: the size that the loader wrote, the
  ROM_SZ that pce_top.vhd decodes (280h = 2.5 MB: the SF2 mapper; a 512-byte header does not
  change bits 23-12). `six_button = six_on | (six_auto & sf2_card)`; `six_active = six_button`
  goes to main.vhd, so that the keys of pad 1 follow the protocol that is really on (C A S D do
  nothing unless the Avenue Pad 6 is on). With Auto, a 2-button game never sees the second half
  (all four directions held every other frame); SF2' Champion Edition (the only 2.5 MB HuCard
  and the only HuCard among upstream's 6-button games) gets it.
- main.vhd: the wrong comment at the keys is fixed (it now says protocol off / on, and what each
  key does); Help page 1: "6-button pad on (menu, or Auto + a 2.5 MB HuCard)".

### Part 2: the HuCard load (no change needed in the Shell)

- **Finding:** `LOAD_IMAGE` (M2M/rom/shell.asm) has copied a HuCard with the sector copy
  `LI_COPY` (M2M/rom/loadcopy.asm) since the framework import of P1. The "about 27 s for SF2'" of
  p2/NOTES.md ("Load rate", decision 8) assumed the stock byte loop, which this core never used.
  So the brief's goal is already the state of the core; P3 adds the proof and the numbers, and
  the hardware test list times the loads with a stopwatch.
- The proof, `CORE/m2m-rom/tests/pce_hucard_load_test.py` (new): 13 HuCard files on a FAT32
  image (128 / 256 / 384 / 512 / 768 KB, 1 MB, 2.5 MB; 384 KB, 1 MB and 2.5 MB also with the
  512-byte copier header; 1, 513 and 8,191 bytes), each copied through both paths (sector path =
  LI_COPY, byte path = f32_fread per byte, the stock loop) into a model of the 4K windows of the
  HuCard device; both must give the bytes of the file, window by window: **26 copies identical,
  PASS**. The header strip, the size checks and messages, 384K/768K, the SuperGrafx line and the
  eject are not in the copy: the header is skipped by the core (`header_not_skipped` mutant), the
  rest by PREP_LOAD_IMAGE / pce_core (unchanged, pce_callbacks_test.py and the core benches).
- No file is rejected after the load: PREP_LOAD_IMAGE refuses a HuCard before the copy, as in P2B
  (the framework bug fixed in MSX-MEGA65 f945f78 does not apply).

### Part 3: MB128 (Memory Base 128)

- **The MB128:** upstream `rtl/mb128.sv` in pce_core.sv, wired as TurboGrafx16.sv does: CLR
  (joy_out[1]) clocks it only while the menu line "MB128" is on, SEL (joy_out[0]) is its data,
  and `joy_in = (mb128_ena & mb128_active) ? mb128_data : joy_latch`. Its RAM (16 banks of 64K x
  1) is `dpram_difclk` of upstream, rewritten for Xilinx (CORE/xilinx/dpram_difclk_xil.sv,
  block RAM inferred; second port = the bk port on the QNICE clock).
- **The menu:** "MB128 file:%s" (drive 1, group 24) under "Backup RAM:%s"; "MB128" (group 25, a
  switch, off at the start as upstream) under "Turbo Tap". `C_MENU_MB128` = 29.
- **The file:** `/pce/mb128.sav`, 131,072 bytes, as `bram.sav` in P2B: virtual drive 1
  (`C_VDNUM` 2) with its own mount buffer (device `C_DEV_PCE_MB128` 0x0104, 128 KB of block RAM in
  mega65.vhd); pce_bram_sd.vhd moves it in 8 requests of 16 KB (vdrives.vhd moves at most 16 KB
  per request). File byte k bit j = MB128 bit 8k + j: byte 2w is the low byte of bk word w, the
  layout of the MiSTer .sav after its 2 KB of backup RAM.
  - mounted at the start (PREP_START opens a second invisible session: PCE_BRAM_AUTO with R8 = 1,
    the table `PCE_AUTO_TAB` gives the name and the menu group per drive), whether "MB128" is on
    or off;
  - a write of the MB128 starts the same quiet time as a write of the CPU, then the framework
    saves 2 s later (anti-thrashing delay) through the vdrive; the LED is yellow until both
    files are saved, green while one loads; the PC Engine is held in reset while a file loads;
  - Space on the line unmounts it (no more saves); a file of another size is refused before
    the load: "An MB128 file has exactly 131072 bytes." (the backup RAM line still wants 2048);
  - how a write is seen without a change of mb128.sv: it sets bk_written with every bit it
    writes and clears it whenever bk_address is in 0800h-0BFFh, so pce_bram_sd keeps bk_address
    at 0800h when it does not copy: bk_written is then a pulse per written bit. During a copy it
    can stay set, but the first write has already asked for the next save, so nothing is lost.
- **Memory: block RAM.** The MB128 RAM is 32 RAMB36 and the mount buffer another 32 (128 KB
  each); P2B used 150 of the 365 tiles of the R6 FPGA, the checkpoint build uses 214. HyperRAM: an arbiter port, an Avalon client for the bk port and a cache for the
  bit-by-bit reads of the MB128 (the CPU reads the bit about 0.5 us after the clock edge: too
  short for a HyperRAM access without a cache). SDRAM: it holds the HuCard and serves the CPU at
  full speed; a second client means changing the controller of P2 that passed the board timing
  tests. Both cost time and risk for the 64 tiles that are free anyway. The study measured
  mb128.sv alone at 121 LUT, 82 FF, 32 BRAM (port-studies/pcengine-cd/synth/out/).
- **"Blank" mb128.sav** (written by ~/builds/pce/build.sh): 131,072 bytes of 00h, an MB128 that
  was never formatted (no directory, no data). MB128 software formats it at its first save, as
  on a MiSTer without a .sav file; the test HuCard uses only unit 1023 (the last 128 bytes).
- **The test HuCard** (CORE/sim/testcard/testcard.s) has two new rows. At every start it reads a
  record from the last 128 bytes of the MB128 ("M65MB1", a 16-bit count, a check byte, 5Ah),
  writes it back with the count + 1 and reads it again:
  - row 23 **MB128**: green when the record reads back as written, red when not; no block when
    the MB128 does not answer its ident (menu line "MB128" off);
  - row 24 **MB128 COUNT**: the count in hex; green when the record was there (it came back
    from mb128.sav), yellow when it is new (count 0001).
  Not part of the verdict (row 18), so the benches without an MB128 are as before.

## Evidence

### pce_bram_sd alone (tb_bram_sd.sv, run_bram_sd.sh, mutate_bram_sd.sh)

T12-T20 are new: the MB128 at power-up (no file: nothing loads), an MB128 file and a backup RAM
file mounted at once, no write of the MB128 (no save), writes of the MB128 (one save of 8
requests, the file holds the MB128 byte for byte, the quiet time restarts with each write, LED
yellow until written), a write of the MB128 while the Shell copies (saved again), MB128 files of
the wrong size (not loaded, not saved), a power cycle (the file back into the MB128), a write of
the CPU and one of the MB128 at once (both saved), the QNICE reset while a save of the MB128
waits. The bench re-arms the anti-thrashing delay of drive 1 after every QNICE reset (the reset
sets it to 2 s; the bench runs with a short one). **93 checks, PASS** (P2B: 39; 89 before the
T13 check added for the mutant below).
Mutants: 30 and a control (P2B: 17; 13 new for the MB128: any size, one request only, the LBA
not scaled, bytes or lanes swapped, no parking, no hold, LED never yellow, a write of any drive,
pending kept, no quiet time, level instead of edge, the reset ignored, port B without enable).
**Result: 29 of 29 caught, 1 equivalent.** The first run caught the 17 of P2B, mb_any_size and
mb_one_request; the other 12 never ran (bash dropped the unescaped quotes of their patterns:
"pattern found 0 times"). With the quotes escaped (and mb_lba_unscaled rewritten for the fixed
code), the rerun with the filter `^mb_|^port_b` caught 13 of 14; mb_we_any_drive (mb_we_o without
vd_ack(1)) was not caught, also after a new T13 check (a backup RAM file loaded alone while the
MB128 holds M2: the MB128 RAM unchanged, 93 checks). It is **equivalent** under the vdrive
protocol: it differs only while S_LOAD waits between two MB128 requests, when mb_req already
points at the next request, whose full 16 KB copy follows any drive-0 request (one request at a
time); at request 7 the state leaves S_LOAD on the same edge. The reasoning is in
mutate_bram_sd.sh, where it is commented out; the term stays as a guard. Verdicts:
CORE/sim/work_bram_sd_mut/mut_run1.txt (first run, with duplicate lines from two writers),
mut_run2.txt (rerun), run3.out (control 93 checks PASS, the equivalent one).

### The whole core (tb_core.sv, run_core.sh) with the extended test HuCard

| Run | Result |
|---|---|
| Auto, the 2.5 MB card (+full +auto=1) | **53 checks PASS**: III-VI seen |
| Auto, the 512 KB card (+full +auto=1) | **53 checks PASS**: never the second half |
| FULLPATH (main.vhd, pce_bram_sd with two drives, vdrives, the Shell model) | **66 checks, 0 errors, PASS** (P2B: 64) |
| MB128 on, a file with a record of count 5 loaded through the bk port (control_mb128_file) | **PASS**: the card found it and wrote count 6 (MB128 COUNT green) |
| MB128 on, empty (control_mb128 of mutate_core.sh) | **28 checks PASS** |
| MB128 on, empty, then its RAM dumped into a file (run 1 of the power cycle) | **53 checks PASS**: rows MB128 green and MB128 COUNT 0001 yellow, the record M65MB1 count 1, mb1.sav 131,072 bytes |
| MB128 on, the dump of run 1 loaded (run 2: the power cycle, +mb128_count=2) | **53 checks PASS**: count 2, MB128 COUNT green |
| Off and On as before (+full) | **50 checks PASS** |
| testcard.pce, MB128 off | **52 checks PASS** (P2B: 49): rows 23 and 24 without a block |

The first run with the MB128 on found a bug of the test HuCard: its record arrays were in the
zero page but read with lda abs,y and copied with tii, which go to 00xx: the I/O page, the VDC
(screen garbage). Fixed in e031271 (the arrays in BSS); the runs above are with the fixed card,
except the MB128-off ones, which never reach that code.

### Mutants of the whole core (mutate_core.sh)

New: auto_always, auto_ignored, auto_size_2m (Auto with the 2.5 MB and the 512 KB card),
mb128_not_read, mb128_data_inverted, mb128_file_not_loaded (MB128 on), with the controls
control_mb128 and control_mb128_file (both PASS) and control_auto_512k/sf2 (the Auto runs
above). auto_no_card_check was dropped: it is equivalent. **All 6 caught:** auto_always,
auto_ignored, auto_size_2m (55 checks; 6, 8 and 6 errors), mb128_not_read, mb128_data_inverted,
mb128_file_not_loaded (31 checks; 3, 4 and 2 errors); control_mb128 and control_mb128_file
28 checks, 0 errors (verdicts in CORE/sim/work/mut_*.txt).

### The keys (tb_keys.sv, run_keys.sh, mutate_keys.sh)

New phase A: "6-button pad" Auto: with a 2.5 MB HuCard the keys of the Avenue Pad 6, with a
smaller one the 2-button keys (C A S D nothing); Off and On as before. **178 checks, PASS**
(P2B: 150). Mutants: **10 of 10 caught** (P2B: 7; new: the three of Auto in main_mutants.sh),
the control passes.

### Shell (QNICE emulator)

| Test | Result |
|---|---|
| loadcopy_test.py (framework) | PASS (24 copies; LI_COPY 15.0 instructions per byte on its C64 image) |
| menu_test.py run | **PASS**, all 8 testbeds, after the fix of MENU_HEAP_SIZE (see below; P2B HEAD failed the heap testbed: the wording of its comment) |
| menu_test.py verify, mutate | **not passing, not new:** see "What is not verified" |
| pce_bram_auto_test.py | **PASS**: 21 cases (12 for bram.sav, 9 new for mb128.sav: found, upper case names, 131071 / 131073 / 2048 bytes, only bram.sav, no SD card, SD card mounted already, HANDLE_MOUNTING fails); **19 of 19 mutants caught** (P2B: 14) |
| pce_bram_writeback_test.py | PASS, 8 of 8 mutants (unchanged: the framework code of the save is the same for both drives) |
| pce_callbacks_test.py | **PASS**: 109 checks (P2B: 96; new: PREP_START with two sessions, drive 0 then drive 1; the MB128 line with 10 sizes, only 131072 accepted, with the MB128 message; the backup RAM line refuses 131072; R10 = 0 follows the backup RAM rule); **35 of 35 mutants caught** (P2B: 27) |
| pce_hucard_load_test.py (new) | **PASS**: 26 copies identical (see Part 2) |
| pce_menu_check.py | PASS (115 lines, two drive lines, every C_MENU_* on its line, the help pages fit) |

## Performance

### HuCard load (Part 2)

| File | Bytes | LI_COPY instructions (7.84 per byte) | CPU time at 13 MIPS | Byte path (158.7 per byte) at 13 MIPS | Estimate on the board (0.52 MB/s, C64 core) |
|---|---:|---:|---:|---:|---:|
| 1 MB | 1,048,576 | 8,220,273 | 0.63 s | 12.8 s | about 2.0 s |
| 256 KB | 262,144 | 2,054,385 | 0.16 s | 3.2 s | about 0.5 s |
| 2.5 MB (SF2') | 2,621,440 | 20,552,681 | 1.58 s | 32.0 s | **about 5.0 s** |
| 512 KB | 524,288 | 4,109,681 | 0.32 s | 6.4 s | about 1.0 s |

- The emulator does not wait for the SD card; on the C64 core the same LI_COPY measured 0.52 MB/s
  on the board, so the SD card takes about two thirds of the time. xsim: the core takes a byte
  every 139.7 ns (ioctl_wait, 4 clk_sys per byte: 7.2 MB/s), never the limit.

### MB128 save path (QNICE)

Measured: the mount session of drive 1 (PCE_BRAM_AUTO, /pce/mb128.sav found, with the FAT32
mount of the card) 17,029 instructions (1.3 ms); not found: 7,639-9,699; no SD card: 194.
Computed from the P2B per-byte numbers of pce_bram_writeback_test.py (the same framework code;
the emulator has no 4K windows to run 128 KB, see "What is not verified"):

| Path | When | Instructions | Time at 13 MIPS |
|---|---|---:|---:|
| HANDLE_DRV_RD: 128 KB into the MB128 (PC Engine in reset) | each mount | about 7.5 M (57.1 per byte) | about 0.58 s |
| HANDLE_DRV_WR: 128 KB of the MB128, 8 requests | each save | about 5.0 M (38.1 per byte) | about 0.38 s (48 ms per request) |
| FLUSH_CACHE: 1,311 steps of 100 bytes + fflush | each save, after the delay | about 19.1 M (145.8 per byte) | about 1.5 s (1.2 ms per step) |
| LI_COPY: the file into the mount buffer | each mount | about 1.03 M (7.84 per byte) | about 0.08 s |
| HANDLE_IO, two drives, no request | every main loop iteration | about 191 (P2B: 115) | about 15 us |

The PC Engine keeps running during a save; a save of the MB128 blocks the Shell (menu, keys) for
at most 48 ms at once.

### Shell ROM and RAM

- ROM: the Shell **19,373 of 28,672 words** (P2B: 19,276, so **+97**); the string ROM 8,175 of
  16,384 characters as before. Free after P3: 9,299 words for the CD-ROM work.
- RAM: MENU_HEAP_SIZE 2,176 -> **2,304** words (peak 1,887 -> 2,086: two drives, nine more
  lines; headroom 218, menu_test.py wants at least 180), HEAP_SIZE 28,032 -> 27,904 (RELEASE),
  total 30,208 as before.

### Vivado (checkpoint `main-e031271e` against P2B `main-6c06b264`)

| | P2B `main-6c06b264` | P3 checkpoint `main-e031271e` | Change |
|---|---:|---:|---:|
| Block RAM tiles (of 365) | 150 | 214 | +64: the MB128 RAM (32) and its mount buffer (32) |
| DSP | 67 | 68 | +1 |
| FF (slice registers) | 24,760 | 24,983 | +223 |
| LUT | 28,940 | 29,324 | +384 |
| WHS | +0.036 | +0.010 | |
| WNS | +0.428 | +0.376 | |

- Per clock: main_clk WNS +5.197, qnice_clk +0.413, hdmi_clk +2.543, hr_clk +1.223; WHS +0.010
  is hdmi_clk. No RAM built of flip-flops (Synth 8-4767: 0). No re-roll needed.
- **`main-a7aaa292` (a7aaa29) missed timing:** WNS -6.943 ns on one path, i_pce_bram_sd
  (QNICE clock) -> i_mb128/bk_written_reg (clk_sys): mb128.sv clears bk_written on clk_sys from
  bk_address, which runs on the QNICE clock here (upstream: one clock). Safe without a
  synchronizer (bk_address is parked at 0800h except during a copy, and a write sets the flag
  and wins over the clear), so CORE.xdc bounds it: `set_max_delay 8 -datapath_only` (e031271).
  The same build had qnice_clk at -0.056 (the QNICE bus mux, 12 levels); e031271e met it.

## Decisions to review (the recommended option was taken)

1. **"MB128" off at the start**, as upstream: no HuCard uses it (all 23 games of upstream's
   list are CD games), and a game that sends A8h on the pad port by chance would see an MB128.
2. **mb128.sav mounted at the start whether "MB128" is on or off:** the file stays in step with
   the MB128 RAM, and turning the line on later needs no reload.
3. **Block RAM** for the MB128 and its mount buffer (64 tiles; see Part 3).
4. **Byte order of mb128.sav:** the MiSTer layout (byte k bit j = MB128 bit 8k + j), so a MiSTer
   .sav (after its first 2 KB) can be cut into an mb128.sav.
5. **The PC Engine is held in reset while mb128.sav loads** (about 0.6 s at the start or after a
   mount from the menu), as for bram.sav: no game reads a half-loaded MB128.
6. **Auto = exactly 2.5 MB (ROM_SZ 280h)**, not "2 MB or more": the brief's rule; the
   `auto_size_2m` mutant shows a bench sees the difference.
7. **Part 1 and Part 3 in one commit** (see "State").
8. **MENU_HEAP_SIZE 2,304** (+128 words of RAM from the main heap) for the larger menu.
9. **No change of the loader** (Part 2): it is already the sector copy.

## What is not verified

- **Everything on the board** (the draft items below).
- **Open when these notes were written** (the tool budget ran out): the FULLPATH run, the end of
  MB128 run 1 and run 2 (the power cycle in xsim), the core mutants auto_ignored,
  mb128_data_inverted and mb128_file_not_loaded, and the last mutants of mutate_bram_sd.sh.
  Their logs: CORE/sim/work_p3_fp, work_p3_mb, work/mut_*.txt, work_bram_sd_mut/mut.txt.
- **menu_test.py verify and mutate:** the golden model in M2M/rom/tests/menu_test.py (V6_MENU,
  the C_MENU table) is the C64 V6 / MSX menu, imported with the framework in P1 and never
  described for the PC Engine: verify reports 50 mismatches against that model (P2B HEAD too),
  and mutate refuses to start while verify fails. The PC Engine's own pce_menu_check.py does
  the cross-check of verify (every C_MENU_* on the line with its text and group) and passes.
  Porting the model means describing the 115 lines and the C_MENU table in menu_test.py (the
  README there, steps 1-4).
- **The save of 128 KB in the QNICE emulator:** the emulator has no 4K windows (one plain RAM at
  7000h), so the write-back test stays at 2 KB; the MB128 path is the same framework code with
  another drive number and is covered by tb_bram_sd (T12-T20) in xsim; its instruction counts
  above are computed.
- **mega65.vhd** (the decode of the new mount buffer, device 0x0104) is in no bench: the first
  MB128 save on the board tests it.
- **MB128 software:** no HuCard of Paolo's collection uses the MB128; the test HuCard's record is the
  only MB128 data. Paolo's collection (1,478 files, searched by file name only) has no MB128 tool:
  only BRAMTool, which is for the backup RAM.

## CD1: CD-ROM² (S1, S2 and S3 done; the build `main-69155f29`)

Design: the study ~/mega65_stuff/port-studies/pcengine-cd/NOTES.md (verdict GO). S1 ports the
drive of MiSTer (Main_MiSTer support/pcecd: pcecdd.cpp, pcecd.cpp, seektime.cpp) to the Shell.

### What S1 added

- `CORE/m2m-rom/pce_cd.asm` (2410 lines) and `pce_cd_vars.asm` (2,667 words of RAM):
  - CD_PARSE: the .cue as it is (Redump BIN/CUE, one .bin per track or one for all): FILE,
    TRACK, PREGAP, INDEX 00/01; every .bin opened in the folder of the .cue and mapped once
    into extents of SD blocks (CD_MAPF walks the FAT chain), the TOC built as pcecdd LoadCUE.
  - CD_SERVICE (HANDLE_CORE_IO, with enter/leave): the poll of MiSTer: ticks of 13, 13, 14 ms
    (16 ms while data is read) from the millisecond counter of cd_link; status before data
    request; Update; then the pending events of the core in a fixed order (command, data-out,
    can-read-next, reset; the reset last, disarming the timer).
  - CD_CMDEXEC: the nine commands of pcecdd (TEST UNIT READY, REQUEST SENSE, READ6,
    MODESELECT6, SAPSP, SAPEP, PAUSE, READSUBQ, GETDIRINFO) and CHECK CONDITION for the rest.
  - CD_SEEK: seektime.cpp in integers (tests/pce_cd_seek.py proves it against the float
    formula for every reachable case: 0 mismatches; one case where C rounds up is explicit).
  - CD_RDSEC: the 2,048 data bytes of a sector ((lba - base) x 2352 + 16, or x 2048) through
    the extent maps with raw SD block reads; CD_SDPREP first flushes and releases the block of
    the FAT32 library (DEV_BUFFERED_FDH = 0), so the library reads its block again.
  - CD_MOUNT: CD_PARSE, then CD_BIOS: the System Card `/pce/cd_bios.rom` as the HuCard (LI_COPY
    without a progress bar, HANDLE_CRTROM_M), the CD mode bit of cd_link set before the copy;
    the HuCard and SuperGrafx lines show nothing loaded afterwards. Returns 0xFFFF (handled:
    LOAD_IMAGE copies nothing) or an error string (the drive empty).
  - CD_OFF (a HuCard is loaded: CD mode off, drive empty), CD_EJECT, CD_EJECTL (and the menu
    line), CD_INIT (PREP_START).
- m2m-rom.asm: HANDLE_CORE_IO calls CD_SERVICE; PREP_START calls CD_INIT; HEAP_SIZE 27,904 ->
  25,216 (RELEASE) and 4,864 -> 2,176 (debug), the 2,688 words of the CD variables (rounded).
- **Nothing calls CD_MOUNT yet** (S3): no menu line, PREP_LOAD_IMAGE, FILTER_FILES,
  UNLOAD_CRTROM and shell.asm unchanged. CDV_ACTIVE stays 0, so CD_SERVICE returns at once.
- Tests: tests/pce_cd_ref.py (the reference: parse_cue and Drive, from pcecdd/pcecd),
  tests/pce_cd_seek.py, tests/pce_cd_test.py (the emulator); pce_callbacks_test.py stubs
  CD_INIT and CD_SERVICE (the drive has its own tests).

The cd_link registers the Shell expects (device 0x0105; S2 built them, see S2 below for the
windows: registers in every window, the buffer in window 0, the tables in window 1): 7000 events
(sticky: bit 0 command, 1 data-out, 2 can-read-next, 3 reset; bit 8 BUSY while a status, data
request or data is not out yet), 7001 ACK (clears the written events), 7002 milliseconds (stop
while the core is paused), 7003 CTRL (bit 0: CD mode after the HuCard download), 7004 STATUS
(status | message << 8), 7005 data request, 7006 DATA (bit 15 DM, length: send the buffer),
7010-701D the 14 command bytes (byte 13 bit 7: fast seek), 7800-7FFF the 2,048-byte buffer (one
byte per word). The Shell writes the buffer, STATUS or DREQ only when BUSY is clear (at most
65,536 rounds, so a paused core cannot hang the Shell).

### Tests (QNICE emulator, all PASS)

| Test | What | Result |
|---|---|---|
| cues | every .cue of a local PC Engine CD collection (541) in FAT32 images with the real file sizes (sparse) and long names; 4, 8, 16 and 32 KB clusters; every other batch fragmented (2-4 pieces per file, the files interleaved, holes) | **541 of 541**: TOC, files and extents equal to the reference and the FAT chains |
| synth | 16 cases x 3 layouts (512-byte clusters in pieces of 1-3, 32 KB, 4 KB in pieces): one .bin for all tracks, PREGAP, INDEX 00, MODE1/2048, CR LF, empty lines, a NUL, a 127-character line, an empty file, a stop at a missing track number, tabs (ignored, as MiSTer), and the refusals (missing file, WAVE, MODE2, no track, INDEX first, no TRACK, 100 files, too fragmented) | **0 errors** |
| drive | 3 discs (4 files at 512-byte clusters in pieces of 8-40, the same at 32 KB, one .bin MODE1/2048), commands from TEST UNIT READY to READSUBQ and the reset, the times across the 16-bit wrap | **687 outputs equal** to the reference (statuses, data requests, 559 sectors by sum, hash and the first 18 bytes, with their times); reads across track ends, back to an earlier extent, the same-LBA cases (120, 252), loop and interrupt plays, a negative LBA |
| seek | 3,400 pairs (group borders, the quirks, out of range, negative, random) | **0 errors** |
| mount | the System Card: 256 KB, 256 KB + 512, 128 KB, missing, the copy fails | **5 of 5** |
| mutants | 33 faults of pce_cd.asm (the tick, the events, READ6, the lookup and the SD cache, the parser, BCD and MSF, SENSE, SUBQ, PLAY, the seek, the System Card) | **33 of 33 caught** |
| the other Shell tests | pce_callbacks_test, pce_bram_auto_test (19 of 19 mutants), pce_hucard_load_test, pce_bram_writeback_test (8 of 8), pce_menu_check | **PASS** |

Run: `python3 -I tests/pce_cd_test.py [synth|seek|mount|drive|cues|count|mutants] <work dir>`
(the cues test needs ~/builds/pce/cd1-work/cues: the .cue files and members.json with the file
sizes, extracted from Paolo's folder with python3 -I; nothing of it is in git).

### Performance (QNICE instructions; P3 measured about 12.8 M instructions per second)

| Path | Instructions | Time |
|---|---|---|
| a tick that reads a sector (lookup, 4-5 SD blocks, 2,048 bytes into cd_link) | 7,640-7,770 (32 KB clusters), at most 8,254 (512-byte clusters, a new extent) | about 0.6 ms |
| reading at 1x (MiSTer: a sector per 16 ms tick, 62.5 per second) | about 0.48 M per second | 3.8 % counts the instructions only; with the SD card (the study: about 4.6 blocks per sector at about 0.65 ms each on the card of the C64 numbers, about 3.0 ms) a sector costs about 3.6 ms: **about 22 % (20-25 %) of the QNICE busy at 1x** (S2 correction) |
| READ6 with a seek (TRKBYLBA, CD_SEEK) | 1,866; CD_SEEK alone 21-2,702 (mean 2,368) | at most 0.2 ms |
| CD_SERVICE without a tick (CD mode) | 50-53; a tick without work 92; outside CD mode about 8 | under 10 us |
| mount: CD_PARSE (lines, opens, FAT chains) | disc A (4 files, 32 KB clusters) 99,426; the 541 real cues: mean 5.19 M, at most 36.4 M (93 tracks, small clusters: the FAT chain is walked entry by entry) | mean 0.4 s, at most 2.8 s |
| mount: the System Card (LI_COPY of 256 KB, 7.84 per byte in P3) | about 2.1 M | about 0.16 s |

SD card: about 4.5 blocks of 512 bytes per sector, so about 140 KB/s at 1x. The SDRAM
bandwidth: S2 adds no traffic (see S2).

Write-backs and the drive: the saves of the backup RAM and the MB128 run in HANDLE_IO after
CD_SERVICE. A save step (FLUSH_CACHE: 100 bytes, 1.2 ms; an MB128 request blocks the Shell at
most 48 ms) delays the next poll by that much; the tick time is absolute, so late ticks follow
back to back: the drive answers later (at most about 4 ticks per MB128 request), never wrong,
as MiSTer's drive under load. A sector costs the saves about 0.6 ms per main loop iteration.

### Shell ROM and RAM

- ROM: the Shell **23,344 of 28,672 words** (+3,971: drive, parser, seek tables, strings); free
  **5,328** of the 9,299 of the budget, for S3 (mount hooks, menu line). S2 (the windows):
  **23,393** (+49), free 5,279.
- RAM (S1): 2,667 words of variables (TOC 800, extents 1,536 = 384 x 4, files 100, the .cue line
  128, the drive about 100); the heap ends at 0xF84C, 148 words below the stack (was 127).
  S2 moved the tables into cd_link (see S2): **95 words** of variables, HEAP_SIZE back to 27,904,
  the heap ends at 0xF8C0, **32 words** below the stack.

### Decisions to review (S1)

1. The System Card file is `/pce/cd_bios.rom` (the name of MiSTer), 262,144 bytes or 262,656
   (a 512-byte copier header); the Japanese Super CD-ROM System 3.0. It is loaded again at
   every mount. US cards need the region (CD3).
2. TOC and extent maps in QNICE RAM (2,667 words, the heap 2,688 smaller: the file browser holds
   about 10 % fewer entries) instead of a BRAM window of cd_link: testable in the emulator,
   no HDL. **Replaced in S2 by Paolo's decision of 2026-12-06: the tables are in window 1 of
   cd_link** (see S2).
3. At most 384 extents for all files of a disc: a contiguous copy needs one per file (at most
   99); a more fragmented disc is refused ("copy them again").
4. The parser refuses what MiSTer leaves undefined: a FILE that is not BINARY, track modes other
   than AUDIO, MODE1/2352, MODE1/2048 (all 541 cues of the collection use only MODE1/2352 and AUDIO), an
   INDEX before any FILE, a track without TRACK, no track, more than 99 files. The checks run in
   the order BINARY, 99 files, open (the reference follows). As MiSTer: only spaces are skipped
   at the start of a line (tab-indented lines are ignored), 127 characters per line, a NUL ends
   the text.
5. All pending events in one poll, in the order command, data-out, can-read-next, reset.
6. An SD read error or a sector beyond the map is counted (CDV_ERRS) and the sector is sent
   anyway (no eject, no error status).
7. A new SD card while a disc is in the drive ejects the disc (the CD mode stays).
8. CD1 audio: PLAY moves 1 + CDDAFirst sectors per tick without data; states and statuses as
   MiSTer.
9. P3: mb_we_any_drive is an equivalent mutant (see Evidence); T13 gained a check.

### Not verified

- S1 runs only in the emulator: there the cd_link registers are RAM, and the testbed models
  BUSY (never set) and ACK (clears the taken events).
- The CD unit's "can read next": the reference (and the drive) expect it only after a data
  sector; a READ6 of an audio track stalls after its first sector without it (as the
  reference). S2 must check the semantics in the HDL of the core and MiSTer. **Answered in S2:
  as MiSTer, no change** (see S2).
- Mount times are estimates from instruction counts.

### S2: the HDL in xsim (2026-12-06)

**cd_link** (`vhdl/pce_cd_link.vhd`, device 0x0105, in main.vhd; mega65.vhd decodes it):
- Registers in **every window** (offsets 000-01F): 000 EVENTS (bits 3-0 sticky: command,
  data-out, can-read-next, SCSI reset; bit 8 BUSY), 001 ACK, 002 MS (stops while paused), 003
  CTRL (bit 0: CD mode after the next HuCard download), 004 STATUS, 005 DREQ, 006 DATA (bit 15
  DM, bits 11-0 n, more than 2048: 2048; a byte every 3 clk_sys), 010-01D COMM (14 bytes; 13
  bit 7: fast seek, from the menu in S3, tied to 0 now).
- **Window 0**, 800-FFF: the 2 KB buffer (one byte per word), streamed into the SCSI FIFO on
  clk_sys. **Window 1**, 020-FFF: 4,064 words of block RAM for the tables of the drive (below).
  Other offsets of window 0 and windows 2 and up: read 0, writes ignored.
- Clock domains: registers, events and the ms counter on the falling edge of the QNICE clock;
  the requests and the stream on clk_sys; toggles through two flip-flops (ASYNC_REG) both ways,
  data stable by the protocol (BUSY). A request at the clock of a core reset is acknowledged, so
  BUSY never sticks (a bug the reset sweep of the bench found). S3: set_max_delay
  -datapath_only for the crossings in CORE.xdc.
- Bench `sim/tb_cd_link.sv` (`run_cd_link.sh`): phases A-L and a reset sweep, **405 checks
  PASS**; `mutate_cd_link.sh`: **27 of 27 mutants caught** (sticky/ACK races, COMM timing,
  pause of the ms counter, BUSY, kinds, DM, clamp, stream length, resets, CD mode, 5 window
  faults).

**The CD unit** (`rtl/pce_core.sv`): pce_top with CD_UNIT 1, wired as upstream TurboGrafx16.sv
(hps_ext and ioctl replaced by cd_link); `xilinx/cd_fifo_xil.vhd`: the CD-DA, subcode and
SCSI FIFOs for Vivado (from the study). CD mode: `cd_en` is set at the end of a download when
CTRL bit 0 was set (the System Card), cleared by any other download or eject; the fork's
pce_top enables the unit with CD_EN (upstream: always), so a HuCard sees a console without it.
- Memory (the study's map): **CD RAM 64 KB + Super CD RAM 192 KB in the SDRAM** at byte address
  {001, cd_ram_a} = 0x600000-0x63FFFF (bank 0, above the HuCard), through the ROM read slot of
  the controller (pce_top gates ROM_RD with the CD RAM select) and its CPU write port with byte
  masks; **ADPCM RAM 64 KB in block RAM** (upstream dpram 128K x 4 in cd.vhd).
- The brief assumed DQML/DQMH always 00: the P2 controller already writes bytes (`rq_b`, the
  masks from rq_a[0] at the write command, 350e87d). S2 proves it on the CD RAM map:
  `tb_sdram.sv` RAM_LO 0x600000, 256 KB: seeds 1, 2, 3 on the fast board **PASS** (13,239 /
  12,026 / 13,917 CPU cycles, 1,040 / 879 / 1,017 byte writes; rd_rdy waits 146 / 152 / 149
  clk, the longest 6: the slot timing holds); `mutate_sdram.py` **20 of 20** (byte masks
  swapped, no masks among them), the controls PASS.
- **SDRAM bandwidth: no new traffic.** The CD RAMs take the CPU's ROM slot (a CPU cycle reads
  either the HuCard/System Card or a CD RAM), the ADPCM RAM and the FIFOs are block RAM; the
  controller's slots are those of P2.
- Audio: ADPCM through upstream's IIR filter, mixed as upstream (CD-DA + PSG + ADPCM, the boost
  options off).
- **Pause stops the CD unit** (fork bc39956): cd.vhd PAUSE port: the SCSI phases and their
  delays (SCSI.vhd CE), the ADPCM RAM slots and DMA, the MSM5205 clock, CD-DA, subcode and fader
  stop and go on where they stopped; commands, statuses and data of the drive are still taken.
  Bench `sim/tb_cd_pause.sv` (unit level): 10 checks PASS; `mutate_cd_pause.sh`: 4 of 5
  caught, the fifth (the ADPCM RAM slots ungated) is equivalent: the slots only serve the
  ADPCM, whose clock is gated. Fork ab799b8: initial values for four never-reset signals
  (simulation only: the ADPCM never played in xsim).
- Regressions: core alone with the CD unit (testcard, MB128 off) **52 checks PASS**; full path
  (main.vhd, the SDRAM chip model, the Shell's loader protocol) **66 checks PASS**; tb_keys
  **178 checks PASS** (its pce_core stub got the CD ports), mutate_keys 10 of 10; tb_bram_sd
  93 checks PASS, mutate_bram_sd 29 of 29; mutate_core.sh (33 mutants of the whole core bench, rerun on the S2 core): **10 caught, 0 missed** when these notes were written, the run goes on (sim/work/mut_all.txt). The mutate scripts now delete the log
  of an earlier run first (a compile error had shown an old PASS: found when the keys stub
  lacked the CD ports).

**Can read next** (the open question of S1): the CD unit raises CD_DATA_END when the SCSI FIFO
runs empty after the CPU's last ACK of a data-in phase; upstream passes it to hps_ext, and
Main_MiSTer (support/pcecd) sets can_read_next only on it. A READ6 of an audio track sends one
sector, the CPU never sees data, so MiSTer's drive stalls after it too. The Shell does the same:
**no change**; the drive test has that case (READ6 of LBA 0, an audio track).

**Paolo's decision 2026-12-06: the tables in cd_link** ("In FPGA memory"):
- Window 1 of cd_link holds TOC (020, 800 words), FX (340, 100), EXT (3A4, 1,536 = 384 x 4),
  the .cue line (9A4, 128) and the zero track (A24, 8): 2,572 words; S1's limits stay (99
  tracks, 384 extents). pce_cd_vars.asm: 2,667 -> **95 words**.
- **HEAP_SIZE 27,904** (RELEASE) and 4,864 (debug) again: the file browser holds (27,904 -
  259) / 7 = **3,949 entries** again (S1: 3,565; **+384**; 7 words per entry, the names are in
  the name store). Heap end 0xF8C0: 32 words below the stack (before S1: 127).
- Window rule (pce_cd.asm, header): the routines the Shell calls (CD_INIT, CD_EJECT, CD_EJECTL,
  CD_OFF, CD_MOUNT, CD_SERVICE) save M2M$RAMROM_DEV and _4KWIN, select cd_link and restore both
  on every way out; inside the drive window 1 is selected (CD_SELDEV); only the buffer writes
  select window 0 (CD_SELBUF: CD_READF, the subcode Q, REQUEST SENSE, GETDIRINFO) and window 1
  right after. CD_EJECT selects by itself (it runs after CD_BIOS has the HuCard device selected).
- Instructions (emulator, no test hooks; `pce_cd_test.py count`), before -> after:
  sector tick (32 KB clusters) mean 7,636 -> **7,655**, max 7,765 -> 7,785; 512-byte clusters
  interleaved mean 7,658 -> 7,681, max 8,254 -> 8,293 (an extent change: two more selects);
  READ6 with a seek 7,758 -> 7,778; mount of disc A (CD_PARSE) 99,426 -> **99,441** (+15:
  CD_EJECT); the 541 real cues mean 5,191,462, max 36,435,766 (+15 each); idle poll 53 -> 54.
- Block RAM: 4,096 x 16 for the tables (2 RAMB36; a 3,072-word table would take 1.5, see the
  decisions).
- Tests: the emulator has no devices, so the test build keeps M2M$RAMROM_DEV and _4KWIN in RAM
  (a copy of sysdef.asm) and **TB_BANK** shows in 0x7000-0x7FFF what they select (cd_link window
  0, window 1, or another device: poison everywhere, the registers too); the block RAM starts
  as poison (the Shell may restart without a new bitstream); the stubs of LI_COPY, CRTROM_CSR_W
  and HANDLE_CRTROM_M select their device. Before every call the testbed selects another
  device (0x0102, window 5) and after it checks that device and window are back (else a line
  WE: the run fails); inside CD_SERVICE the test build checks window 1 after every tick and
  every command (TB_CHK1). TB_BANK subtracts its own instructions from the counts (op CAL
  proves it: 9 -> 11 for two MOVEs). New op OFF (CD_OFF), and the mount test compares the
  tables after CD_MOUNT with CD_PARSE alone.
- Results after the move: synth 0 errors, seek 3,400 pairs 0 errors, mount 5 of 5 (and CD_OFF),
  drive 687 outputs equal, **cues 541 of 541**, count PASS, the other Shell tests PASS;
  **mutants 54 of 54** (21 new for the windows: a missing select, a missing restore, the
  buffer selected too early or never left). The first run caught 53: the drive could leave
  window 0 selected after GETDIRINFO without a visible fault in the test, until the TB_CHK1
  checks.

**The CD-ROM² system in xsim** (`sim/tb_cd_sys.sv`, `run_cd_sys.sh`): main.vhd on the full
path (the CD unit, cd_link, the SDRAM chip model behind the board model), the real System Card
(Super CD-ROM System 3.0, loaded with CTRL bit 0 set, as CD_BIOS does), RUN pressed every 1.6 s
until the first READ6. The bench is the QNICE side of CD_SERVICE register by register (a poll
per ms: EVENTS, MS, COMM, ACK; BUSY clear before every write; the sector into window 0, then
DATA); the drive is `cd_cosim.py` over two named pipes: the reference drive of the emulator
tests (pce_cd_ref.Drive, equal to pce_cd.asm in 687 outputs), the sectors from the .bin files.
`cd_sys_check.py` compares the CD RAM at the end (dumped from the chip model) with the sectors.
- **(b) the real System Card with A.III. - A Ressha de Ikou III** (BIN/CUE; data track 2 at LBA
  3590, the audio tracks only as sizes from members.json): after RUN the System Card asks the
  TOC (GETDIRINFO 0, 1 and 2 for tracks 1 and 2: 4-byte answers), reads the boot records
  (READ6 lba 3590 count 2), checks them and **accepts the disc: READ6 lba 3623 count 16**
  (IPLBLK 21h, IPLBLN 16) 15 ms after the status, at 1.7 s of simulated time. So statuses, data
  of 4 and 2,048 bytes (buffer, stream, SCSI FIFO, the CPU), can-read-next and the SCSI reset
  work on the full path with the real System Card. The run goes on to 6 s; cd_sys_check.py then
  compares the program in the CD RAM with records 33-48 (~/builds/pce/cd1-work/s2/sys_b/
  check.txt): **not seen when these notes were written**.
- **(a) the synthetic disc** (`make_cd_disc.py`: an audio track, a data track whose record 1
  holds the IPL header and the signature copied from the System Card, the program `cd_ipl.s`
  in record 2 that marks the CD RAM and reads 4 records with cd_read): the System Card reads the
  TOC and the boot records the same way, then resets the CD unit 3 ms after the status and
  reads nothing more: it **rejects the disc**. Header and signature are equal to A.III.'s (but
  IPLBLK); A.III.'s record 0 holds a Shift-JIS copyright text, the synthetic one a pattern.
  **Open:** what the System Card checks beyond the signature (a disassembly of the BIOS, or
  record 0 of a real disc in the work folder). The rerun dumps the screen every 500 ms
  (sys_a/cd_sys_*.png).
- Speed: about 40 ms of simulated time per minute of xsim (1 s in 25 minutes).

**Resources and timing** (OOC synthesis of main.vhd, `sim/synth_ooc.tcl`, xc7a200t-2, clk_sys
42.95 MHz, SDRAM 85.9 MHz, QNICE 50 MHz asynchronous):

| Part | LUT | FF | Block RAM | 
|---|---:|---:|---:|
| main (all) | 14,263 | 12,037 | 101 RAMB36 + 10 RAMB18 (106 tiles), 22 DSP |
| CD unit (cd.vhd: SCSI, ADPCM, MSM5205, FIFOs) | 876 | 615 | 19 RAMB36 + 1 RAMB18 |
| ADPCM IIR filter (pce_core) | 404 | 152 | 0 |
| cd_link | 141 | 358 | 2 RAMB36 (tables) + 1 RAMB18 (buffer) |

- Timing met on every clock: WNS clk_main +8.427, clk_sdram +8.114, clk_qnice +7.493 ns, WHS
  +0.156; 0 failing endpoints. The study estimated cd_link at 400-600 LUT and 5.5 BRAM (with a
  ring buffer); the CD unit at 1,005 LUT and 21.5 BRAM.
- For the R6 build (S3), from P3 `main-e031271e` (214 tiles, 29,324 LUT, 68 DSP): about
  **236 BRAM tiles of 365 (65 %)** and about 30.8k LUT (23 %).

### Decisions to review (S2)

1. The tables of the drive in a 4,096 x 16 block RAM (2 RAMB36) for 2,572 words: a 3,072-word
   RAM would take 1.5 RAMB36 but needs an address check; kept the plain 12-bit offset.
2. The registers of cd_link answer in every window, so the drive never switches windows to
   poll; window 1's table starts at 020.
3. The CD RAMs share the CPU's ROM slot in the SDRAM (no new slot), as upstream's single
   SDRAM port does; ADPCM RAM in block RAM (16 RAMB36) instead of SDRAM.
4. The CD unit runs only in CD mode (CTRL bit 0 at the end of the System Card download); any
   other download or an eject turns it off. Upstream keeps it on with a HuCard.
5. Pause stops the whole CD unit, the SCSI timers too; cd_link still takes statuses and data
   (the Shell's ticks stop anyway: the ms counter stops).
6. The fast-seek bit (COMM byte 13 bit 7) is 0 until the menu line of S3.
7. mutate_cd_pause's dram_slots_ungated is equivalent (see above), like P3's mb_we_any_drive.

### Not verified (S2)

- Everything on hardware: the crossings of cd_link (no xdc constraints yet), the SDRAM byte
  writes on the real chip, the CD unit's audio.
- The real pce_cd.asm against the HDL: the system bench runs the reference drive (checked
  against pce_cd.asm in the emulator), with the QNICE register protocol written as
  CD_SERVICE does it; the SD card latency is not there (sectors come at the ticks of the
  model).
- ADPCM and CD-DA playback: no bench plays them (the ADPCM only in the unit-level pause bench).
- Timing: OOC synthesis only; the full R6 build is S3.
- The System Card's cd_read and a program from the disc running: bench (a) is rejected
  (above), bench (b) stops being watched at the program load.

### Next: S3 (integration)

- CORE.xdc: set_max_delay -datapath_only for the cd_link crossings (toggles and their data).
- PREP_LOAD_IMAGE and FILTER_FILES for .cue, UNLOAD_CRTROM (CD_EJECTL), CD_OFF when a HuCard
  or SGX card is loaded, the shell.asm patch (R6 = 0xFFFF: handled, nothing copied; marked
  M2M-UPSTREAM), the menu line (fast seek: COMM byte 13 bit 7) and the settings version, log
  stubs for CD_MOUNT, CD_OFF and CD_EJECTL in pce_callbacks_test.py, Help and README, the one
  R6 build, the SD folder and the hardware list.
- The hardware tests: the System Card boot, a data-only game, CD-DA, ADPCM, a pause in the
  middle of each, the browser with a full folder.

### S3: integration (2026-12-06; done, build `main-69155f29`)

**The Shell side** (`fd795c7`): FILTER_FILES and PREP_LOAD_IMAGE for `.cue` (CD_MOUNT, then the
System Card `/pce/cd_bios.rom` through its own loader device C_DEV_PCE_SYSCARD 0x0106), the
handled-load patch in shell.asm (R8 = 0xFFFF, M2M-UPSTREAM), UNLOAD_CRTROM -> CD_EJECTL, CD_OFF
when a HuCard or SuperGrafx card loads, the CSR STATUS of cd_link follows the disc, LOAD_TIMING
from C64MEGA65 `a4d9d53c` (marks around the System Card copy; LT_WAIT instead of HM_NET_WAIT),
the lines "CD-ROM:%s" and "CD fast seek", Help page 3 of 4. Tests, mutants and instruction
counts in its commit message (Shell ROM 23,393 -> 23,956 of 28,672 words; the TB_C1 borrow fix).
`2eaa318`: two window mutants (win_init_no_restore, win_eject_no_restore) had stale patterns
after S3 put CD_CSRIDLE before the restore; fixed: **pce_cd_test.py mutants 68 of 68**.

**The jobs of S2, ended:**
- **Bench (b)** (PID 1794000; A.III. with the real Super CD-ROM System 3.0; 6,000 ms simulated in
  8,986 s, ended 12:02): the bench's own check PASS (1 check). Its wrapper printed FAIL with
  one error, "the System Card never read the IPL record": a bug of cd_sys_check.py, which looked
  for a READ6 that starts at record 1, while the System Card reads records 0 and 1 with one
  READ6 of 2 (fork A fixed the line in its working copy). **Checked by hand**
  (`~/builds/pce/cd1-work/s3/handcheck/check_b.py`, which reads the .bin itself): the CD RAM
  dump (262,144 bytes) holds at 00000 the 32,768 bytes of records 33-48 (IPLBLK 33, IPLBLN 16,
  IPLSTA 4000, MPR2 00): **0 bytes differ**, MD5 c755b09e96b332f657e37d4d324d62ac on both
  sides; 11 READ6 (3590 x2 at 1,135 ms, 3623 x16 at 1,698 ms, then 4323 x4, 4867 x14, 4881 x14,
  4895 x14, 4909 x14, 4937 x14, 3975 x4, 4951 x1, 4985 x4); 97 of the 101 sectors asked were
  served, in order (the last READ6, at 5,862 ms, was still running at 6,000 ms).
- **Bench (a) rerun** (PID 1794514, the synthetic disc; ended 11:41): FAIL as in S2: two READ6
  of records 0-1 (150 x2, twice), then no READ6 of the program: the System Card rejects the
  disc. Fork A's task (below).
- **mutate_core.sh** (PID 1712292, ended 15:10): **25 of 25 mutants caught, 8 controls ok**
  (copy: `~/builds/pce/cd1-work/s3/mut_all_s2.txt`).

**Task 4, the real Shell code against the HDL** (`tests/pce_cd_replay.py`, `2d62aaf`,
`ab6e633`): bench (b)'s cosim.log replayed through the reference drive (it must give the log
again) and through the real pce_cd.asm in the emulator (it must give the same outputs). The
whole log: **16 commands, 116 outputs, 97 sectors, 87 can-read-next events placed; step 1: 0
errors; step 2: 0 errors in both layouts** (32 KB clusters contiguous; 4 KB clusters, 2 to 4
pieces per file); 21 s. Controls (REPLAY_MUTANTS=1): the log with one sector byte changed is
caught; 11 of 14 drive mutants are caught; the other 3 need what the A.III. boot does not do (a
read across a track end, a READ6 of 120 sectors at the current LBA, a seek of exactly 644
sectors). A.III. in 512-byte clusters cut into chunks of 8-40 clusters needs more than 384
extents: "too fragmented", as S1 decided.

**The HDL patch** (applied at 15:11 by `~/builds/pce/cd1-work/s3/hdl_patch/apply_s3.sh`; that
folder also holds unrelated files of the shared scratch: only hdl/, the edit_/fix_/apply_
scripts, ooc*.sh/tcl, mut_cdl_csr.txt, pce_menu_check.py.full and CORE-R6.xpr.before are S3's):
- `edit_hdl_s3.py <repo>`: globals.vhd (C_DEV_PCE_SYSCARD 0x0106; C_CRTROMS_MAN gets
  C_DEV_PCE_CDLINK, NUM 3), mega65.vhd (qnice_load_dev 0 to 2, the SYSCARD decode),
  pce_load.vhd (3 devices, device 2 loads the PCE slot; START of one idles the others),
  pce_cd_link.vhd (CSR window 0xFFFF: STATUS bits 3-0 at 000, r/w, cleared by the QNICE reset;
  the registers 000-01F answer in every window but 0xFFFF). Dry run at 13:10 on copies of the
  current files: the same result as the tested copy.
- `edit_tb_cdl.py <repo>`: tb_cd_link test M (the CSR); new tb_pce_load.sv, run_pce_load.sh,
  mutate_pce_load.sh; mutate_cd_link.sh with 5 CSR mutants.
- Results on the copy: tb_cd_link **417 checks PASS, 5 of 5 CSR mutants**; tb_pce_load **19
  checks PASS, 5 of 5 mutants**.
- **Out of context** (study-vivado.sh): main with the CSR **14,288 LUT, 12,041 FF, 106 BRAM
  tiles, 22 DSP**, WNS +5.760, WHS +0.156; pce_cd_link 166 LUT, 362 FF, 2 RAMB36 + 1 RAMB18;
  pce_load 123 -> **132 LUT**, 252 -> **283 FF**, WNS +7.099 -> +7.617. **mega65_core** (mega65.vhd
  with main, pce_load, the mount buffers, clk.vhd, video_filters; `ooc_m65.tcl`): **14,528 LUT,
  12,326 FF, 139 BRAM tiles, 22 DSP**; no RAM inference warning. The xdc lines of cd_link, with
  the clock names of the full design: every pattern matches (s_req_s1 1 pin, s_ctrl_s1 1,
  s_kind 2, s_val 16, q_ev_s1 4, q_ack_s1 1, q_pause_s1 1, comm_q 97 of 112 bits, the rest
  constant); the cd_link crossings get the 8 ns (s_comm -> comm_q: slack +7.197 of 8.000). The
  other qnice_clk/main_clk paths that fail in this flow are the XPM CDC cells of pce_load and
  pce_bram_sd, whose own constraints need the clocks before synthesis (the project flow has
  them; P2B met timing with the same cells): the routed report of the build decides.

**Applied and committed with it:** CORE-R6.xpr (+7 files it lacked: arcade.sv, CEGen.vhd,
cd_fifo_xil.vhd, MSM5205.vhd, SCSI.vhd, cd.vhd, pce_cd_link.vhd, by xilinx/update_xpr.sh),
CORE.xdc (the cd_link lines), pce_menu_check.py (C_CRTROMS_MAN with the CD-ROM line),
**MENU_HEAP_SIZE 2,304 -> 2,320** (menu_test.py run failed with 169 words of headroom, it wants
180; now 185; HEAP_SIZE 27,904 -> 27,888: the file browser keeps **3,947** entries, was 3,949),
and the **MSM5205 fix** (fork `9e8404e`, Paolo's decision; below).
- Regressions after the patch, all PASS: tb_cd_link **417 checks**, mutate_cd_link **32 of 32**;
  tb_pce_load **19 checks**, mutate_pce_load **5 of 5**; tb_keys **178 checks**; tb_bram_sd **93
  checks**; the core alone **52 checks**; the full path (main.vhd, pce_load with three devices,
  the SDRAM chip model, the Shell's loader protocol) **66 checks**; pce_menu_check PASS;
  menu_test.py run ALL TESTS PASSED; the Shell suites (pce_bram_auto, bram_writeback,
  callbacks, hucard_load, bankdepth, browse_nav, hidden_redraw, loadcopy, loadtime,
  mount_reject, next_disk, remount, rosm_save, saving_text, typematic) PASS, pce_cd_test mount
  10 cases PASS, strrom_test only its P1 failures (C64 entries); make_rom: Shell ROM **23,957**
  of 28,672 words (+1: the third entry of the CRT/ROM tables).

**Bench (a) and the ADPCM bench** (fork A, `136667d`; checked by hand):
- Bench (a) **PASS**: the System Card compares record 0 with 1,237 bytes of its own ($DAE1,
  then 74 zero bytes; upstream's listing lines 170-235); make_cd_disc.py copies them from the
  System Card given on its command line into the disc it writes into the work folder (no byte
  of the card in git). The card loads the program (32 KB equal), the program runs (A5 5A), its
  cd_read of records 40-43 has 0 bytes wrong. 1,600 ms in 56 min: the cheap regression.
- **ADPCM bench**: ad_trans of 8,192 nibbles (a 300 Hz - 3 kHz sweep, then pseudo-random data)
  from the disc through cd_link and the CD unit, ad_play at rate 14; adpcm_check.py decodes the
  disc on its own. Before the fix: 2 errors, 516 samples wrong from 28 sums beyond +-4095 (the
  clamp of upstream's MSM5205.vhd); everything else right. **With the fix** (run on a copy of the
  tree while mutate_core ran; its MSM5205.vhd is byte for byte the fork commit): **PASS, all
  8,192 samples equal**, 16,044.0 Hz (programmed 16,043.75), AD_S = SOUT x 1023/1024, silence
  before, correlation 0.975 with main's audio; tb 3 checks PASS; cd_sys_check PASS (marker AD).
  The control ADPCM_REF=upstream (the reference with the upstream clamp) **FAILs** on the fixed
  output (516 differ), as it must. 2,416 ms in 58 min.
- **ADPCM not verified** (open, not for this build): repeat, ad_cplay streaming, the half-way
  IRQ, ad_read, the fade, rates other than 14; and CD-DA (CD2).

**SD folder, staged** in `~/builds/pce/cd1-work/sd_stage/pce/` (moves into the build folder):
cd_bios.rom (262,144 bytes, MD5 38179df8f4ac870017db21ebcbf53114), cd/ (A.III., Shin Megami
Tensei, Juuouki Rev 5, Akumajou Dracula X, with cd/README.txt), games/ (the P2B games with the
README of checkpoint e031271e), browse/ (full/ 3,946 and over/ 3,947 empty .pce files, with
browse/README.txt), README.txt. The build adds the settings file, bram.sav, mb128.sav and test/.

### The P3 build `main-69155f29` (2026-12-06, 16:08 to 16:19)

From `69155f2` (fork `9e8404e`), a clean tree, through `~/builds/study-vivado.sh
~/builds/pce/build.sh` (log `~/builds/pce/build-69155f2.log`): check_units 140 design units, no
name used twice; no RAM built of flip-flops (Synth 8-4767: 0); no unconnected VHDL input with a
non-zero default; **timing met at the first pass, no re-roll**. Bitstream
`~/builds/pce/main-69155f29/pce-main-69155f29-r6.bit`.

| | P2B `main-6c06b264` | P3 1-3 `main-e031271e` | S2 estimate | **P3 `main-69155f29`** | vs e031271e |
|---|---|---|---|---|---|
| Slice LUTs | 28,940 | 29,324 | about 30,800 | **31,051** (23.2 %) | +1,727 |
| Registers | 24,760 | 24,983 | | **26,161** (9.8 %) | +1,178 |
| BRAM tiles | 150 | 214 | about 236 | **236** (64.7 %) | +22 |
| DSP | 67 | 68 | | **78** (10.5 %) | +10 |
| WNS | +0.428 | +0.376 | | **+0.171** (qnice_clk) | -0.205 |
| WHS | +0.036 | +0.010 | | **+0.036** | +0.026 |

- **Against the S2 estimate:** BRAM as estimated, LUTs 0.8 % above. The 10 DSPs: 7 for the
  ADPCM filter of pce_core.sv (IIR_filter with 6 taps; the DSP table of synthesis: IIR_filter
  4 -> 5, iir_filter_tap 12 -> 18) and 3 in the CD unit (cd.vhd); before S3 the CD unit had no
  output and synthesis dropped both.
- **Per clock:** clk +2.852, hdmi_clk +2.203, hr_clk +0.920, main_clk +3.199, **qnice_clk
  +0.171**, sdram_clk +3.642, hr_rwds +0.377, audio, sdcard: large; hold all at least +0.036.
- **The worst path is not the CD:** qnice_clk's half cycle (rise to fall, 10 ns) from the QNICE
  CPU's ADDR_Bus_reg[10] to the address pins of the file browser's name store (fb_names_ram,
  0 logic levels, 8.835 of 9.214 ns route). The same kind of path was the worst of e031271e
  (ADDR_Bus to the MB128 mount buffer, +0.413); P2B's worst qnice_clk path had +0.714. The
  QNICE address bus reaches more block RAMs on a fuller chip at each stage: **the margin
  shrinks** (decision 38).
- **The cd_link constraints (CORE.xdc), checked in the routed report:** no "No valid object"
  and no Vivado 12-* warning in synthesis or implementation; every cd_link crossing is
  reported with "MaxDelay Path 8.000ns -datapath_only": qnice_clk -> main_clk worst **+6.693**
  (ctrl -> s_ctrl_s1, 1.232 ns), the s_val and s_req lines +6.821 to +6.991; main_clk ->
  qnice_clk worst **+4.237** (the framework's main_pause synchroniser
  i_qnice2main/syncstages_ff_reg[3][1] -> q_pause_s1, the worst path of that pair), s_comm ->
  comm_q +6.453 and more. Both pairs (qnice_clk -> main_clk WNS +3.815, main_clk -> qnice_clk
  +4.237) have no hold check at all: every path between the two clocks is datapath-only, so
  no cd_link path is timed by the 50 / 42.95 MHz edge relation. check_timing as in e031271e
  (no unconstrained internal endpoint; the framework's 29 inputs and 58 outputs without
  delays); routed: 55,907 nets, 0 errors.

**The SD folder** `~/builds/pce/main-69155f29/sd/pce/` (`~/builds/pce/cd1-work/s3/sd_merge.sh`):
7,995 files, 805 MB. From the build: pcemega65-P3.cfg, bram.sav (formatted), **mb128.sav**
(131,072 bytes of 00h), test/ (the test HuCards with the 6-button, Turbo Tap and MB128 rows,
the sf2card files, test.sav, wrong_size.sav, **mb128_count5.sav**). Staged: README.txt,
**cd_bios.rom** (262,144 bytes, MD5 38179df8f4ac870017db21ebcbf53114), cd/ (778 MB: a3 36 MB,
shin_megami_tensei 145 MB, juuouki 100 MB, dracula_x 497 MB, cd/README.txt), games/ (17 MB, the
P2B HuCards, SF2' for the 6 buttons), browse/ (full/ 3,946 and over/ 3,947 empty .pce files),
test/README.txt. `~/builds/pce/main-69155f29/sd/MD5SUMS`: 101 files (browse/ left out); the
discs equal the staged copies. Every file the test list names is there.

## Hardware test list (P3 with CD1, build main-69155f29)

Setup (the SD card in before loading the core). The new `sd/pce` (about 800 MB: four discs)
holds the settings file pcemega65-P3.cfg (FFh: new, older ones are not read), **bram.sav**
(formatted), **mb128.sav** (131,072 bytes of 00h), **cd_bios.rom** (the Super CD-ROM System 3.0,
Japan, 262,144 bytes), test/ (the test HuCards, the sf2card files, test.sav, wrong_size.sav,
mb128_count5.sav: test/README.txt), games/ (the HuCards of P2B), cd/ (four Japanese discs as
Redump BIN/CUE folders: cd/README.txt) and browse/ (two folders at the limit of the file
browser: browse/README.txt). The copy overwrites bram.sav and mb128.sav: once they hold saves
you want to keep, copy the rest without them.

```
rm -rf /tmp/pce && scp -r 'nasone:builds/pce/main-69155f29/sd/pce' /tmp/ && mkdir -p /media/flag/MEGA65FDISK/pce && cp -r /tmp/pce/* /media/flag/MEGA65FDISK/pce/
scp 'nasone:builds/pce/main-69155f29/pce-main-69155f29-r6.bit' /tmp/ && m65 -q /tmp/pce-main-69155f29-r6.bit
```

This build shows a box **"Load time"** after every load from the menu: `total` (the whole
load), `copy` (the copy loop) in milliseconds, `bytes`, and "Return: continue". For a disc,
`total` is the whole mount (the .cue, the maps of its files and the System Card) and `copy` and
`bytes` are those of the System Card. Return closes the box. Please note the three numbers
where a step asks for them.

**Start and menu**

1. **Start:** the welcome screen says "PC Engine for MEGA65 P3". The drive LED is green for a
   moment (bram.sav and mb128.sav are mounted). Menu: "HuCard", "SuperGrafx", the new
   **"CD-ROM"** (empty), "Backup RAM: bram.sav", "MB128 file: mb128.sav", ..., "6-button pad:
   Auto" (a submenu Off / Auto / On), "Turbo Tap", "MB128" (off), the new **"CD fast seek"**
   (off), "Flip joystick ports", "Pause when menu open". Help has **4 pages**: 1 the keys
   (Space = Select, Return = Run, X = I, Z = II, the 6-button rows), 2 the backup RAM and the
   MB128, **3 the CD-ROM** ("No CD music (CD-DA) yet: games run without it. No Arcade Card, no
   US discs."), 4 the menu keys.

**HuCards: load times and the 6-button pad (P3 parts 1 and 2)**

2. **SF2' with Auto:** "HuCard" -> `games/sf2/SF2 Champion Edition JP.pce`: the box "Load
   time": **total about 5,000 ms, bytes 2621440** (expected from the copy rate of about
   0.5 MB/s; please note total and copy). Return: the game starts. All six buttons work:
   Z X C = III II I, A S D = IV V VI.
3. **Two more load times:** `games/big/Bomberman 94 JP.pce` (1 MB): **total about 2,000 ms,
   bytes 1048576**; `games/small/Alien Crush US.pce` (256 KB): **about 500 ms, bytes 262144**.
   Please note both totals.
4. **Dragon's Curse with Auto** (`games/bram/Dragons Curse US.pce`): its menus no longer jump
   (no four directions held); X = I, Z = II, C A S D do nothing.
5. **On, then Off:** "6-button pad" -> On: Dragon's Curse misbehaves as in P2B (a real Avenue
   Pad 6 switched to 6 buttons does the same); -> Off: SF2' has only I and II. Back to Auto.

**MB128 (P3 part 3)**

6. **MB128 rows:** "MB128" on, "HuCard" -> `test/testcard.pce`: **MB128 green, MB128 COUNT
   0001 yellow**. Wait until the drive LED is off (a few seconds), reset the core: **COUNT 0002
   green**.
7. **Power cycle:** switch off after the LED is off, on, load the core (`m65 -q` as above),
   "MB128" on, `test/testcard.pce`: **COUNT 0003 green**.
8. **"MB128" off:** rows 23 and 24 show no block.
9. **The line "MB128 file":** "MB128" on, mount `test/mb128_count5.sav` (the PC Engine
   restarts): **COUNT 0006 green** (it saves into that file). `test/wrong_size.sav` is refused
   with "An MB128 file has exactly 131072 bytes.". Space on the line: `<Not saved>`, no more
   saves. Mount `mb128.sav` again.

**CD-ROM (CD1)**

10. **The first disc, A.III.:** "CD-ROM" -> `cd/a3/A.III. - A Ressha de Ikou III
    (Japan).cue`. The box "Load time": **total about 1,000 ms, copy about 500 ms, bytes
    262144** (the System Card); please note total and copy. Return: the title screen of the
    **Super CD-ROM2 System Ver. 3.00** ("PUSH RUN BUTTON"). The line CD-ROM shows the .cue;
    the lines HuCard and SuperGrafx are empty (the System Card took the HuCard's place).
    Return (Run): the System Card reads the disc and **A.III. starts** (its title, then the
    game). Music that comes from the CD (CD-DA) is silent; the PC Engine's own sound (PSG)
    and ADPCM sounds play. (A.III. also takes a mouse, which this core does not have: the pad
    is enough.)
11. **Shin Megami Tensei** (`cd/shin_megami_tensei/`, Super CD-ROM2): mount (note total), Run:
    the game starts; its intro and menus use ADPCM: **voices and effects play**, CD music is
    silent. Please note which sounds play and which are missing.
12. **Juuouki** (`cd/juuouki/`, a CD-ROM2 disc of 1989, Rev 5): it starts with the 3.0 card
    (backward compatible); the voices of the game (ADPCM) play. Play the first stage.
13. **Akumajou Dracula X** (`cd/dracula_x/`, Super CD-ROM2): the game starts and runs through a
    few stages: every stage is a load from the disc (seeks). Voices that are ADPCM play; the
    music and the spoken scenes on CD audio tracks are silent. Please note whether any load
    hangs.
14. **CD fast seek:** switch it on and load a stage of Dracula X again: the loads may be a
    little shorter, nothing else changes; switch it off.
15. **Pause in the middle:** "Pause when menu open" on. During an ADPCM voice and during a
    stage load of Dracula X, open the menu (Help) for a few seconds and close it: the game goes
    on where it was, the voice or the load finishes, no hang, no noise.
16. **Eject and switch:** Space on the line CD-ROM: the line is empty (the System Card sees an
    empty drive: note what it shows). Then "HuCard" -> `games/small/Alien Crush US.pce`: the
    box (about 500 ms), the game runs; the line CD-ROM stays empty. Then "CD-ROM" -> A.III.
    again: the box, the System Card, Run: A.III. starts; the line HuCard is empty again.
17. **A HuCard turns the CD-ROM off:** while A.III. runs, "SuperGrafx" ->
    `games/sgx/Aldynes.sgx`: the line CD-ROM becomes empty and Aldynes runs.
18. **Saves of a CD game:** in A.III. or Shin Megami Tensei save a game (the System Card keeps
    saves in the backup RAM, bram.sav): the LED goes yellow and off. Switch off and on, load
    the core, mount the disc again: the game finds the save. `games/tools/BRAMTool.pce` lists
    the file of the game. If a game offers the MB128 for its saves ("MB128" on), try that too
    and note which game offers it.

**The file browser at its limit**

19. **Full folder:** "HuCard" -> `browse/full/`: after a moment the list shows ".." and
    `Full 0001.pce` .. `Full 3946.pce` (3,947 entries: the most the browser keeps), **no
    warning**; the last entry is `Full 3946.pce`. Leave with Run/Stop.
20. **One too many:** "HuCard" -> `browse/over/`: the warning "This directory contains more
    files than this core is able to load into memory. ... If you continue by pressing SPACE, be
    aware that random files will be missing."; Space: the list, **one of the 3,947 files
    missing** (3,946 shown). Leave with Run/Stop.
21. **Only .cue counts on the CD line:** "CD-ROM" -> `browse/over/`: only ".." (the .pce files
    are not shown and take no room), **no warning**. Then mount A.III. from `cd/a3/`: it starts
    as in step 10 (the drive's tables are not in the browser's memory).

**No regression (P2B)**

22. `test/testcard.pce` with "Backup RAM" -> `test/test.sav`: BACKUP RAM green, BOOT COUNT
    counts up; Bomberman 93 (`games/bram`) with "Turbo Tap" on: players 1 and 2; a SuperGrafx
    game (`games/sgx`); Space on the line HuCard ejects it. "Backup RAM" -> `bram.sav` at the
    end.

## Decisions to review (P3 and CD1: the one list; the recommended option was taken each time)

**P3 parts 1-3** (details in "Decisions to review" above)
1. "MB128" off at the start, as upstream.
2. mb128.sav mounted at the start whether "MB128" is on or off.
3. Block RAM for the MB128 and its mount buffer (64 tiles).
4. Byte order of mb128.sav: the MiSTer layout.
5. The PC Engine held in reset while mb128.sav loads (about 0.6 s).
6. "6-button pad: Auto" = exactly 2.5 MB (ROM_SZ 280h).
7. Parts 1 and 3 in one commit.
8. MENU_HEAP_SIZE 2,304.
9. No change of the HuCard loader (it is already the sector copy).

**CD1 S1** (the Shell drive)
10. The System Card file is `/pce/cd_bios.rom` (MiSTer's name), 262,144 bytes or 262,656 with a
    512-byte header; the Japanese Super CD-ROM System 3.0; loaded again at every mount. US
    cards need the region (CD3).
11. At most 384 extents for all files of a disc: a contiguous copy needs one per file; a more
    fragmented disc is refused ("The files of the disc are too fragmented: copy them again.").
12. The .cue parser refuses what MiSTer leaves undefined (a FILE that is not BINARY, track
    modes other than AUDIO, MODE1/2352, MODE1/2048, an INDEX before any FILE, no track, more
    than 99 files); as MiSTer only spaces are skipped at the start of a line, 127 characters
    per line.
13. All pending events in one poll, in the order command, data-out, can-read-next, reset.
14. An SD read error or a sector beyond the map is counted (CDV_ERRS) and the sector is sent
    anyway (no eject, no error status).
15. A new SD card while a disc is in the drive ejects the disc (the CD mode stays).
16. CD1 audio: PLAY moves 1 + CDDAFirst sectors per tick without data; states and statuses as
    MiSTer (the music itself is CD2).
17. mb_we_any_drive (P3) is an equivalent mutant.
    (S1's decision 2, the tables in QNICE RAM, was replaced by Paolo's decision of 2026-12-06:
    the tables are in window 1 of cd_link.)

**CD1 S2** (the HDL)
18. The drive's tables in a 4,096 x 16 block RAM (2 RAMB36) for 2,572 words, not a 3,072-word
    RAM with an address check.
19. The registers of cd_link answer in every window (S3: every window except the CSR window
    0xFFFF), so the drive never switches windows to poll; window 1's table starts at 020.
20. The CD RAMs share the CPU's ROM slot in the SDRAM (no new slot, as upstream's single SDRAM
    port); the ADPCM RAM in block RAM (16 RAMB36) instead of the SDRAM.
21. The CD unit runs only in CD mode (CTRL bit 0, set at the end of the System Card download);
    any other download or an eject turns it off. Upstream keeps it on with a HuCard.
22. Pause stops the whole CD unit, the SCSI timers too; cd_link still takes statuses and data.
23. The fast-seek bit (COMM byte 13 bit 7) comes from the menu line "CD fast seek" (S3; off at
    the start).
24. mutate_cd_pause's dram_slots_ungated is an equivalent mutant.

**CD1 S3** (the integration)
25. The System Card loads through its own loader device C_DEV_PCE_SYSCARD 0x0106 (a third
    device of pce_load into the PCE ROM slot), not through the HuCard device: the line HuCard
    never shows the System Card as a HuCard. Starting any of the three downloads idles the
    other two, so a disc mount empties the lines HuCard and SuperGrafx.
26. The line CD-ROM gets its state from a CSR window 0xFFFF of cd_link (STATUS bits 3-0), so
    the framework's CRT/ROM manager handles it like the HuCard lines.
27. The handled-load value (M2M-UPSTREAM in shell.asm): R8 = 0xFFFF from PREP_LOAD_IMAGE for a
    CRT/ROM means "loaded by the core": OK, image type 0, nothing copied, the CSR untouched.
    For a drive 0xFFFF stays an error code.
28. A HuCard or SuperGrafx card that is accepted turns the CD-ROM off (CD_OFF, the line CD-ROM
    empty); Space on the line CD-ROM ejects (CD_EJECTL; the System Card sees an empty drive).
29. CORE_VERSION stays "P3": the settings file of P3 is new anyway; the copy of the SD folder
    overwrites the one of the checkpoint e031271e (whose menu had fewer lines).
30. LOAD_TIMING is on in this test build (Paolo's rule): the box after every load from the
    menu, Return each time. A release leaves it out (one #define in m2m-rom.asm).
31. LT_WAIT (Return pressed and released, HANDLE_IO meanwhile) instead of HM_NET_WAIT of the
    C64 netshare branch, which this framework does not have.
32. mount_reject's handled_for_drives mutant is argued equivalent (a disk image never reaches
    the handled path).
33. CORE.xdc: set_max_delay 8 -datapath_only for the cd_link crossings, the M2M convention,
    not set_clock_groups -asynchronous (which would hide every other path between the clocks).
34. Task 4 is a replay of bench (b)'s log through the real pce_cd.asm, not a co-simulation; the
    log has no can-read-next events, so the replay places one 1 ms before each following
    sector. A.III. in 512-byte clusters cut into chunks of 8-40 clusters exceeds the 384
    extents (decision 11): the replay uses 4 KB clusters with 2 to 4 pieces per file.
35. The SD folder: four Japanese discs picked from the approved CD collection (A.III., Shin
    Megami Tensei, Juuouki Rev 5, Akumajou Dracula X); the browser folders hold empty files.
36. MENU_HEAP_SIZE 2,304 -> 2,320 (HEAP_SIZE 27,904 -> 27,888, debug 4,864 -> 4,848): the third
    CRT/ROM line (the CD-ROM, decision 26) needs one more "%s" slot of 26 words, and
    menu_test.py wants 180 words of headroom (now 185). The file browser keeps 3,947 entries
    instead of 3,949. The other way, using 16 of the 32 free words below the stack, would need
    the framework's menu_test.py (HEAP_TOTAL 30,208) changed.
37. **Paolo's decision (2026-12-06): the MSM5205 clamp is fixed in our fork** (fork `9e8404e`;
    no upstream report). Upstream's rtl/cd/MSM5205.vhd clamps on bits 12 and 11 of the sum only,
    so a sum beyond +-4095 lands on the other rail (a full-scale click); the fork saturates on
    the true sign (bit 15; the sum stays within +-4957). Found by the ADPCM bench of S3 (516 of
    8,192 samples wrong, from 28 sums beyond +-4095). Out of context 115 -> 125 LUT, 32 -> 35 FF.
38. The build met timing at the first pass with WNS +0.171 ns: accepted as it is. The worst
    path is the framework's (the QNICE address bus to the file browser's name store, a half
    cycle of qnice_clk), and its margin shrinks with each block RAM on the QNICE bus (P2B
    +0.714, e031271e +0.413, now +0.171). A fix (a register or a copy of the address for the
    name store, or a placement block) waits until a build misses; build.sh re-rolls a miss of
    up to 0.3 ns.

## What is not verified (P3 with CD1)

- **Everything on the board:** the whole test list above.
- **The real Shell drive against the HDL** only as a replay of bench (b)'s log (task 4), not a
  co-simulation: the SD card's latency is not in it (the sectors come at the ticks of the
  model), and it covers the A.III. boot (READ6, TEST UNIT READY, GETDIRINFO); 3 drive mutants
  need paths that boot does not take (pce_cd_test.py catches all 68).
- **The System Card through pce_load device 2 on the full path:** the system benches load the
  System Card through main.vhd's ioctl directly; device 2 is checked by tb_pce_load (unit, 19
  checks, 5 mutants), the full-path bench runs devices 0 and 1 (66 checks). The decode of
  0x0106 in mega65.vhd is in no bench (like the MB128 mount buffer in P3): the first disc mount
  on the board tests it.
- **The CSR window of cd_link under the real Shell:** CRTROM_MLST_GET polls it on the board; the
  emulator models it (TB_BANK) and tb_cd_link test M checks the HDL.
- **CD-DA** (CD2), **the Arcade Card and US discs** (CD3); **ADPCM** repeat, ad_cplay streaming,
  the half-way IRQ, ad_read, the fade and rates other than 14.
- **The browser at 3,947 entries:** heap arithmetic; steps 19-20 check it.
- **Load times:** the expected numbers in the list are estimates; the box shows the real ones.
- **The MB128 with a CD game:** no CD game ran with the MB128 in xsim (step 18 asks Paolo).
