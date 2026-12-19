# PC Engine for MEGA65, P4: the release V1.0

Paolo's answers of 2026-12-15 (the release stage, "Now, in background"):

- **V1.0 = HuCards only** ("Leave the CD out"): the CD-ROM comes back in V1.1, with the CD
  music. The CD code of CD1 stays in the tree, switched off.
- **Boards R6 + R3**: on R3 a HuCard of up to 512 KB goes into block RAM (the path of P1); no
  CD on R3.
- **License: "Release, don't ask"**: `AUTHORS` states the facts of
  `port-studies/pcengine/NOTES.md` ("Licenses"); no request goes upstream.
- **The history rewrite first**, as for SMS-MEGA65 and Lynx-MEGA65.
- The name: **"PC Engine for MEGA65"**, as on the Help pages, also in the core menu (the
  `.cor` header). The order of the releases: Lynx, then SMS, then PCE, each as it passes.
- Paolo was offline from the evening of 2026-12-15 and asked to prepare as much as possible:
  so this stage went on to the release builds and the ZIP (the coordinator's change of plan);
  nothing was pushed, tagged, uploaded or posted.

## State (2026-12-19, evening)

- **The release-candidate list passed on hardware (2026-12-19):** Paolo, "everything tested,
  and looks good", split as planned (`main-ff47d907`: part B and C 2-5, 19, 20;
  `main-ebff6520`: A1-A6 and C 1, 6-9, 22, 23). One finding: the Keys menu shows Z twice
  ("II: Z (X in 6-btn)", "III: Z"; photo `~/builds/pce/hw-photos/IMG_2521.jpeg`), see "The
  Keys menu: Z twice" below.
- **Release candidate `main-88173d20`** (commit `88173d2`: the Keys lines of III-VI say
  "(6-btn)"; R6 + R3) with the **dated package** (`f9ae16f`, "Version 1.0 - 19 Dec 2026"):
  `~/builds/pce/main-88173d20/release/PCE-MEGA65-V1.0.zip`, 5,100,739 bytes, MD5
  `538a53c7fc0f2a04a36dbc558e715af5`. Timing met on both boards in the first pass (a new
  placement: R6 WNS +0.165 ns, R3 +0.009 ns). **Not on hardware yet**: the short list
  "Hardware test list for `main-88173d20`" below.
