# PC Engine P2B (saves and controls): notes

Plan: port-studies/pcengine/NOTES.md section 7, the P2 row ("backup RAM + MB128 save vdrive,
menu (6-button, Turbo Tap ...)"): what P2 left out. Done on 2026-12-04 by an agent while Paolo
was away, after P2 (`main-583e116a`) had passed every hardware test; every decision that is
Paolo's took the recommended option and is listed below. R6 only. Nothing pushed anywhere.
Paolo reviewed the decisions on 2026-12-04 ("Paolo's review" below): one change, the keys of
the 6-button pad, in build `main-6c06b264`.

## State

- Commits fc99d91 (the code, the benches and the Shell tests) and 0371417 (the backup RAM as a
  block RAM, see "The first build" below); these notes, the evidence and sim/mutate_full.sh in
  the commit after them. Build `main-03714179` (see "Vivado"). The fork
  CORE/TurboGrafx16_MiSTer is not changed (still 350e87d).
- **After Paolo's review:** commit 6c06b26 (the keys of the Avenue Pad 6, the benches of the
  keys); the notes, the evidence and three changes of the benches (the FULLPATH E3 reordered,
  core alone F again with the 6-button pad on, the pattern of the mutant six_half_kept) in the
  commit after it. Build `main-6c06b264` (from 6c06b26; the changes after it touch only
  CORE/sim and these notes): the one to test on the board, the hardware test list below is for
  it.
