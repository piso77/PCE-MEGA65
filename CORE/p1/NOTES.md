# PC Engine P1 (PC Engine / TurboGrafx-16 / SuperGrafx HuCards for MEGA65): notes

Plan: port-studies/pcengine/NOTES.md (P0 study, P1 row). Repo started 2026-12-03. R6 only in
P1. Nothing pushed anywhere.

## State

- Framework: M2M/ from MSX-MEGA65 7466f74 (QNICE submodule at 5ccb507).
- Core: CORE/TurboGrafx16_MiSTer = MiSTer-devel/TurboGrafx16_MiSTer 827d45f + branch `mega65`:
  - fde9a9d Vivado fixes of the P0 study and the generic CD_UNIT (0 = no CD unit)
  - 602a3f3 generic CHEATS (0 = no cheat engine, SuperGrafx kept), the CD unit as a component
    (a build without it needs none of the rtl/cd files)
- Work in progress (milestone 1): CORE/rtl/pce_core.sv (the core without the MiSTer framework,
  HuCard ROM in 512 KB of BRAM), CORE/vhdl/clk.vhd (42.954545 MHz), pce_load.vhd (two loader
  devices), globals.vhd; the other glue files are still the SMS-MEGA65 copies they start from.
- Note: 602a3f3 and the first globals.vhd edit came from a twin of this fork in a duplicate
  resumed session (2026-12-03 07:53-07:56); both are kept.