- **Next (Paolo):** that short list, then `publish.md` (its step 1, the date, is done).
- The first RC `main-ff47d907` failed at its first start ("The boot error of
  `main-ff47d907`" below); `main-ebff6520` fixed it and passed.
- **R3**: built and timing-checked, never on real hardware (no board).
- Nothing was pushed, tagged, uploaded or posted.

## The commits

| Commit | What |
|---|---|
| `0b824ea` | `doc/history-rewrite.md`: the map of the history rewrite |
| `4a94ce5` | V1.0: CORE_VERSION V1.0, HuCards only (C_PCE_CD), no load timer |
| `b522e12` | V1.0: the MEGA65 R3 board (HuCards in 512 KB of BRAM) |
| `39d1b73` | V1.0 hygiene: the video_filters.vhd header, .gitignore for *.gen |
| `4c2861b` | V1.0 docs: README.md (the manual), AUTHORS, LICENSE, VERSIONS.md, release README |
| `ad7c4d8` | V1.0 packaging: make_release.py, CORE/release.toml, CORE/release_hooks.py, release checks (`ff47d90` before the second rewrite, `doc/history-rewrite.md`: the tree of the first RC `main-ff47d907`) |
| `b79068a` | the notes of the first RC: `CORE/p4/NOTES.md`, `publish.md`, `github-release.md` |
| `f407f87`, `af96aae` | the second history rewrite; release_test.py without the collection names |
| `ebff652` | V1.0 fix: the MB128 file at the start (SF_CONTEXT_DATA for LOAD_IMAGE) (**the release candidate `main-ebff6520`**) |
| `73ec319` | the notes of `main-ebff6520`; a comment of `m2m-rom.asm` |
| `88173d2` | V1.0 menu: the Keys lines of III-VI say "(6-btn)" (**the release candidate `main-88173d20`**) |
| `f9ae16f` | VERSIONS.md: the date of V1.0 ("Version 1.0 - 19 Dec 2026"); release_test.py: the mutant of the old VERSIONS entry |
| this one | the notes of `main-88173d20`; `publish.md` for it |

From `ad7c4d8` to `ebff652` no commit changes a file of the bitstream; `ebff652` changes the
Shell ROM (`CORE/m2m-rom/m2m-rom.asm`) and two Shell tests. After `ebff652` no commit changes
a bit of it: the corrected comment of `m2m-rom.asm` assembles to the same Shell ROM (21,215
words, `cmp` with the ROM of the build tree). `88173d2` changes four strings of `config.vhd`
(the menu: they are in the bitstream, not in the Shell ROM; the Shell ROM and the string ROM of
`main-88173d20` are byte for byte those of `main-ebff6520`), a comment of `m2m-rom.asm`, a
Shell test and `README.md`; after it no commit changes a bit of the bitstreams (`f9ae16f`:
`VERSIONS.md` and a test; then the notes).

## The history rewrite (before `0b824ea`)

`~/builds/history-backup/rewrite_index.py` and `verify_rewrite.py` got a mode "pce" (backups
`*.before-pce`). The rewrite replaced the lines that named local folders and sets of the test
files; the verification: **40 commits paired, 30 with a changed tree, 334 lines replaced,
submodule links equal, 0 errors**; the patterns found 17 hits before and 0 after. The bundle
of the old history: `~/builds/history-backup/PCE-MEGA65-before-rewrite-2026-12-15.bundle`; the
map old -> new: `~/builds/history-backup/PCE-MEGA65-map.txt` and, published,
`doc/history-rewrite.md`. The P3B build `main-656a4441` is commit `323b2573` now (the build
folders keep their old names).

## V1.0 without the CD (`4a94ce5`)

- `CORE_VERSION` "V1.0"; the settings file `/pce/pcemega65-V1.0.cfg` (373 bytes: the menu has
  two lines less than P3B's 375).
- **C_PCE_CD** (globals.vhd, false in V1.0) and **`#define PCE_CD`** (m2m-rom.asm, not
  defined) leave the CD out, both together (release_test.py check C):
  - mega65.vhd: `C_CD`, the generic `G_CD` of main.vhd and the parameter `CD` of
    pce_core.sv (labels `gen_cd` / `gen_nocd`); without the CD the devices cd_link (0x0105)
    and the System Card (0x0106) are not decoded (they read 0xEEEE) and `cd_fast_seek` is 0;
  - config.vhd: no lines "CD-ROM" and "CD fast seek", no CD page in Help (4 pages, the main
    menu 22 lines, OPTM_DY 22), Help page 1 "HuCards"; the C_MENU_* numbers one lower;
  - globals.vhd: the manual load table HuCard + SuperGrafx (2 entries);
  - m2m-rom.asm: the CD paths of CD1 in `#ifdef PCE_CD` blocks (the line, the .cue, the
    System Card, CD_SERVICE);
  - the CD timing constraints moved from CORE.xdc to `CORE/cd.xdc` (in no project now; V1.1
    adds it to CORE-R6.xpr again).
- **LOAD_TIMING** is not defined any more (no box "Load time" after a load in a release).
- The tests: every Shell test runs V1.0 by default and the CD build with `--cd` (or `#define
  PCE_CD` in the asm); release_test.py from SMS-MEGA65 (the version grammar, the settings file,
  the version on every screen, no stage names on screen, the unescape rule for `\n`).

## R3 (`b522e12`)

The R3 board has no SDRAM: the HuCard goes into 512 KB of block RAM, the P1 path.

```
                      G_BOARD (top_mega65-r3.vhd / -r6.vhd)
                         |
  mega65.vhd   rom_sdram(G_BOARD): R3 -> 0, R6 -> 1   ----------------------------.
               C_CD = C_PCE_CD and SDRAM (no CD on R3)                            |
               device 0x0109 C_DEV_PCE_HCMAX: 0x0028 (R6) / 0x0008 (R3) <- Shell  |
                         |                                                        |
  main.vhd     G_ROM_SDRAM                                                        |
                         |                                                        |
  pce_core.sv  ROM_SDRAM = 1: g_rom_sdram (P2: sdram.v, 2.5 MB)                   |
               ROM_SDRAM = 0: g_rom_bram  (P1: rom_lo + rom_hi, 2 x 256K x 8)     |
                              SDRAM pins idle (CKE low, nCS high, DQ open)        |
                                                                                  |
  m2m-rom.asm  PREP_LOAD_IMAGE: limit = PCE_HUCARD_MAX (reads 0x0109) <-----------'
               too big -> "...a HuCard has up to 2.5 MB." (limit 0x28)
                          "...on a MEGA65 R3, a HuCard has up to 512 KB." (else)
```

An example, a 512 KB card with a 512-byte copier header (524,800 bytes) on R3: the Shell reads
the limit 0x0008 from the core, the size has the high word 0x0008 and the low word 0x0200
(exactly the limit + header): accepted. The loader writes byte k of the file to BRAM address k
mod 512 KB, so the header lands on 0..511 and is overwritten by the last 512 bytes of the card,
which wrap. The CPU reads address a at `a + 200h` (a header was seen: bit 9 of the end address)
mod 512 KB: card byte a. A 513th byte more: "The file is too big: on a MEGA65 R3, a HuCard has
up to 512 KB."

- **Device 0x0109** (read only, any window and address): the high word of the largest HuCard
  without the header. One Shell ROM for both boards, as SMS-MEGA65 (its register 2).
- `pce_core.sv` stops the elaboration if `CD` is set without the SDRAM (the CD RAM is in it).
- Vivado: `CORE/sdram.xdc` (new) holds the SDRAM constraints that were in CORE.xdc, only in
  `CORE-R6.xpr`; `CORE-R3.xpr` (new) is SMS-MEGA65's recipe (top_mega65-r3.vhd, MEGA65-R3.xdc,
  audio max10 + pcm_to_pdm, no sdram.xdc); `run_vivado_r3.sh`.
- Help page 1: "up to 2.5 MB (R3: 512 KB)."
- On R3 most HuCards fit (256-512 KB), but not the 768 KB and 1 MB cards (Raiden, Bomberman
  '94, Parodius, ...), SF2' (2.5 MB) and four of the five SuperGrafx games (only Battle Ace has
  512 KB): the README says so.

### Performance (QNICE instructions, pce_callbacks_test.py, the real Shell)

| PREP_LOAD_IMAGE | `4a94ce5` | `b522e12` |
|---|---:|---:|
| HuCard 512 KB / 512 KB + header / 2.5 MB / 2.5 MB + header: accepted | 23 / 23 / 26 / 28 | 56 / 56 / 59 / 61 |
| too big: 2.5 MB + header + 1 / 3 MB | 29 / 25 | 64 / 60 |
| R3: 256 KB / 512 KB / 512 KB + header accepted; + 1, 2.5 MB too big | - | 56 / 59 / 61; 65 / 61 |
| SGX 0 bytes (empty) | 24 | 24 |

+33 per HuCard load (the device read with the device selection saved and restored), next to
a load of up to 2.5 MB from the SD card (millions of instructions). Unchanged: PREP_START 88,
FILTER_FILES 120 / 206 / 196, UNLOAD_CRTROM 22. Shell ROM **21,207 words** of 28,672
(`4a94ce5`: 21,103; P3B with the CD: 25,671); the heap as in P3B (MENU_HEAP_SIZE 5,573,
HEAP_SIZE 24,426: the file browser keeps 3,452 entries, as in P3B), the variables start lower
(HEAP 0x82BA instead of 0x8349: no CD variables), so the stack has more room.

## Tests (V1.0, nasone)

| Test | Result |
|---|---|
| pce_callbacks_test.py | V1.0: **164 checks, 45 of 45 mutants** (`4a94ce5`: 116 checks, 35 mutants); `--cd`: 175 checks, 58 of 58 mutants (`4a94ce5`: 127, 48) |
| pce_controls_test.py | V1.0: 68 checks, 41 of 41 mutants; `--cd`: 68 checks, 43 of 43 mutants (unchanged since `4a94ce5`) |
| pce_bram_auto_test.py | PASS, **21 of 21 mutants** since `ebff652` (its stub of HANDLE_MOUNTING runs LOAD_IMAGE's second check; `main-ff47d907`: 19 of 19); its testbed has the helpers of PCE_HUCARD_MAX since `b522e12` |
| pce_hucard_load_test.py, pce_bram_writeback_test.py (8 of 8), stick_test_test.py, M2M menu_test.py | PASS |
| pce_menu_check.py | PASS (218 checks: the menu, the C_MENU_* numbers, the help pages) |
| rom_listing_test.py | PASS (PCE_HCMAX_DEV = C_DEV_PCE_HCMAX) |
| release_test.py | **62 of 62 mutants**; with `--release` on the release folder: **77 of 77** |
| tb_keys | 178 checks PASS |
| tb_core core alone, R6 (testcard, SDRAM) | 52 checks PASS (SDRAM 262,144 writes, 4,520,307 reads, 0 errors) |
| tb_core core alone, R3 (BOARD=R3: testcard, testcard_hdr, the SuperGrafx run) | 53 checks PASS each: the BRAM holds the 524,288 bytes of the file; SDRAM pins idle (0 commands, CKE never high, nCS never low); 4,520,302 ROM reads, none waited |
| tb_core core alone, R6, sf2card (2.5 MB, the SF2 mapper) | 53 checks PASS: 319 banks checked, 0 bad; SDRAM 1,310,720 writes, 4,520,918 reads, 0 errors |
| tb_core FULLPATH (mega65.vhd, main.vhd, the Shell model), R6 / R3 | 66 checks PASS on both boards (mega65.vhd with the board, main.vhd, pce_bram_sd and the vdrives, the Shell model on the QNICE bus: 2 loads, 18 saves, 18 writes into the file, 0 bad requests); R6: SDRAM 262,144 writes, 6,339,841 reads, 0 errors (2,331 s of xsim); R3: SDRAM pins idle (2,081 s) |
| tb_m65pad R6 / R3 (section V new: the limit word, ROM_SDRAM, CD, the CD devices 0xEEEE) | **456 checks PASS** on each board (R6 699 s, R3 693 s of xsim; G_R3 for R3). The first R6 run had 453 checks pass and failed only the last check of V, which read the device 0x0107 as an "unknown" device: 0x0107 is the pad register of P3B, so the bench was wrong; `b522e12` reads cd_link (0x0105), the System Card (0x0106) and 0x010A instead |
| tb_m65pad mutants | R3 (G_R3): **5 of 5 caught** (hcmax_fixed, r3_on_sdram, hcmax_not_in_mux, hcmax_r3_value, rom_sdram_not_passed); R6: **27 of 27 caught** (the 25 mutants of P3B, hcmax_not_in_mux and cd_on; 6 in parallel, 1,999 s) |

**`88173d2` (2026-12-19):** pce_menu_check.py PASS (the Keys lines it expects are the new
ones); M2M menu_test.py run: ALL TESTS PASSED, menu heap 4522 + 32 x 26 = **5354 words of
5573, headroom 219** (`ebff652`: 4490 + 832 = 5322, headroom 251; at least 180); `menu_test.py
verify` prints the same 51 lines before and after the change (its model is the template menu,
not this one); pce_callbacks, pce_controls, pce_bram_auto, pce_hucard_load, pce_bram_writeback,
stick_test, rom_listing and release_test: PASS; release_test.py `--mutants` 62 of 62 (also
after `f9ae16f`), `--mutants --release` on the dated folder **77 of 77**. The HDL benches did
not run again: the change is four menu strings, no logic.

A correction: the message of `b522e12` compares its 164 checks of pce_callbacks_test.py with
"151" of `4a94ce5`; 151 were all the "ok" lines of that run (116 checks + 35 caught
mutants; run again on `4a94ce5`, 2026-12-15). The checks went 116 -> 164 (+48: the R3 cases
and the devsel checks), the mutants 35 -> 45. The same counting gave 175 for `--cd` of
`4a94ce5` (127 checks + 48 mutants) and 109 / 111 for pce_controls_test.py (68 checks + 41 /
43 mutants).

## Builds (nasone, Vivado 2025.2, `~/builds/pce/build.sh R3|R6`)

All first passes met timing (no re-roll). P3B `main-656a4441` (R6, with the CD unit) for
comparison:

| Build | Board | Commit | WNS | WHS | LUT | FF | BRAM tiles | DSP | Time |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| `main-656a4441` (P3B) | R6 | `323b257` | +0.342 | +0.029 | 32,079 | 27,926 | 236 | 78 | |
| `main-b522e123` (trial) | R3 | `b522e12` | +0.163 | +0.046 | 30,856 | 27,079 | **342 of 365** | 75 | 12 min |
| `main-ff47d907` (first RC) | R6 | `ff47d90` | +0.345 | +0.036 | 30,746 | 26,916 | 214 | 75 | 11 min |
| `main-ff47d907` (first RC) | R3 | `ff47d90` | +0.163 | +0.046 | 30,856 | 27,079 | 342 of 365 | 75 | 11 min |
| `main-ebff6520` (RC) | R6 | `ebff652` | +0.345 | +0.036 | 30,746 | 26,916 | 214 | 75 | 10 min |
| `main-ebff6520` (RC) | R3 | `ebff652` | +0.163 | +0.046 | 30,856 | 27,079 | 342 of 365 | 75 | 11 min |
| **`main-88173d20` (RC)** | **R6** | `88173d2` | **+0.165** | **+0.013** | 30,732 | 26,916 | 214 | 75 | 10 min |
| **`main-88173d20` (RC)** | **R3** | `88173d2` | **+0.009** | **+0.010** | 30,851 | 27,079 | **342 of 365** | 75 | 11 min |

- **`main-88173d20`: a new placement on both boards.** Four longer menu strings of
  `config.vhd` moved every clock (log `~/builds/pce/build-88173d2.log`). Met in the first
  pass, with thinner margins: R6 WNS +0.165 (hr_rwds -> hr_clk; 0.428 before, the R3 RCs had
  0.163 on that path), WHS +0.013 (hr_clk); R3 WNS +0.009 (qnice_clk -> clk; 0.528 before),
  WHS +0.010 (qnice_clk -> sdcard_clk). LUTs 30,746 -> 30,732 (R6) and 30,856 -> 30,851 (R3);
  FF, BRAM and DSP unchanged; the same critical warnings (7 and 3). The new placement is why
  the hardware list of `main-88173d20` has a short game and save run besides the menu.
- **`main-ebff6520` = `main-ff47d907`** on both boards: the WNS and WHS of every clock (9 on
  R6, 8 on R3, the routed timing reports), the resources and the critical warnings are the
  same. The fix changes only the contents of the Shell ROM (block RAM: 21,207 -> 21,215 words
  of 28,672), not the logic. Log: `~/builds/pce/build-ebff652.log`.

- **R3 BRAM: 342 of 365 tiles (93.7 %), exactly the estimate of the plan** (342 of 365: the
  214 tiles of R6 plus the 128 RAMB36 of the 512 KB HuCard, as in P1). 23 tiles stay free.
- R6 without the CD unit: 1,333 LUT, 1,010 FF, 22 BRAM tiles and 3 DSP less than P3B.
- The tightest paths: R3 hr_rwds -> hr_clk +0.163 (the HyperRAM of the framework), main_clk
  +0.187 (the BRAM of the HuCard), qnice_clk +0.255; R6 qnice_clk +0.345 / +0.036, hr_rwds
  +0.374, main_clk +5.019.
- Critical warnings: 3 on R3 (Synth 8-5550 "explicit dontcare in slice" in rtl/HUC6280: upstream
  code, in every PCE build), 7 on R6 (the same 3, and Place 30-722 "IOB constraint ... not
  connected to a FLOP" on sdram_ba_o[1], sdram_cke_o, sdram_dqmh_o, sdram_dqml_o: outputs that
  sdram.v drives with constants; P2 `main-583e116a` and P2B `main-6c06b264` had the same 4).
- No RAM built of flip-flops (Synth 8-4767: 0); `sv_vhdl_defaults.sh`: no unconnected VHDL input
  with a non-zero default. Logs: `~/builds/pce/main-ff47d907/CORE/build.log`, the reports in
  `CORE-R6.runs/impl_1` and `CORE-R3.runs/impl_1` of that tree.

## The release (`main-88173d20`, dated by `f9ae16f`)

`cp ~/mega65_stuff/PCE-MEGA65/VERSIONS.md ~/builds/pce/main-88173d20/VERSIONS.md` (the dated
file of `f9ae16f`), then `./make_release.py V1.0 ~/builds/pce/main-88173d20/release
--verbatim` in the tree of the build (log `~/builds/pce/make_release-88173d2.log`, 48 lines,
every line of its summary [OK]): `release/PCE-MEGA65-V1.0/` (10 files) and
**`release/PCE-MEGA65-V1.0.zip`: 5,100,739 bytes, MD5 `538a53c7fc0f2a04a36dbc558e715af5`,
SHA-256 `4a9c2efa6ed70e6d17748aa13ecc734032a826fcee39a8215367cd07a8896ce0`**.

| File | Bytes | MD5 | SHA-256 |
|---|---|---|---|
| `PCE-MEGA65-V1.0-R6.cor` | 4,967,560 | `c24087b0a566363425b234a44f016d09` | `6354a35381c2dc23e65f9cd223ee186d7dfdc89ddb3b1169967bb8e4ae92d336` |
| `PCE-MEGA65-V1.0-R6.bit` | 4,963,464 | `f226a044b7abc868da62c54c76a434c0` | `173ffa97ad3ce9dcea9bffe03d4a4d52719b6853eb41876c7ce2827e55ea6cb3` |
| `PCE-MEGA65-V1.0-R3.cor` | 5,490,296 | `55e861db993e7f165e0f0b5e2e61e316` | `ad1044e2b497ba9b839a751ca471eb71d2386c05a7113ac4f0a1622817c74945` |
| `PCE-MEGA65-V1.0-R3.bit` | 5,486,200 | `b31ae6a9252ffb617bc5ce1ac143bcf5` | `61cadbdfb79c4c5fd787cc073882d86f096c87effc3762ca0402ca40063a1607` |
| `pcemega65-V1.0.cfg` | 373 | `45689242bd31bc65cce2d17d4114392a` | `ccf32d8b389ad5643a312ae5d1ba5ba0f1d46ccd7803883b9fda81b8d744ac30` |
| `bram.sav` | 2,048 | `2c063b192787ac9e7528c0e2096fc034` | `7e631b4e463a04481939fde974cd341a1478af8c1f75350fd73c94a3430a0887` |
| `mb128.sav` | 131,072 | `0dfbe8aa4c20b52e1b8bf3cb6cbdf193` | `fa43239bcee7b97ca62f007cc68487560a39e19f74f3dde7486db3f98df8e471` |
| `VERSIONS.md` | 3,426 | `9f8d4ea16ec4c3add6dd13973abc9570` | `c78645256165c2b3c7002322047246de60dda21138f87aa6d7edf086098c6f24` |
| `README.md` | 3,294 | `09e5fa68ab29c5bb7e580bda972e0cce` | `dbf872337e0e6f729a042826fba2cd8b6d6804bed9140b87ac6a90d239e3fdad` |
| `AUTHORS` | 5,786 | `62aff319680d67caead7bfd76ecd5f33` | `50b716448126b243da4a1b7ef9a1fe29c70ac6ff8e2c369c9f156514bf637040` |

The checks: `check_release.sh ~/builds/pce/main-88173d20 ~/mega65_stuff/PCE-MEGA65`: **0 bad**
(the list of "The release" of `main-ebff6520` below: the .cor headers "MEGA65BITSTREAM0", "PC
Engine for MEGA65", "V1.0", mega65r6 / 06h and mega65r3 / 03h, each .cor = header + its .bit,
each .bit = the bitstream of its run and build.sh's copy, the empty files, the ZIP); with
`~/builds/pce/main-ebff6520` as the older RC: 1 bad, `VERSIONS.md` (the date, the only
difference; the other five files byte for byte those of `main-ebff6520`); `release_test.py
--mutants --release`: PASS, **77 of 77 mutants**; the ZIP has the same 10 entries. The Shell
ROM and the string ROM of the build tree are those of `main-ebff6520` (`cmp`); the SD folder
`~/builds/pce/main-88173d20/sd/pce` is byte for byte the one of `main-ebff6520` (29 MB, 6,945
files: build.sh's files plus `games/`, `browse/` and the README.txt files copied from it).

## The previous release candidate (`main-ebff6520`)

`./make_release.py V1.0 ~/builds/pce/main-ebff6520/release --verbatim` in the tree of the
build (log `~/builds/pce/make_release-ebff652.log`, 48 lines, every line of its summary [OK], no warning):
`release/PCE-MEGA65-V1.0/` (10 files) and **`release/PCE-MEGA65-V1.0.zip`: 5,182,634 bytes,
MD5 `bdf5652d06cba1265750dabb78378954`, SHA-256
`91e2e3c90899801b8a9cb3086ac5278773b7d94604ba8386ff97135e79915afc`**.

| File | Bytes | MD5 | SHA-256 |
|---|---|---|---|
| `PCE-MEGA65-V1.0-R6.cor` | 5,010,276 | `1ee98200ac718c14f8b02f9d47f5e6e8` | `9e8b42d2c1ba30ec1dccdcb43d718469d86d682de6f6c1330f9e2ddd11cf30ca` |
| `PCE-MEGA65-V1.0-R6.bit` | 5,006,180 | `6396559ee6f4c3ce1727153dd66fc93c` | `4f1a1d97118ac53f3b601dbef0ad3841d740a986de5ad75662cb40af1b740258` |
| `PCE-MEGA65-V1.0-R3.cor` | 5,955,524 | `a630bd6dd0f0a4e98dbd377abfa9bd3e` | `3ac829b538ec26548e9858b80c0d3a2c3174f068ebf0742298a3800049e7ee27` |
| `PCE-MEGA65-V1.0-R3.bit` | 5,951,428 | `ea2c31a27882b8da1a84e4283901f060` | `b377d9d6d0f3ac18995b5d2ee40b52d881a2a7d5599737b3ff1087ac4af2eff5` |
| `pcemega65-V1.0.cfg` | 373 | `45689242bd31bc65cce2d17d4114392a` | `ccf32d8b389ad5643a312ae5d1ba5ba0f1d46ccd7803883b9fda81b8d744ac30` |
| `bram.sav` | 2,048 | `2c063b192787ac9e7528c0e2096fc034` | `7e631b4e463a04481939fde974cd341a1478af8c1f75350fd73c94a3430a0887` |
| `mb128.sav` | 131,072 | `0dfbe8aa4c20b52e1b8bf3cb6cbdf193` | `fa43239bcee7b97ca62f007cc68487560a39e19f74f3dde7486db3f98df8e471` |
| `VERSIONS.md` | 3,410 | `8fac2a9d656f32e979fedfeab3856d9f` | `531e10b711a921bd474e43a7f169e482f6ebb3ed7133e7ce987ec4af1a0e0592` |
| `README.md` | 3,294 | `09e5fa68ab29c5bb7e580bda972e0cce` | `dbf872337e0e6f729a042826fba2cd8b6d6804bed9140b87ac6a90d239e3fdad` |
| `AUTHORS` | 5,786 | `62aff319680d67caead7bfd76ecd5f33` | `50b716448126b243da4a1b7ef9a1fe29c70ac6ff8e2c369c9f156514bf637040` |

The last six files are byte for byte those of the first RC `main-ff47d907`; the four bitstream
files differ (the Shell ROM). The first RC stays in `~/builds/pce/main-ff47d907/release/` (for
the steps that run on it): ZIP 5,182,478 bytes, MD5 `a96a527bf6e0bf94a583d298ef6eeb05`, SHA-256
`6e5f07935769f5490d55ffdf2be3694429e22684292d8f88c1de34a564b3ce16`; R6 `.cor` MD5
`cbdb95771cc240d2fad91e99bccbe9c4`, R3 `.cor` MD5 `12bb4a9357e224e412d60c1595a9b503`.

The checks (`~/builds/pce/tools/check_release.sh ~/builds/pce/main-ebff6520
~/mega65_stuff/PCE-MEGA65 ~/builds/pce/main-ff47d907`: 0 bad; `release_test.py --mutants
--release ~/builds/pce/main-ebff6520/release/PCE-MEGA65-V1.0`: PASS, **77 of 77 mutants**):

- each .bit is the bitstream of its run (`CORE-R6.runs/impl_1/mega65_r6.bit`,
  `CORE-R3.runs/impl_1/mega65_r3.bit`) and build.sh's copy (`pce-main-ebff6520-r6.bit`,
  `pce-main-ebff6520-r3.bit`), byte for byte;
- each .cor is a 4,096-byte header and the .bit of its board; the header says
  "MEGA65BITSTREAM0", "PC Engine for MEGA65", "V1.0" and mega65r6 / model 06h (R6),
  mega65r3 / 03h (R3);
- README.md = `doc/release-README.md`, AUTHORS and VERSIONS.md = the repository's, byte for
  byte;
- `pcemega65-V1.0.cfg`: 373 bytes of FFh (OPTM_SIZE); `bram.sav`: "HUBM", 00 88 10 80 and
  2,040 zeros; `mb128.sav`: 131,072 bytes of 00h;
- the ZIP: `unzip -t` without errors, 10 entries, all in `PCE-MEGA65-V1.0/`, no ROM-like name
  (.pce .sgx .bin .cue .iso .chd .rom .img .mif .zip .7z .gz .hex .png .jpg), each entry equal to
  the file of the folder;
- the Shell ROM of the build tree is the one of `ebff652` (21,215 words, `cmp` with the ROM
  that make_rom.sh builds in the repository; `main-ff47d907`: 21,207 words); the string ROM
  is the one of `main-ff47d907`.

`check_release.sh` (in `~/builds/pce/tools`, not in git) does the checks of this list. On
`main-ff47d907` it gives every number of the first RC's table (`b79068a`), 0 bad, and it
catches 3 of 3 planted faults (a byte of bram.sav, a line of README.md, an extra entry
`extra/game.pce` in the ZIP).

The SD folder of the test: `~/builds/pce/main-ebff6520/sd/pce` (29 MB, 6,945 files), byte for
byte the one of `main-ff47d907` (`diff -r`; build.sh's files of this build, plus `games/`,
`browse/` and the README.txt files copied from the first RC's folder): the settings file,
`bram.sav` and `mb128.sav` (equal to those of the release), `test/` (the test HuCards and save
files of build.sh: testcard, testcard_hdr, testcard.sgx, sf2card, sf2card_hdr, sf2card_bad,
sf2card_toobig, test.sav, wrong_size.sav, mb128_count5.sav), `games/` and `browse/` (`full`,
`over`: the browser tests) as in P3B, and the V1.0 README.txt files (the folder, `test/`,
`browse/`). No `cd/` and no `cd_bios.rom`.

## The Keys menu: Z twice (2026-12-19)

On `main-ebff6520` Paolo saw "II: Z (X in 6-btn)" and "III: Z" in the Keys list (photo
`~/builds/pce/hw-photos/IMG_2521.jpeg`). Z never presses both: the keys copy the real pad.

```
real 6-button pad (Avenue Pad 6)   keys (6-button pad on)        keys (2-button pad)
  IV   V   VI                        A  S  D  = IV  V  VI
  III  II  I                         Z  X  C  = III II I           Z  X = II  I
real 2-button pad: II  I            (II follows from Z to X)       (III-VI off)
```

Paolo's question: why not Z X C = I II III, in the order of A S D? Because the bottom row of
the pad runs III II I (I and II keep their places of the 2-button pad, III is added on their
left): the order of the numbers would flip the kick strengths of Street Fighter II' against the
punches and swap I and II in the 2-button games (MAME's default does that, MAME Testers 08047,
"Inverted button layout for bottom row of 6-Button pads", closed "no change required").
**Paolo's choice: the layout of the pad, and the lines say it** (`88173d2`): "III (6-btn): Z",
"IV (6-btn): A", "V (6-btn): S", "VI (6-btn): D" (the longest, "III (6-btn): Return", has 20 of
the 24 columns). No item added or removed: OPTM_SIZE 373, the settings file unchanged. The
OPTM_ITEMS string 2976 -> 3008 characters (of 4096); the menu heap peak 5322 -> 5354 words of
5573 (headroom 251 -> 219). The Help pages already said it (page 2: "The first entry of I and
II follows the 6-button pad ... III to VI need it on"), as do README.md and the release
README; README.md now also names the "(6-btn)" lines. The test screen (F1, the keys) takes its
names from the Shell (`PT_KB_III` "III"), not from the menu: unchanged.

## The boot error of `main-ff47d907` (2026-12-19)

At the first start of the first RC (part A): the window "A backup RAM file has exactly 2048
bytes."; a key closed it; `bram.sav` was mounted, `mb128.sav` was not.

The start mounts both files in invisible sessions (`PREP_START`: `SC$SESSION` of
`PCE_BRAM_AUTO`, drive 0, then drive 1), and each file is checked twice: by `PCE_BRAM_AUTO`
itself, then by the framework's `LOAD_IMAGE`. Drive 1 on `main-ff47d907`:

```
PCE_BRAM_AUTO, drive 1 (m2m-rom.asm)         the Shell of M2M (shell.asm, unchanged)
-------------------------------------        -----------------------------------------------
PCE_AUTO_TAB[1]: mb128.sav, group 24
check 1: PREP_LOAD_IMAGE(R10 = 24)
         131,072 bytes: accepted
HANDLE_MOUNTING(drive 1) ------------------> LOAD_IMAGE
                                             check 2: PREP_LOAD_IMAGE(R10 = @SF_CONTEXT_DATA)
                                                      SF_CONTEXT_DATA = 0: only the menu
                                                      sets it (OPTM_CB_SEL, for a pick)
                                                      0 is not 24 -> the 2048-byte rule
                                                      131,072 bytes: REJECTED -> the error
                                                      window, waits for a key; drive 1
                                                      stays unmounted
```

Drive 0 (`bram.sav`, group 9) passes check 2 only because every group but 24 gets the
2048-byte rule.

**The fix (`ebff652`):** `PCE_BRAM_AUTO` sets `SF_CONTEXT_DATA` to the group of the drive (the
second word of its `PCE_AUTO_TAB` entry) around `HANDLE_MOUNTING`, as the menu does for a pick,
and restores the old value after it: check 2 of drive 1 runs with group 24, the 131,072-byte
rule. The message of `ebff652` (and its first comment, corrected in the next commit) calls the
0 "the Backup RAM line": wrong, that line is group 9; 0 is no group. The message also says 3
cases fail on the old code: that was the first stub; the final one (with the "second check
accepts" condition) gives 4.

**Why no test saw it:** the `HANDLE_MOUNTING` stub of `pce_bram_auto_test.py` logged its input
and mounted, without check 2; P3 and P3B, which brought the MB128 file into the start, never
ran on hardware. The stub now runs the real `PREP_LOAD_IMAGE` with `CTX_MOUNT_DISKIMG` and
`SF_CONTEXT_DATA` as `LOAD_IMAGE` does, does not mount a rejected file, and `SF_CONTEXT_DATA`
must be 0 again at the end. On the code of `main-ff47d907` 4 cases fail (the three MB128
mounts, and "HANDLE_MOUNTING does not mount" of the MB128, where check 2 rejects); with the
fix: PASS, 21 of 21 mutants (19 and 2 new: the group not set, not restored).
`pce_callbacks_test.py` got the variable for its testbed (V1.0: 164 checks and 45 mutants,
`--cd`: 175 and 58, as for `main-ff47d907`); every other Shell test of the table above: PASS.

**The cost** (QNICE instructions of `PCE_BRAM_AUTO`; the test bed of `ebff652` on the code of
`main-ff47d907` and of `ebff652`):

| Case | `main-ff47d907` | `ebff652` | |
|---|---:|---:|---:|
| `/pce/bram.sav`, 2048 bytes | 14,101 | 14,107 | +6 |
| `/pce/bram.sav` after 40 other files | 365,752 | 365,758 | +6 |
| a file that check 1 rejects (`bram.sav` of 2047 bytes) | 7,876 | 7,876 | 0 |
| MB128: `/pce/mb128.sav`, 131,072 bytes | 17,008 (not mounted) | 17,071 (mounted) | +63 |

+6 per mounted file (5 instructions before `HANDLE_MOUNTING`, 1 after it); the MB128 line adds
the path of a mount that succeeds, which `main-ff47d907` never reached. The Shell ROM: 21,207
-> 21,215 words of 28,672.

## Decisions to review

1. **The empty save files of the release:** `bram.sav` is the formatted, empty backup RAM
   ("HUBM", 8800h, 8010h, zeros: what the core has without a file and what make_bram_sav.py
   writes); `mb128.sav` is 131,072 bytes of 00h (an MB128 that was never formatted: the first
   game that saves formats it, as on a MiSTer without a .sav). The README tells users to copy
   both once and keep them.
2. **R3 limit = 512 KB + an optional header**, also for the SuperGrafx line (only Battle Ace
   fits). The README lists what needs an R6.
3. **The limit comes from the core** (device 0x0109), not from a constant of the Shell: one
   Shell ROM for both boards, as SMS-MEGA65. The R3 text is shown whenever the limit is not
   2.5 MB.
4. **No CD on R3, ever**: C_CD also needs the SDRAM, and pce_core.sv refuses CD without the
   SDRAM at elaboration. V1.1's CD is R6 only.
5. **The CD code stays in the tree** behind C_PCE_CD / PCE_CD, `CORE/cd.xdc` in no project;
   the `--cd` Shell tests keep it tested. V1.1 switches both on and adds cd.xdc to CORE-R6.xpr.
6. **The README's "Tested devices"** describe the controls tests of P3B, which run on
   hardware for the first time in the RC list (part B, C3): if a device behaves differently
   there, the README needs the change before the release.
7. **The load times are not measured on hardware**: V1.0 has no LOAD_TIMING (a release shows
   no box), so P3 steps 2-3 only load. If Paolo wants the numbers, a LOAD_TIMING build of the
   same commit is one `#define` away (not made).
8. **The RC list replaces the never-run lists of P3B and P3** (Paolo's gate: the non-CD steps
   C1-C10 and P3 1-9, 19, 20, 22, plus a real save in the release's bram.sav).
9. **AUTHORS states the license facts only** (Paolo: "Release, don't ask"): no license is
   claimed for the files without one, nothing is asked upstream.
10. **The name in the core menu** is "PC Engine for MEGA65" (20 characters, fits the 31 of
    coretool), the same as on the Help pages.
11. **`.gitmodules`** points at the fork `piso77/TurboGrafx16_MiSTer` (branch `mega65`), which
    must be pushed before the repository (publish.md step 2).
12. **The SD folder of the RC** (`~/builds/pce/main-ebff6520/sd/pce`, not in git; the same as the first RC's): build.sh's files (the
    settings file, bram.sav, mb128.sav, test/) plus `games/` and `browse/` copied from the P3B
    build folder; no `cd/` and no `cd_bios.rom` (about 30 MB instead of 800 MB).
13. **The collection names of `release_test.py` are not in the test** (main session,
    2026-12-16): its check 4 scans the published documents (13 files) for the names of the
    local ROM collections and folders, and since the second history rewrite (2026-12-16,
    `doc/history-rewrite.md`) the names come from a private file outside the repository
    (`~/builds/release-private/collection-names.txt` on nasone, or the file that
    `$M2M_COLLECTION_NAMES` names; 16 names, those of SMS-MEGA65 and PCE-MEGA65). Without that
    file the scan looks only for a made-up name (so that its three mutants still work) and the
    summary line says "NOT LOOKED FOR". Both ways: 77 of 77 mutants with `--release` on the
    release folder, PASS. `ff47d90` had the names in the test; the rewrite took them out of
    every commit.

## Not verified

- **R3 on real hardware** (no board): the BRAM path, the R3 text, the R3 timing margins on a
  real board. The R3 bitstream is checked by xsim (core alone and FULLPATH) and timing only.
- **The RC on hardware**: the list below; the fix of `ebff652` (the start mounts `mb128.sav`)
  only in the emulator.
- **The CD build** (C_PCE_CD true) was not built in Vivado since `4a94ce5`; its Shell paths
  pass the `--cd` tests, its HDL is the one of P3B.
- The load times of P3 on hardware (decision 7); the retro 15 kHz VGA modes with this core.
- The `.cor` install: only part A of the list proves it.

## Open points

- V1.1: the CD-ROM with the CD music (CD-DA), on R6.
- The fork `piso77/TurboGrafx16_MiSTer` and the repository: Paolo pushes them (publish.md).
- A real R3 or R3A user report after the release.

## Hardware test list for `main-88173d20` (the dated release)

What changed since `main-ebff6520`: the four Keys lines of III-VI, and a new placement of
both bitstreams (timing met; "Builds" above). The results of the RC list below stay those of
`main-ebff6520` and `main-ff47d907`; this short list covers the change and a quick run of the
new placement. It is the package to publish: the ZIP of the test is the ZIP of the release.

**Setup** (keeps the settings file and the saves of the card; the `.cor` has the name of the
last one and replaces it):

```
rm -rf /tmp/PCE-MEGA65-V1.0 /tmp/PCE-MEGA65-V1.0.zip && scp 'nasone:builds/pce/main-88173d20/release/PCE-MEGA65-V1.0.zip' /tmp/ && md5sum /tmp/PCE-MEGA65-V1.0.zip && unzip -q -o /tmp/PCE-MEGA65-V1.0.zip -d /tmp && cp /tmp/PCE-MEGA65-V1.0/PCE-MEGA65-V1.0-R6.cor /media/$USER/MEGA65FDISK/ && sync && ls -l /media/$USER/MEGA65FDISK/PCE-MEGA65-V1.0-R6.cor
```

`md5sum` prints `538a53c7fc0f2a04a36dbc558e715af5`; the `.cor` has 4,967,560 bytes.

N1. **Install** (A1): `PCE-MEGA65-V1.0-R6.cor` into the PCE slot; the slot shows "PC Engine
    for MEGA65" and "V1.0"; start the core from that slot.
N2. **Start, Help, menu** (A2-A4): "PC Engine for MEGA65 V1.0"; no error window, the LED green
    for a moment; Help has 4 pages; the main menu has 22 lines.
N3. **The Keys list** (Controls -> Keys): "I: X (C in 6-btn)", "II: Z (X in 6-btn)", "III
    (6-btn): Z", "IV (6-btn): A", "V (6-btn): S", "VI (6-btn): D", "Select: Space", "Run:
    Return", "Default keys", "Back"; every line fits. Key III to "Return", then "C": "III
    (6-btn): C" and nothing after it; "Default keys": "III (6-btn): Z" again. (This line proves
    the new build: `main-ebff6520` says "III: Z".)
N4. **A game on the new placement**: `games/sf2/SF2 Champion Edition JP.pce` (Auto) loads and
    plays a round with sound and a steady picture; Z X C = III II I and A S D = IV V VI work;
    `games/bram/Bomberman 93 US.pce` with the Sega pad in port 1 (B = I, C = II).
N5. **A save**: a game save in `bram.sav` (as C 23: save, LED off, power cycle, start from the
    slot, the game finds it), or the test card with `test/test.sav` (BACKUP RAM green, BOOT
    COUNT counts up; "Backup RAM" -> `bram.sav` at the end).

If all pass: `publish.md` (step 1, the date, is done).

## Hardware test list for the release candidate (`main-ebff6520`, V1.0)

**2026-12-19, the split (Paolo: "Fix + rebuild, partial retest"):** the first RC
`main-ff47d907` stopped at its first start ("The boot error of `main-ff47d907`" above). Part B
and the HuCard steps of part C (2-5, 19, 20) run on `main-ff47d907`: a key closes its error
window, and only `mb128.sav` stays unmounted, which those steps do not use. **A1-A6 and the
save steps (C 1, 6-9, 22, 23) run on `main-ebff6520`**, after the setup below, which also
resets the settings file, `bram.sav` and `mb128.sav` to the empty files of the release. The
setup for `main-ff47d907` is the same command with `main-ff47d907` in its two `scp` paths.

This list replaces the never-run lists of P3B (`main-656a4441`, `../p3b/NOTES.md`) and of P3
(`main-69155f29`): it holds their HuCard and controls steps (the gate), adapted to V1.0, on the
release build itself. Only a `.cor` installed into a core slot proves the release (JTAG proves
only the bitstream), so part A starts from the ZIP, as a user gets it; parts B and C can run
from the slot too (or with `m65 -q` of the `.bit`, the same bitstream).

What changed for the tester since P3B: **no CD-ROM** (no lines "CD-ROM" and "CD fast seek", no
CD page in Help: **4 pages**, the main menu has **22 lines**), **no box "Load time"** after a
load (LOAD_TIMING is not in a release; the load-time steps of P3 only load), the new settings
file **`pcemega65-V1.0.cfg`** (373 bytes of FFh: the core starts at the menu defaults; it
never reads or writes the files of P3 and P3B). **R3**: nothing to test (no board); its files
are in the ZIP, untested, and its "too big" message ("The file is too big: on a MEGA65 R3, a
HuCard has up to 512 KB.") can only be seen on an R3.

### Setup

On the desktop, the MEGA65 off, its SD card mounted (`/media/$USER/MEGA65FDISK`, the card of
the P2B tests). If the card has a `/pce/pcemega65-P3B.cfg` or `pcemega65-P3.cfg`, nothing
reads them any more (C10 below no longer compares them).

```
rm -rf /tmp/PCE-MEGA65-V1.0 /tmp/pce && scp 'nasone:builds/pce/main-ebff6520/release/PCE-MEGA65-V1.0.zip' /tmp/ && unzip -q -o /tmp/PCE-MEGA65-V1.0.zip -d /tmp && scp -r 'nasone:builds/pce/main-ebff6520/sd/pce' /tmp/ && mkdir -p /media/$USER/MEGA65FDISK/pce && rm -rf /media/$USER/MEGA65FDISK/pce/browse && cp -r /tmp/pce/* /media/$USER/MEGA65FDISK/pce/ && cp /tmp/PCE-MEGA65-V1.0/PCE-MEGA65-V1.0-R6.cor /media/$USER/MEGA65FDISK/ && cp /tmp/PCE-MEGA65-V1.0/pcemega65-V1.0.cfg /tmp/PCE-MEGA65-V1.0/bram.sav /tmp/PCE-MEGA65-V1.0/mb128.sav /media/$USER/MEGA65FDISK/pce/ && sync && ls -l /media/$USER/MEGA65FDISK/PCE-MEGA65-V1.0-R6.cor /media/$USER/MEGA65FDISK/pce/pcemega65-V1.0.cfg /media/$USER/MEGA65FDISK/pce/bram.sav /media/$USER/MEGA65FDISK/pce/mb128.sav
```

The folder `sd/pce` of the build (about 30 MB, no discs) holds `test/` (the test HuCards and
save files, `test/README.txt`), `games/` (the HuCards of P2B and P3) and `browse/` (two folders
at the limit of the file browser, 3,451 and 3,452 files: the limit of P3B, unchanged in V1.0);
the old `/pce/browse` is removed first. **The copy overwrites `bram.sav` and `mb128.sav`** with
the empty files of the release (formatted backup RAM; MB128 of 00h): if the card's files hold
saves you want to keep, copy them away first. The last command shows four files: the `.cor`,
the `.cfg` (373 bytes), `bram.sav` (2,048) and `mb128.sav` (131,072). Eject the card the usual
way and put it into the MEGA65. Photos of anything unexpected: `scp <photo>
nasone:builds/pce/hw-photos/`.

Devices (as in the P3B list): the **Sega pad adapter** (OpenC64MegaDrivePadAdapter, J4 on C64,
the Sega 3-button pad: B = Fire, C = B2), the **HID2AMI + F500** (C64 mode: SW1 OFF, SW2 ON; T1
fire, T3 button 2, T2 up, B2 down), the **USB4AMI + 8BitDo** (C64 mode, blue LED: one fire), a
**plain 1-button stick**. Adapters can be swapped with the power on. Menu paths: everything of
the sticks and keys is under **Controls** (main menu) -> **Sticks** or **Keys**.

The test HuCard `test/testcard.pce` (512 KB: with "6-button pad: Auto" the protocol is off) has
three rows for the pads; each stays green once reached, a new load or a reset of the core
starts it again:
- row 15 **PAD**: yellow until up, right, down, left, I, II, Select and Run of pad 1 were seen;
- row 21 **6-BUTTON**: yellow until III, IV, V and VI of pad 1 were seen (only with the
  6-button protocol on);
- row 22 **TURBO TAP**: yellow until up, right, down, left and I of pad 2 were seen ("Turbo
  Tap" on).

### A. The release

A1. **Install from the `.cor`.** Hold No Scroll while switching on: the core menu. Install
    `PCE-MEGA65-V1.0-R6.cor` into a free slot (or over an older PCE slot). The slot shows
    **"PC Engine for MEGA65"** and **"V1.0"**. Switch off, switch on with No Scroll, start the
    core **from that slot**. From here on the core is started from its slot after every power
    cycle (or make it the default core).
A2. **The version and the start.** The welcome screen says "PC Engine for MEGA65 V1.0" (Space
    closes it). The drive LED is green for a moment (bram.sav and mb128.sav mounted), and **no
    error window** comes at the start (`main-ff47d907` showed "A backup RAM file has exactly
    2048 bytes." here). Nothing in the menu, on the Help pages or in a message says "P3B", "P3"
    or "CD".
A3. **Help** ("About & Help"): **4 pages** ("(n of 4)"): 1 begins "PC Engine for MEGA65 V1.0",
    "MiSTer TurboGrafx16 core: PC Engine, SuperGrafx HuCards", "Load a HuCard with the menu:
    .pce .bin, SuperGrafx .sgx, up to 2.5 MB (R3: 512 KB). Space on a loaded HuCard ejects
    it.", then the keys of pad 1; 2 "Menu line Controls:"; 3 the backup RAM and the MB128;
    4 the menu keys. Each page fits the screen.
A4. **The main menu has 22 lines** and fits the screen: PC Engine for MEGA65; HuCard,
    SuperGrafx, "Backup RAM: bram.sav", "MB128 file: mb128.sav"; Overscan visible, Border:
    Black, Sprites: No limit, Colors: Raw RGB, Audio Boost, ROM Data Swap, Controls, MB128
    (off), Pause when menu open, Volume, HDMI, VGA, OSM; About & Help, Close Menu. No
    "CD-ROM", no "CD fast seek".
A5. **The settings file is used and survives a power cycle.** Border: Black on, Volume 80%;
    close the menu (the file is written now). Switch off, wait 5 s, switch on, start the core
    from its slot, open the menu: Border: Black on, "Volume: 80%". Set them back (off, 100%)
    and close the menu.
A6. **The HuCard limit of R6** (it now comes from the core, device 0x0109): "HuCard" ->
    `games/sf2/SF2 Champion Edition JP.pce` (2.5 MB) loads and plays (P3 step 2 below);
    `test/sf2card_toobig.pce` (2.5 MB + 513 bytes): **"The file is too big: a HuCard has up to
    2.5 MB."**
    (the R6 text: no "MEGA65 R3"), and the menu keeps working.

### B. Controls (C1-C10 of P3B, adapted to V1.0)

C1. **The menu.**
   a. (A3 and A4 above.)
   b. Controls: "Sticks", "Keys", "Back to main menu". **Sticks**: "Port 1: 2 btn C64", "Port
      2: 2 btn C64", "Fire: I", "B2: II", "B3: Run", "Select: Select", "Start: Run",
      "6-button pad: Auto", "Turbo Tap" (off), "Flip joystick ports" (off), "Test the sticks",
      "Default sticks", "Back". **Keys**: "I: X (C in 6-btn)", "II: Z (X in 6-btn)", "III: Z",
      "IV: A", "V: S", "VI: D", "Select: Space", "Run: Return", "Default keys", "Back". Each
      list opens with its headline ("Port 1 stick type", "Stick Fire", "Stick button 2 (B2)",
      "6-button pad", "Key for I", ...); Run/Stop leaves a list, then a submenu.
   c. **No stray letters**: Fire to "Select", then to "V ": the line reads "Fire: V" and
      nothing after it; B2 to "Nothing", then "I": "B2: I"; Key III to "Return", then "C":
      "III: C"; Key I to "Space", then its first entry: "I: X (C in 6-btn)". Then "Default
      sticks" and "Default keys" (C9 checks them in detail).
C2. **The keys at the defaults.**
   a. `test/testcard.pce` with "6-button pad: Auto": the cursor keys, X (I), Z (II), Space
      (Select) and Return (Run) turn row 15 green; C, A, S and D do nothing (row 21 stays
      yellow).
   b. "6-button pad: On", load `test/testcard.pce` again: C = I, X = II, Z = III, A = IV,
      S = V, D = VI: rows 15 and 21 green (row 15 with the cursor keys, C, X, Space, Return).
      Back to Auto.
   c. Part C steps 2, 4 and 5 check the same in games (SF2' with six buttons, Dragon's Curse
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
C7. **Flip joystick ports** (Sticks; it swaps the pads after the stick decoders).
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
      switch off after the LED is off, on, start the core from its slot: both kept; then
      "Default sticks" and "Default keys", close the menu, the same power cycle: "Port 1: 2 btn
      C64" and "I: X (C in 6-btn)".
C10. **Settings**: the first start of this build showed the defaults (A2-A4: the new, empty
   pcemega65-V1.0.cfg). Port 1 "3 btn C64", Fire "II", Key I "Space", "6-button pad: On",
   Turbo Tap on; close the menu, power cycle as in C9 d: all five kept. Then "Default sticks"
   and "Default keys", close the menu.

### C. HuCards and saves (P3 steps 1-9, 19, 20 and 22, adapted to V1.0)

The numbers (p3:...) point to the step in `../p3/NOTES.md`; the CD steps 10-18 and 21 are not
in V1.0.

1. **Start** (p3:780): (A2 and A4 above) the LED green for a moment; the lines HuCard,
   SuperGrafx (both empty), "Backup RAM: bram.sav", "MB128 file: mb128.sav", MB128 (off),
   Pause when menu open; no CD line.
2. **SF2' with Auto** (p3:791): "HuCard" -> `games/sf2/SF2 Champion Edition JP.pce` (2.5 MB):
   it loads (no box: about 5 s at the copy rate of P3; nothing to note) and starts. All six
   buttons work: Z X C = III II I, A S D = IV V VI.
3. **Two more loads** (p3:795): `games/big/Bomberman 94 JP.pce` (1 MB) and
   `games/small/Alien Crush US.pce` (256 KB) load and start.
4. **Dragon's Curse with Auto** (p3:798, `games/bram/Dragons Curse US.pce`): the menus do not
   jump; X = I, Z = II, C A S D nothing.
5. **On, then Off** (p3:800): "6-button pad: On": Dragon's Curse misbehaves as in P2B; "Off":
   SF2' has only I and II. Back to Auto.
6. **MB128 rows** (p3:805): "MB128" on, `test/testcard.pce`: MB128 green, COUNT 0001 yellow
   (the empty mb128.sav of the release); LED off, reset the core: COUNT 0002 green.
7. **Power cycle** (p3:808): "MB128" on, the test HuCard: COUNT 0003 green.
8. **"MB128" off** (p3:810): rows 23 and 24 show no block.
9. **The line "MB128 file"** (p3:811): `test/mb128_count5.sav`: COUNT 0006 green;
   `test/wrong_size.sav` refused; Space: `<Not saved>`; `mb128.sav` again.
19. **Full folder** (p3:855, the P3B counts): "HuCard" -> `browse/full/`: ".." and `Full
    0001.pce` .. `Full 3451.pce` (3,452 entries, the most the browser keeps), **no warning**;
    the last entry is `Full 3451.pce`. Run/Stop.
20. **One too many** (p3:858): "HuCard" -> `browse/over/` (3,452 files): the warning "This
    directory contains more files than this core is able to load into memory. ..."; Space:
    the list with one of the 3,452 files missing (3,451 shown). Run/Stop.
22. **No regression (P2B)** (p3:868): the test HuCard with `test/test.sav` (BACKUP RAM green,
    BOOT COUNT counts up); Bomberman 93 with "Turbo Tap" (in Controls -> Sticks): players 1
    and 2; a SuperGrafx game (`games/sgx/`); Space ejects the HuCard. "Backup RAM" ->
    `bram.sav` at the end.
23. **A game save in the release's bram.sav** (P2B step 8, `../p2b/NOTES.md`; new in this
    list): play a game that saves into the backup RAM and save: Neutopia II US (games/big),
    Neutopia US (games/small), Dragon's Curse US or Bomberman '93 US (games/bram) have backup
    RAM code (Neutopia: probably the Book of Revival in its item screen). Wait for the LED,
    switch off and on, start the core from its slot, load the game again: it finds the save.
    `games/tools/BRAMTool.pce` lists the saved files. Please note which game saved.

If everything passes, the release can be published (`publish.md`).

## Publishing (for Paolo; nothing done)

`publish.md`: the date in VERSIONS.md and the repackaging, the fork of TurboGrafx16_MiSTer
first, then the repository, the tag `v1.0`, the GitHub release (body `github-release.md`),
Filehost, Discord. After the Lynx and SMS releases.
