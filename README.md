PC Engine for MEGA65
====================

Play [PC Engine](https://en.wikipedia.org/wiki/TurboGrafx-16) (TurboGrafx-16)
and [SuperGrafx](https://en.wikipedia.org/wiki/PC_Engine_SuperGrafx) HuCard
games on your [MEGA65](https://mega65.org/)!

This core turns the MEGA65 into the PC Engine of NEC and Hudson Soft (1987),
the TurboGrafx-16 of its American release, and the SuperGrafx (1989). It is a
port of the
[TurboGrafx16 core of the MiSTer project](https://github.com/MiSTer-devel/TurboGrafx16_MiSTer)
(itself a port of Gregory Estrade's FPGAPCE, by Sorgelig, srg320, GreyRogue,
Kitrinx, David Shadoff and contributors) on the
[MiSTer2MEGA65](https://github.com/sy2002/MiSTer2MEGA65) framework. It runs
HuCards from `.pce`, `.bin` and `.sgx` files on the SD card, keeps the backup
RAM and the Memory Base 128 of the games in files on the SD card, and takes
the MEGA65 keyboard and two joysticks (also 2-, 3- and 5-button sticks
through adapters, and a 6-button pad mode) as the pads. Everything is set up
in an on-screen menu.

**Version 1.0** is the first release, for **HuCards only**: the CD-ROM (CD-ROM²
and Super CD-ROM² discs) is planned for V1.1. It runs on the MEGA65 board
revisions **R6** and **R3** (R3A included):

* **R6**: tested on real hardware. HuCards up to 2.5 MB (in the SDRAM of the
  R6 board): every HuCard, Street Fighter II' Champion Edition included.
* **R3**: built and checked for timing, but **not tested on real hardware**,
  because we have no R3 board. The R3 has no SDRAM, so there a HuCard has up
  to 512 KB: most HuCards have 512 KB or less, but the bigger ones (the 768 KB
  and 1 MB cards such as Raiden or Bomberman '94, Street Fighter II', and all
  SuperGrafx games except Battle Ace) need an R6. If you own an R3 or R3A
  MEGA65, please try the core and report what works and what does not (see
  [Feedback](#feedback)).

There are no builds for the R4 and R5 boards.

Credits
-------

* The TurboGrafx16 core of the MiSTer project is a port of Gregory Estrade's
  [FPGAPCE](https://github.com/Torlus/FPGAPCE): the port to MiSTer, the
  Arcade Card, the mappers and other tweaks by Sorgelig; the rewritten CPU
  and VDC, tweaks and the CD support by srg320 (Sergey Dvodnenko); bug fixes
  by GreyRogue; palettes and audio filters by Kitrinx; refinements, the
  Memory Base 128 and the upkeep by David Shadoff; with contributions by many
  others.
* Paolo Pisati ported the core to the MEGA65 in 2026, on the MiSTer2MEGA65
  framework by sy2002 and MJoergen. The Shell (the on-screen menu, the file
  browser, the settings, the saves) is based on the one of C16-MEGA65 V2.1.
* The core uses [QNICE-FPGA](https://github.com/sy2002/QNICE-FPGA) for the
  on-screen menu and for reading and writing the SD card.

See [AUTHORS](AUTHORS) for the full list of credits and the licenses, and
[VERSIONS.md](VERSIONS.md) for the changelog.

Features
--------

* The PC Engine of the MiSTer core: the HuC6280 CPU (with the PSG), the
  HuC6270 VDC, the HuC6260 VCE, and the SuperGrafx with its second VDC and
  the HuC6202 VPC
* HuCards from the SD card: PC Engine and TurboGrafx-16 (`.pce`, `.bin`) and
  SuperGrafx (`.sgx`), up to 2.5 MB on R6 and 512 KB on R3, with or without
  the 512-byte header of copiers
* The Street Fighter II mapper (2.5 MB) and the Populous HuCard (its RAM)
* The backup RAM (2 KB, as in the CD-ROM² system and the Tennokoe Bank) in a
  file on the SD card, for the HuCards that save into it
* The Memory Base 128 (the 128 KB storage unit on the pad port) in a file on
  the SD card
* The 6-button pad (Off, On, or Auto: on for a 2.5 MB HuCard) and the Turbo
  Tap (pad 2 from joystick port 2)
* Overscan visible, Border: Black, Sprites: No limit, Colors: Raw RGB, Audio
  Boost, ROM Data Swap (for bit-reversed dumps), Pause when menu open
* HDMI: seven display modes, eight HDMI filters, DVI mode
* VGA, plus the retro 15 kHz modes (HS/VS and CSYNC) of the framework for
  analog CRT displays
* Volume (100% to 0% in 10% steps) and Stereo Mix
* A key for each pad button, chosen in the menu
* Joysticks in both ports (pad 1 and pad 2): 1-button sticks and 2-, 3- and
  5-button sticks in the C64 or Amiga convention, each button mapped to a pad
  button in the menu; a stick test screen
* All settings are kept in a settings file on the SD card
* Both MEGA65 SD card slots are supported

Not supported in V1.0: the **CD-ROM** (planned for V1.1, with the CD music),
the Arcade Card (a CD-ROM card), the mouse, the Pachinko controller, the
XE-1AP analog stick, more than two pads on the Turbo Tap and cheats (see
[Known limits](#known-limits)).

Installation
------------

1. Download the ZIP file of the release and unpack it. It holds a `.cor` and a
   `.bit` file for each board (`PCE-MEGA65-V1.0-R6.cor`,
   `PCE-MEGA65-V1.0-R3.cor`, ...), the settings file `pcemega65-V1.0.cfg`, an
   empty backup RAM file `bram.sav`, an empty Memory Base 128 file
   `mb128.sav`, this version's `VERSIONS.md`, a short `README.md` and
   `AUTHORS` (the credits and licenses).
2. Choose the `.cor` file of your board: **R6** for a MEGA65 of board revision
   R6, **R3** for R3 and R3A. A `.cor` file only works on the board it was
   built for.
3. Copy the `.cor` file onto your SD card and install it into a core slot
   using the MEGA65's core installer (hold <kbd>No Scroll</kbd> during boot
   to reach the core menu).
4. Prepare the SD card (next section), then start the core from the core
   menu.

The `.bit` file is for developers: it starts the core once, without
installing it, through a JTAG connection (for example with `m65 -q` of the
[mega65-tools](https://github.com/MEGA65/mega65-tools)).

The SD card
-----------

Create a folder `/pce` on the SD card. The core reads and writes these files
there:

| File | What it is | Without it |
|------|------------|------------|
| `/pce/pcemega65-V1.0.cfg` | The settings file of this version (373 bytes, from the release) | The core starts with the default settings every time and does not save your settings |
| `/pce/bram.sav` | The backup RAM (2048 bytes, from the release: formatted and empty) | The backup RAM works, but what the games save is lost when you switch off |
| `/pce/mb128.sav` | The Memory Base 128 (131,072 bytes, from the release: empty) | The same for the Memory Base 128 |
| `/pce/*.pce`, `*.bin`, `*.sgx` | Your HuCards, in `/pce` or in any sub-folder | - |

The file browser of the core starts in `/pce`. Long file names and arbitrary
sub-folders are supported. Both SD card slots work: the card in the **back**
of the MEGA65 takes precedence over the card at the **bottom**.

While the core runs, press <kbd>Help</kbd> to open the on-screen menu.

HuCards
-------

The first two lines of the menu load a HuCard. Each opens the file browser,
which shows only the files of its kind (and folders):

| Menu line | Files | The console |
|-----------|-------|-------------|
| **HuCard** | `.pce`, `.bin` | PC Engine and TurboGrafx-16 |
| **SuperGrafx** | `.sgx` | SuperGrafx |

A HuCard has up to 2.5 MB on R6 (Street Fighter II' is the largest) and up to
512 KB on R3. A file with the 512-byte header that some copiers put in front
of the game works too: the core recognizes it by the size of the file.
Loading a file restarts the console with it. A file that is empty or too big
is rejected with an error message.

<kbd>Space</kbd> on the line of the loaded HuCard ejects it: the console
restarts without it.

Some dumps of TurboGrafx-16 HuCards have the bits of each byte in reverse
order (the American HuCards are wired that way): if such a game shows only
garbage, switch on **ROM Data Swap** and load it again.

In the file browser:

* <kbd>Cursor up</kbd> / <kbd>Cursor down</kbd> - move the file selection;
  at the end of the list it wraps around to the other end
* <kbd>Cursor left</kbd> / <kbd>Cursor right</kbd> - page up / down
* All cursor keys repeat while you hold them down
* <kbd>Return</kbd> - load the file, or open the folder
* <kbd>F1</kbd> - switch to the bottom SD card
* <kbd>F3</kbd> - switch to the back SD card
* <kbd>Run/Stop</kbd> - cancel browsing

The settings file
-----------------

The core keeps the settings of the on-screen menu in `/pce/pcemega65-V1.0.cfg`
and saves them when you close the menu. It only saves into a file that already
exists and has exactly the size of its menu (373 bytes), so copy the file of
the release to `/pce`: it is "empty" (all bytes `FF`), and the core fills it
with your settings. If the file is missing, the core starts with the defaults
every time and saves nothing.

The name of the file carries the version, so every version of the core has
its own settings file: **when you update the core, copy the file of the new
release**.

The backup RAM and the Memory Base 128
--------------------------------------

Many PC Engine games keep their saved games in the **backup RAM**: 2 KB of
memory in the CD-ROM² system, the Tennokoe Bank or the PC Engine Duo, shared
by all games. The core has it for every HuCard and keeps it in the file
`/pce/bram.sav`: at the start it loads the file (the drive LED of the MEGA65
is green for a moment) and from then on it saves into it.

**The core cannot create files** on the SD card, so copy `bram.sav` of the
release to `/pce` once. It is a formatted, empty backup RAM; keep your copy
from then on (it holds the saves of all your games). Then:

* A game saves as on the real console; **0.34 s after its last write** the
  core writes the backup RAM to the file. The drive LED is yellow from the
  write until the data is on the SD card: **switch off only when the LED is
  off**.
* The **Backup RAM** line of the menu shows the file. On that line you can
  pick another file of exactly 2048 bytes (for example a copy of `bram.sav`
  with another name): the core loads it and restarts the console, and saves
  into that file from then on. A file of another size is rejected.
* <kbd>Space</kbd> on the **Backup RAM** line stops saving (the console goes
  on with what it has in memory).
* Without `/pce/bram.sav` the line says `<Not saved>`: the games can still
  save, but the backup RAM is lost when you switch off.

The **Memory Base 128** (MB128) is a 128 KB storage unit of the PC Engine
that sits between the console and the pad; some later games save into it.
Switch it on with the menu line **MB128** (off by default, as in the MiSTer
core). The core keeps it in
`/pce/mb128.sav` (131,072 bytes) in the same way, on the menu line
**MB128 file**: copy `mb128.sav` of the release to `/pce` once (an MB128 that
was never formatted: the first game that saves into it formats it).

Keys
----

The keys follow the rule of the MEGA65 console cores: the cursor keys are the
D-pad, <kbd>X</kbd> <kbd>Z</kbd> are the buttons I and II (II is on the left
of the pad, I on the right, as on the PC Engine pad), <kbd>Space</kbd> is
Select and <kbd>Return</kbd> is Run.

| MEGA65 | PC Engine | Can be changed |
|--------|-----------|----------------|
| Cursor keys | D-pad of pad 1 | no |
| <kbd>X</kbd> | Button I | yes, menu **Keys** |
| <kbd>Z</kbd> | Button II | yes |
| <kbd>Space</kbd> | Select | yes |
| <kbd>Return</kbd> | Run | yes |
| <kbd>Help</kbd> | Open and close the on-screen menu | no |

With the **6-button pad** on (see below) the keys are those of the 6-button
pad of the PC Engine (the Avenue Pad 6):

    A S D  =  IV  V  VI
    Z X C  = III II  I

In the **Keys** submenu (under **Controls**) each of the eight buttons I, II,
III, IV, V, VI, Select and Run gets one of the keys <kbd>Z</kbd> <kbd>X</kbd>
<kbd>C</kbd> <kbd>V</kbd> <kbd>A</kbd> <kbd>S</kbd> <kbd>D</kbd>
<kbd>Q</kbd> <kbd>W</kbd> <kbd>1</kbd> <kbd>2</kbd> <kbd>Space</kbd>
<kbd>Return</kbd>; the first entry of I and II, "X (C in 6-btn)" and "Z (X in
6-btn)", follows the 6-button pad. The lines of III to VI say "(6-btn)": those
buttons exist only with the 6-button pad on, so <kbd>Z</kbd> is II on the
2-button pad and III on the 6-button pad, never both. **Default keys** sets the
eight keys back to their defaults.

The PC Engine has no reset button: the games restart when you hold
<kbd>Run</kbd> and press <kbd>Select</kbd> (most games; some need both held
for a while). Press the **reset button** of the MEGA65 briefly to reset just
the console (the HuCard stays loaded, the game starts again); hold it for
longer than 1.5 s to reset the whole MEGA65.

In the menu: <kbd>Help</kbd> opens and closes it, the cursor keys move,
<kbd>Return</kbd> selects, <kbd>Run/Stop</kbd> leaves a submenu.

Joysticks
---------

Joysticks work in both ports: the stick in port 1 is pad 1, the stick in port
2 is pad 2, through the **Turbo Tap** (the multi-pad adapter of the PC
Engine): switch on **Turbo Tap** for the games for two or more players.
Without it only pad 1 reaches the console, as without a Turbo Tap on the real
one. **Flip joystick ports** swaps the two pads. The D-pad of a stick is the
D-pad of the pad; its buttons are mapped in the **Sticks** submenu (under
**Controls** in the menu).

### Stick types

A MEGA65 joystick port has the four directions and Fire on their own pins;
a second and a third button come on pin 9 and pin 5 (the paddle pins). Sticks
and adapters use one of two conventions for them, so choose the type for
each port in the lines **Port 1** and **Port 2**:

| Type | Buttons | Pin 9 / pin 5 |
|------|---------|---------------|
| **1 button** | Fire | not read |
| **2 btn C64** (default) | Fire, B2 (pin 9) | C64 convention: a pressed button pulls its pin up, at rest the pin is open |
| **3 btn C64** | Fire, B2 (pin 9), B3 (pin 5) | C64 convention |
| **5 btn C64** | Fire, B2, B3, and Select = up + down, Start = left + right (the D-pad then reports neither direction) | C64 convention |
| **2 btn Amiga** | Fire, B2 (pin 9) | Amiga convention: a pressed button leaves its pin open, at rest the pin is pulled up |
| **3 btn Amiga** | Fire, B2 (pin 9), B3 (pin 5) | Amiga convention |

A plain 1-button stick works with every type. A button on pin 9 or pin 5
counts only once its pin has been seen at rest since the type was last set;
until then the stick test screen shows it as "ignored". So a device that
holds a pin pulled up all the time (in C64 convention) never presses that
button. With the wrong convention a button works inverted after its first
press: the test screen shows it.

In the Amiga convention an unplugged device reads as pressed buttons: if you
unplug an adapter from a port set to an Amiga type, the console sees B2 (and
B3) held until you plug it in again or set the port to another type.

### Buttons

The lines **Fire**, **B2**, **B3**, **Select** and **Start** of the Sticks
submenu give each stick button a pad button (I, II, III, IV, V, VI, Select,
Run or Nothing), the same for both ports:

| Stick | PC Engine (default) |
|-------|---------------------|
| Fire | I |
| B2 | II |
| B3 | Run |
| Select | Select |
| Start | Run |

III to VI reach the console only with the 6-button pad on. **Default sticks**
sets both port types back to "2 btn C64", the five buttons back to this table,
the 6-button pad back to Auto and Turbo Tap and Flip joystick ports off; the
menu stays open.

### The 6-button pad

**6-button pad** in the Sticks submenu: **Off** (the 2-button pad), **On**
(the 6-button pad, for the games that know it: Street Fighter II' and a few
others) or **Auto** (default): on while a 2.5 MB HuCard (Street Fighter II')
is loaded, off for all other games. Some 2-button games misbehave with the
6-button pad on (Dragon's Curse, for example), which is why Auto keeps it off
for them.

### Tested devices

Tested on the R6 with the default settings ("2 btn C64"), in both ports:

* **A plain 1-button stick**: the directions and Fire (button I).
* **OpenC64MegaDrivePadAdapter** with a Sega Mega Drive 3-button pad (the
  adapter's jumper J4 on C64): the pad's B = Fire (button I), C = B2 (button
  II). The pad's A and Start do not reach the MEGA65 through this adapter.
* **HID2AMI** with a Mayflash F500 stick (HID2AMI in C64 mode: DIP switch SW1
  off, SW2 on): T1, T4, B3 and B4 = Fire (button I); T3 and B1 = B2 (button
  II). In C64 mode the HID2AMI holds pin 5 pulled up all the time, so with
  "3 btn C64" the test screen shows B3 as "ignored".
* **USB4AMI** with an 8BitDo controller (USB4AMI in C64 mode, blue LED): the
  directions and the first button of the bottom row = Fire (button I); no
  other button.
* Two devices at once, one in each port, with the Turbo Tap: pad 1 and pad 2.

### The stick test screen

**Test the sticks** in the Sticks submenu has two pages. The first shows both
ports, one under the other: the type of each port, its D-pad and only the
buttons of its type, each with the pad button it is mapped to, and for pin 9
and pin 5 the count (255 = open) and the state ("open", "pulled up"). A
pressed direction or button is shown in reverse. <kbd>F1</kbd> switches to
the second page, **KEYS**: the cursor keys as a D-pad and a box for each pad
button with its key, for example `[X     ] I`; a pressed key turns its box
reverse (III to VI only with the 6-button pad on). <kbd>F1</kbd> again goes
back to the sticks.

While the test screen is open nothing reaches the game, neither the sticks
nor the keys. Only <kbd>Run/Stop</kbd> and <kbd>Help</kbd> close it (back to
the menu); the other keys can be tried on the screen.

The menu
--------

<kbd>Help</kbd> opens the menu. The defaults are marked with *(default)*.

* **HuCard**, **SuperGrafx**: load a HuCard (see [HuCards](#hucards)); the
  line shows the loaded file, <kbd>Space</kbd> ejects it
* **Backup RAM**, **MB128 file**: the files of the backup RAM and of the
  Memory Base 128 (see
  [The backup RAM and the Memory Base 128](#the-backup-ram-and-the-memory-base-128))
* **Overscan visible**: 242 lines instead of 231
* **Border: Black**: a black border instead of the original one
* **Sprites: No limit**: more sprites per line than the real console shows
  (less flicker in some games)
* **Colors: Raw RGB**: the raw RGB colors instead of the original palette
* **Audio Boost**: No *(default)*, 2x, 4x
* **ROM Data Swap**: for HuCard dumps with the bits of each byte reversed
* **Controls**
  * **Sticks**: Port 1 and Port 2 (the stick types, "2 btn C64"
    *(default)*), Fire, B2, B3, Select, Start (the buttons), 6-button pad
    (Off, Auto *(default)*, On), Turbo Tap, Flip joystick ports, Test the
    sticks, Default sticks (see [Joysticks](#joysticks))
  * **Keys**: the keys of I, II, III, IV, V, VI, Select and Run, Default
    keys (see [Keys](#keys))
* **MB128**: the Memory Base 128 on the pad port
* **Pause when menu open** *(default: on)*: the console stops while the menu
  is open
* **Volume**: 100% *(default)* to 0% in 10% steps; Stereo: Full Stereo
  *(default)*, Wide Stereo, Narrow Stereo, Mono
* **HDMI**: the display mode (16:9 720p 50 Hz, 16:9 720p 60 Hz *(default)*,
  4:3 576p 50 Hz, 5:4 576p 50 Hz, 4:3 480p 60 Hz, 3:2 480p 59.94 Hz, 4:3 600p
  60 Hz), HDMI: Flicker-free *(default: on)*, HDMI: DVI (no sound), the HDMI
  filter (No Filter, Sharp Bilinear, Bicubic, Smooth, Lanczos, Scanlines
  *(default)*, CRT (S-Video), CRT (Composite))
* **VGA**: Standard *(default)*, the retro 15 kHz modes with HS/VS or with
  CSYNC
* **OSM**: the size of the on-screen menu on HDMI, 100% *(default)* to 50%
* **About & Help**: the version and four help pages
* **Close Menu**

Known limits
------------

* **No CD-ROM** in V1.0 (CD-ROM², Super CD-ROM², the System Cards, the
  Arcade Card): planned for V1.1, with the CD music.
* **R3 and R3A are not tested** on real hardware: please report how the core
  works on your board. On R3 a HuCard has up to 512 KB. There are no builds
  for R4 and R5.
* **The core cannot create files** on the SD card: the backup RAM and the
  Memory Base 128 need the files `bram.sav` and `mb128.sav` of the release
  (see [The backup RAM and the Memory Base 128](#the-backup-ram-and-the-memory-base-128)).
* The Turbo Tap has two pads (the two joystick ports; the keyboard is pad
  1): games for three to five players get only two.
* **The retro 15 kHz VGA modes** were not tested with this core.
* Not supported: the **mouse**, the **Pachinko** controller, the **XE-1AP**
  analog stick, **cheats**.
* Joysticks: the MEGA65 reads a second and third button on the paddle pins,
  so 2-, 3- and 5-button devices work only in the C64 or the Amiga
  convention (see [Stick types](#stick-types)). A stick has at most five
  buttons (Fire, B2, B3, Select, Start), so a 6-button game also needs the
  keys.
* **The licenses** of most of the machine (the CPU, the VDC, the VCE): the
  files carry no license statement (see [AUTHORS](AUTHORS)).

Feedback
--------

Please report bugs, and how the core works on an R3 or R3A board, as an
issue on the GitHub page of this core, or in the MEGA65 Discord.

Building the core
-----------------

You need Vivado 2025.2 and the QNICE toolchain:

    git clone --recursive <this repository>
    cd PCE-MEGA65/M2M/QNICE/tools && ./make-toolchain.sh    # once
    cd ../../../CORE && ./run_vivado_r6.sh                  # or ./run_vivado_r3.sh

The bitstream is `CORE/CORE-R6.runs/impl_1/mega65_r6.bit` (R3:
`CORE/CORE-R3.runs/impl_1/mega65_r3.bit`); the pre-synthesis hook of the
projects builds the Shell firmware (`CORE/m2m-rom/make_rom.sh`). You can also
open `CORE/CORE-R6.xpr` or `CORE/CORE-R3.xpr` in the Vivado GUI.
`./make_release.py V1.0 <folder>` packages both bitstreams as configured in
`CORE/release.toml` and `CORE/release_hooks.py`: the folder
`PCE-MEGA65-V1.0` with the `.bit` and `.cor` files, the settings file, the
empty `bram.sav` and `mb128.sav`, `VERSIONS.md`, `AUTHORS` and
`doc/release-README.md` as `README.md`, and the ZIP `PCE-MEGA65-V1.0.zip`
next to it (it needs `coretool` or `bit2core` of the
[mega65-tools](https://github.com/MEGA65/mega65-tools)).

The MiSTer core is the submodule `CORE/TurboGrafx16_MiSTer`: a fork of
TurboGrafx16_MiSTer with nine MEGA65 changes (Vivado and xsim fixes, a
generic to leave out the CD unit, the SDRAM controller for the R6 board, the
CD unit of CD1 for V1.1), on its branch `mega65`. The CD-ROM code of the port
is in the tree too, switched off (`C_PCE_CD` of `CORE/vhdl/globals.vhd` and
`PCE_CD` of `CORE/m2m-rom/m2m-rom.asm`).

The development notes of the port (design, tests, measurements, hardware test
lists) are in `CORE/p1` to `CORE/p4`.

License
-------

PCE-MEGA65 is licensed under the GNU GPL v3, see [LICENSE](LICENSE). Parts of
the project are licensed under other licenses, as described in the source
code and in [AUTHORS](AUTHORS): the files of the MiSTer core by Sorgelig are
GNU GPL v2 or later or GNU GPL v3 or later; most files of the machine itself
(from FPGAPCE by Gregory Estrade, and the rewrites of the MiSTer core) carry
no license statement, as in the MiSTer core, which is distributed openly.

This repository contains no copyrighted ROMs and no games: the HuCards come
from you.