- **The first build** (`main-fc99d91c`) was stopped after its synthesis: the 2 KB backup RAM of
  pce_bram_sd.vhd had become 16,384 flip-flops (Synth 8-4767, "No valid clock found for write
  to RAM"). It was written as one process with two clocks and no clock enables: xsim runs it
  correctly, Vivado cannot map it. 0371417 writes the RAM as the template of the framework's
  tdp_ram (the entity pce_bram_sd_ram: a clock enable per port, no start value on the address
  registers; with start values Vivado stops, Synth 8-2914, because the formatted word 0 would
  have to be on the read port at power-up). Out-of-context syntheses of the module
  (ooc_bram_sd.txt): before 57,306 LUTs, 33,817 flip-flops, no block RAM; after 253 LUTs, 359
  flip-flops (mostly vdrives.vhd) and one RAMB18 whose INIT_00 holds the HUBM header.
  ~/builds/pce/build.sh now warns about any Synth 8-4767. The stopped build was deleted.
- **Backup RAM saved to the SD card:** CORE/vhdl/pce_bram_sd.vhd (new) holds the 2 KB backup
  RAM (page F7, open without the CD unit, as upstream) in a dual-clock block RAM (one RAMB18):
  port A for the CPU (clk_sys), port B for the Shell (QNICE clock), which is also the buffer of
  the virtual drive 0 of the framework (vdrives.vhd inside, the MiSTer "SD" protocol: one
  request of 2048 bytes at LBA 0). How it works:
  - **Load:** the Shell mounts a file of 2048 bytes (img_mounted), pce_bram_sd asks for it
    (sd_rd) and the Shell copies its mount buffer into the backup RAM (HANDLE_DRV_RD). The PC
    Engine is held in reset from the mount to the end of the copy, then starts again (as
    upstream with bk_loading): a game finds the new file from its start. The drive LED is green
    meanwhile.
  - **Save:** every write of the CPU into the backup RAM starts a quiet time of 2^24 QNICE
    clocks (0.34 s) again; after it pce_bram_sd asks the Shell to take the 2 KB (sd_wr,
    HANDLE_DRV_WR into the mount buffer), the Shell's write cache is dirty, and after its
    anti-thrashing delay (2 s, VD_ANTI_THRASHING_DELAY) FLUSH_CACHE writes the buffer into the
    file, 100 bytes per main loop iteration. The drive LED is yellow from the first write until
    the file is up to date. A write of the CPU during the copy starts the next save.
  - **No file** (no SD card, no /pce/bram.sav, or Space on the menu line): the backup RAM works
    as in P2, only nothing is saved. It starts formatted (the header of an empty backup RAM:
    "HUBM", end 8800h, next free byte 8010h, what "Format Backup RAM" of the MiSTer core
    writes), so that a game can save at once.
- **Shell (m2m-rom.asm):** PREP_START mounts /pce/bram.sav after the HDMI filter
  (PCE_BRAM_AUTO in a menu session, SC$SESSION: the file browser's own mount path with the
  name preselected, HM_PRESELECT, as the framework's "Next disk" does; then the menu line shows
  the file). PREP_LOAD_IMAGE takes exactly 2048 bytes for the drive ("A backup RAM file has
  exactly 2048 bytes."), FILTER_FILES shows only *.sav files (and folders) there. ROM 19,276 of
  28,672 words, strings 8,175 of 16,384.
- **Menu (config.vhd):** "Backup RAM:%s" (the drive line; "<Not saved>" without a file, Space
  stops the saving), "6-button pad", "Turbo Tap"; help page 1 with the new keys, page 2 (new,
  2 of 3) about the saves and the drive LED. CORE_VERSION "P2B": a new settings file
  /pce/pcemega65-P2B.cfg (OPTM_SIZE 106).
- **mega65.vhd / globals.vhd:** the devices C_DEV_PCE_VDRIVES (0102h, vdrives in
  pce_bram_sd) and C_DEV_PCE_MOUNT (0103h, the mount buffer: a 2 KB BRAM on the QNICE clock, as
  the disk buffers of the C64 / C16 / MSX1 cores); C_VDNUM 1; the drive LED from main.vhd.
- **Controls (rtl/pce_core.sv, main.vhd):** the input logic of TurboGrafx16.sv: the 6-button
  pad (Avenue Pad 6: every CLR switches between the two halves; the second half reads 0000 on
  SEL 1, how a game finds the pad, and III, IV, V, VI on SEL 0) and the Turbo Tap (CLR: pad 1,
  every rising edge of SEL with CLR low: the next pad; pads 3-5 are empty). Keys since
  Paolo's review: "6-button pad" off X = I, Z = II, C A S D nothing; on, the keys of the real
  Avenue Pad 6: bottom row Z X C = III II I, top row A S D = IV V VI (before 6c06b26: C A S D =
  III-VI in both modes, X = I and Z = II always). The joystick fire is I in both modes. Pad 2
  is joystick port 2 (fire = I), read only through the Turbo Tap. "Flip joystick ports" swaps
  the two joysticks as before (the framework).
- **CORE/sd/make_bram_sav.py** writes the formatted 2048-byte file; ~/builds/pce/build.sh now
  puts `sd/pce/bram.sav`, `sd/pce/test/test.sav` and `sd/pce/test/wrong_size.sav` (1024 bytes)
  on the SD folder (the Shell cannot create files).
- CORE-R6.xpr: vdrives.vhd and pce_bram_sd.vhd (xilinx/update_xpr.sh; check_units.py: 128
  design units with pce_bram_sd_ram, none twice).

### What the MiSTer core does, and why this design

- **MiSTer TurboGrafx16** (TurboGrafx16.sv): the MiSTer main program mounts one save file per
  game (saves/TGFX16/<game>.sav, created by the HPS) at the end of every HuCard download; the
  core then loads it through hps_io's sd_* (4 blocks of 512 bytes, the core in reset while it
  loads: bk_loading), and saves it only with "Save Backup RAM" or, with "Autosave" on, when the
  OSD is opened after a write. "Format Backup RAM" writes the HUBM header. With the MB128 on,
  the same file grows by 128 KB (sd_lba from 4 on).
- **M2M cores** write data back through vdrives.vhd: the C64 / C16 / MSX1 disk drives (a mount
  buffer, sd_wr into it, a dirty write cache, the anti-thrashing delay, FLUSH_CACHE in steps of
  VD_ITERATION_SIZE, the drive LED). The Shell cannot create files (QNICE FAT32), so a file per
  game would need a file per game prepared on the card.
- So: **one file for all HuCards, a vdrive with write-back, mounted at the start.** It is the
  real hardware's way (the backup RAM of a Tennokoe Bank, a Turbo Booster-Plus or the CD unit
  is shared, every game keeps its entries in the directory of the backup RAM; BRAMTool shows
  them), it needs one prepared file, and it uses the framework's write-back path unchanged
  (the same code that saves the C64's disks). The save is automatic (no menu item to forget):
  the core decides when (quiet time), the Shell when the SD card is written (2 s delay).

## Evidence

All xsim runs with nice and `ulimit -v 8000000`; evidence in CORE/p2b/evidence (logs as .txt,
screens as .png). The subsections up to "Shell" are P2B as built in `main-03714179` (the keys
of P2B: C A S D = III-VI); the runs of Paolo's review are in "After Paolo's review" at the end
of this section (files review_*).

### pce_bram_sd alone (tb_bram_sd.sv, run_bram_sd.sh, mutate_bram_sd.sh)

pce_bram_sd.vhd with vdrives.vhd and a model of the Shell (HANDLE_DRV_RD / HANDLE_DRV_WR /
FLUSH_CACHE as the QNICE bus sees them: the falling-edge writes, the anti-thrashing delay
register set to 1 ms), a quiet time of 2^10 QNICE clocks (20.48 us) and a CPU model. Tests T1-T11:
the start (formatted, a write without a file saves nothing), mount A (held in reset, LED green,
the contents), no write = no save, a burst of writes = one save at the end of the quiet time,
the LED yellow until the file is written, a write during the copy = a second save, unmount
(Space), a mount with a write still waiting, the sizes 2049 / 4096 / 1024 (refused), the QNICE
reset, a mount while sd_wr waits, a block move of 64 bytes.
With the block RAM of 0371417: **39 checks PASS** (6 loads, 4 saves, 3 writes into the file;
tb_bram_sd.txt; the same as with fc99d91). Mutants (mutate_bram_sd.txt): the control passes,
**17 of 17 caught**: the quiet time not restarted by a write, pending kept after a save, no
reset hold, sd_rd kept after the ack, port B never written, any file size taken, saves without
a file, the LED never yellow, the LED yellow while loading, the QNICE reset ignored, the CPU
writes not seen in the QNICE domain, a new file keeps the waiting write of the old one, a new
file keeps a waiting sd_wr, the hold released at the start of the copy; new with 0371417: the
RAM starts without the HUBM header, the CPU port of the RAM never written, port B of the RAM
never enabled.

### The whole core (tb_core.sv, run_core.sh) with the extended test HuCard

The test HuCard (sim/testcard/testcard.s) has four new rows: BACKUP RAM (a pattern test at
67C0-67CF), BOOT COUNT (a record at 67F0-67FF counts the starts of the card: green when the
record was there, yellow when new), 6-BUTTON (III-VI of pad 1 seen) and TURBO TAP (up, right,
down, left and I of pad 2 seen); it logs what it saw at 67E0-67EF (the bench reads the log
from the backup RAM, or from the file in FULLPATH). It uses only the last 64 bytes of the
backup RAM. The SF2 record moved to 67D0.

| Run | Result | Evidence |
|---|---|---|
| core alone, testcard.pce (A, the pad test B, the 6-button and Turbo Tap phases E and F) | **49 checks PASS**; E1: with the option off III-VI give nothing; E2: III / IV / V / VI (keys C, A, S, D) one by one: log 01 / 03 / 07 / 0F; F1: without the Turbo Tap pad 2 is not read; F2: pad 2 up / right / down / left / I: log 01 / 03 / 07 / 0F / 1F; every byte of the 2 KB backup RAM checked after A, B and EF | core_testcard.txt, core_testcard_EF.png (the run control_full of mutate_core.sh: +full, +verdict_frames=30) |
| FULLPATH: main.vhd (keys, joystick port 2, pce_bram_sd, vdrives) and the Shell model on the QNICE bus | **57 checks PASS** (run again with the block RAM of 0371417: the same results, 1366 s of xsim): file A (boot count 41h) mounted before the HuCard: loaded in 329 us of the model, LED green meanwhile, the card counts 42h; the saves of the pad, 6-button and Turbo Tap phases land in the file (all 2048 bytes compared each time; LED yellow while saving, off after); R: file B (count 1233h) mounted while the card runs: the PC Engine restarts with it, count 1234h; U: Space on the menu line, then a reset: the start is not saved (file unchanged, LED off); eject. Shell model: 2 loads, 13 saves, 13 writes into the file, 0 bad requests | core_full_path.txt, core_full_path_EF.png, core_full_path_R.png |

### Mutants of the whole core (mutate_core.sh)

The mutants of P2 (the ROM bytes, the SDRAM board model, the SF2 mapper, the copier header,
the integration bug of P2, the loader's back pressure) run again on the P2B core, with 9 new
ones (2 of the backup RAM port of pce_core, 3 of the 6-button pad, 4 of the Turbo Tap and pad
2) and 2 new controls (the 2.5 MB card; the whole bench). The core alone: pce_bram_sd is a
model here. The pad mutants and control_full run the whole bench (+full), the others check A
(the screen after the load). Every mutant must end in FAIL, every control in PASS: **18 of
18 caught, 4 of 4 controls PASS** (mutate_core.txt; three groups at once, 13:12-14:53, on
fc99d91: 0371417 changes only pce_bram_sd.vhd, which is not in this bench).

| Mutant | What is wrong | Verdict | Result | Time (s) |
|---|---|---|---|---:|
| control_512k | no fault (must PASS with the same options) | control ok | PASS (28 checks) | 226 |
| control_hdr | no fault, the card with a header (must PASS) | control ok | PASS (28 checks) | 237 |
| control_sf2 | P2B: no fault, the 2.5 MB card (must PASS; the control of the SF2 mutants) | control ok | PASS (29 checks) | 435 |
| rom_byte_512k | one byte of bank 37 of the 512 KB card changed | caught | FAIL, 2 of 28 checks failed | 235 |
| rom_byte_sf2 | one byte of bank 291 (SF2 page 3) of the 2.5 MB card changed | caught | FAIL, 3 of 29 checks failed | 438 |
| dq_stuck | the read data: DQ5 stuck at 0 on the board | caught | FAIL, 24 of 28 checks failed | 440 |
| read_late | the read data 4.5 ns late at the FPGA (board timing) | caught | FAIL, 25 of 28 checks failed | 371 |
| control_full | P2B: no fault, the whole bench (must PASS) | control ok | PASS (49 checks) | 810 |
| sf2_bank_not_written | the SF2 bank register is never written | caught | FAIL, 3 of 29 checks failed | 441 |
| sf2_bank_bits_swapped | the SF2 bank register takes A1 and A0 swapped | caught | FAIL, 3 of 29 checks failed | 436 |
| header_not_skipped | the 512-byte header is not skipped | caught | FAIL, 24 of 28 checks failed | 398 |
| rom_data_registered | a clk_sys register between the controller and the CPU (the integration bug found in P2) | caught | FAIL, 24 of 28 checks failed | 465 |
| no_back_pressure | ioctl_wait never holds the loader | caught | FAIL, 25 of 28 checks failed | 353 |
| bram_no_write | P2B: the writes of the CPU never reach the backup RAM | caught | FAIL, 3 of 28 checks failed | 225 |
| bram_q_zero | P2B: the CPU reads 00 from the backup RAM | caught | FAIL, 2 of 28 checks failed | 226 |
| six_no_toggle | P2B: a 6-button pad never shows its second half | caught | FAIL, 6 of 49 checks failed | 838 |
| six_iii_iv_swapped | P2B: III and IV of pad 1 swapped | caught | FAIL, 1 of 49 checks failed | 841 |
| six_no_id | P2B: the second half of the 6-button pad 1 without its ID (all four directions low) | caught | FAIL, 9 of 49 checks failed | 811 |
| tap_no_step | P2B: the Turbo Tap never goes to the next pad | caught | FAIL, 7 of 49 checks failed | 805 |
| tap_always | P2B: a Turbo Tap also with the option off | caught | FAIL, 5 of 49 checks failed | 815 |
| tap_both_edges | P2B: the Turbo Tap steps on both edges of SEL | caught | FAIL, 7 of 49 checks failed | 807 |
| pad2_is_pad1 | P2B: the Turbo Tap shows pad 1 as pad 2 | caught | FAIL, 7 of 49 checks failed | 798 |

### Mutants of main.vhd on the full path (mutate_full.sh, new)

What the core alone cannot see: the keys and joystick port 2 of main.vhd, and the reset hold of
pce_bram_sd as main.vhd wires it. Each mutant runs the whole FULLPATH bench (about 23 minutes
of xsim each; the control is the FULLPATH run above): **3 of 3 caught** (mutate_full.txt).

| Mutant | What is wrong | Verdict | Result | Time (s) |
|---|---|---|---|---:|
| keys_c_a_swapped | the key A gives III (as C), IV has no key | caught | FAIL, 5 of 57 checks failed | 1388 |
| no_bram_hold | the PC Engine runs on while a backup RAM file loads | caught | FAIL, 2 of 57 checks failed | 1378 |
| pad2_up_down_swapped | joystick port 2: up and down swapped | caught | FAIL, 2 of 57 checks failed | 1377 |

### Shell (QNICE emulator)

- `m2m-rom/tests/pce_callbacks_test.py` (extended): **96 checks PASS, 27 of 27 mutants
  caught**. New: PREP_START runs PCE_BRAM_AUTO in a menu session after the HDMI filter;
  PREP_LOAD_IMAGE of a backup RAM file: 2048 bytes taken, 0 / 1 / 2047 / 2049 / 4096 / 1024 /
  64 KB + 2048 / 128 MB + 2048 / 4 GB - 63 KB / 4 GB - 1 refused with the message;
  FILTER_FILES in the context of mounting: *.SAV shown, BRAM.SAV.BAK / BRAM.SA / BRAMSAV /
  .PCE / .SGX / .TXT hidden, folders shown. 9 new mutants (no auto-mount, another routine, no
  size check, any low word, the high word ignored, 1 KB, the wrong message, no .SAV filter, the
  wrong extension). pce_callbacks_test.txt.
- `m2m-rom/tests/pce_bram_auto_test.py` (new): PCE_BRAM_AUTO with the real FAT32 code of the
  monitor on FAT32 images (the builder of M2M/rom/tests/next_disk_test.py) and logging stubs of
  the Shell: **16 cases PASS** (no SD card; /pce/bram.sav of 2048 bytes; upper case names; after
  40 long names (a folder of several clusters); 2047, 2049, 4096 and 0 bytes; no /pce; /pce
  without bram.sav; bram.sav a folder; /pce a file; the SD card changed (SD_CHANGED); the card
  mounted already with another active folder; HANDLE_MOUNTING that does not mount; a stale
  scratch handle of 2048 bytes), **14 of 14 mutants caught**. Not a mutant: the check of the
  error code of f32_fopen (equivalent: FAT32$FILE_OPEN returns the handle 0 on an error and the
  size check refuses what it reads there). pce_bram_auto_test.txt.
- `m2m-rom/tests/pce_bram_writeback_test.py` (new): the real HANDLE_IO, HANDLE_DRV_RD,
  HANDLE_DRV_WR, FLUSH_CACHE (shell.asm), VD_* (vdrives.asm) and LI_COPY (loadcopy.asm) on a
  FAT32 image, the vdrives registers moved away from the mount buffer (the emulator has no
  device windows) and the testbed playing vdrives.vhd: **8 checks PASS** (the mount copy, the
  copy into the core, the copy from the core: exactly 2048 bytes, no flush before the delay, 22
  calls of the flush, /pce/bram.sav holds the buffer afterwards, nothing else on the card
  changed, the SD card writes each of the 4 sectors of the file once), **8 of 8 mutants
  caught** (among them WREN left on: upstream M2M issue 52, no fflush, the flush one byte
  short, no seek, the whole file in one call). pce_bram_writeback_test.txt.
- `m2m-rom/tests/pce_menu_check.py`: PASS (the menu lines and C_MENU_* of mega65.vhd, the
  three help pages fit). pce_menu_check.txt.

### After Paolo's review (2026-12-04): the keys

The benches of commit 6c06b26 with the changes of the commit after it (the FULLPATH E3
reordered; core alone, F again with the 6-button pad on, as in P2B; the pattern of
six_half_kept; see below). Every run below on that final state of CORE/sim and the VHDL of
6c06b26, nice and `ulimit -v 8000000`, up to 18 runs at once (so the xsim times are long).

| Run | Result | Evidence |
|---|---|---|
| tb_keys.sv (new; run_keys.sh: main.vhd with a stub of pce_core, which hands joy_0, joy_1 and the options to the bench) | **150 checks PASS** in 4 s of xsim. Option off and on: every key alone (X, Z, C, A, S, D, Space, Return, the four cursor keys), C A S D together, all six together, joystick port 1 (fire, the four directions, fire with C), pad 2 (joystick port 2 with the Turbo Tap on: all five inputs, then each alone). T1-T7: the option switched while X / C / Z / A S D / X and C / the joystick fire are held, and keys released while the option is off before it goes on. Each check compares all 12 buttons of both pads and six_button, turbotap, reset: at once after a switch and after the keyboard scan | review_tb_keys.txt |
| FULLPATH (tb_core.sv: main.vhd, the real pce_core, the test HuCard, the Shell model) | **64 checks PASS** (4280 s of xsim; P2B: 57). K1 option off, C A S D held: nothing (log 00 00); K2-K4 option on: C = I (log 10), X = II (30), Z = III (30 01); B with III from K4; E2 A, S, D = IV, V, VI (log 03, 07, 0F); E3 the option switched while X, Z and C are held, C released with the option off, then F2 (option off): pad 2 is counted, so pad 1 is idle (nothing stuck); after the new start of R: K5 option off, X = I (log 10), K6 Z held: III with the option on (10 01), II after it goes off with Z still held (30 01). Each K and E2 check compares all 2048 bytes of the file. Shell model: 2 loads, 18 saves, 18 writes into the file, 0 bad requests | review_core_full_path.txt, review_core_full_path_EF.png |
| core alone (control_full of mutate_core.sh) | **50 checks PASS** (932 s; P2B: 49): as before plus E3 (new): the option goes off while pad 1 shows its second half (white box: high_buttons) and III is held: pad 1 is back in its first half; then the option on again, F1 and F2 as in P2B | review_core_testcard.txt |
| core alone, the other controls (check A) | control_512k **PASS (28 checks)**, control_hdr **PASS (28 checks)**, control_sf2 **PASS (29 checks)** | review_mutate_core.txt |

**Mutants:** tb_keys.sv (mutate_keys.sh, 11 s each): **7 of 7 caught**, the control passes.
The FULLPATH bench (mutate_full.sh, now on main_mutants.sh; keys_a_as_z replaces
keys_c_a_swapped of P2B, whose keys are gone): **7 of 7 caught**. The whole core
alone (mutate_core.sh): the new six_half_kept and the 7 pad mutants of P2B on the changed
bench: **8 of 8 caught**. Errors per mutant (of 150 / 64 / 50 checks; - = not run
there):

| Mutant | What is wrong | tb_keys | FULLPATH | core alone |
|---|---|---:|---:|---:|
| six_ignored | the keys ignore the option: X = I, Z = II, C = III in both modes (the keys of P2B) | 20 | 4 | - |
| six_i_ii_swapped | with the option on, I and II swapped: X = I, C = II | 14 | 1 | - |
| six_iii_on_c | III left on C: with the option on C gives I and III, Z nothing | 13 | 4 | - |
| six_latched | I of the key C in a register that follows C only while the option is on: C held while the option goes off leaves I pressed | 8 | 7 | - |
| fire_lost_six | the joystick fire of port 1 lost with the option on (it must stay I in both modes) | 4 | - | - |
| keys_a_as_z | the key A acts as Z (III with the option on), IV has no key | 7 | 5 | - |
| no_bram_hold | the PC Engine runs on while a backup RAM file loads | - | 5 | - |
| pad2_up_down_swapped | joystick port 2: up and down swapped | 2 | 2 | - |
| six_half_kept (pce_core.sv, new) | the second half of the 6-button pad 1 kept when the option goes off (upstream: until a reset) | - | - | 1 |
| six_no_toggle (P2B) | a 6-button pad never shows its second half | - | - | 7 |
| six_iii_iv_swapped (P2B) | III and IV of pad 1 swapped | - | - | 1 |
| six_no_id (P2B) | the second half of the 6-button pad 1 without its ID (all four directions low) | - | - | 9 |
| tap_no_step (P2B) | the Turbo Tap never goes to the next pad | - | - | 7 |
| tap_always (P2B) | a Turbo Tap also with the option off | - | - | 5 |
| tap_both_edges (P2B) | the Turbo Tap steps on both edges of SEL | - | - | 7 |
| pad2_is_pad1 (P2B) | the Turbo Tap shows pad 1 as pad 2 | - | - | 7 |

- **The first FULLPATH E3 missed six_latched** (64 checks PASS: NOT CAUGHT, 3101 s): it let
  the option go on again after C had been released with the option off, which cleared the
  latch before F2. E3 now holds C last and releases it with the option off; the control and all
  7 mutants ran again with it (the table). tb_keys.sv caught the mutant from the start (T2).
- six_half_kept (`~six_button` taken out of the clear of high_buttons in pce_core.sv: the
  upstream behaviour, P2B decision 10) is caught by E3's white-box check (1 error: F runs with
  the option on again, which takes pad 1 out of the stuck half). Its first pattern held
  Verilog's `|`, which mutate_core.sh takes as its field separator: that run checked an
  unchanged core with the wrong card (no result); the pattern is now `~six_button)` ->
  `1'b0)`.
- fire_lost_six runs only in tb_keys.sv (the full path presses the joystick fire of pad 1 with
  the option off only), no_bram_hold only on the full path (tb_keys.sv loads no backup RAM
  file).
- The pad mutants of P2B are caught as before, with the same errors; six_no_toggle has one more
  (E3: the second half never comes).

## Performance

### QNICE (instruction counts in the QNICE emulator, time at 13 MIPS: QNICE doc/MIPS.md)

From pce_bram_writeback_test.py and pce_bram_auto_test.py; the emulator does not wait for the
SD card, so the SD card's own time comes on top (each block: a read or write of 512 bytes).

| Path | When | Instructions | Time |
|---|---|---:|---:|
| HANDLE_IO, no virtual drive (P2) | every main loop iteration | 39 | 3 us |
| HANDLE_IO, one drive, no request (P2B) | every main loop iteration | 115 | 9 us |
| HANDLE_IO, cache dirty, delay not over | every iteration for 2 s after a save | 145 | 11 us |
| PCE_BRAM_AUTO: /pce/bram.sav found and mounted (with the FAT32 mount of the card) | once at the start | 14,057 | 1.1 ms |
| PCE_BRAM_AUTO, the file after 40 long names in /pce | once at the start | 365,708 | 28 ms |
| PCE_BRAM_AUTO, no SD card / no /pce / no bram.sav | once at the start | 190 / 4,616 / 9,695 | up to 0.75 ms |
| LI_COPY: the file into the mount buffer (LOAD_IMAGE) | each mount | 16,740 | 1.3 ms |
| HANDLE_DRV_RD: 2048 bytes into the backup RAM (core in reset) | each mount | 116,953 | 9.0 ms |
| HANDLE_DRV_WR: 2048 bytes of the backup RAM into the mount buffer | each save | 78,063 | 6.0 ms |
| FLUSH_CACHE: start (seek) / a step of 100 bytes / the last step + fflush | the 22 iterations after the delay | 1,498 / 14,373-15,831 / 7,247 | 0.1 / 1.1-1.2 / 0.6 ms |
| the whole flush (22 iterations) | each save | 298,649 | 23 ms |
| **one save in all: HANDLE_DRV_WR + the flush** | each save | **376,712** | **29 ms** |

- The PC Engine keeps running during a save; HANDLE_DRV_WR blocks the Shell (menu, keys) for 6
  ms at once, the flush at most 1.2 ms per iteration. The SD card: 4 block writes and 6 block
  reads per save (the 4 sectors of the file, the FAT once).
- A save reaches the SD card about 2.4 s after the last write of the CPU: 0.34 s quiet time,
  2 s anti-thrashing delay, 23 ms of flush plus the SD card.
- The callbacks: PREP_START 44 instructions with the stubs (P2: 24; the menu session itself not
  counted), PREP_LOAD_IMAGE 16-20 for a backup RAM file and 23-29 for a HuCard (P2: 21-27: the
  context check comes first now), FILTER_FILES 102-112 for *.sav and 120-236 for HuCards (P2:
  117-233).
- ROM: the Shell 19,276 of 28,672 words (P2: 19,062, so +214), the string ROM 8,175 as before.
  The menu heap: peak 1,887 words of MENU_HEAP_SIZE 2,176 (P2: 1,780; 289 words left).

### Vivado (R6 build `main-03714179` against P2 `main-583e116a`)

From the reports of both builds (impl_1 mega65_r6_utilization_placed.rpt and
mega65_r6_timing_summary_routed.rpt; first pass, no re-roll in either; ~/builds/pce/
build-0371417.log):

| | P2 `main-583e116a` | P2B `main-03714179` | change |
|---|---:|---:|---:|
| Slice LUTs | 28,591 | 28,948 | +357 (+1.2 %) |
| Slice registers | 24,351 | 24,760 | +409 |
| Block RAM tiles | 149.5 (136 RAMB36 + 27 RAMB18) | 150 (136 + 28) | +0.5 |
| DSPs | 66 | 67 | +1 |
| WNS / WHS, whole design | +0.366 / +0.014 ns | +0.386 / +0.032 ns | |
| main_clk (the PC Engine) | +4.445 / +0.053 | +5.810 / +0.032 | |
| qnice_clk | +0.504 / +0.036 | +0.682 / +0.036 | |
| sdram_clk / hdmi_clk / hr_clk | +5.203 / +2.637 / +2.340 | +4.477 / +1.848 / +1.821 | (WNS) |

- The worst setup path is still the HyperRAM's hr_rwds -> hr_clk (+0.366 -> +0.386 ns), the
  worst hold path now main_clk (+0.032; P2: qnice_clk -> sdcard_clk +0.014). TNS and THS 0;
  check_timing identical to P2 (no clock, unconstrained endpoints, loops: 0).
- Block RAM: the backup RAM left pce_core (P2: one RAMB18 there) for pce_bram_sd
  (CORE/main_inst/i_0/i_pce_bram_sd/i_ram: 2 K x 8, true dual port, in the synthesis log's final
  mapping report), and the Shell's mount buffer (mega65.vhd, i_bram_mount_buf) is new: one
  RAMB18 more in all. The DSP is the anti-thrashing timer of vdrives.vhd (cache_flush_de_cnt,
  a multiplication by 50,000). The LUTs and registers: vdrives.vhd, the load/save logic and
  its clock-domain crossings, the pad logic, the device decode.
- Synthesis log: the same 10 Synth 8-3848, 4 Synth 8-7071 and 3 critical warnings (HUC6280
  "explicit dontcare") as P2 (diffed), no black box, no Synth 8-4767 (RAM of flip-flops) or
  8-2914. Methodology DRC as in P2 except one more SYNTH-6 (a block RAM without output
  register: the backup RAM).

### After Paolo's review: Vivado (R6 build `main-6c06b264` against `main-03714179`)

From the reports of both builds (impl_1 mega65_r6_utilization_placed.rpt and
mega65_r6_timing_summary_routed.rpt; first pass, no re-roll; ~/builds/pce/build-6c06b26.log).
The Shell ROM did not change: make_rom.sh builds the same m2m-rom.rom and m2m-strings.rom (MD5
identical; 19,276 of 28,672 words, strings 8,175 of 16,384), the help text is in config.vhd.

| | P2B `main-03714179` | review `main-6c06b264` | change |
|---|---:|---:|---:|
| Slice LUTs | 28,948 | 28,940 | -8 |
| Slice registers | 24,760 | 24,760 | 0 |
| Block RAM tiles | 150 (136 RAMB36 + 28 RAMB18) | 150 (136 + 28) | 0 |
| DSPs | 67 | 67 | 0 |
| WNS / TNS, whole design | +0.386 / 0.000 ns | +0.428 / 0.000 ns | +0.042 |
| WHS / THS, whole design | +0.032 / 0.000 ns | +0.036 / 0.000 ns | +0.004 |
| main_clk (the PC Engine) WNS / WHS | +5.810 / +0.032 | +3.140 / +0.058 | |
| qnice_clk WNS / WHS | +0.682 / +0.036 | +0.714 / +0.036 | |
| sdram_clk / hdmi_clk / hr_clk (WNS) | +4.477 / +1.848 / +1.821 | +5.314 / +2.426 / +1.781 | |

- The keys are 6 registers as before (key_z ... key_d instead of key_i ... key_vi) and a few
  LUTs of multiplexers; the help text is a ROM that config.vhd synthesizes. Together: LUTs -8,
  F7 / F8 muxes 1,833 / 602 -> 1,824 / 589; slices 12,088 -> 12,201 (placement).
- The worst setup path is still the HyperRAM's hr_rwds -> hr_clk (+0.428 ns), the worst hold
  path is now in qnice_clk (+0.036; before main_clk, +0.032). TNS and THS 0. main_clk lost
  2.67 ns on a path that has nothing to do with the keys: the clock enable of the VCE
  (CLKEN_FF, fanout 2,750) to a sprite register of VDC1, 19.5 ns of route, one LUT. The same
  net was the worst main_clk path of P2 (+4.445 ns, 18.0 ns of route); in `main-03714179` it was
  not among the worst (the PSG filter's DSP chain was, +5.810). Placement, not the change.
- Synthesis log: the same warnings as `main-03714179` (diffed without file positions: 10 Synth
  8-3848, 4 Synth 8-7071, 3 critical warnings), the black box report empty, no Synth 8-4767 or
  8-2914. Methodology DRC identical (the same checks and counts).

## Decisions to review (the recommended option was taken)

1. **One backup RAM file for all HuCards** (`/pce/bram.sav`), not one per game as on MiSTer:
   authentic (Tennokoe Bank, Turbo Booster-Plus, CD unit), one prepared file instead of one per
   game (the Shell cannot create files), and the games keep their own entries in its
   directory. Any other 2048-byte .sav file can be picked in the menu.
2. **A virtual drive with the framework's write-back** (vdrives.vhd, mount buffer, dirty cache,
   anti-thrashing delay 2 s, steps of 100 bytes, drive LED): the M2M way the C64 / C16 / MSX1
   cores save disks; no new Shell code for the saving itself.
3. **Automatic saves**, no "Save Backup RAM" menu item: the core asks for a save 0.34 s after
   the last write of the CPU (G_QUIET_BITS 24), the Shell writes the file 2 s after that.
   MiSTer saves only on request or, with Autosave, when the OSD opens.
4. **Mounted at the start from PREP_START** through a menu session (SC$SESSION, HM_PRESELECT,
   HANDLE_MOUNTING): the file browser's own mount path, so the menu line, the settings and the
   Space key behave as for a file picked by hand. Silent when there is no card or no file.
5. **A mount restarts the PC Engine** (held in reset while the file loads, as MiSTer's
   bk_loading): a game never sees the backup RAM change under it. Writes that were not saved
   yet belong to the old file and are dropped.
6. **Without a file the backup RAM starts formatted** (HUBM, 8800h, 8010h, zeros); MiSTer
   starts with whatever its save file holds (zeros for a new one) and has "Format Backup RAM".
   There is no format item here: a game or BRAMTool can format it.
7. **The MB128 is left out** (not cheap: 128 KB more, its own serial protocol on the pad port,
   a second, larger file and its own save logic; few HuCards use it, most of them CD games). A
   later step if wanted (with the CD unit).
8. **Keys C A S D for III-VI**: C next to Z (II) and X (I) in the bottom row, A S D above it
   as the top row IV V VI of the Avenue Pad 6 (whose bottom row reads III II I from the left;
   Z and X keep their meaning of P1). **Changed in Paolo's review** (below).
9. **Pad 2 only through the Turbo Tap**, as on the real console with its single pad port; pads
   3-5 of the Turbo Tap are empty (two joystick ports). Pad 2 has one button (fire = I): the
   framework reads no second fire button from the POT lines, so that option was skipped.
10. **The 6-button half is cleared when the option is off** (upstream keeps it until a reset):
    switching the option off in the menu cannot leave pad 1 stuck in its second half.
11. **The test HuCard uses the last 64 bytes of the backup RAM** (67C0-67FF): mount
    `test/test.sav` for it, so that bram.sav keeps only game saves.
12. **CORE_VERSION "P2B"**: a new settings file (the P2 file is not read; build.sh writes the
    new one, 106 bytes of FFh).
13. **~/builds/pce/build.sh** (not a repo) writes `sd/pce/bram.sav` and `sd/pce/test/test.sav`
    (CORE/sd/make_bram_sav.py) and `sd/pce/test/wrong_size.sav` (1024 bytes), and warns when
    synthesis builds a RAM of flip-flops (Synth 8-4767).
14. **The formatted start of the backup RAM is a VHDL function** (the initial value of
    pce_bram_sd_ram), not an init file for the framework's tdp_ram (ROM_PRELOAD): no file path
    that must resolve both in the Vivado run directory and in the work directories of the
    benches. The price: a copy of the tdp_ram template (30 lines) in pce_bram_sd.vhd.

## Paolo's review (2026-12-04)

Paolo went through the decisions above on 2026-12-04:

- **Decisions 1 and 3** (one shared `/pce/bram.sav`, automatic saves): kept.
- **Decision 8** (keys): changed. With "6-button pad" off nothing changes: X = I, Z = II (the
  real 2-button pad reads II I from the left), C A S D do nothing. With the option on the keys
  follow the real Avenue Pad 6: bottom row Z X C = III II I, top row A S D = IV V VI, so X
  becomes II and C becomes I (a 2-button game then uses X and C for II and I). The joystick
  fire stays I in both modes; Space, Return and the cursor keys do not change. A key held while
  the option is switched moves to its new button at once and leaves nothing pressed. Commit
  6c06b26, build `main-6c06b264` (the evidence and the Vivado numbers: "After Paolo's review"
  in Evidence and in Performance above). The menu did not change: CORE_VERSION stays "P2B",
  the settings file /pce/pcemega65-P2B.cfg stays valid.
- **Joystick button II on the paddle pins** (decision 9 / the open issue of P1): postponed.
  Nothing Paolo owns sends a second button the MEGA65 can read. His Retro Frog USB4AMI sends one
  button in its C64 mode, the mode to use on the MEGA65. In its Amiga mode, Blue only grounds
  pin 9, and the board has no pull-up there. Also in Amiga mode, the framework's paddle drain
  (pins 5 and 9 low for 256 us of every 514 us) starts the adapter's CD32 handshake each time,
  and it lets go of fire meanwhile. CD32 pads (real or emulated) cannot be read on the MEGA65:
  the shift handshake needs pin 5 held low while pin 9 carries the data, and the board's single
  paddle_drain pulls pins 5 and 9 of both ports low only together.
- **After P2B passes on the board**, the plan is: the faster loader (the C16 core's LI_COPY
  sector copy; SF2 about 27 s down to about 5 s), the MB128, and a CD-ROM2 go/no-go study. An
  R3 build is not on the plan.
- The remaining P1 / P2 / P2B decisions were not raised and stand as taken.

## What is not verified

- **Nothing of P2B ran on the board yet.** Everything above is xsim, the QNICE emulator and
  Vivado.
- The benches cannot see how Vivado maps a RAM (the first build's backup RAM of flip-flops
  passed every bench). The block RAM of the fix is checked by synthesis only (the out-of-context
  runs, the mapping report and the BRAM count of the build), not by a simulation of the
  netlist.
- mega65.vhd (the mount buffer RAM and the device decode of 0102h / 0103h) is in no bench: the
  FULLPATH bench stops at main.vhd and models the mount buffer; synthesis only.
- The Shell code runs in the QNICE emulator in pieces (the callbacks, PCE_BRAM_AUTO, the
  write-back path); the Shell as a whole, the menu session at the start (SC$SESSION) and
  HANDLE_MOUNTING itself never ran with the PC Engine (the FULLPATH bench drives the QNICE bus
  with a model of the Shell, as in P2).
- The SD card's own time (block reads and writes) is not in the instruction counts.
- Real games that save into the backup RAM, the Turbo Tap with real multi-player games and the
  6-button protocol with Street Fighter II' were not run (no game runs in xsim); the protocols
  are checked against the upstream logic and the test HuCard only.
- A remount or Space on the "Backup RAM" line while the drive LED is yellow: the Shell refuses
  it while its cache is dirty (HANDLE_MOUNTING keeps the drive, no message); in the quiet time
  before (LED yellow, cache clean) Space drops the waiting save. Paolo should wait for the LED.
- Power off during a save (LED yellow) loses that save; the file stays what it was before (the
  file is written in place, sector by sector: a power cut in the middle of the 23 ms of flush
  can leave a mix of old and new sectors).
- R3 / R4 / R5: not built.
- The keys of Paolo's review (6c06b26) are checked in xsim only (tb_keys.sv and the FULLPATH
  bench). Which attack of SF2 Champion Edition sits on which button of the real pad was not
  checked here (hardware test 10).

