# PC Engine for MEGA65 V1.0: drafts for publishing (for Paolo; nothing here was run)

Everything below is for Paolo to read, change and run himself, after the release-candidate
test of `NOTES.md` ("Hardware test list for the release candidate") passed. Nothing was pushed,
tagged, uploaded or posted. Paolo's order of the releases (2026-12-15): Lynx, then SMS, then
PCE, each as it passes.

The release: `~/builds/pce/main-ebff6520/release/PCE-MEGA65-V1.0/` and
`~/builds/pce/main-ebff6520/release/PCE-MEGA65-V1.0.zip` on nasone (`~/builds` is not in the
mirror: copy the ZIP to the desktop with `scp` when needed).

**The order matters:** the submodule `CORE/TurboGrafx16_MiSTer` points at the fork
`https://github.com/piso77/TurboGrafx16_MiSTer.git` (`.gitmodules`, since `4c2861b`), which
does not exist yet. Create the fork and push its branch `mega65` **first** (step 2), then the
repository: otherwise `git clone --recursive` of PCE-MEGA65 fails for everyone.

## 1. The date of the release

`VERSIONS.md` says "Version 1.0 - TBD". On the day of the release, on nasone:

```
cd ~/mega65_stuff/PCE-MEGA65 && sed -i 's/^Version 1.0 - TBD$/Version 1.0 - December 2026/' VERSIONS.md && git commit -s -m "VERSIONS.md: the date of V1.0" VERSIONS.md
cp ~/mega65_stuff/PCE-MEGA65/VERSIONS.md ~/builds/pce/main-ebff6520/VERSIONS.md && cd ~/builds/pce/main-ebff6520 && ./make_release.py V1.0 release --force
cd ~/mega65_stuff/PCE-MEGA65 && python3 -I CORE/m2m-rom/tests/release_test.py --release ~/builds/pce/main-ebff6520/release/PCE-MEGA65-V1.0
```

The second line packages the same bitstreams again with the dated `VERSIONS.md` (the `.cor`
files come out the same; make_release.py warns that the bitstreams were not built today:
expected) and writes the ZIP again (`CORE/release_hooks.py` checks its file list, `bram.sav`
and `mb128.sav`). The third line must end with "RESULT: PASS": its check 6 reads the `.cor`
headers (the name "PC Engine for MEGA65", "V1.0", the board), compares each `.cor` with its
`.bit` and checks the settings file and the two save files of the folder. Change the date
format to taste; `release_test.py` only checks "Version 1.0 - ". The GitHub release body
(`github-release.md`) has the text of `VERSIONS.md` without the title lines: nothing to change
there.

## 2. GitHub: the fork of TurboGrafx16_MiSTer (first)

The fork carries nine MEGA65 commits on top of upstream `827d45f` (2026-07-10; branch
`mega65`, tip `9e8404e`): `fde9a9d` Vivado fixes and a generic to leave out the CD unit,
`602a3f3` generic CHEATS and the CD unit as a component, `8892cd7` the CD unit instance label,
`58ab534` psg.vhd simulates, `472067b` entity ALU of the HuC6280 renamed HUC6280_ALU,
`350e87d` sdram.v for the R6 SDRAM, `bc39956` the CD unit stops while paused, `ab799b8`
initial values for four CD signals (simulation), `9e8404e` MSM5205 saturation (the CD
commits are for V1.1; V1.0 builds without the CD unit). On the desktop (after `./cores
mirror`) or on nasone, with `gh` logged in:

```
gh repo fork MiSTer-devel/TurboGrafx16_MiSTer --clone=false --default-branch-only
cd ~/mega65_stuff/PCE-MEGA65/CORE/TurboGrafx16_MiSTer && git log --oneline -1 mega65
git remote add piso77 git@github.com:piso77/TurboGrafx16_MiSTer.git && git push piso77 mega65
git ls-remote https://github.com/piso77/TurboGrafx16_MiSTer.git mega65
```

The last line must print `9e8404eebd1b73709607b42107a7e0d4301fda46 refs/heads/mega65`. The
local submodule keeps `origin` = MiSTer-devel (no `git submodule sync` was run); the remote
`piso77` is only for this push.

## 3. GitHub: the repository, the tag, the release

The repository name `piso77/PCE-MEGA65` is assumed in `AUTHORS`, `doc/release-README.md` and
`github-release.md` (change them if the name differs). The other submodule points to upstream:
`sy2002/QNICE-FPGA` at `5ccb507` (2026-11-22, as in SMS-MEGA65; in the local QNICE-FPGA clone,
not checked online).

