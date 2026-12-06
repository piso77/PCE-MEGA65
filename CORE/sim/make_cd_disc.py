#!/usr/bin/env python3
"""make_cd_disc.py: the synthetic disc of tb_cd_sys.sv (PC Engine CD1 S2, S3).

  make_cd_disc.py <System Card> <out dir> [adpcm]

Track 1: AUDIO, 150 sectors of silence (t1.bin); track 2: MODE1/2352, 64 sectors (t2.bin), disc
LBA 150 on. Records of track 2 (2048 data bytes each, behind the 16-byte header):
  0       the boot record: the bytes that the System Card compares (see below), then zeros
  1       the IPL record: IPLBLK 2, IPLBLN 16, IPLSTA = IPLJMP = $4000, MPR2-6 = banks 80h-84h, the
          signature of the System Card at 20h (copied from the System Card file: its check
          compares the two), the program name at 6Ah
  2-17    the program (cd_ipl.s, ca65) at the start of record 2, its settings at 100h ($4100:
          mode, the first ADPCM record (3 bytes, big endian), the ADPCM records, the ADPCM rate),
          the pattern behind it
  18-63   pattern; with "adpcm", records 48-49 hold the ADPCM test sound (adpcm_data below)
pattern(record, k) = (record * 37 + k * 13 + (k >> 8) * 5 + 0x5A) & 0xFF.

The boot check of the System Card (Super CD-ROM System 3.0, bank 0 at E17Ch-E20Ah): it reads
records 0 and 1 to 2800h, compares record 0 with 1237 bytes of its own bank 1Fh (DAE1h with
MPR6 = 1Fh, file offset 3FAE1h: a Japanese copyright text, the credits and code) and wants the
next 74 bytes zero, then calls into record 0 (2B26h, that code), which compares the IPL record
at 3020h with the signature (DFB6h) and loads the program. The address and the length are read
from that code of the System Card file, so nothing of it is in this script; the disc stays in
the work folder, never in git.

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import math
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CC65 = os.path.expanduser("~/mega65_stuff/mega65-tools/cc65/bin")
SIG_AT, SIG_LEN = 0x3FFB6, 74
N_DATA = 64
AD_REC, AD_NREC, AD_RATE = 48, 2, 14          # ADPCM: 2 records (8192 nibbles), 32087.5 / 2 Hz


def pattern(r, k):
    return (r * 37 + k * 13 + (k >> 8) * 5 + 0x5A) & 0xFF


def boot_check(bios):
    """The record 0 that the System Card wants: (bytes, its offset in the file), from the code of
    its boot check: LDA #$1F TAM #$40 ... LDA #lo STA $EE LDA #hi STA $EF LDA #nlo STA $FC
    LDA #nhi STA $FD LDA ($EC) CMP ($EE)"""
    pat = bytes.fromhex("a9 1f 53 40 a9 00 85 ec a9 28 85 ed".replace(" ", ""))
    i = bios.find(pat)
    if i < 0 or i >= 0x2000:
        raise SystemExit("make_cd_disc.py: no boot check of a known System Card in bank 0")
    c = bios[i + len(pat):i + len(pat) + 20]
    shape = bytes([0xA9, 0, 0x85, 0xEE, 0xA9, 0, 0x85, 0xEF, 0xA9, 0, 0x85, 0xFC, 0xA9, 0, 0x85, 0xFD,
                   0xB2, 0xEC, 0xD2, 0xEE])
    if any(s and s != b for s, b in zip(shape, c)):
        raise SystemExit("make_cd_disc.py: the boot check has another shape")
    addr, n = c[1] | c[5] << 8, c[9] | c[13] << 8
    if not 0xC000 <= addr < 0xE000:
        raise SystemExit("make_cd_disc.py: the boot text is not in MPR6 (%04X)" % addr)
    off = 0x1F * 0x2000 + addr - 0xC000
    return bios[off:off + n], off