## Hardware test list (P2B, build main-6c06b264)

Setup (the SD card in before loading the core). The new `sd/pce` holds the settings file
pcemega65-P2B.cfg (106 bytes of FFh), **bram.sav** (the backup RAM file for the games, 2048
bytes, formatted), in test/: **test.sav** (the backup RAM file for the test HuCard),
**wrong_size.sav** (1024 bytes: refused), testcard.pce, testcard_hdr.pce, testcard.sgx (the
test HuCard with the four new rows), the sf2card files as in P2, and games/ (the 22 files of
P2 and three new ones, see games/README.txt and "HuCards for the test" below). The copy
overwrites bram.sav on the card: once it holds saves you want to keep, copy the rest without
it.

```
rm -rf /tmp/pce && scp -r 'nasone:builds/pce/main-6c06b264/sd/pce' /tmp/ && mkdir -p /media/flag/MEGA65FDISK/pce && cp -r /tmp/pce/* /media/flag/MEGA65FDISK/pce/
scp 'nasone:builds/pce/main-6c06b264/pce-main-6c06b264-r6.bit' /tmp/ && m65 -q /tmp/pce-main-6c06b264-r6.bit
```

1. **Start:** the welcome screen says "PC Engine for MEGA65 P2B". At the start the drive LED is
   green for a moment (the Shell mounts /pce/bram.sav). In the menu: "Backup RAM:" shows
   `bram.sav`, and the new lines "6-button pad" and "Turbo Tap" (both off). Help has 3 pages:
   page 1 lists C A S D and the two joystick ports, page 2 is about the backup RAM.
