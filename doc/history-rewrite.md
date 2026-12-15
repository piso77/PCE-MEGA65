# The history rewrite of 2026-12-15

Before its first publication the history of this repository was rewritten (git
filter-branch, 2026-12-15; a second, smaller rewrite of 2026-12-16 is at the end): lines that named local folders and sets of the test files now say
"a local collection" (or name the format, BIN/CUE). The files: the development notes
(`CORE/p2/NOTES.md`, `CORE/p2b/NOTES.md`, `CORE/p3/NOTES.md`), the evidence list
`CORE/p2b/evidence/sd_folder_md5.txt`, the comments of `CORE/m2m-rom/tests/pce_cd_test.py`
and `CORE/sim/cd_cosim.py`, and `CORE/sim/run_cd_sys.sh`, whose default System Card path
pointed into such a folder: `BIOS=<file>` is now needed by its `run` mode. Nothing else
changed: the same commits in the same order, the same authors, dates and messages, every other
file byte for byte (the code and everything that goes into a bitstream), the same submodule
links; only the commit hashes are new (40 commits, 30 with a changed file, 334 lines in all).

The development notes and the commit messages written before the rewrite quote the old
hashes, and the builds are named after them (`main-` and the first 8 digits: the P3B build
`main-656a4441` is commit `323b2573` now). This table maps each old hash to the new one,
oldest first:

| Old | New | Commit |
|---|---|---|
| `d704e21a` | `d704e21a` | PC Engine for MEGA65: framework import and the core fork (P1 start) |
| `1b0afaa4` | `1b0afaa4` | PCE P1 milestone 1 (work in progress): core wrapper, clock, loader, test HuCard tools |
| `780d033d` | `780d033d` | PCE P1: test HuCard and the core bench |
| `0842cc8a` | `0842cc8a` | PCE P1: menu, Shell callbacks, glue, Vivado project |
| `83754243` | `83754243` | PCE P1: HuC6280 ALU renamed, check for design units used twice |
| `39d6e010` | `39d6e010` | PCE P1: notes (state, xsim results, decisions, hardware test list; build to follow) |
| `2a3c3052` | `2a3c3052` | PCE P1: notes with the R6 build main-83754243 |
| `9629d1e4` | `9629d1e4` | PCE P2: the HuCard ROM in the R6 SDRAM, up to 2.5 MB (SF2 mapper) |
| `583e116a` | `583e116a` | PCE P2: ioctl_wait from an internal register, bench checks CPU waits |
| `5b1dc4e2` | `5b1dc4e2` | PCE P2: notes, xsim evidence and the hardware test list |
| `0cdbb165` | `7f419197` | p2: notes: the real HuCards picked for the hardware test |
| `e9bee742` | `2185846b` | p2: notes: every hardware test passed (build main-583e116a) |
| `fc99d91c` | `f189a70a` | PCE P2B: backup RAM saved to the SD card, 6-button pads, Turbo Tap |
| `03714179` | `66ac1e26` | PCE P2B: the backup RAM as a block RAM |
| `03957b1e` | `8ebac741` | PCE P2B: notes, evidence and the main.vhd mutants |
| `6c06b264` | `2e71a79a` | PCE P2B: the keys of the Avenue Pad 6 (Paolo's review) |
| `7cc7c250` | `2a962d5c` | PCE P2B: notes and evidence of Paolo's review, bench fixes |
| `f3365e7f` | `01c37307` | notes: main-6c06b264 passed on hardware, P2B done; the 6-button pad Off/Auto/On decision |
| `25f1124c` | `68bd6fff` | PC Engine P3: proof that the HuCard load is already the sector copy |
| `a7aaa292` | `ad32c413` | PC Engine P3: 6-button pad Off / Auto / On, the MB128 with its file |
| `e031271e` | `67ac1cea` | PC Engine P3: timing of bk_written, the MB128 record of the test HuCard |
| `8f20e55d` | `8a351cba` | PC Engine P3: notes of parts 1-3 (6-button Auto, HuCard load, MB128) |
| `f1e3cd41` | `ea5509d7` | PC Engine P3: bram_sd mutants run with escaped patterns, T13 check |
| `efb3c507` | `a97f391a` | PC Engine CD1 S1: the CD-ROM drive in the Shell |
| `00efd78d` | `c27f4034` | PC Engine CD1 S2: cd_link, the device between the drive of the Shell and the CD unit |
| `3c7b676e` | `4ff242ef` | CD1 S2: the TOC and extent maps in window 1 of cd_link |
| `231276bb` | `e270272e` | CD1 S2: the CD unit in the core, cd_link in main.vhd, the CD RAM |
| `5345798b` | `4854c9ad` | CD1 S2: the CD-ROM2 system bench, OOC synthesis, notes |
| `fd795c75` | `7ed0fa8a` | PCE CD1 S3: the Shell side of the CD-ROM line and the load stopwatch |
| `2d62aaf9` | `755e81a8` | PCE CD1 S3: replay of a system bench through the real CD drive; state notes |
| `9aad81f9` | `cd30513c` | PCE CD1 S3: the hardware test list and the one list of decisions (draft) |
| `2eaa3189` | `16c5fa39` | PCE CD1 S3: two window mutants of the CD drive follow the S3 code |
| `ab6e633a` | `3d6959f0` | PCE CD1 S3: the replay on bench (b)'s final log, with controls |
| `3404a79f` | `bd09f0cf` | PCE CD1 S3: notes: the S2 jobs, the replay, the OOC of mega65_core, the SD folder |
| `136667d0` | `570e199d` | PCE CD1 S3: bench (a) passes; an ADPCM bench through the CD unit |
| `69155f29` | `e9e7fb91` | PCE CD1 S3: the System Card device, the CSR of cd_link, the MSM5205 fix |
| `9e41067a` | `002f0b1b` | PCE CD1 S3: notes: the P3 build main-69155f29, its SD folder, the test list |
| `d818f9bc` | `379bfc89` | PCE P3B M1: the sticks and keys of padkit in the HDL, the Controls menu |
| `656a4441` | `323b2573` | PCE P3B M2: the Shell of the Controls menu: test screen, Default actions |
| `7af2d6b1` | `258d20f5` | PCE P3B M4: notes: the build main-656a4441, its SD folder, the test list |

## The second rewrite (2026-12-16)

The release test `CORE/m2m-rom/tests/release_test.py`, added by the packaging commit
`ff47d90`, had the names of the local ROM collections and folders in its patterns and in three
mutants. Since this rewrite they come from a private file outside the repository (decision 13
of `CORE/p4/NOTES.md`). Only the two commits from `ff47d90` on changed, and in each only
`release_test.py`: the same messages, authors and dates, every other file byte for byte.

| Old | New | Commit |
|-----|-----|--------|
| `ff47d907` | `ad7c4d8` | V1.0 packaging: make_release.py, CORE/release.toml, CORE/release_hooks.py, release checks |
| `c062b2a` | `b79068a` | V1.0 notes: the release candidate main-ff47d907, the ZIP, the RC test list, publish drafts |

The release candidate `main-ff47d907` keeps its name, from the old hash of the packaging
commit: its bitstreams and its ZIP are those of the new commits too (the test is in neither).
