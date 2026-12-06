#!/usr/bin/env python3
"""cd_sys_check.py: the verdict of a tb_cd_sys.sv run (PC Engine CD1 S2).

  cd_sys_check.py <cue> <out dir> [members key]

From cosim.log (the commands of the CD unit and the sectors the drive served) and cdram.hex (the
CD RAM at the end, 256 KB): the System Card read the IPL record (data track, record 1), accepted
it (it read IPLBLN records from IPLBLK, the program), and the program is in the CD RAM where the
IPL record says (IPLSTA, IPLMPR); on the synthetic disc (make_cd_disc.py) also the 4 records of
the cd_read of the test program (record 40 to bank 86h) and its markers; with its ADPCM test
(make_cd_disc.py ... adpcm) also the marker of its end (the samples: adpcm_check.py).

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "m2m-rom", "tests"))
import pce_cd_ref as ref  # noqa: E402
sys.path.insert(0, HERE)
from cd_cosim import file_sizes  # noqa: E402


def main():
    cue, out = sys.argv[1], sys.argv[2]
    key = sys.argv[3] if len(sys.argv) > 3 else None
    folder = os.path.dirname(os.path.abspath(cue))
    known = {}
    if key:
        import json
        known = json.load(open(os.path.expanduser("~/builds/pce/cd1-work/cues/members.json")))[key]["members"]
    text = open(cue, "rb").read().decode("latin-1")
    tracks, tend, files = ref.parse_cue(text, file_sizes(text, folder, known))
    data = [i for i, t in enumerate(tracks) if t["type"]]
    errors = 0

    def sector(lba):
        i = next(i for i, t in enumerate(tracks) if t["start"] <= lba < t["end"])
        t = tracks[i]
        with open(os.path.join(folder, files[t["file"]]), "rb") as f:
            f.seek((lba - t["base"]) * t["ssize"] + (16 if t["ssize"] == 2352 else 0))
            return f.read(2048)

    log = open(os.path.join(out, "cosim.log")).read().splitlines()
    cmds = [l for l in log if re.match(r"\s*\d+ C ", l)]
    reads = [(int(m.group(1)), int(m.group(2))) for m in
             (re.search(r"READ6 lba (\d+) count (\d+)", l) for l in cmds) if m]
    served = [int(m.group(1)) for m in (re.search(r" R track \d+ lba (\d+)", l) for l in log) if m]
    names = {}
    for l in cmds:
        n = l.split(" C ")[1][30:].split(" lba")[0].strip()
        names[n] = names.get(n, 0) + 1
    print("commands: %s" % ", ".join("%s %d" % kv for kv in sorted(names.items())))
    print("READ6: %s" % ", ".join("%d x%d" % r for r in reads[:24]) + (" ..." if len(reads) > 24 else ""))
    print("sectors served: %d" % len(served))
    if not data:
        print("ERROR: no data track")
        return 1
    s = tracks[data[0]]["start"]
    ipl = sector(s + 1)
    blk = int.from_bytes(ipl[0:3], "big")
    bln = ipl[3]
    sta = int.from_bytes(ipl[4:6], "little")
    mpr = list(ipl[8:13])
    print("IPL record (lba %d): IPLBLK %d, IPLBLN %d, IPLSTA %04X, IPLJMP %04X, MPR2-6 %s, %r" %
          (s + 1, blk, bln, sta, int.from_bytes(ipl[6:8], "little"), " ".join("%02X" % m for m in mpr),
           ipl[0x20:0x37]))
    if not any(lba <= s + 1 < lba + n for lba, n in reads):      # (one READ6 reads records 0 and 1)
        print("ERROR: the System Card never read the IPL record")
        errors += 1
    prog = [r for r in reads if r[0] == s + blk]
    if not prog:
        print("ERROR: the System Card did not load the program (READ6 of lba %d): not accepted" % (s + blk))
        errors += 1
    else:
        print("ok: the System Card accepted the disc: READ6 lba %d count %d (the program)" % prog[0])
    hexs = open(os.path.join(out, "cdram.hex")).read().split()
    cdram = bytes.fromhex("".join(hexs))
    # the program in the CD RAM: IPLSTA in the bank of its MPR
    page = sta >> 13
    base = mpr[page - 2] * 8192 + (sta & 0x1FFF)
    exp = b"".join(sector(s + blk + k) for k in range(bln))
    synthetic = os.path.basename(cue) == "disc.cue" and os.path.exists(os.path.join(folder, "ipl.bin"))
    got = bytearray(cdram[base:base + len(exp)])
    if synthetic:                                   # the markers of the test program
        for a in range(0x7FF0, 0x7FF6):
            if base <= a < base + len(exp):
                got[a - base] = exp[a - base]
    bad = [k for k in range(len(exp)) if got[k] != exp[k]]
    if prog and bad:
        print("ERROR: the program in the CD RAM: %d of %d bytes differ, the first at CD RAM %05X" %
              (len(bad), len(exp), base + bad[0]))
        errors += 1
    elif prog:
        print("ok: the program in the CD RAM: %d bytes at %05X equal to records %d-%d" %
              (len(exp), base, blk, blk + bln - 1))
    if synthetic:
        m1 = cdram[0x7FF0:0x7FF2] == b"\xA5\x5A"
        m2 = cdram[0x7FF2]
        print("%s: the test program ran (marker A5 5A)" % ("ok" if m1 else "ERROR"))
        errors += 0 if m1 else 1
        if m2 == 0xC3:
            exp2 = b"".join(sector(s + 40 + k) for k in range(4))
            got2 = cdram[0xC000:0xC000 + len(exp2)]
            nb = sum(1 for a, b in zip(got2, exp2) if a != b)
            print("%s: cd_read of records 40-43 into bank 86h: %d bytes differ" % ("ok" if nb == 0 else "ERROR", nb))
            errors += 1 if nb else 0
        else:
            print("ERROR: cd_read of the test program: marker %02X, code %02X" % (m2, cdram[0x7FF3]))
            errors += 1
        if sector(s + 2)[0x100] == 1:               # the ADPCM test of the program (S3)
            m3 = cdram[0x7FF4]
            print("%s: the ADPCM test of the program: marker %02X (AD: ad_trans, ad_play, the end)%s" %
                  ("ok" if m3 == 0xAD else "ERROR", m3, "" if m3 == 0xAD else ", code %02X" % cdram[0x7FF5]))
            errors += 0 if m3 == 0xAD else 1
    print("cd_sys_check: %d errors: %s" % (errors, "PASS" if not errors else "FAIL"))
    return errors


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
