#!/bin/bash
# Build the test HuCards of the xsim bench into CORE/sim/work/testcard (see make_card.py).
# Needs cc65 (default: the build in ~/mega65_stuff/mega65-tools/cc65, override with CC65).
set -e
SRC=$(cd "$(dirname "$0")" && pwd)
CC65=${CC65:-$HOME/mega65_stuff/mega65-tools/cc65}
OUT=${OUT:-$SRC/../work/testcard}
mkdir -p "$OUT"; cd "$OUT"
python3 -I "$SRC/mkfont.py" font.inc
"$CC65/bin/ca65" --cpu huc6280 -I . -l testcard.lst -o testcard.o "$SRC/testcard.s"
"$CC65/bin/ld65" -C "$SRC/testcard.cfg" -m testcard.map -o testcard.bin testcard.o
python3 -I "$SRC/make_card.py" testcard.bin
ls -l testcard*.pce
