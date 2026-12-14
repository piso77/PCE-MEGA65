# PC Engine P3B (the Controls submenu: padkit sticks and keys): notes

## State

P3B ports the padkit controls of the Lynx pilot (Lynx-MEGA65 `5225816..ae12afa`, notes
`CORE/p4/NOTES.md`, P4B and P4C) to the PC Engine, on top of the P3 + CD1 build `main-69155f29`
(never run on hardware: its test list is part of this one). padkit `735a04e` (the second page
of the test screen on F1), copied unchanged; nothing in the padkit repository was edited.

- **M1 (HDL)** `d818f9b`: the two stick decoders and the register of the test screen in
  mega65.vhd (device 0x0107), the 6-button word for the Shell (device 0x0108), the Sticks and
  Keys lists into main.vhd, the keys word with the "follow" entries; the menu and Help in
  config.vhd; the bench tb_m65pad (mega65.vhd level) with 25 mutants; the PCE benches again.
- **M2 (Shell)** `656a444`: Test the sticks, Default sticks, Default keys, the PT_* tables with
  8 keys, check_rom.sh in make_rom.sh; pce_controls_test.py, rom_listing_test.py, padkit's
  stick_test_test.py; the whole Shell suite.
- **M3 (build)** `main-656a4441`, R6: timing met at the first pass (WNS +0.342 ns, WHS
  +0.029 ns), no re-roll; 32,079 LUT, 27,926 FF, 236 BRAM tiles, 78 DSP; its SD folder (7,005
  files, 805 MB). **Not run on hardware.**
- **M4**: these notes, the test list at the end.

## What P3B changes

### The menu (config.vhd; CORE_VERSION "P3B", 375 lines, OPTM_DY 24)

The line "6-button pad: %s" of the main menu becomes the line **Controls**, a submenu with two
submenus; Turbo Tap and Flip joystick ports move into Sticks. The main menu: 26 -> **24 rows**.

```
 Controls -------> Controls
                    Sticks -------> Sticks
                    Keys ----+       Port 1: 2 btn C64        6 stick types (padkit)
                    Back     |       Port 2: 2 btn C64
                             |       Fire: I                  each: I II III IV V VI
                             |       B2: II                         Select Run Nothing
                             |       B3: Run
                             |       Select: Select
                             |       Start: Run
                             |       6-button pad: Auto       Off Auto On (as P3)
                             |       Turbo Tap
                             |       Flip joystick ports
                             |       Test the sticks          an action
                             |       Default sticks           an action
                             |       Back
                             +----> Keys
                                     I: X (C in 6-btn)        the "follow" entry, then
                                     II: Z (X in 6-btn)       Z X C V A S D Q W 1 2
                                     III: Z    IV: A          Space Return (13 keys)
                                     V: S      VI: D
                                     Select: Space
                                     Run: Return
                                     Default keys             an action
                                     Back
```

### The HDL, with one example traced: Fire of a stick in port 2, "Flip joystick ports" on

```
 joystick port 2 ---> pad_decoder (type of port 2) ---> main_pad2 ---> pad_register words 4-6
 (lines and pots)     mega65.vhd, padkit                 Fire = bit 4    (the test screen)
                                                              |
         gate: register 7 (the Shell's copy of the CSR, joystick bit of port 2) and
               register 0 (test screen open: nothing passes)  --> main_pad2_on
                                                              |
         "Flip joystick ports" (menu bit, after the decoders) +--> main_pad1_pce: pad 1
                                                              |
 main.vhd pad_proc:  the list of Fire (Sticks: I) ---------> joy_0 bit 4: button I of pad 1
                     III-VI only while six_active (On, or Auto with a 2.5 MB HuCard)
 MEGA65 keyboard --> key_list (13 keys) --> the Keys lists --> joy_0 (not while the test
                     screen is open); the same keys word (cursor keys 3:0, the eight
                     buttons 11:4) --> pad_register word 8 (the KEYS page)
```

- The framework's own flip (qnice_flip_joyports_o) stays '0': the core flips after the
  decoders, so each stick type and the test screen stay with the physical port.
- The "follow" entries of I and II are key code 13 in main.vhd: I = C while the 6-button
  protocol is on, else X; II = X on, else Z. The protocol is pce_core's six_active (On, or Auto
  with a 2.5 MB HuCard), the signal P3 used, so the keys at the defaults are those of P3. The
  keys and stick buttons of III-VI are ANDed with six_active (both pads).
- pad_proc is one register (P3 had none): a key or stick reaches the core one clock later
  (23 ns); tb_keys' test T allows 2 clocks after a switch of the protocol and passes.
- Pad 2 (the stick of port 2, read through the Turbo Tap) now gets all five stick buttons
  through the lists (P3: d-pad and fire); the keys stay on pad 1.

### The Shell (m2m-rom.asm, pce_controls.asm, padkit's stick_test.asm)

- HANDLE_CORE_IO: CD_SERVICE first, as in P3, then PT_CORE_IO (the CSR into register 7);
  pce_cd.asm is untouched.
- OSM_SEL_POST: **Test the sticks** -> the line cleared (FORCE_MENU 0), PCE_PT_KEYS, PT_RUN.
  **Default sticks** -> the line cleared, Turbo Tap off, Flip off, then PCE_DEFAULTS over the
  two stick types, the five button lists and the 6-button pad. **Default keys** -> the line
  cleared, PCE_DEFAULTS over the eight Keys lists. Both draw the menu again (OPTM_SHOW); the
  menu stays open; the settings file gets the change when the menu closes.