2. **The test HuCard with its own file:** "Backup RAM" -> `test/test.sav` (the LED is green
   for a moment: the PC Engine restarts with the file). Then "HuCard" -> `test/testcard.pce`:
   as in P2 (green blocks CPU ... VCE PALETTE, yellow PAD, "ALL TESTS PASS", the magenta square,
   the 440 Hz tone) plus **BACKUP RAM green, BOOT COUNT 0001 yellow** (a new record), 6-BUTTON
   and TURBO TAP yellow. The drive LED turns yellow and goes off about 2.5 s later: the start
   was saved into test.sav.
3. **Pad 1 and the 6-button pad, both modes:** with "6-button pad" off press C, A, S, D:
   6-BUTTON stays yellow (the keys do nothing). Switch "6-button pad" on: the keys follow the
   real Avenue Pad 6 (bottom row Z X C = III II I, top row A S D = IV V VI). Press Z, A, S, D:
   **6-BUTTON green** (III, IV, V, VI). Then the cursor keys, Space, Return and X: PAD stays
   yellow (X is II now, I is still missing); then C: **PAD green** (C = I). (The LED goes
   yellow and off after each new input: the card logs what it saw into the backup RAM.)
4. **Turbo Tap:** a joystick in port 2. With "Turbo Tap" off move it up, right, down, left and
   press fire: TURBO TAP stays yellow. Switch "Turbo Tap" on and repeat (without touching pad
   1): **TURBO TAP green**. Then "Flip joystick ports" on: the joystick in port 1 is pad 2 now
   (it no longer moves pad 1); switch it off again.
