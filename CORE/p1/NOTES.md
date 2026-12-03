# PC Engine P1 (PC Engine / TurboGrafx-16 / SuperGrafx HuCards for MEGA65): notes

Plan: port-studies/pcengine/NOTES.md (P0 study, P1 row). Repo started 2026-12-03. R6 only in
P1. Nothing pushed anywhere.

## State

- Framework: M2M/ from MSX-MEGA65 7466f74 (QNICE submodule at 5ccb507).
- Core: CORE/TurboGrafx16_MiSTer = MiSTer-devel/TurboGrafx16_MiSTer 827d45f + branch `mega65`:
  - fde9a9d Vivado fixes of the P0 study and the generic CD_UNIT (0 = no CD unit)
  - 602a3f3 generic CHEATS (0 = no cheat engine, SuperGrafx kept), the CD unit as a component
    (a build without it needs none of the rtl/cd files)
  - 8892cd7 the CD unit instance label CDU (the label CD hid the component cd: xvhdl error)
  - 58ab534 psg.vhd for simulation: the channel record split by the process that writes
    it (one record signal written by three processes: by the VHDL driver rule every field had
    three drivers and resolved to 'U', the PSG gave a constant), initial values 0 for the
    channel registers (AL and the waveform RAM have no reset: a channel never written had a
    'U' volume and played its loudest negative level). Synthesis assigns per field and starts
    the flip-flops at 0, so the hardware is the same.
  - 472067b entity ALU of the HuC6280 renamed HUC6280_ALU: QNICE has an entity alu, in one
    Vivado library one replaced the other and HUC6280_CPU became a black box (the first R6
    build stopped in opt_design). xilinx/check_units.py now fails a build on any design unit
    name used twice (update_xpr.sh and ~/builds/pce/build.sh run it).
  - Note: 602a3f3 and the first globals.vhd edit came from a twin of this fork in a duplicate
    resumed session (2026-12-03 07:53-07:56); both are kept.