- PCE_PT_KEYS fills PT_KEYLISTS (RAM, 8 pairs) for the KEYS page: a selected "follow" line
  shows as a one-line list with the key in effect (I: X or C, II: Z or X, from the 6-button
  word of device 0x0108, read when the screen opens); III-VI get no box (size 0: an empty row)
  while the protocol is off.
- F1 (the page key of the test screen) is no Shell shortcut: shortcuts_pce.asm has none, the
  framework's shortcuts are F9, F11 and F13 and run only while the menu is closed, and F1 of
  the file browser (the internal SD card) works only inside the browser.

## Evidence

### tb_m65pad.vhd (new, `CORE/sim/run_m65pad.sh`): mega65.vhd with main.vhd and a pce_core stub

Phases A-I (header of tb_m65pad.vhd): the keys of P3 at the defaults in all four 6-button
cases, the sticks after the first register 7, the guard of the decoder, the test screen
(nothing reaches the core, register 8 shows the keys), the framework's port bits, 3- and
5-button types, the lists changed, a list without a set bit, the defaults again, Flip (each
port keeps its type, the keys stay on pad 1, Turbo Tap reaches the core), the QNICE reset.
- **END PASS, 447 checks** (117 ms simulated in 637 s; log `~/builds/pce/p3b-work/m65pad_2.out`).
- **Mutants: 25 of 25 caught**, none failed to compile (`PAR=5 ./run_m65pad.sh mutants`, 39 min,
  each stops at its first error; `~/builds/pce/p3b-work/m65pad_mutants.out`): lists_swapped,
  no_gate, port2_pin9_of_port1, pots_swapped, no_test_gate, keys_word_gated, no_mux,
  keys_reach_pce, keys_word_shifted, follow_ignores_six, key_list_short, type_of_port1,
  test_on_not_to_main, follow_ii_wrong, keys_on_pad2, fol_code_off_by_one, six_word_stuck,
  joy_on_swapped, flip_in_framework, keys_vi_ungated, flip_ignored, turbotap_lost,
  sticks_vi_ungated, pad2_from_port1, b3_list_short.

### The PCE benches again (main.vhd changed)