def adpcm_nibbles():
    """The ADPCM test sound, AD_NREC x 4096 nibbles: a sine sweep from 300 Hz to 3 kHz (at the
    programmed rate) encoded with the OKI algorithm, then pseudo-random nibbles (all 16 codes,
    the clamps of the sample and of the step index)."""
    rate = 1540200 / 48 / (16 - AD_RATE)
    n = AD_NREC * 4096
    steps = [16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107,
             118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544,
             598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552]
    adj = [-1, -1, -1, -1, 2, 4, 6, 8]
    out, x, idx, ph = [], 0, 0, 0.0
    for k in range(n):
        if k < n * 3 // 4:
            f = 300 + 2700 * k / (n * 3 // 4)
            ph += 2 * math.pi * f / rate
            want = int(1500 * math.sin(ph))
            st = steps[idx]
            d, nib = want - x, 0
            if d < 0:
                nib, d = 8, -d
            for bit, part in ((4, st), (2, st >> 1), (1, st >> 2)):
                if d >= part:
                    nib |= bit
                    d -= part
        else:
            nib = (k * 7 + (k >> 3) * 5 + (k >> 6)) & 0xF
        st = steps[idx]
        diff = st >> 3
        if nib & 4:
            diff += st
        if nib & 2:
            diff += st >> 1
        if nib & 1:
            diff += st >> 2
        x = max(-2048, min(2047, x - diff if nib & 8 else x + diff))
        idx = max(0, min(48, idx + adj[nib & 7]))
        out.append(nib)
    return out


def adpcm_bytes():
    """The nibbles as bytes: the high nibble first (the CD unit plays them in that order)"""
    nb = adpcm_nibbles()
    return bytes((nb[2 * i] << 4) | nb[2 * i + 1] for i in range(len(nb) // 2))


def record_data(r, prog=b"", sig=b"", boot=b"", adpcm=None):
    d = bytearray(pattern(r, k) for k in range(2048))
    if r == 0:
        d = bytearray(2048)
        d[0:len(boot)] = boot
    elif r == 1:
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
        d[0x100:0x106] = bytes([1 if adpcm else 0]) + AD_REC.to_bytes(3, "big") + bytes([AD_NREC, AD_RATE])
    elif adpcm and AD_REC <= r < AD_REC + AD_NREC:
        d = bytearray(adpcm[(r - AD_REC) * 2048:(r - AD_REC + 1) * 2048])
    return bytes(d)


def main():
    bios, out = sys.argv[1], sys.argv[2]
    mode = sys.argv[3] if len(sys.argv) > 3 else ""
    if mode not in ("", "adpcm"):
        raise SystemExit("usage: make_cd_disc.py <System Card> <out dir> [adpcm]")
    os.makedirs(out, exist_ok=True)
    data = open(bios, "rb").read()
    if len(data) == 262656:
        data = data[512:]
    sig = data[SIG_AT:SIG_AT + SIG_LEN]
    if not sig.startswith(b"PC Engine CD-ROM SYSTEM\0"):
        raise SystemExit("no signature in %s" % bios)
    boot, boot_off = boot_check(data)
    adpcm = adpcm_bytes() if mode else None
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
            f.write(hdr + record_data(r, prog, sig, boot, adpcm) + bytes(288))
    open(os.path.join(out, "disc.cue"), "w").write(
        'FILE "t1.bin" BINARY\n  TRACK 01 AUDIO\n    INDEX 01 00:00:00\n'
        'FILE "t2.bin" BINARY\n  TRACK 02 MODE1/2352\n    INDEX 01 00:00:00\n')
    print("disc: %s/disc.cue, program %d bytes, boot record %d bytes (System Card %05Xh)%s" %
          (out, len(prog), len(boot), boot_off,
           ", ADPCM records %d-%d, rate %d" % (AD_REC, AD_REC + AD_NREC - 1, AD_RATE) if adpcm else ""))


if __name__ == "__main__":
    main()