- CORE/rtl/pce_core.sv: the core without the MiSTer framework (from TurboGrafx16.sv and the
  study's pce_p0_top.sv): pce_top with LITE 0, CD_UNIT 0, CHEATS 0; HuCard ROM in 512 KB of
  BRAM (two 256K x 8 halves, loaded as words like hps_io WIDE, the 512 byte header skipped
  as upstream: by the odd 512 bytes of the size), SuperGrafx by the loader index (1),
  Populous detection, ROM Data Swap; backup RAM 2 KB in BRAM (not saved); pad 1; the
  palette, color_mix, the PSG low-pass (IIR_filter of the framework, reset by the core
  reset), the mixer and the Master Audio Boost compressor of upstream. No HuCard: the ROM
  reads FFh, the VCE keeps the video timing. Eject: the HuCard is forgotten and the core
  restarts.
- CORE/xilinx/dpram_xil.vhd: the dpram entity of the core for Xilinx (true dual port, write
  first); the .mif files are opened as ../../TurboGrafx16_MiSTer/rtl/<name> (the synthesis
  run directory and CORE/sim/work are both two levels below CORE).
- CORE/vhdl: clk.vhd (945 MHz VCO, /22 = 42.954545 MHz, the clk_sys of MiSTer), globals.vhd
  (two CRT/ROM devices, OSM 512 x 448), main.vhd (keyboard and joystick to pad 1, video and
  the OSM clock enable, stereo mix and volume), pce_load.vhd (from sms_load.vhd: two devices,
  xpm_cdc_handshake per byte), mega65.vhd, config.vhd (menu, help), video_filters.vhd.
- CORE/m2m-rom: m2m-rom.asm (from SMS P1: FILTER_FILES .PCE/.BIN and .SGX, PREP_LOAD_IMAGE up
  to 512 KB or exactly 512 KB + 512, UNLOAD_CRTROM, PREP_START, LOAD_HDMI_FILTER),
  make_rom.sh, shortcuts_pce.asm (no shortcuts). Shell ROM 19062 / 28672 words, string ROM
  8175 / 16384. MENU_HEAP_SIZE 2176 (peak 1780: 103 items, 1112 characters, 7 submenus, 2
  CRT/ROMs), HEAP_SIZE 28032.
- Vivado: CORE-R6.xpr (from SMS-MEGA65, sources by xilinx/update_xpr.sh from
  sim/core_files.sh), CORE.xdc (main_clk on CLKOUT1), ~/builds/pce/build.sh (from the SMS one;
  re-roll with ~/builds/msx/reroll.tcl; writes sd/pce next to the bitstream).
- Tests:
  - CORE/sim/testcard: our own test HuCard (testcard.s, ca65 --cpu huc6280 from
    mega65-tools/cc65; make_card.py: 512 KB, a copy with a 512 byte header, a mutant with
    one byte of bank 37 changed).
  - CORE/sim/tb_core.sv + run_core.sh: the core alone (ioctl download), or with FULLPATH=1
    pce_load.vhd + main.vhd (QNICE bus like the Shell, keyboard scan, joystick port 1).
  - CORE/m2m-rom/tests/pce_callbacks_test.py (QNICE emulator, mutants),
    pce_menu_check.py (static check of the menu, the C_MENU_* numbers and the help pages).

## xsim results

| Run | HuCard | What it shows | Result |
|---|---|---|---|
| core (`./run_core.sh all`) | testcard.pce, 512 KB, ioctl download like hps_io | 13 status rows, title, background, sprite; the 440 Hz tone centered on 0; all 8 pad inputs | 22 checks, PASS |
| full path (`FULLPATH=1`) | testcard.pce over the QNICE bus -> pce_load -> main, keyboard scan | as core, plus the load handshake and Space = eject (the picture is gone) | 25 checks, PASS |
| header (`+cart=../work/testcard/testcard_hdr.pce`) | 512 KB + a 512 byte header | the header is skipped | 22 checks, PASS |
| mutant (`+cart=../work/testcard/testcard_bad.pce +bad=1`) | one byte of bank 37 changed | the bench must see ROM BANKS red and "TEST FAILED" | 22 checks, PASS |
| SuperGrafx (`+sgx=1`) | testcard.pce on the SuperGrafx line | the second VDC: SUPERGRAFX green | 22 checks, PASS |
| menu (`m2m-rom/tests/pce_menu_check.py`) | | config.vhd arrays in lockstep, the C_MENU_* numbers of mega65.vhd, the help pages | 63 checks, PASS |
| Shell callbacks (`m2m-rom/tests/pce_callbacks_test.py`) | | FILTER_FILES, PREP_LOAD_IMAGE (sizes up to 4 GB-1), UNLOAD_CRTROM, PREP_START; 16 mutants of m2m-rom.asm | 75 checks, PASS, all 16 mutants caught |

Wall time on nasone: a core run about 4 minutes, the full path 10.5 minutes (623 s), the
Shell test 28 s.

Audio levels (core output, no Audio Boost): the PSG gives channel 0 at full volume as +-5461
(+-1398101 / 256 from voltab.mif: one sixth of the range, room for six channels), the low-pass
filter +-5186, the core output +-1620 (the HuCard mix of upstream: (PSG + PSG / 4) / 4, the
rest is room for CD-DA and ADPCM). Audio Boost 2x / 4x raises it.

What the test HuCard checks, each with a status block on the screen: the CPU (BCD and binary
ADC/SBC and flags, SXY/SAX/SAY, CLA/CLX/CLY, SMB/RMB, BBR/BBS, TSB/TRB, TST, SET, BSR), the
block moves (TII, TDD, TIN, TIA, TAI), the CPU speed (loop count of one frame at 7.16 MHz
against 1.79 MHz: ratio 3..5), work RAM, ROM banks 1-63 through MPR2 (4 bytes each), VRAM to
VRAM DMA with its end interrupt, VBL and raster (RCR) interrupts, timer interrupts (380..560
in 4 frames), the VCE palette (write and read back), the second VDC (SuperGrafx: own VRAM),
the pad (all 8 inputs), the PSG (440 Hz square on channel 0). The bench checks the screen
(every status block, the title text, the background, the 16 x 16 sprite), the tone (swing,
31 crossings in 2 frames = 440 Hz, centered on 0), presses all 8 pad inputs, and the full path
also the load over the QNICE bus and Space = eject.

QNICE instructions per Shell callback (pce_callbacks_test.py, emulator instruction counter, call
setup included): PREP_START 24 (LOAD_HDMI_FILTER stubbed), PREP_LOAD_IMAGE 22-26, FILTER_FILES
13 for a folder, 117 for GAME.PCE, 203 for GAME.BIN (two extension checks), 193 for a hidden
8.3 name, 233 for a 24 character name, UNLOAD_CRTROM 22 (stubbed). The file browser calls
FILTER_FILES once per directory entry: about 0.1 ms per entry at most.

Speed of the loader: 524288 bytes with 7821691 QNICE wait cycles, about 15 per byte (the
handshake of xpm_cdc_handshake per byte, as in SMS P1).

## R6 build

`main-83754243` (commit 8375424; ~/builds/pce/main-83754243, 14 minutes from synthesis to
bitstream). Met timing on the first pass, no re-roll.

| LUT | FF | BRAM tiles | DSP | WNS | WHS |
|---|---|---|---|---|---|
| 28,601 (21.4 %) | 24,379 (9.1 %) | 277.5 (76.0 %) | 66 (8.9 %) | +0.301 | +0.052 |

- Per clock (WNS / WHS): clk +2.470 / +0.114, hdmi_clk +2.597 / +0.060, hr_clk +1.962 /
  +0.066, hr_rwds +0.387 / +0.226, main_clk (clk_sys 42.95 MHz) +4.035 / +0.052, qnice_clk
  +0.615 / +0.092. The worst path overall is the HyperRAM read of the framework
  (hr_rwds -> hr_clk +0.301); between clk_sys and the others at least +6.8.
- By instance (synthesis): pce_core 13,940 LUT / 11,759 FF / 180 RAMB36 + 8 RAMB18; in it
  VDC0 5,176 LUT, VDC1 (SuperGrafx) 5,418, CPU 2,060 (of it PSG 1,099), VCE 133; the
  framework 15,345 LUT, 84 RAMB36 + 18 RAMB18, 56 DSP.
- Block RAM: the HuCard ROM 128 RAMB36 (512 KB); pce_top 51 RAMB36 + 7 RAMB18 (the VRAM of
  both VDCs, work RAM 32 KB for the SuperGrafx, the PSG volume table 3, VCE and VDC
  tables); backup RAM and the rest of pce_core 1 + 1; the framework 84 + 18. 87.5 tiles
  are left: enough for the 2 KB backup RAM saving, not for a bigger ROM.
- The study's estimate for HuCard with the ROM in BRAM (29-34k LUT, 250-285 BRAM, ~75 DSP)
  holds: 28.6k, 277.5, 66.
- Warnings: 3 critical warnings in synthesis, all Synth 8-5550 (explicit don't-care in the
  HuC6280 microcode table, as in the study), 0 in implementation. Synth 8-3848 (no driver)
  10 and 8-7071 (port unconnected) 4, all in the framework (ascal, the keyboard JTAG
  outputs of the top level, video_freezer, scandoubler), as in the other M2M cores;
  8-11241 and 8-3391 none; sv_vhdl_defaults.sh OK; check_units.py: 123 units, none twice.
- psg.vhd before (8892cd7) and after (58ab534), synthesized alone out of context at 42.95 MHz:
  identical (1098 LUT, 1559 FF, 120 F7 muxes, 3 BRAM tiles, every primitive count the same,
  WNS +19.302). The simulation fix costs nothing in the FPGA.
- The first build, main-0842cc8a (commit 0842cc8), stopped in opt_design (ALU black box,
  see 472067b); its directory is kept for reference.

## Decisions to review

1. Repo name PCE-MEGA65, core name "PC Engine for MEGA65", SD folder /pce, settings file
   /pce/pcemega65-P1.cfg.
2. HuCards only. Left out in P1: the CD unit (P4), the Arcade Card, the MB128 backup memory,
   cheats (CHEATS = 0), the Turbo Tap (multitap), 6-button pads, mouse, pachinko, XE-1AP.
3. The HuCard ROM in 512 KB of block RAM (no SDRAM before MSX P2 has proven it on hardware):
   files up to 512 KB, or exactly 512 KB + the 512 byte header of a copier. Street Fighter II
   (2.5 MB, its own mapper) needs P2.
4. Two load lines like the two load entries of the MiSTer core: "HuCard" (*.pce, *.bin) and
   "SuperGrafx" (*.sgx).
5. Backup RAM (2 KB at page F7, always on without the CD unit, as upstream) in BRAM, not saved
   to the SD card (P2).
6. Pad 1 only: cursor keys = D-pad, X = I, Z = II, Space = Select, Return = Run; joystick
   port 1 = D-pad, fire = I (one fire button); port 2 through "Flip joystick ports".
7. Pause when the menu is open holds the CPU (CPU_PAUSE_EN) and mutes the audio; the video keeps
   running.
8. Video on clk_sys (42.95 MHz; upstream: CLK_VIDEO = 2 x clk_sys), pixel enable = VIDEO_CE_FS.
   OSM raster 512 x 448 (32 x 28 characters): the overlay counts every 4th clock (15 kHz) or
   every 2nd (scandoubled), 540 columns per line in every dot clock mode.
9. Menu (21 lines): HuCard, SuperGrafx, Overscan visible, Border: Black, Sprites: No limit,
   Colors: Raw RGB, Audio Boost (No / 2x / 4x), ROM Data Swap, Flip joystick ports, Pause when
   menu open, Volume (10% steps) with Stereo Mix, HDMI, VGA, OSM, About & Help. Defaults as
   upstream (overscan hidden: 231 lines, original border and colors, 16 sprites per line, no
   boost), Pause when menu open on, HDMI 720p 60 Hz, Scanlines filter.
10. Space on a loaded HuCard line ejects it: the core restarts without a HuCard (ROM reads FFh),
    only the background color is left.
11. The PSG low-pass filter gets the core reset (upstream leaves it open).

## Open issues

- License: the machine HDL of the MiSTer core (HUC6280, huc6260, huc6270, huc6202, psg,
  pce_top) carries no license statement, and FPGAPCE says "All rights reserved". Everything
  stays local until that is cleared.
- R3 build (P1 is R6 only).
- No backup RAM saving, no CD-ROM, no Arcade Card, no Street Fighter II mapper (SDRAM, P2).
- Joysticks: one fire button (I); II, Select and Run only from the keyboard. No multitap.
- psg.vhd LFO: the study's width fix (xor "10000", "intent assumed") still needs a check
  against MiSTer with a game that uses the LFO.

## Hardware test list (P1, build main-83754243)

Setup (the SD card in before loading the core; `sd/pce` holds the settings file
pcemega65-P1.cfg, 103 bytes of FFh, and test/testcard.pce, testcard_hdr.pce, testcard.sgx):

```
scp -r 'nasone:builds/pce/main-83754243/sd/pce' /tmp/ && mkdir -p /media/flag/MEGA65FDISK/pce && cp -r /tmp/pce/* /media/flag/MEGA65FDISK/pce/
scp 'nasone:builds/pce/main-83754243/pce-main-83754243-r6.bit' /tmp/ && m65 -q /tmp/pce-main-83754243-r6.bit
```

1. **Start:** the core starts without a HuCard (an empty screen, no hang). Help opens the menu
   (21 lines); About & Help shows two help pages.
2. **Test HuCard:** "HuCard" -> `test/testcard.pce`. The core restarts and shows "MEGA65 PCE TEST
   HUCARD" with green blocks on CPU, BLOCK MOVES, CPU SPEED, WORK RAM, ROM BANKS 1-63, VRAM DMA,
   VBL + RASTER IRQ, TIMER IRQ and VCE PALETTE, no block on SUPERGRAFX, a yellow block on PAD,
   "ALL TESTS PASS", a magenta square at the bottom right and a 440 Hz tone.
3. **Pad:** cursor keys, X (I), Z (II), Space (Select), Return (Run): PAD turns green once all 8
   were pressed. A joystick in port 1 moves and fires the same way (one button: I).
4. **Header:** "HuCard" -> `test/testcard_hdr.pce` (512 KB + a 512 byte header): the same
   screen as in 2.
5. **SuperGrafx:** "SuperGrafx" -> `test/testcard.sgx`: as in 2, and SUPERGRAFX green.
6. **Eject:** Space on the HuCard line: only the background color is left; loading again works.
7. **Size check:** a file over 512 KB (any file renamed to .pce) gives "The file is too big"
   and an empty .sgx file an error, both without a hang.
8. **Options:** Overscan visible (more lines), Border: Black, Sprites: No limit, Colors: Raw
   RGB, Audio Boost 2x / 4x (louder), Flip joystick ports (the joystick in port 2 drives the
   pad). ROM Data Swap on, then load the test HuCard again: it must not start; off and load
   again: all green.
9. **Video and audio:** Volume, Stereo Mix, every HDMI mode and filter, the VGA modes incl.
   15 kHz; Pause when menu open: the tone stops while the menu is open, and the picture stays.
10. **Settings:** change some settings and reload the core: they are kept.
11. **Your own HuCards** (.pce/.bin up to 512 KB, Japanese and US cards; a US card in the
    bit-swapped format needs ROM Data Swap) and a SuperGrafx game (.sgx) play with sound.