| Bench | Result |
|---|---|
| tb_keys (P3: 178 checks) | **178 checks, 0 errors: PASS**; the maps at the defaults, every check of P3 as it was |
| mutate_keys.sh | **11 of 11** caught (main_mutants.sh rewritten for pad_proc, the same 11 ideas) |
| tb_core, full path (P3: 66 checks; main.vhd with the new pad ports at the defaults, pce_load, the SDRAM model, the Shell's loader protocol) | **66 checks, 0 errors: PASS** (1,854 ms simulated in 53 min; `~/builds/pce/p3b-work/full_control.out`) |
| CD bench (a), the synthetic disc (P3: PASS at 1,600 ms; the CD path through main.vhd, pce_load and cd_link) | **PASS** at 1,600 ms (54 min): the System Card takes the disc (READ6 of the program), the 32 KB program equal in the CD RAM, it runs (marker A5 5A), its cd_read of records 40-43 0 bytes wrong; cd_sys_check 0 errors, tb_cd_sys 2 checks (`~/builds/pce/p3b-work/cd_a/`) |
| tb_bram_sd (P3: 93 checks; it compiles globals.vhd) | **93 checks, 0 errors: PASS** |

tb_cd_link, tb_pce_load, tb_cd_pause and the core alone (tb_core without FULLPATH, 52 checks)
were not run again: none of their files changed (they do not compile globals.vhd, main.vhd or
mega65.vhd; tb_core.sv changed only inside `ifdef FULLPATH`).

### Shell (QNICE emulator), all on the P3B tree (`~/builds/pce/p3b-work/shell_suite.sh`, logs in `suite/`)

| Test | Result |
|---|---|
| pce_controls_test.py (new, as lynx_callbacks_test.py) | **PASS, 100 checks, 43 of 43 mutants** |
| stick_test_test.py (padkit's, copied) | **PASS, 72 of 72 mutants** (`--mutants`) |
| rom_listing_test.py (from the Lynx) | **PASS**: PT windows 0x7000, PT_DEVICE = C_DEV_PCE_PAD, PCE_PADMODE_DEV = C_DEV_PCE_PADMODE, PT_KEYCOUNT 8, stack 1,640 words and 115 free, the check_rom.sh cases |
| pce_menu_check.py | **PASS, 215 checks** (main menu 24 rows, every C_MENU constant, the lists, their defaults, one-letter labels, the five Help pages) |
| menu_test.py run | **ALL TESTS PASSED** (heap: peak 5,383 of 5,573, headroom 190) |
| pce_callbacks, pce_bram_auto (19 of 19 mutants), pce_bram_writeback, pce_hucard_load | PASS |
| pce_cd_test mount, synth, seek, drive, count | PASS; the counts equal those of the P3 sources |
| bankdepth (margin 27), browse_nav, hidden_redraw, loadcopy, loadtime, mount_reject, next_disk, remount, rosm_save, saving_text, typematic | PASS |
| strrom_test | **setup error**: its reference build puts the strings back into the code; 25,671 + 8,175 words no longer fit below 0x8000 ("address 0x8000 occurs twice"); P3 still fit (23,957 + 8,175) and ran with only its known P1 failures (the C64 entries) |

## Performance (before -> after)

### Vivado (R6; `main-69155f29` -> `main-656a4441`)

| | `main-69155f29` (P3) | P3B `main-656a4441` |
|---|---:|---:|
| LUT | 31,051 | **32,079** |
| FF | 26,161 | **27,926** |
| BRAM tiles | 236 | **236** |
| DSP | 78 | **78** |
| WNS (ns) | 0.171 | **0.342** |
| WHS (ns) | 0.036 | **0.029** |
| clk WNS / WHS | 2.852 / 0.099 | 2.905 / 0.094 |
| audio_clk WNS / WHS | 62.587 / 0.120 | 62.335 / 0.111 |
| hdmi_clk WNS / WHS | 2.203 / 0.066 | 1.853 / 0.045 |
| hr_clk WNS / WHS | 0.920 / 0.061 | 1.324 / 0.070 |
| main_clk WNS / WHS | 3.199 / 0.052 | 5.105 / 0.029 |
| qnice_clk WNS / WHS | 0.171 / 0.036 | 0.443 / 0.036 |
| sdcard_clk WNS / WHS | 32.050 / 0.264 | 32.126 / 0.293 |
| sdram_clk WNS / WHS | 3.642 / 0.121 | 5.595 / 0.159 |
| hr_rwds WNS / WHS | 0.377 / 0.183 | 0.384 / 0.193 |

Between clocks (WNS / WHS, an empty WHS: no hold check):

| Pair | P3 | P3B |
|---|---:|---:|
| div_clk -> clk | 8.262 / 0.318 | 8.433 / 0.217 |
| qnice_clk -> clk | 0.752 / 2.283 | 0.649 / 2.361 |
| main_clk -> audio_clk | 6.746 / - | 6.814 / - |
| clk -> hdmi_clk | 6.191 / - | 5.578 / - |
| qnice_clk -> hr_clk | 18.840 / - | 18.883 / - |
| hr_rwds -> hr_clk | 0.366 / - | 0.342 / - |
| hr_clk -> hr_clk_del | 0.541 / 7.444 | 0.343 / 7.518 |
| hr_clk -> hr_ck | 0.696 / 0.176 | 0.696 / 0.176 |
| clk -> main_clk | 6.861 / - | 7.334 / - |
| qnice_clk -> main_clk | 3.815 / - | 3.196 / - |
| sdram_clk -> main_clk | 4.646 / 1.445 | 5.205 / 0.618 |
| clk -> qnice_clk | 7.050 / - | 7.024 / - |
| hdmi_clk -> qnice_clk | 6.942 / - | 6.370 / - |
| hr_clk -> qnice_clk | 6.309 / - | 6.630 / - |
| main_clk -> qnice_clk | 4.237 / - | 5.823 / - |
| sdcard_clk -> qnice_clk | 4.540 / 0.440 | 5.082 / 0.349 |
| qnice_clk -> sdcard_clk | 6.737 / 0.103 | 6.653 / 0.144 |
| sdram_clk -> sdram_clk_pin | 2.328 / 3.629 | 2.328 / 3.629 |
| main_clk -> sdram_clk | 5.659 / 0.069 | 7.639 / 0.124 |
| sdram_dq_clk -> sdram_clk | 1.147 / 8.534 | 1.144 / 8.537 |
| sdram_clk_pin -> sdram_dq_clk | 1.751 / 1.382 | 1.751 / 1.382 |
| hr_clk -> hr_rwds | 0.578 / - | 0.516 / - |

- **LUT +1,028 (+3.3 %), FF +1,765 (+6.7 %), BRAM and DSP unchanged.** Where they go (the
  hierarchical utilization of both routed designs, `~/builds/pce/p3b-work/compare/`):
  - the core (`CORE`) **+533 LUT / +578 FF**: the two decoders 51 LUT / 63 FF each;
    pad_register 87 / 350 (338 FF are its two cdc_stable, the pad words and the keys word);
    the gate, the flip and the lists in mega65.vhd +200 / +58; main.vhd +142 / +41 (pad_proc
    and the maps of the lists);
  - the framework **+496 LUT / +1,187 FF**: its crossing into the core clock (`i_qnice2main`,
    an xpm_cdc_array_single of the menu bits, the paddle values and the CSR) +979 FF (P3: 185;
    the bits of the fifteen new lists and the four paddle values of 8 bits are now read by the
    core, about 196 more bits); the paddle reader (`i_mouse_paddles`) +56 LUT / +192 FF (no
    logic read the paddles in P3, so Vivado had removed its counters); the menu's config ROM
    (`shell_cfg`, 375 lines instead of 115) +403 LUT; QNICE_SOC +16 FF.
  - As in the Lynx (its padkit step: core +329 LUT / +465 FF, framework +311 / +881), most of
    the new FF are the framework's crossing of the menu bits.
- **WNS +0.342** is now the framework's HyperRAM receive FIFO (`hr_rwds -> hr_clk`, its 2 ns
  max-delay path, 0 logic levels; P3 0.366 on that pair); P3's worst, qnice_clk +0.171, is
  **+0.443** (below).
- **WHS +0.029**: main_clk, inside the framework's scaler (`i_ascal`, `i_dw_reg -> i_dpram`);
  P3's main_clk hold was +0.052. A path of the framework, not of the new logic.

### Shell ROM and RAM

| | P3 `main-69155f29` | P3B `main-656a4441` |
|---|---:|---:|
| Shell ROM (words of 28,672) | 23,957 | **25,671** (+1,714: padkit's screen about 1,444, pce_controls.asm, OSM_SEL_POST) |
| String ROM | 8,175 characters in 180 strings | the same |
| Variables | HEAP 0x82F0 | HEAP 0x8349 (+89: stick_test_vars 73, PT_KEYLISTS 16) |
| MENU_HEAP_SIZE | 2,320 (peak 2,135) | **5,573** (peak 5,383, headroom 190) |
| HEAP_SIZE (RELEASE) | 27,888 | **24,426** |
| File browser entries | 3,947 | **3,452** |
| Stack | 1,520 words, 515 free while a callback draws the menu again | **1,640 words, 115 free** |

### QNICE instructions (emulator; P3 measured about 12.8 M instructions per second)

| Path | P3 | P3B |
|---|---:|---:|
| HANDLE_CORE_IO without CD_SERVICE (every HANDLE_IO) | 22 | **38** (+16: RSUB PT_CORE_IO and its 15; about 1.3 us) |
| CD_SERVICE: sector tick mean / max, idle poll, mount of disc A | 7,655 / 7,785, 54, 99,465 | **the same** (pce_cd.asm untouched; measured on both trees) |
| OSM_SEL_POST of another line (with its RSUB) | 8 | 14 |
| OSM_SEL_POST HDMI filter, without LOAD_HDMI_FILTER | 8 | 15 |
| Test the sticks before PT_RUN (6-button off / on) | | 145 / 126 |
| PCE_PT_KEYS (off / on; in the line above) | | 134 / 115 |
| Default sticks (all at the default / all 8 lists changed) | | 799 / 815 |
| Default keys (all at the default / all 8 lists changed) | | 1,106 / 1,120 |
| The test screen (padkit's emulator, 32 x 28 with 8 keys) | | F1 to the keys 24,522 (about 1.9 ms), back 6,399; a poll without a change 70; the stack at most 24 words below PT_RUN's caller |

The last four rows leave out the framework routines they call (counted by the test with its
stubs: FORCE_MENU 3 or 11 / 1 or 8 times, GET_SETTING 2 or 8 times, OPTM_SHOW once); with
the real Shell, OPTM_SHOW's redraw of the submenu is the larger part.

## Decisions to review (the recommended option was taken each time)

1. **Three menu levels**: the main menu line Controls, then Sticks and Keys, then each list;
   OPTM_DY 24 everywhere. One-letter entries end with a space ("I ", "V ", "Z "), the Lynx
   lesson against a stray letter.
2. **Flip in the core**: "Flip joystick ports" swaps the two decoded pads after the decoders and
   the gate (qnice_flip_joyports_o = '0'); each port keeps its stick type, and the test screen
   always shows the physical ports.
3. **Absent buttons, the simplest way**: main.vhd ANDs III-VI of both pads with six_active,
   from the keys and from the sticks, and the keys word of register 8 too. A stick button
   mapped to III-VI while the protocol is off does nothing in the game; the test screen's
   PORT block still names its button (e.g. "[Fire  ] III") and shows it pressed (the screen
   tests the stick, not the mapping).
4. **The follow entries use six_active**, the protocol of the core (On, or Auto with a 2.5 MB
   HuCard), not the menu line, so Auto follows the HuCard as the keys of P3 did. The keys stay
   on pad 1.
5. **The KEYS page shows the key in effect**: at each "Test the sticks" PCE_PT_KEYS reads the
   6-button word (C_DEV_PCE_PADMODE 0x0108, read only, bit 0 through an xpm_cdc_single) and
   shows a selected follow line as its key of the moment (X or C, Z or X); III-VI have no box
   while the protocol is off. A fixed key chosen in the list of I or II shows as itself.
6. **Pad 2 gets all five stick buttons** through the same lists as pad 1 (P3: d-pad and fire).
7. **Default sticks** also sets "6-button pad" back to Auto and turns Turbo Tap and Flip
   joystick ports off (every item of its submenu, as the brief).
8. **pad_proc is one register** (one clock, 23 ns).
9. **Device ids** 0x0107 (pad register) and 0x0108 (the 6-button word); 0x0109 and 0x010A
   stay free.
10. **Heap**: MENU_HEAP_SIZE 5,573 (headroom 190, as the Lynx); the total heap 30,208 ->
    29,999 for 89 words of variables and 120 more words of stack, so 115 words stay free while
    a callback draws the menu of 375 lines again (the Lynx: 115; rom_listing_test wants 100).
    The file browser keeps **3,452 entries instead of 3,947**; P3 tests 19-20 get new folders.
11. **Help**: a new page 2 "Controls" (5 pages); page 1 keeps the default keys and says "Fire:
    I, B2: II".
12. **The SD folder** is P3's with new browse folders; the copy command removes the card's
    /pce/browse first (P3's folders held more files) and, like P3's, overwrites bram.sav and
    mb128.sav.
13. **The test list keeps the P3 + CD1 tests**, changed only where P3B moved something (test 1:
    the menu and five Help pages; tests 2-5: "6-button pad" is in Controls -> Sticks; tests
    19-20: the new counts).

## Deviations from the brief

- M1 holds the menu, CORE_VERSION and the Help text of config.vhd (the brief puts the menu in
  M2): the C_MENU constants of mega65.vhd need the menu. M1 alone does not boot the menu (the
  menu heap of P3 is too small); M2 follows it.
- M1 was committed while three runs were still going (the 25 mutants of tb_m65pad, the
  full-path tb_core, the CD bench (a)); all three passed afterwards (above), nothing changed.
- strrom_test (the framework's) can no longer build its reference (above); not changed.

## What is not verified

- **Everything on the board**: the whole test list below. **padkit has not passed on hardware
  in any core yet**: the Lynx P4B build had dead sticks (the .EQU bug), and its fix build P4C
  `main-38ad7161` was not tested when these notes were written.
- The real Shell against the HDL register: tb_m65pad drives the QNICE bus as the Shell does;
  stick_test.asm runs only in padkit's emulator test (with stubs).
- The framework routines in the Default actions (FORCE_MENU, GET_SETTING, OPTM_SHOW) and the
  test screen run with stubs in the emulator; their real cost is not measured.
- mutate_core.sh (the mutants of the whole core bench) was not run again; the full-path bench
  ran once.
- The file browser at 3,452 entries: arithmetic; tests 19-20 check it.
- The paddle path: tb_m65pad drives the paddle values of the framework (main_pot*_i) directly;
  the framework's paddle reader with the real pins 9 and 5 runs only on the board.
- The new texts on screen (the menu, the five Help pages, the test screen on the 32 x 28 OSM):
  pce_menu_check.py and padkit's emulator test check their sizes; nobody has seen them.

## padkit issues

- stick_test.asm (735a04e): the C preprocessor of make_rom.sh warns four times "missing
  terminating ' character" (apostrophes in comments, lines 37, 91, 98, 262). Harmless: the
  comments are dropped and the ROM is right (check_rom.sh, rom_listing_test). Not worked around.
- Nothing else: the README's interface (PT_DEVICE, PT_LISTS, PT_KEYCOUNT, PT_KEYLISTS,
  PT_KEYBTNS, word 8, the hooks) was enough; the KEYS lists of the PC Engine change with the
  6-button protocol, so PCE_PT_KEYS rewrites PT_KEYLISTS (in RAM) before PT_RUN.

## The P3B build `main-656a4441` (2026-12-14, 15:35 to 15:59)

From `656a444`, a clean tree (tracked files), through `STUDY_VIVADO_SLOTS=2
~/builds/study-vivado.sh ~/builds/pce/build.sh` (log `~/builds/pce/build-656a444.log`, 23 min
beside an SMS build): check_units 143 design units (P3: 140), no name used twice; no RAM built
of flip-flops (Synth 8-4767: 0); the critical warnings are those of P3 (3 Synth 8-5550 in
HUC6280_MC.vhd, 2 Place 30-722 for SDRAM pins); **timing met at the first pass, no re-roll**;
routed: 58,396 nets (P3 55,907), 0 routing errors. Bitstream
`~/builds/pce/main-656a4441/pce-main-656a4441-r6.bit`. The repository's CORE-R6.xpr is
unchanged; the build copy's has only Vivado's usual changes (Path, the run Dir, GeneratedRun, a
report name). The numbers before and after are under "Performance" above.

- **qnice_clk +0.443** (P3 +0.171): the half cycle from the MB128 mount buffer
  (`i_mb128_mount_buf`, a block RAM) into the QNICE CPU's ADDR_Bus_reg[7], 10 logic levels:
  the read multiplexer of the QNICE bus, the kind of path P3 had (ADDR_Bus into the file
  browser's name store). The register of the test screen adds one more device to that
  multiplexer; it is not on the worst path.
- **The new logic:** padkit's crossing qnice_clk -> main_clk (`pad_register_inst/cdc_ctl_inst`,
  the test-on and joystick bits) is timed as the other crossings of that pair, "MaxDelay Path
  8.000ns" datapath only: worst +6.045. The pair main_clk -> qnice_clk, which now also
  carries the pad words and the keys word into the register, +5.823 (P3 +4.237). The decoders into main.vhd: worst hold
  +0.073 (`pad2_inst/pad_o_reg[3] -> main_inst/joy_1_reg[0]`); no path of the decoders, of
  pad_register or of pad_proc is among the worst setup paths of main_clk.
- **check_timing** as P3, except 33 input ports without an input delay (P3: 29): the four
  paddle pins (pins 9 and 5 of both ports), now read: the framework's paddle reader
  (`i_mouse_paddles`, mega65-core's mouse_input in qnice_wrapper.vhd) feeds the decoders;
  nothing read the paddles in P3, so Vivado had removed its counters. The reader samples the
  pins as in every core that reads paddles.

**The SD folder** `~/builds/pce/main-656a4441/sd/pce/` (`~/builds/pce/p3b-work/sd_p3b.sh`):
7,005 files, 805 MB. From the build: **pcemega65-P3B.cfg** (375 bytes of FFh), bram.sav,
mb128.sav, test/ (the test HuCards and save files, all equal to P3's; test/README.txt with the
P3B headline). From the CD1 staging (`~/builds/pce/cd1-work/sd_stage/pce`), as in P3:
cd_bios.rom (MD5 38179df8f4ac870017db21ebcbf53114), cd/ (776 MB, the four discs), games/ (17
MB; games/README.txt gets a P3B paragraph: "6-button pad" and "Turbo Tap" are in Controls ->
Sticks). New: README.txt (with a section "Controls"), browse/ (full/ 3,451 and over/ 3,452
empty .pce files, browse/README.txt). `~/builds/pce/main-656a4441/sd/MD5SUMS`: 101 files
(browse/ left out); against P3's MD5SUMS only the three READMEs and the settings file differ;
the discs equal the staged copies. Every file the test list names is there.

## Hardware test list for `main-656a4441` (P3B)

Setup (the SD card in the desktop). If the card already holds `/pce/pcemega65-P3.cfg` (from
P3), note its checksum first: `md5sum /media/flag/MEGA65FDISK/pce/pcemega65-P3.cfg >
/tmp/p3cfg.md5` (test C10 compares it). Then:

```
rm -rf /tmp/pce && scp -r 'nasone:builds/pce/main-656a4441/sd/pce' /tmp/ && mkdir -p /media/flag/MEGA65FDISK/pce && rm -rf /media/flag/MEGA65FDISK/pce/browse && cp -r /tmp/pce/* /media/flag/MEGA65FDISK/pce/
scp 'nasone:builds/pce/main-656a4441/pce-main-656a4441-r6.bit' /tmp/ && m65 -q /tmp/pce-main-656a4441-r6.bit
```

The folder (about 800 MB, the discs of P3) holds the new **pcemega65-P3B.cfg** (375 bytes of
FFh: this build starts at the menu defaults; it never reads or writes `pcemega65-P3.cfg`),
bram.sav, mb128.sav, cd_bios.rom, test/, games/, cd/ and browse/ (new folders: the browser
keeps 3,452 entries now). As in P3 the copy overwrites bram.sav and mb128.sav; the old
/pce/browse is removed first (P3's folders held more files). This build shows the box "Load
time" after every load from the menu (P3's LOAD_TIMING); Return closes it.

Devices (as in the Lynx P4C list): the **Sega pad adapter** (OpenC64MegaDrivePadAdapter, J4 on
C64, the Sega 3-button pad: B = Fire, C = B2), the **HID2AMI + F500** (C64 mode: SW1 OFF, SW2
ON; T1 fire, T3 button 2, T2 up, B2 down), the **USB4AMI + 8BitDo** (C64 mode, blue LED: one
fire), a **plain 1-button stick**. Adapters can be swapped with the power on. Menu paths:
everything of the sticks and keys is under **Controls** (main menu) -> **Sticks** or **Keys**.

The test HuCard `test/testcard.pce` (512 KB: with "6-button pad: Auto" the protocol is off)
has three rows for the pads; each stays green once reached, a new load or a reset of the core
starts it again:
- row 15 **PAD**: yellow until up, right, down, left, I, II, Select and Run of pad 1 were seen;
- row 21 **6-BUTTON**: yellow until III, IV, V and VI of pad 1 were seen (only with the
  6-button protocol on);
- row 22 **TURBO TAP**: yellow until up, right, down, left and I of pad 2 were seen ("Turbo
  Tap" on).

### Controls (new in P3B)

C1. **Start, Help and the menu.**
   a. The welcome screen says "PC Engine for MEGA65 P3B". Help has **5 pages** (counters "(n of
      5)"): 1 the keys ("Keys of pad 1 (defaults):" ... "(Turbo Tap). Fire: I, B2: II."),
      **2 the new Controls page** ("Menu line Controls:" ... "Test the sticks: what the sticks
      send, live. F1: the keys. Run/Stop or Help: back." ... "Default sticks, Default keys: the
      submenu to its defaults."), 3 the backup RAM and the MB128, 4 the CD-ROM, 5 the menu keys.
   b. The main menu has **24 lines** and fits the screen: PC Engine for MEGA65; HuCard,
      SuperGrafx, CD-ROM, Backup RAM, MB128 file; Overscan visible, Border: Black, Sprites: No
      limit, Colors: Raw RGB, Audio Boost, ROM Data Swap, **Controls**, MB128, CD fast seek,
      Pause when menu open, Volume, HDMI, VGA, OSM; About & Help, Close Menu. "6-button pad",
      "Turbo Tap" and "Flip joystick ports" are no longer in it.
   c. Controls: "Sticks", "Keys", "Back to main menu". **Sticks**: "Port 1: 2 btn C64", "Port
      2: 2 btn C64", "Fire: I", "B2: II", "B3: Run", "Select: Select", "Start: Run",
      "6-button pad: Auto", "Turbo Tap" (off), "Flip joystick ports" (off), "Test the sticks",
      "Default sticks", "Back". **Keys**: "I: X (C in 6-btn)", "II: Z (X in 6-btn)", "III: Z",
      "IV: A", "V: S", "VI: D", "Select: Space", "Run: Return", "Default keys", "Back". Each
      list opens with its headline ("Port 1 stick type", "Stick Fire", "Stick button 2 (B2)",
      "6-button pad", "Key for I", ...); Run/Stop leaves a list, then a submenu.
   d. **No stray letters**: Fire to "Select", then to "V ": the line reads "Fire: V" and
      nothing after it; B2 to "Nothing", then "I": "B2: I"; Key III to "Return", then "C":
      "III: C"; Key I to "Space", then its first entry: "I: X (C in 6-btn)". Then "Default
      sticks" and "Default keys" (C9 checks them in detail).
C2. **The keys at the defaults are the keys of P3.**
   a. `test/testcard.pce` with "6-button pad: Auto": the cursor keys, X (I), Z (II), Space
      (Select) and Return (Run) turn row 15 green; C, A, S and D do nothing (row 21 stays
      yellow).
   b. "6-button pad: On", load `test/testcard.pce` again: C = I, X = II, Z = III, A = IV,
      S = V, D = VI: rows 15 and 21 green (row 15 with the cursor keys, C, X, Space, Return).
      Back to Auto.
   c. P3 tests 2, 4 and 5 below check the same in games (SF2' with six buttons, Dragon's Curse
      with two).
C3. **Sticks at the defaults ("2 btn C64")**: first on the test screen (C5), then on
   `test/testcard.pce` with "Turbo Tap" on (Sticks).
   a. The Sega pad adapter in **port 1**: the d-pad, B = I, C = II; with Space and Return on
      the keyboard row 15 turns green.
   b. The same adapter in **port 2**: row 22 turns green (pad 2 through the Turbo Tap). In
      `games/bram/Bomberman 93 US.pce` ("Turbo Tap" on) player 2 walks and drops bombs with it.
   c. The HID2AMI + F500 in port 1: T1 (or T4, B3, B4) = I, T3 (or B1) = II, T2 = up, B2 = down.
   d. The USB4AMI + 8BitDo in port 1: the directions and the bottom-row 1st button = I, nothing
      else.
   e. A plain 1-button stick: the directions and I.
   f. Two devices, one per port, "Turbo Tap" on: two players in Bomberman 93. Then "Turbo Tap"
      off.
C4. **Wrong settings**: the HID2AMI (C64 mode) with its port at "3 btn C64": the test screen
   shows [B3] "ignored" (pin 5 is never at rest with it), and in a game the stick never presses
   Run; T3 (II) still works. Back to "2 btn C64": no "ignored", no B3.
C5. **The test screen** (Sticks -> "Test the sticks").
   a. **Page 1**: "Stick test", PORT 1 and PORT 2 one under the other, each with its type
      ("2 buttons C64 style") and only its buttons: "[Fire  ] I", "[B2    ] II"; a pressed
      direction or button in reverse; the lines "pin 9" and "pin 5" with a count and "open" or
      "pulled up"; at the bottom "Run/Stop: back to the menu" and "F1: keys". Set Fire to "VI"
      (Sticks), open the screen again: "[Fire  ] VI". Port 1 at "5 btn C64": "[B3    ] Run",
      "[Select] Select", "[Start ] Run"; with the HID2AMI + F500, T2 and B2 together (up +
      down) light [Select]. Back to the defaults.
   b. **F1: page 2, the keys** ("6-button pad: Auto", `test/testcard.pce` loaded: the protocol
      is off): "KEYS", the d-pad letters U L R D, then "[X     ] I", "[Z     ] II", **four
      empty rows** (III-VI: no buttons while the protocol is off), "[Space ] Select",
      "[Return] Run"; at the bottom "Run/Stop: back to the menu" and "F1: sticks". Each cursor
      key turns its letter reverse; X, Z, Space and Return their boxes; two keys at once, both.
      C, A, S, D, V, Q, W, 1 and 2 change nothing. F1: page 1 again; F1: page 2.
   c. **The follow entries**: "6-button pad: On", open the screen, F1: "[C     ] I", "[X     ]
      II", "[Z     ] III", "[A     ] IV", "[S     ] V", "[D     ] VI", "[Space ] Select",
      "[Return] Run"; each of those keys lights its box. The same with "Auto" while
      `games/sf2/SF2 Champion Edition JP.pce` is loaded (2.5 MB). "Off": as in b. Back to Auto.
   d. **Only Run/Stop and Help close it**, from either page: back in Sticks, "Test the sticks"
      not marked, the menu stays open. Return, Space, the cursor keys, F3, F9, F11, F13 and
      the sticks do not close it.
   e. "Pause when menu open" off, a game running behind the menu (Bomberman 93, or SF2'):
      while the test screen is open the game reacts neither to the sticks nor to the keys; with
      the menu open (no test screen) C of the Sega pad (B2) does not reach the game either.
      After the screen and the menu are closed, keys and sticks work again. "Pause when menu
      open" back on.
C6. **The lists** (Sticks), on `test/testcard.pce` and in a game.
   a. Fire = Run, B2 = Select: the Sega pad's B presses Run (a game starts or pauses), C
      presses Select.
   b. **Absent buttons**: Fire = III. "6-button pad: On", load the card again: B, then A, S
      and D (IV, V, VI; not Z) turn row 21 green: B is III. "6-button pad: Off" in SF2': B does
      nothing (the test screen still shows "[Fire  ] III" pressed: it shows the stick, not the
      game).
   c. B2 = Nothing: C does nothing.
   d. "Default sticks" (C9): back to I, II, Run, Select, Run.
C7. **Flip joystick ports** (Sticks; it now swaps the pads after the stick decoders).
   a. Flip on, "Turbo Tap" on, `test/testcard.pce`: the Sega pad in **port 2** drives pad 1
      (row 15 with Space and Return), in **port 1** pad 2 (row 22). The keys stay on pad 1.
   b. Each port keeps its type: Port 1 "1 button", Port 2 "2 btn C64", Flip on, the Sega pad
      in **port 2**, load the card again: the d-pad, B (I), **C (II)**, Space and Return turn
      row 15 green. Then Port 2 "1 button", load the card again: the same presses leave row 15
      yellow (C gives no II now; Z on the keyboard turns it green). The test screen shows the
      pad under PORT 2 both times. Back to "2 btn C64" for both.
   c. Flip off: as before. "Turbo Tap" off.
C8. **Remapped keys** (Keys): I = Space, II = Q, Select = V, Run = A. Page 2 of the test screen:
   "[Space ] I", "[Q     ] II", "[V     ] Select", "[A     ] Run", and those keys light them.
   `test/testcard.pce` ("6-button pad: Auto"): row 15 green with the cursor keys, Space, Q, V,
   A; X, Z and Return do nothing. Then "Default keys": X, Z, Space, Return again, on the screen
   too.
C9. **Default sticks and Default keys.**
   a. Sticks: Port 1 "3 btn C64", Port 2 "1 button", Fire "VI", Start "Nothing", "6-button
      pad: On", Turbo Tap on, Flip on; then "Default sticks": at once "Port 1: 2 btn C64",
      "Port 2: 2 btn C64", "Fire: I", "Start: Run", "6-button pad: Auto", Turbo Tap and Flip
      not marked; "Default sticks" itself not marked; the menu stays open; the Keys lines do not
      change. The test screen agrees.
   b. Keys: I "Space", Run "Q", then "Default keys": at once "I: X (C in 6-btn)", "Run:
      Return"; the Sticks lines do not change.
   c. Both again with everything at its default: nothing changes, no error screen.
   d. Saved like a hand selection: Port 1 "3 btn C64" and Key I "Space", close the menu,
      switch off after the LED is off, on, load the core (`m65 -q` as above): both kept; then
      "Default sticks" and "Default keys", close the menu, the same power cycle: "Port 1: 2 btn
      C64" and "I: X (C in 6-btn)".
C10. **Settings**: the first start of this build shows the defaults (the new
   pcemega65-P3B.cfg). Port 1 "3 btn C64", Fire "II", Key I "Space", "6-button pad: On",
   Turbo Tap on; close the menu, power cycle as in C9 d: all five kept. Then "Default sticks" and
   "Default keys", close the menu. With the card in the desktop: `md5sum -c /tmp/p3cfg.md5`
   says OK (if P3's file was there before the copy).

### P3 with CD1 (never run on hardware; the details in `CORE/p3/NOTES.md`, from line 756)

Each step as written there, with these changes: "6-button pad" is now in Controls -> Sticks;
Help has 5 pages (the CD-ROM page is page 4); the browse folders hold 3,451 and 3,452 files.

1. **Start** (p3:780): the LED green for a moment (bram.sav and mb128.sav mounted); the lines
   HuCard, SuperGrafx, **CD-ROM** (empty), "Backup RAM: bram.sav", "MB128 file: mb128.sav",
   MB128 (off), **CD fast seek** (off), Pause when menu open; Help page 4: "No CD music (CD-DA)
   yet".
2. **SF2' with Auto** (p3:791): `games/sf2/SF2 Champion Edition JP.pce`, the box: total about
   5,000 ms, bytes 2621440 (note total and copy); all six buttons (Z X C = III II I, A S D =
   IV V VI).
3. **Two more load times** (p3:795): Bomberman 94 (1 MB, about 2,000 ms), Alien Crush (256 KB,
   about 500 ms); note both totals.
4. **Dragon's Curse with Auto** (p3:798): the menus do not jump; X = I, Z = II, C A S D nothing.
5. **On, then Off** (p3:800): "6-button pad: On": Dragon's Curse misbehaves as in P2B; "Off":
   SF2' has only I and II. Back to Auto.
6. **MB128 rows** (p3:805): "MB128" on, `test/testcard.pce`: MB128 green, COUNT 0001 yellow;
   LED off, reset the core: COUNT 0002 green.
7. **Power cycle** (p3:808): "MB128" on, the test HuCard: COUNT 0003 green.
8. **"MB128" off** (p3:810): rows 23 and 24 show no block.
9. **The line "MB128 file"** (p3:811): `test/mb128_count5.sav`: COUNT 0006 green;
   `test/wrong_size.sav` refused; Space: `<Not saved>`; `mb128.sav` again.
10. **A.III.** (p3:818): `cd/a3/...cue`: the box (total about 1,000 ms, copy about 500 ms,
    bytes 262144; note them), the Super CD-ROM2 System 3.00, Run: A.III. starts; no CD music;
    the lines HuCard and SuperGrafx empty.
11. **Shin Megami Tensei** (p3:827): starts; ADPCM voices and effects play; note which sounds
    are missing.
12. **Juuouki** (p3:830): starts with the 3.0 card; ADPCM voices; play the first stage.
13. **Akumajou Dracula X** (p3:832): a few stages (seeks); note whether any load hangs.
14. **CD fast seek** (p3:836): on, a stage again: loads maybe shorter; off.
15. **Pause in the middle** (p3:838): "Pause when menu open" on, the menu open for a few
    seconds during a voice and during a stage load: no hang, no noise.
16. **Eject and switch** (p3:841): Space on CD-ROM (note what the System Card shows), a HuCard,
    then A.III. again.
17. **A HuCard turns the CD-ROM off** (p3:845): SuperGrafx -> `games/sgx/Aldynes.sgx` while
    A.III. runs.
18. **Saves of a CD game** (p3:847): save in A.III. or Shin Megami Tensei, power cycle, the save
    is found; BRAMTool lists it; the MB128 if a game offers it.
19. **Full folder** (p3:855, **new counts**): "HuCard" -> `browse/full/`: ".." and `Full
    0001.pce` .. **`Full 3451.pce`** (3,452 entries, the most the browser keeps now), **no
    warning**; the last entry is `Full 3451.pce`. Run/Stop.
20. **One too many** (p3:858, **new counts**): "HuCard" -> `browse/over/` (3,452 files): the
    warning "This directory contains more files than this core is able to load into memory.
    ..."; Space: the list with **one of the 3,452 files missing** (3,451 shown). Run/Stop.
21. **Only .cue counts on the CD line** (p3:862): "CD-ROM" -> `browse/over/`: only "..", no
    warning; then A.III. mounts and starts.
22. **No regression (P2B)** (p3:868): the test HuCard with `test/test.sav` (BACKUP RAM green,
    BOOT COUNT counts up); Bomberman 93 with "Turbo Tap" (now in Controls -> Sticks): players
    1 and 2; a SuperGrafx game; Space ejects the HuCard. "Backup RAM" -> `bram.sav` at the end.
