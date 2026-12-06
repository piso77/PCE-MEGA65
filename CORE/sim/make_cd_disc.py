#!/usr/bin/env python3
"""make_cd_disc.py: the synthetic disc of tb_cd_sys.sv (PC Engine CD1 S2).

  make_cd_disc.py <System Card> <out dir>

Track 1: AUDIO, 150 sectors of silence (t1.bin); track 2: MODE1/2352, 64 sectors (t2.bin), disc
LBA 150 on. Records of track 2 (2048 data bytes each, behind the 16-byte header):
  0       pattern
  1       the IPL record: IPLBLK 2, IPLBLN 16, IPLSTA = IPLJMP = $4000, MPR2-6 = banks 80h-84h, the
          signature of the System Card at 20h (copied from the System Card file: its check
          compares the two), the program name at 6Ah
  2-17    the program (cd_ipl.s, ca65) at the start of record 2, the pattern behind it
  18-63   pattern
pattern(record, k) = (record * 37 + k * 13 + (k >> 8) * 5 + 0x5A) & 0xFF.
Nothing of the System Card is written except the 74 bytes of the signature (the disc stays in
the work folder, never in git).

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CC65 = os.path.expanduser("~/mega65_stuff/mega65-tools/cc65/bin")
SIG_AT, SIG_LEN = 0x3FFB6, 74
N_DATA = 64


def pattern(r, k):
    return (r * 37 + k * 13 + (k >> 8) * 5 + 0x5A) & 0xFF


def record_data(r, prog=b"", sig=b""):
    d = bytearray(pattern(r, k) for k in range(2048))
    if r == 1:
        d = bytearray(2048)
        d[0:3] = (2).to_bytes(3, "big")         # IPLBLK
        d[3] = 16                               # IPLBLN
        d[4:6] = (0x4000).to_bytes(2, "little")  # IPLSTA
        d[6:8] = (0x4000).to_bytes(2, "little")  # IPLJMP
        d[8:13] = bytes([0, 1, 2, 3, 4])        # IPLMPR2-6: banks 80h-84h
        d[0x20:0x20 + len(sig)] = sig
        name = b"TB CD SYS TEST"
        d[0x6A:0x6A + len(name)] = name
    elif r == 2:
        d[0:len(prog)] = prog
    return bytes(d)


def main():
    bios, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    data = open(bios, "rb").read()
    if len(data) == 262656:
        data = data[512:]
    sig = data[SIG_AT:SIG_AT + SIG_LEN]
    if not sig.startswith(b"PC Engine CD-ROM SYSTEM\0"):
        raise SystemExit("no signature in %s" % bios)
    cfg = os.path.join(out, "ipl.cfg")
    open(cfg, "w").write("MEMORY { RAM: start = $4000, size = $100, file = %O; }\n"
                         "SEGMENTS { CODE: load = RAM, type = ro; }\n")
    obj = os.path.join(out, "ipl.o")
    binf = os.path.join(out, "ipl.bin")
    subprocess.run([os.path.join(CC65, "ca65"), "--cpu", "huc6280", "-o", obj, os.path.join(HERE, "cd_ipl.s")],
                   check=True)
    subprocess.run([os.path.join(CC65, "ld65"), "-C", cfg, "-o", binf, obj], check=True)
    prog = open(binf, "rb").read()
    with open(os.path.join(out, "t1.bin"), "wb") as f:
        f.write(bytes(150 * 2352))
    with open(os.path.join(out, "t2.bin"), "wb") as f:
        for r in range(N_DATA):
            lba = 150 + r
            m, s, fr = (lba + 150) // 4500, (lba + 150) // 75 % 60, (lba + 150) % 75
            hdr = bytes([0] + [0xFF] * 10 + [0]) + bytes([int("%d" % m, 16), int("%d" % s, 16),
                                                          int("%d" % fr, 16), 1])
            f.write(hdr + record_data(r, prog, sig) + bytes(288))
    open(os.path.join(out, "disc.cue"), "w").write(
        'FILE "t1.bin" BINARY\n  TRACK 01 AUDIO\n    INDEX 01 00:00:00\n'
        'FILE "t2.bin" BINARY\n  TRACK 02 MODE1/2352\n    INDEX 01 00:00:00\n')
    print("disc: %s/disc.cue, program %d bytes" % (out, len(prog)))


if __name__ == "__main__":
    main()