5. **The save survives the power:** wait until the drive LED is off. Switch the MEGA65 off and
   on, load the core again (`m65 -q` as above), "Backup RAM" -> `test/test.sav`, "HuCard" ->
   `test/testcard.pce`: **BOOT COUNT 0002, green** (the record came back from the file).
6. **Space stops the saving:** Space on the "Backup RAM" line: it shows `<Not saved>`. Press the
   reset button a few times: the count goes up (0003, 0004, ...) but the LED stays off. Now
   "Backup RAM" -> `test/test.sav` again: the PC Engine restarts with the file and shows **0003**
   (the file still had 0002; the unsaved starts are gone). While the LED is yellow the "Backup
   RAM" line does nothing (the Shell does not unmount a drive with unsaved data): wait for it.
7. **Wrong size:** "Backup RAM" -> `test/wrong_size.sav`: the message "A backup RAM file has
   exactly 2048 bytes." and no hang.
8. **A game save in bram.sav:** "Backup RAM" -> `bram.sav` (or switch off and on: it is mounted
   at the start). Play a game that saves into the backup RAM and save: Neutopia II US
   (games/big), Neutopia US (games/small), Dragon's Curse US or Bomberman '93 US (games/bram)
   have backup RAM code (how each one saves was not checked here; Neutopia: probably the Book
   of Revival in its item screen). Wait
   for the LED, switch off and on, load the game again: it finds the save. Then
   `games/tools/BRAMTool.pce` (Chris Covell): it lists the saved files of the games in the
   backup RAM (bram.sav). Please note which games saved.
