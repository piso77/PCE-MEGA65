The first release: the TurboGrafx16 core of the MiSTer project
(TurboGrafx16_MiSTer by Sorgelig, srg320, GreyRogue, Kitrinx, David Shadoff
and contributors, a port of Gregory Estrade's FPGAPCE), ported to the
MEGA65. It plays PC Engine, TurboGrafx-16 and SuperGrafx HuCards; the CD-ROM
is planned for V1.1.

**Boards:** R6 (tested on real hardware) and R3 / R3A (built and checked for
timing, **not tested on real hardware**: if you own an R3 or R3A, please
report how the core works). The R3 has no SDRAM, so there a HuCard has up to
512 KB (on R6 up to 2.5 MB). No builds for R4 and R5.

Copy `pcemega65-V1.0.cfg`, `bram.sav` and `mb128.sav` of this release to
`/pce` on the SD card: the core keeps your settings, the backup RAM and the
Memory Base 128 in them.

## Features

* HuCards from the SD card: PC Engine and TurboGrafx-16 (`.pce`, `.bin`) and
  SuperGrafx (`.sgx`), up to 2.5 MB on R6 (512 KB on R3), with or without
  the 512-byte header of copiers; the Street Fighter II mapper and the
  Populous HuCard; <kbd>Space</kbd> on the line of a HuCard ejects it; ROM
  Data Swap for bit-reversed dumps
* The backup RAM (2 KB) in `/pce/bram.sav` and the Memory Base 128 (128 KB,
  menu line **MB128**) in `/pce/mb128.sav`, saved 0.34 s after the game's
  last write; the drive LED is yellow until the data is on the SD card. The
  menu lines **Backup RAM** and **MB128 file** take another file of the right
  size, or stop saving
* Overscan visible, Border: Black, Sprites: No limit, Colors: Raw RGB, Audio
  Boost (2x, 4x), Pause when menu open
* HDMI: seven display modes (720p 50/60 Hz, 576p, 480p, 600p), Flicker-free,
  eight HDMI filters, DVI (no sound)
* VGA: Standard, retro 15 kHz modes (HS/VS or CSYNC)
* Volume (100% to 0% in 10% steps), Stereo Mix (Full, Wide, Narrow, Mono)
* Keyboard: cursor keys = D-pad, <kbd>X</kbd> / <kbd>Z</kbd> = buttons I /
  II, <kbd>Space</kbd> = Select, <kbd>Return</kbd> = Run; the 6-button pad
  (**6-button pad**: Off, Auto = on for a 2.5 MB HuCard, On) with
  <kbd>Z</kbd> <kbd>X</kbd> <kbd>C</kbd> = III II I and <kbd>A</kbd>
  <kbd>S</kbd> <kbd>D</kbd> = IV V VI; the key of each button can be changed
  in the **Keys** menu (Default keys)
* Joysticks in both ports (pad 2 through the **Turbo Tap**): 1-button sticks
  and 2-, 3- and 5-button sticks in the C64 or the Amiga convention (the
  stick type per port in the **Sticks** menu), each stick button mapped to a
  PC Engine button (Default sticks), Flip joystick ports, and a stick test
  screen. Tested with a plain stick, the OpenC64MegaDrivePadAdapter with a
  Sega 3-button pad, the HID2AMI with a Mayflash F500 and the USB4AMI with an
  8BitDo controller
* Settings saved in `/pce/pcemega65-V1.0.cfg`

## Known limits

* No CD-ROM (CD-ROM², Super CD-ROM², the System Cards, the Arcade Card):
  planned for V1.1, with the CD music
* R3 / R3A: not tested on real hardware; HuCards up to 512 KB
* The core cannot create files on the SD card: the backup RAM and the Memory
  Base 128 need `bram.sav` and `mb128.sav` of the release
* The Turbo Tap has two pads (the two joystick ports)
* The retro 15 kHz VGA modes: not tested with this core
* Not supported: the mouse, the Pachinko controller, the XE-1AP analog stick,
  cheats
* Most files of the PC Engine machine (the CPU, the VDC, the VCE) carry no
  license statement (see `AUTHORS`)

## Files

`PCE-MEGA65-V1.0.zip` holds the folder `PCE-MEGA65-V1.0` with:

* `PCE-MEGA65-V1.0-R6.cor` and `PCE-MEGA65-V1.0-R3.cor`: install the one of
  your board into a core slot (hold <kbd>No Scroll</kbd> during boot to reach
  the core menu); `R3` is for R3 and R3A
* `PCE-MEGA65-V1.0-R6.bit` and `PCE-MEGA65-V1.0-R3.bit`: for JTAG
  (developers)
* `pcemega65-V1.0.cfg`: the settings file, copy it to `/pce` on the SD card
* `bram.sav`: the backup RAM (2 KB, formatted and empty) and `mb128.sav`: the
  Memory Base 128 (128 KB, empty): copy both to `/pce` once; the core cannot
  create files, and from then on they hold the saves of your games
* `VERSIONS.md`, a short `README.md`, and `AUTHORS` (the credits and the
  licenses)

No HuCard and no System Card is included. The whole manual is the
[README](https://github.com/piso77/PCE-MEGA65#readme) of the repository.
