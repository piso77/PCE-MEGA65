#!/usr/bin/env python3
"""Builds the test HuCards of the xsim bench from bank 0 (testcard.bin, 8 KB):

  testcard.pce      512 KB: bank 0 + banks 1-63
  testcard_hdr.pce  the same with a 512-byte copier header in front (524800 bytes)
  testcard_bad.pce  the same as testcard.pce with one byte changed (bank 37, offset 0800h):
                    the ROM row of the test must turn red (mutant)

Every bank n >= 1 is filled with a pattern; the test reads offset 0000h (n), 0001h (n xor FFh),
0800h (n xor 5Ah) and 1FFFh (n xor A5h).

PC Engine for MEGA65, done by Paolo Pisati in 2026, GPL v3."""
import sys

bank0 = open(sys.argv[1], 'rb').read()
assert len(bank0) == 0x2000, len(bank0)
img = bytearray(bank0)
for n in range(1, 64):
    b = bytearray(((n * 7 + o * 13 + (o >> 8)) & 0xFF) for o in range(0x2000))
    b[0x0000] = n
    b[0x0001] = n ^ 0xFF
    b[0x0800] = n ^ 0x5A
    b[0x1FFF] = n ^ 0xA5
    img += b
assert len(img) == 512 * 1024
open('testcard.pce', 'wb').write(img)
open('testcard_hdr.pce', 'wb').write(bytes(512) + img)
bad = bytearray(img)
bad[37 * 0x2000 + 0x0800] ^= 0x01
open('testcard_bad.pce', 'wb').write(bad)