```
cd ~/mega65_stuff/PCE-MEGA65 && git status --short && git log --oneline -3
gh repo create piso77/PCE-MEGA65 --public --description "PC Engine, TurboGrafx-16 and SuperGrafx for MEGA65: a port of the MiSTer TurboGrafx16 core (TurboGrafx16_MiSTer) on MiSTer2MEGA65"
git remote add origin git@github.com:piso77/PCE-MEGA65.git && git push -u origin main
git tag v1.0 && git push origin v1.0
scp 'nasone:builds/pce/main-ebff6520/release/PCE-MEGA65-V1.0.zip' /tmp/ && gh release create v1.0 /tmp/PCE-MEGA65-V1.0.zip --repo piso77/PCE-MEGA65 --title "PC Engine for MEGA65 V1.0" --notes-file CORE/p4/github-release.md
```

(`v1.0` is a lightweight tag, as `v1.0` and `v2.0` of C16-MEGA65. `git tag` without a commit
tags `HEAD`: the commit with the dated `VERSIONS.md`; the bitstreams are from `ebff652`, and the
commits after it change no bit of them: `CORE/p4`, `VERSIONS.md` and a comment of
`m2m-rom.asm` (the same Shell ROM). On nasone
the `scp` is not needed: use the path in `~/builds`.) A check after the push, from any machine:
`git clone --recursive https://github.com/piso77/PCE-MEGA65.git /tmp/pce-check && git -C
/tmp/pce-check submodule status` shows `9e8404e` and `5ccb507` without a `-`.

## 4. MEGA65 Filehost (files.mega65.org, "My File Uploads")

- **Title:** PC Engine for MEGA65
- **Type:** Alternate Core
- **Version:** V1.0
- **File:** `PCE-MEGA65-V1.0.zip`
- **Description:**

```
Play PC Engine, TurboGrafx-16 and SuperGrafx HuCard games on your MEGA65: a port of the
TurboGrafx16 core of the MiSTer project (TurboGrafx16_MiSTer by Sorgelig, srg320, GreyRogue,
Kitrinx, David Shadoff and contributors, a port of Gregory Estrade's FPGAPCE) on the
MiSTer2MEGA65 framework.

Version 1.0, the first release, for HuCards only (the CD-ROM is planned for V1.1). For the
MEGA65 board revisions R6 (tested on real hardware, HuCards up to 2.5 MB: every HuCard,
Street Fighter II' included) and R3/R3A (built and checked for timing, NOT tested on real
hardware, HuCards up to 512 KB: R3 owners, please report how it works). No builds for R4
and R5.

* HuCards from the SD card: .pce, .bin and SuperGrafx .sgx, with or without a copier header
* The backup RAM and the Memory Base 128 saved on the SD card (bram.sav and mb128.sav of the
  ZIP)
* The 6-button pad (Auto for Street Fighter II') and the Turbo Tap for two players
* Overscan, border, no sprite limit, raw RGB colors; HDMI with eight filters; VGA and the
  retro 15 kHz modes
* Keyboard and joysticks in both ports, also 2-, 3- and 5-button sticks through adapters
  (C64 or Amiga convention), with a stick test screen

Install the .cor of your board into a core slot, then copy pcemega65-V1.0.cfg, bram.sav and
mb128.sav to /pce on the SD card. The README.md in the ZIP has the details; the full manual:
https://github.com/piso77/PCE-MEGA65
```

- Screenshots: two or three photos of the screen (a HuCard game at 720p, a SuperGrafx game,
  the menu or the stick test screen) and a link to the manual.

## 5. Discord announcement (MEGA65 Discord, #announcements-only, with a photo)

```
PC Engine for MEGA65 V1.0 is out!

A port of the MiSTer TurboGrafx16 core (TurboGrafx16_MiSTer by Sorgelig, srg320, GreyRogue,
Kitrinx, David Shadoff and contributors) to the MEGA65: PC Engine, TurboGrafx-16 and
SuperGrafx HuCards from the SD card, the backup RAM and the Memory Base 128 on the SD card,
the 6-button pad and the Turbo Tap, and joysticks with 2, 3 or 5 buttons through adapters,
with a stick test screen. The CD-ROM comes in V1.1.

For R6 boards (tested, HuCards up to 2.5 MB) and R3/R3A (built, but untested, up to 512 KB:
R3 owners, please let me know how it works).

Download: <Filehost link>
Manual and source: https://github.com/piso77/PCE-MEGA65
```

## 6. Other places (optional, from the release guide)

- the list of alternative cores (sy2002.github.io/m65cores: contact its maintainer);
- the MEGA65 board of Forum64, r/mega65.
