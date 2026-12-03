#!/usr/bin/env python3
"""Builds the test HuCards of the xsim bench from bank 0 (8 KB each):

  make_card.py testcard.bin [sf2card.bin]

  testcard.pce        512 KB: bank 0 + banks 1-63
  testcard_hdr.pce    the same with a 512-byte copier header in front (524800 bytes)
  testcard_bad.pce    the same as testcard.pce with one byte changed (bank 37, offset 0800h):
                      the ROM row of the test must turn red (mutant)

Every bank n >= 1 is filled with a pattern; the test reads offset 0000h (n), 0001h (n xor FFh),
0800h (n xor 5Ah) and 1FFFh (n xor A5h).

P2, from sf2card.bin (testcard.s assembled with BIGCARD): the 2.5 MB HuCard of Street Fighter
II (the SF2 mapper of pce_top.vhd takes ROM_SZ = 280h), banks 1-319 with 7 signature bytes of
the bank number n (16 bit): 0000h n lo, 0001h n lo xor FFh, 0002h n hi, 0003h n hi xor C3h,
0800h n lo xor 5Ah, 1000h n lo xor n hi xor 3Ch, 1FFFh n lo xor A5h:

  sf2card.pce         2621440 bytes
  sf2card_hdr.pce     the same with a 512-byte header (2621952 bytes: the largest file the
                      Shell takes)
  sf2card_bad.pce     one byte changed in bank 291 (SF2 page 3), offset 1000h (mutant)
  sf2card_toobig.pce  sf2card_hdr.pce plus one byte (2621953 bytes): the Shell refuses it

PC Engine for MEGA65, done by Paolo Pisati in 2026, GPL v3."""
import sys

def filler(n):
    return bytearray(((n * 7 + o * 13 + (o >> 8)) & 0xFF) for o in range(0x2000))

bank0 = open(sys.argv[1], 'rb').read()
assert len(bank0) == 0x2000, len(bank0)
img = bytearray(bank0)
for n in range(1, 64):
    b = filler(n)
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

if len(sys.argv) > 2:
    bank0 = open(sys.argv[2], 'rb').read()
    assert len(bank0) == 0x2000, len(bank0)
    img = bytearray(bank0)
    for n in range(1, 320):
        lo, hi = n & 0xFF, n >> 8
        b = filler(n)
        b[0x0000] = lo
        b[0x0001] = lo ^ 0xFF
        b[0x0002] = hi
        b[0x0003] = hi ^ 0xC3
        b[0x0800] = lo ^ 0x5A
        b[0x1000] = lo ^ hi ^ 0x3C
        b[0x1FFF] = lo ^ 0xA5
        img += b
    assert len(img) == 0x280000
    open('sf2card.pce', 'wb').write(img)
    hdr = bytes(512) + img
    open('sf2card_hdr.pce', 'wb').write(hdr)
    open('sf2card_toobig.pce', 'wb').write(hdr + b'\xff')
    bad = bytearray(img)
    bad[291 * 0x2000 + 0x1000] ^= 0x01
    open('sf2card_bad.pce', 'wb').write(bad)
