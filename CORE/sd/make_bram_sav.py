#!/usr/bin/env python3
"""
make_bram_sav.py <file>...: write an empty, formatted backup RAM file of the PC Engine core
(P2B): 2048 bytes, the header "HUBM", the end of the backup RAM (8800h) and the next free byte
(8010h), then zeros. That is what the core has without a file (init_ram in
../vhdl/pce_bram_sd.vhd) and what "Format Backup RAM" of the MiSTer core writes.

The Shell cannot create files on the SD card, so /pce/bram.sav has to exist for the backup RAM
to be saved (PCE_BRAM_AUTO in ../m2m-rom/m2m-rom.asm mounts it at the start). The file must have
exactly 2048 bytes; any other size is refused.

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import sys

IMAGE = b"HUBM" + bytes([0x00, 0x88, 0x10, 0x80]) + bytes(2048 - 8)
assert len(IMAGE) == 2048

if len(sys.argv) < 2:
    sys.exit(__doc__)
for name in sys.argv[1:]:
    with open(name, "wb") as f:
        f.write(IMAGE)
