#!/usr/bin/env python3
"""cd_cosim.py: the Shell side of the CD-ROM drive for tb_cd_sys.sv (PC Engine CD1 S2).

The drive is the reference of CORE/m2m-rom/tests/pce_cd_ref.py (MiSTer's pcecdd / pcecd_poll),
the model that pce_cd_test.py checks pce_cd.asm against in the QNICE emulator (687 outputs
equal, statuses, data requests and sectors with their times). The bench plays the QNICE side of
cd_link (vhdl/pce_cd_link.vhd) register by register, as CD_SERVICE does.

  cd_cosim.py <cue> <to_py fifo> <from_py fifo> <work dir> [sizes.json key]

Lines of the bench: "P <ms> <events> <c0> .. <c13>" (hex; the 14 command bytes, valid with
event bit 0) for a poll, "X" at the end. Answer per poll: the outputs of the drive in order,
"S <status>", "Q", "D <lenword>" (the bytes in <work>/cosim_sec.bin), then "E".
The log (<work>/cosim.log): every command, every sector read (track, LBA) and every output,
with the millisecond counter of cd_link.

Sizes of the .bin files that are not on disk (the audio tracks of a BIN/CUE dump: only the data
track is extracted): ~/builds/pce/cd1-work/cues/members.json, key = the name of the set.

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "m2m-rom", "tests"))
import pce_cd_ref as ref    # noqa: E402

def file_sizes(text, folder, known):
    """the sizes of the FILE entries of a cue: on disk, else from members.json"""
    sizes = {}
    for m in re.finditer(r'^\s*FILE\s+"([^"]+)"', text, re.M):
        p = os.path.join(folder, m.group(1))
        s = os.path.getsize(p) if os.path.exists(p) else known.get(m.group(1))
        if s is not None:
            sizes[m.group(1)] = s
    return sizes


NAMES = {0x00: "TEST UNIT READY", 0x03: "REQUEST SENSE", 0x08: "READ6", 0x15: "MODESELECT6",
         0xD8: "SAPSP", 0xD9: "SAPEP", 0xDA: "PAUSE", 0xDD: "READSUBQ", 0xDE: "GETDIRINFO"}


def main():
    cue, to_py, from_py, work = sys.argv[1:5]
    key = sys.argv[5] if len(sys.argv) > 5 else None
    folder = os.path.dirname(os.path.abspath(cue))
    text = open(cue, "rb").read().decode("latin-1")
    known = {}
    if key:
        known = json.load(open(os.path.expanduser("~/builds/pce/cd1-work/cues/members.json")))[key]["members"]

    tracks, tend, files = ref.parse_cue(text, file_sizes(text, folder, known))
    log = open(os.path.join(work, "cosim.log"), "w")
    log.write("disc %s: %d tracks, end %d\n" % (os.path.basename(cue), len(tracks), tend))
    for i, t in enumerate(tracks):
        log.write("  track %d: %s start %d end %d base %d file %s\n" %
                  (i + 1, "data" if t["type"] else "audio", t["start"], t["end"], t["base"],
                   files[t["file"]] if t["file"] >= 0 else "-"))
    handles = {}
    now = [0]

    def read_sector(i, lba):
        t = tracks[i]
        name = files[t["file"]]
        o = (lba - t["base"]) * t["ssize"] + (16 if t["ssize"] == 2352 else 0)
        log.write("%5d R track %d lba %d\n" % (now[0], i + 1, lba))
        if name not in handles:
            p = os.path.join(folder, name)
            handles[name] = open(p, "rb") if os.path.exists(p) else None
        f = handles[name]
        if f is None:
            log.write("      ERROR: %s is not there\n" % name)
            return bytes(2048)
        f.seek(o)
        d = f.read(2048)
        return d + bytes(2048 - len(d))

    d = ref.Drive(read_sector)
    d.mount(tracks, tend)
    fin = open(to_py, "r")
    fout = open(from_py, "w")
    polls = 0
    while True:
        line = fin.readline()
        if not line:
            break
        w = line.split()
        if not w:
            continue
        if w[0] == "X":
            break
        if w[0] == "L":                       # a note of the bench
            log.write("%5d %s\n" % (now[0], line.strip()))
            log.flush()
            continue
        ms, ev = int(w[1], 16), int(w[2], 16)
        comm = [int(x, 16) for x in w[3:17]]
        now[0] = ms
        order = []
        if ev & 1:
            order.append(("cmd", bytes(comm)))
            n = NAMES.get(comm[0], "?")
            extra = ""
            if comm[0] == 0x08:
                extra = " lba %d count %d" % (((comm[1] & 0x1F) << 16) | (comm[2] << 8) | comm[3], comm[4] or 256)
            log.write("%5d C %s %s%s\n" % (ms, " ".join("%02x" % c for c in comm[:10]), n, extra))
        if ev & 2:
            order.append("dout")
            log.write("%5d data-out\n" % ms)
        if ev & 4:
            order.append("crn")
        if ev & 8:
            order.append("reset")
            log.write("%5d reset\n" % ms)
        n0 = len(d.out)
        d.poll(ms, order)
        polls += 1
        for o in d.out[n0:]:
            if o[0] == "S":
                fout.write("S %04x\n" % o[2])
                log.write("%5d S %04x\n" % (ms, o[2]))
            elif o[0] == "Q":
                fout.write("Q\n")
                log.write("%5d Q\n" % ms)
            else:
                with open(os.path.join(work, "cosim_sec.bin"), "wb") as f:
                    f.write(o[3] + bytes(2048 - len(o[3])))
                fout.write("D %04x\n" % o[2])
                fout.flush()
                if len(o[3]) == 2048:
                    log.write("%5d D 2048 %s\n" % (ms, o[3][:16].hex()))
                else:
                    log.write("%5d D %d %s\n" % (ms, len(o[3]), o[3].hex()))
                # the bench reads the file before it asks for more: wait for its "K"
                k = fin.readline()
                if not k.startswith("K"):
                    log.write("ERROR: the bench answered %r\n" % k)
        fout.write("E\n")
        fout.flush()
        log.flush()
    log.write("%d polls\n" % polls)
    log.close()


if __name__ == "__main__":
    main()
