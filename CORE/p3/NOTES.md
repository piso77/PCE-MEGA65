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
- The fork CORE/TurboGrafx16_MiSTer is not changed (still 350e87d): mb128.sv is its
  `rtl/mb128.sv` as it is; only its Xilinx RAM (`CORE/xilinx/dpram_difclk_xil.sv`) is new.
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
sets it to 2 s; the bench runs with a short one). **89 checks, PASS** (P2B: 39).
Mutants: 30 and a control (P2B: 17; 13 new for the MB128: any size, one request only, the LBA
not scaled, bytes or lanes swapped, no parking, no hold, LED never yellow, a write of any drive,
pending kept, no quiet time, level instead of edge, the reset ignored, port B without enable).
**Open:** the run was still going when these notes were written: the control passed and every
verdict so far was "caught" (24 lines, among them mb_any_size and mb_one_request), none missed;
the verdicts are in CORE/sim/work_bram_sd_mut/mut.txt.

### The whole core (tb_core.sv, run_core.sh) with the extended test HuCard

| Run | Result |
|---|---|
| Auto, the 2.5 MB card (+full +auto=1) | **53 checks PASS**: III-VI seen |
| Auto, the 512 KB card (+full +auto=1) | **53 checks PASS**: never the second half |
| FULLPATH (main.vhd, pce_bram_sd with two drives, vdrives, the Shell model) | **open**: check A passed (32 ok, 0 errors), the run was still going |
| MB128 on, a file with a record of count 5 loaded through the bk port (control_mb128_file) | **PASS**: the card found it and wrote count 6 (MB128 COUNT green) |
| MB128 on, empty (control_mb128 of mutate_core.sh) | **28 checks PASS** |
| MB128 on, empty, then its RAM dumped into a file (run 1 of the power cycle) | rows MB128 green and MB128 COUNT 0001 yellow, the record in the RAM read through the bk port: M65MB1, count 1 (39 ok, 0 errors); **open**: the end of the run |
| MB128 on, the dump of run 1 loaded (run 2: the power cycle, +mb128_count=2) | **open**: queued after run 1 |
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
above). auto_no_card_check was dropped: it is equivalent. **Caught so far: auto_always,
auto_size_2m, mb128_not_read. Open:** auto_ignored, mb128_data_inverted and
mb128_file_not_loaded were still running (verdicts in CORE/sim/work/mut_*.txt).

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

## Hardware test items, parts 1-3 (draft)

For the final P3 list: the CD1 work merges them. Files as in the checkpoint folder: games/ of
P2B, a blank /pce/mb128.sav (131,072 bytes of 00h), test/ with the test HuCards of e031271 and
test/mb128_count5.sav; the settings file pcemega65-P3.cfg is new.

1. **Menu:** "6-button pad: Auto" (a submenu Off / Auto / On), "MB128 file: mb128.sav"
   (mounted at the start) under "Backup RAM", "MB128" off; Help pages 1 and 2 show the new text.
2. **Dragon's Curse with Auto** (games/bram): its menus no longer jump (no four directions held);
   X = I, Z = II, C A S D nothing.
3. **SF2' Champion Edition with Auto** (games/sf2): all six buttons, Z X C = III II I,
   A S D = IV V VI.
4. **On, then Off:** with On, Dragon's Curse misbehaves as in P2B (the real Avenue Pad 6 does);
   with Off, SF2' has only I and II.
5. **Load times with a stopwatch** (Return in the file browser to the first picture): SF2'
   (2.5 MB, expected about 5 s), Bomberman 94 (games/big, 1 MB, about 2 s), Alien Crush
   (games/small, 256 KB, about 0.5 s).
6. **MB128 rows:** "MB128" on, test/testcard.pce: MB128 green, MB128 COUNT 0001 yellow. Wait
   until the drive LED is off (a few seconds: the quiet time, 2 s, about 1.5 s of flush plus the
   SD card), reset the core: COUNT 0002 green.
7. **Power cycle:** off after the LED is off, on, "MB128" on, test/testcard.pce: COUNT 0003 green.
8. **"MB128" off:** rows 23 and 24 without a block.
9. **The line "MB128 file":** mount test/mb128_count5.sav (the PC Engine restarts): COUNT 0006
   green (it saves into that file); test/wrong_size.sav is refused with "An MB128 file has
   exactly 131072 bytes."; Space on the line: "<Not saved>", no more saves; mount
   /pce/mb128.sav again.
10. **P2B regression:** test/testcard.pce with bram.sav (BACKUP RAM green, BOOT COUNT counts),
    Bomberman 93 with "Turbo Tap" on (players 1 and 2), a SuperGrafx game (games/sgx), the eject
    (Space on the HuCard line).
