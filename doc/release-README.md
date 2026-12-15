PC Engine for MEGA65 - Version 1.0
==================================

Play PC Engine, TurboGrafx-16 and SuperGrafx HuCard games on your MEGA65.
This core is a port of the TurboGrafx16 core of the MiSTer project
(TurboGrafx16_MiSTer by Sorgelig, srg320, GreyRogue, Kitrinx, David Shadoff
and contributors, a port of Gregory Estrade's FPGAPCE) on the MiSTer2MEGA65
framework, by Paolo Pisati. Version 1.0 is for HuCards only: the CD-ROM is
planned for V1.1.

The full manual: https://github.com/piso77/PCE-MEGA65

Boards
------

* `PCE-MEGA65-V1.0-R6.cor`: MEGA65 board revision R6. Tested on real
  hardware. HuCards up to 2.5 MB.
* `PCE-MEGA65-V1.0-R3.cor`: board revisions R3 and R3A. Built and checked for
  timing, but **not tested on real hardware**: if you own an R3 or R3A, please
  report how the core works. HuCards up to 512 KB (the R3 has no SDRAM).

There are no builds for R4 and R5. The `.bit` files start the core once
through JTAG, for developers.

Installation
------------

1. Install the `.cor` file of your board into a core slot using the MEGA65's
   core installer (hold <kbd>No Scroll</kbd> during boot to reach the core
   menu).
2. Create the folder `/pce` on your SD card and copy into it:
   * `pcemega65-V1.0.cfg` of this ZIP: the core saves your settings in it
     (without it the core does not save your settings);
   * `bram.sav` of this ZIP (2048 bytes): the backup RAM, formatted and empty
     (the saves of the games; without it they are lost at power off);
   * `mb128.sav` of this ZIP (131,072 bytes): the Memory Base 128, empty
     (menu line **MB128**);
   * your HuCards: `.pce` and `.bin` (PC Engine, TurboGrafx-16) and `.sgx`
     (SuperGrafx) files, also in sub-folders.
3. Start the core from the core menu. Press <kbd>Help</kbd> for the menu:
   **HuCard** and **SuperGrafx** load a game.

The core cannot create files on the SD card: keep your `bram.sav` and
`mb128.sav` (they hold your saves). The core writes a save 0.34 s after the
game's last write: the drive LED is yellow until the data is on the SD card,
**switch off only when the LED is off**.

Keys
----

| MEGA65 | PC Engine |
|--------|-----------|
| Cursor keys | D-pad |
| <kbd>X</kbd> / <kbd>Z</kbd> | Button I / Button II |
| <kbd>Space</kbd> / <kbd>Return</kbd> | Select / Run |
| <kbd>Help</kbd> | On-screen menu |

With the 6-button pad on (menu **Controls**, **Sticks**, **6-button pad**:
Auto switches it on for a 2.5 MB HuCard), <kbd>Z</kbd> <kbd>X</kbd>
<kbd>C</kbd> are III II I and <kbd>A</kbd> <kbd>S</kbd> <kbd>D</kbd> are IV
V VI. Hold Run and press Select to restart most games. The keys can be
changed in the menu (**Controls**, **Keys**). Joysticks work in both ports
(pad 2 through the **Turbo Tap**): 1-button sticks, and 2-, 3- and 5-button
sticks or adapters in the C64 or the Amiga convention: choose the type of
each port in **Controls**, **Sticks**, where **Test the sticks** shows what
the core sees.

See `VERSIONS.md` for the features and known limits of this version, and
`AUTHORS` for the credits and the licenses.

License
-------

GNU GPL v3; parts of the MiSTer core are GNU GPL v2 or later and GNU GPL v3
or later, and most files of the PC Engine machine carry no license statement
(see `AUTHORS`). This ZIP contains no copyrighted ROM and no game.