9. **Turbo Tap in a game:** "Turbo Tap" on, Bomberman '93 US (games/bram) or Bomberman 94 JP
   (games/big), battle mode with two players: player 1 on the keys or joystick 1, player 2 on
   joystick 2. With "Turbo Tap" off the game sees one pad only.
10. **6-button pad in a game:** "6-button pad" on, SF2 Champion Edition JP (games/sf2): the six
    attacks on both key rows in the real pad's order, top row A S D = IV V VI, bottom row
    Z X C = III II I (expected with the game's own button setup: A S D the punches and Z X C the
    kicks, light to strong from the left, as the arcade; not checked here: please note what each
    key does). With the option off the game is in its 2-button mode (X = I, Z = II; Select
    switches punches and kicks). Also a few 2-button games with the option on: they take II on
    X and I on C (most games read only the first half of the pad; if one misbehaves, it is the
    option, as on a real Avenue Pad 6 switched to 6 buttons).
11. **No regression:** a few HuCards of P2 (SF2, a SuperGrafx game, Populous) load and run as
    before, with the 6-button pad and the Turbo Tap off.

## HuCards for the test (2026-12-04)

games/ of `main-583e116a` (the 22 files of P2) copied to `main-03714179/sd/pce/games/`, plus
three new files from Paolo's local HuCard collection,
each checked after the copy (MD5); the files stay out of git. Picked by a scan of the images
for backup RAM code (the "HUBM" header string and a mapping of bank F7: Bomberman '93 US,
Dragon's Curse US, Neutopia US, Neutopia II US, Darius Plus JP, Soldier Blade US, Populous JP,
the 240p Test Suite and BRAMTool have both; no image had the plain unlock sequence
`LDA #$80 / STA $1807` except BRAMTool and the 240p Test Suite):

