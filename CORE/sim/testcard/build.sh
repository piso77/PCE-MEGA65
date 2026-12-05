#!/bin/bash
# Build the test HuCards of the xsim bench into CORE/sim/work/testcard (see make_card.py):
# testcard.s as the 512 KB card of P1 and, with BIGCARD, as the 2.5 MB SF2 card of P2.
# Needs cc65 (default: the build in ~/mega65_stuff/mega65-tools/cc65, override with CC65).
set -e
SRC=$(cd "$(dirname "$0")" && pwd)
CC65=${CC65:-$HOME/mega65_stuff/mega65-tools/cc65}
OUT=${OUT:-$SRC/../work/testcard}
mkdir -p "$OUT"; cd "$OUT"
python3 -I "$SRC/mkfont.py" font.inc
"$CC65/bin/ca65" --cpu huc6280 -I . -l testcard.lst -o testcard.o "$SRC/testcard.s"
"$CC65/bin/ld65" -C "$SRC/testcard.cfg" -m testcard.map -o testcard.bin testcard.o
"$CC65/bin/ca65" --cpu huc6280 -D BIGCARD=1 -I . -l sf2card.lst -o sf2card.o "$SRC/testcard.s"
"$CC65/bin/ld65" -C "$SRC/testcard.cfg" -m sf2card.map -o sf2card.bin sf2card.o
python3 -I "$SRC/make_card.py" testcard.bin sf2card.bin
# P3: an MB128 file that holds the record of the test card with the count 5 (unit 1023), for
# mutate_core.sh: the next start must find it and write the count 6
python3 -I -c 'import sys; b = bytearray(131072); b[130944:130954] = b"M65MB1" + bytes([5, 0, 5 ^ 0xA5, 0x5A]); open(sys.argv[1], "wb").write(b)' mb128_rec5.sav
ls -l testcard*.pce sf2card*.pce mb128_rec5.sav