- games/tools/BRAMTool.pce: Chris Covell's backup RAM tool (lists, edits, backs up the files of
  the games in the backup RAM), 128 KB.
- games/bram/Dragons Curse US.pce (256 KB) and games/bram/Bomberman 93 US.pce (512 KB, up to 5
  players with a Turbo Tap).
- Already there: Neutopia US, Neutopia II US (backup RAM), Bomberman 94 JP (Turbo Tap), SF2
  Champion Edition JP (6-button pad).

For `main-6c06b264` (after Paolo's review) the same games/ was copied from
`main-03714179/sd/pce/games/` (26 files, each compared with its source by MD5 after the copy:
0 bad); games/README.txt then got the keys of the review. Both SD folders hold 37 files with
the same MD5 except games/README.txt (review_sd_folder_md5.txt).

## Hardware result (2026-12-05): every test passed

Paolo: "all PCE tests passed", steps 1-11 of the list above on build `main-6c06b264`. P2B is
done on R6; `main-6c06b264` is the P2B reference build.

### Dragon's Curse with "6-button pad" on (step 10)

Paolo saw the menu cursor of Dragon's Curse (Continue / New game) behave strangely with the
option on. Not a bug of the port: the real Avenue Pad 6 switched to 6 buttons does the same.
Every CLR switches the pad between its two halves, and the second half reads 0000 on SEL 1
(all four directions pressed, how a 6-button game finds the pad). A 2-button game reads the pad
once per frame, so it sees up, down, left and right held every other frame. `pce_core.sv`
follows `TurboGrafx16.sv` (input_block) here, and upstream's ReadMe.md warns: "Do not enable
the above features for games not supporting it, otherwise game will work incorrectly (for
example, 6-button is only supported on a very small list of games)."

**Correction:** step 10 above and the comment in `CORE/vhdl/main.vhd` (line 284) say that a
2-button game with the option on only reads X as II and C as I. In fact any 2-button game can
misbehave with the option on (all four directions every other frame).

### Paolo's decision for the next PCE build: Off / Auto / On

"6-button pad" becomes a choice of three, **Auto the default**:

- **Auto:** the 6-button protocol only for 2.5 MB HuCards (ROM_SZ = 280h, the SF2 mapper of
  `pce_top.vhd`). Street Fighter II' Champion Edition is the only HuCard among the 20 games of
  upstream's 6-button list; the other 19 are CD games, which this core does not run.
- **On:** always (homebrew that knows the pad).
- **Off:** never.

To do in that build:
- the menu line as a group of three and its settings-file bytes, the Help page and the README;
- `six_button = On or (Auto and ROM_SZ = 280h)`, and the main.vhd comment fixed;
- xsim: with Auto, a 2.5 MB card sees the second half and a smaller card never does; the old
  On / Off cases; mutants;
- the hardware list: Dragon's Curse menu with Auto, SF2' CE with Auto.

### MB128: no HuCard uses it

The 23 games of upstream's MB128 list (ReadMe.md, "Memory Base 128 / Save-kun") are all CD-ROM²
games; a search of Paolo's local HuCard collection (file
names only) found none of them. The MB128 is therefore only useful together with CD support.
