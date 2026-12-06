#!/usr/bin/env python3
"""
pce_cd_replay.py: a system bench run (CORE/sim/tb_cd_sys.sv with cd_cosim.py) replayed through the
real CD drive of the Shell, CORE/m2m-rom/pce_cd.asm, in the QNICE emulator (PC Engine CD1 S3).

The system benches put the reference drive (pce_cd_ref.Drive, in cd_cosim.py) behind the HDL,
not pce_cd.asm. This script takes what the HDL did in such a run, from its cosim.log: the
commands of the CD unit with their milliseconds, the data-outs and the resets. It replays them
twice:

  1. through pce_cd_ref.Drive alone. The "can read next" events (CD_DATA_END) are not in the log:
     each one goes one millisecond before a sector that followed another sector of the same
     READ6 (the drive reads the next sector at the first tick after it, so any moment between
     the two sectors gives the same outputs). The outputs must be the ones of the log, at the
     same milliseconds: statuses, data requests, sectors with their first 16 bytes, and the
     sectors read from the files (track, LBA). Then the schedule is the one of the bench.
  2. through pce_cd.asm in the QNICE emulator (the testbed of pce_cd_test.py), one poll per
     millisecond as CD_SERVICE gets it, the disc on a FAT32 image: the .cue and the .bin files
     of the set, the data track with its real content, the audio tracks with their real sizes.
     Twice: the files contiguous in 32 KB clusters, and each file in 2 to 4 pieces in 4 KB
     clusters, the pieces of the files in turn (an image of 512-byte clusters with the files
     interleaved in small chunks needs more extents than the drive keeps: the mount says "too
     fragmented", by design of CD1 S1). The outputs must equal those of step 1 (pce_cd_test.compare_out: every status word, data
     request and sector with its time, sum, hash and first 18 bytes).

Usage: pce_cd_replay.py <cosim.log> <cue> <work dir> [audio sizes: name=bytes ...]
       The .bin files are taken from the folder of the .cue; a file that is not there needs its
       size on the command line (its content is then a pattern: only the data tracks are read).
       Ends with "RESULT: PASS".
       REPLAY_MUTANTS=1: then the controls: step 1 against a log with one sector byte changed,
       and step 2 (the layout in pieces) with drive mutants of pce_cd_test.py that touch what the
       log exercises (the ticks, READ6, the sector reads, the extents, the seek times, the
       buffer window); each must give errors. "CONTROLS: PASS" when all do.

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pce_cd_ref as ref        # noqa: E402
import pce_cd_test as cdt       # noqa: E402


def parse_log(path):
    """(events by ms, expected outputs, sectors read, the end: the ms of the last poll + 1 or
    None) of a cosim.log"""
    ev, outs, reads, end = {}, [], [], None
    last_read6 = None
    prev_sector = None
    for line in open(path, encoding="latin-1"):
        m = re.match(r"^\s*(\d+) (\S+)\s*(.*)$", line)
        if not m:
            continue
        t, tag, rest = int(m.group(1)), m.group(2), m.group(3)
        if tag == "C":
            b = [int(x, 16) for x in rest.split()[:10]]
            ev.setdefault(t, []).append(("cmd", bytes(cdt.cmd(*b))))
            if b[0] == 0x08:
                last_read6, prev_sector = t, None
        elif tag == "data-out":
            ev.setdefault(t, []).append("dout")
        elif tag == "reset":
            ev.setdefault(t, []).append("reset")
        elif tag == "S":
            outs.append(("S", t, int(rest.split()[0], 16)))
        elif tag == "Q":
            outs.append(("Q", t))
        elif tag == "D":
            n, data = int(rest.split()[0]), rest.split()[1]
            outs.append(("D", t, n, data))
            if n == 2048 and last_read6 is not None:
                if prev_sector is not None:
                    ev.setdefault(t - 1, []).append("crn")
                prev_sector = t
        elif tag == "R":
            w = rest.split()
            reads.append((t, int(w[1]), int(w[3])))
        elif tag == "polls":                    # the last line: the bench polled ms 0 .. t - 1
            end = t
    return ev, outs, reads, end


def replay_ref(ev, tracks, tend, read_sector, t_from, t_to):
    """the reference drive over the schedule, one poll per millisecond: (ops of the testbed,
    outputs, sectors read)"""
    reads = []

    def rs(i, lba):
        reads.append((d.now, i + 1, lba))
        return read_sector(i, lba)
    d = ref.Drive(rs)
    d.mount(tracks, tend)
    ops, run_from = [], None
    for t in range(t_from, t_to):
        es = ev.get(t, [])
        order = [e for e in es if isinstance(e, tuple)] + [e for e in es if e == "dout"] + \
                [e for e in es if e == "crn"] + [e for e in es if e == "reset"]
        d.poll(t & 0xFFFF, order)
        bits = (1 if any(isinstance(e, tuple) for e in es) else 0) | (2 if "dout" in es else 0) | \
               (4 if "crn" in es else 0) | (8 if "reset" in es else 0)
        if bits:
            if run_from is not None:
                ops.append(("run", run_from, (t - 1) & 0xFFFF))
                run_from = None
            comm = [e for e in es if isinstance(e, tuple)]
            ops.append(("poll", t & 0xFFFF, bits, list(comm[0][1]) if comm else None))
        elif run_from is None:
            run_from = t & 0xFFFF
    if run_from is not None:
        ops.append(("run", run_from, (t_to - 1) & 0xFFFF))
    return ops, d.out, reads


def check_ref(outs, got, reads, got_reads):
    """step 1: the outputs of the replay against the log"""
    errors = 0
    exp = []
    for o in outs:
        if o[0] == "S":
            exp.append("%d S %04x" % (o[1], o[2]))
        elif o[0] == "Q":
            exp.append("%d Q" % o[1])
        else:
            exp.append("%d D %d %s" % (o[1], o[2], o[3]))
    have = []
    for o in got:
        if o[0] == "S":
            have.append("%d S %04x" % (o[1], o[2]))
        elif o[0] == "Q":
            have.append("%d Q" % o[1])
        else:
            data = o[3]
            have.append("%d D %d %s" % (o[1], len(data), data[:16].hex() if len(data) == 2048 else data.hex()))
    for i, (a, b) in enumerate(zip(exp, have)):
        if a != b:
            print("  replay %d: log %s, reference %s" % (i, a[:70], b[:70]))
            errors += 1
            if errors > 5:
                break
    if len(exp) != len(have):
        print("  replay: %d outputs in the log, %d from the reference" % (len(exp), len(have)))
        errors += 1
    if list(reads) != list(got_reads):
        k = next((i for i, (a, b) in enumerate(zip(reads, got_reads)) if a != b), min(len(reads), len(got_reads)))
        print("  replay: the sectors read differ from %d on: log %s, reference %s"
              % (k, reads[k:k + 2], got_reads[k:k + 2]))
        errors += 1
    return errors, len(exp)


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    log, cue, work = sys.argv[1:4]
    extra = dict((a.split("=", 1)[0], int(a.split("=", 1)[1])) for a in sys.argv[4:])
    os.makedirs(work, exist_ok=True)
    folder = os.path.dirname(os.path.abspath(cue))
    text = open(cue, "rb").read().decode("latin-1")
    names = re.findall(r'^\s*FILE\s+"([^"]+)"', text, re.M)
    sizes = {}
    for n in names:
        p = os.path.join(folder, n)
        sizes[n] = os.path.getsize(p) if os.path.exists(p) else extra.get(n)
        if sizes[n] is None:
            sys.exit("%s: not in the folder of the .cue and no size given" % n)
    tracks, tend, flist = ref.parse_cue(text, sizes)
    handles = {}

    def read_sector(i, lba):
        t = tracks[i]
        n = flist[t["file"]]
        o = (lba - t["base"]) * t["ssize"] + (16 if t["ssize"] == 2352 else 0)
        p = os.path.join(folder, n)
        if not os.path.exists(p):
            return cdt.pat_bytes(names.index(n), o, 2048)
        if n not in handles:
            handles[n] = open(p, "rb")
        handles[n].seek(o)
        d = handles[n].read(2048)
        return d + bytes(2048 - len(d))

    ev, outs, reads, end = parse_log(log)
    if not outs:
        sys.exit("no outputs in %s" % log)
    t_from = min(ev) - 1
    t_to = end if end is not None else max(max(ev), max(o[1] for o in outs)) + 50
    ncmd = sum(1 for es in ev.values() for e in es if isinstance(e, tuple))
    ncrn = sum(1 for es in ev.values() for e in es if e == "crn")
    print("log: %d commands, %d outputs (%d sectors), %d can-read-next placed, ms %d .. %d"
          % (ncmd, len(outs), sum(1 for o in outs if o[0] == "D" and o[2] == 2048), ncrn, t_from, t_to))
    ops, out, got_reads = replay_ref(ev, tracks, tend, read_sector, t_from, t_to)
    errors, n = check_ref(outs, out, reads, got_reads)
    print("step 1, the reference drive against the log: %d outputs, %d sectors read, %d errors"
          % (n, len(got_reads), errors))

    files = []
    for k, n in enumerate(names):
        p = os.path.join(folder, n)
        f = {"name": n, "size": sizes[n]}
        if os.path.exists(p) and any(t["type"] and flist[t["file"]] == n for t in tracks):
            f["data"] = open(p, "rb").read()
        else:
            f["pat"] = k
        files.append(f)
    cue_name = os.path.basename(cue)
    files.append({"name": cue_name, "size": len(text.encode("latin-1")), "data": text.encode("latin-1")})
    dname = "DISC"
    def step2(label, spc, inter, src=None, quiet=False):
        vol = cdt.Vol(spc, interleave=inter, seed=11)
        vol.add(dname, [dict(f) for f in files])
        img = os.path.join(work, "replay_%d.img" % spc)
        vol.build(img)
        prog = cdt.Prog()
        prog.op(1, prog.s("/" + dname), prog.s(cue_name))
        prog.op(4)
        cdt.tb_ops(prog, ops)
        lines = cdt.run_tb(prog, img, timeout=3600, src=src)
        os.remove(img)
        if lines is None:
            quiet or print("step 2, %s: the testbed did not end" % label)
            return 1
        mounts = cdt.parse_dump(lines)
        if not mounts or mounts[0]["err"] not in ("0000", "0"):
            quiet or print("step 2, %s: the mount failed: %s (N %s)" % (
                label, mounts[0].get("err") if mounts else None, mounts[0].get("N") if mounts else None))
            return 1
        if quiet:
            with open(os.devnull, "w") as dn:
                old, sys.stdout = sys.stdout, dn
                try:
                    e, n2 = cdt.compare_out(lines, out, label)
                finally:
                    sys.stdout = old
            return e
        e, n2 = cdt.compare_out(lines, out, label)
        print("step 2, pce_cd.asm, %s: %d outputs (%d sectors), %d errors"
              % (label, n2, sum(1 for o in out if o[0] == "D" and len(o[3]) == 2048), e))
        return e

    for label, spc, inter in (("32 KB clusters, contiguous", 64, None),
                              ("4 KB clusters, 2 to 4 pieces per file", 8, "pieces")):
        errors += step2(label, spc, inter)
    print("RESULT: %s" % ("PASS" if not errors else "FAIL (%d)" % errors))
    if os.environ.get("REPLAY_MUTANTS") and not errors:
        missed = 0
        bad_outs = list(outs)
        k = next(i for i, o in enumerate(bad_outs) if o[0] == "D" and o[2] == 2048)
        o = bad_outs[k]
        bad_outs[k] = (o[0], o[1], o[2], "%02x" % (int(o[3][:2], 16) ^ 1) + o[3][2:])
        with open(os.devnull, "w") as dn:
            old, sys.stdout = sys.stdout, dn
            try:
                e1, _ = check_ref(bad_outs, out, reads, got_reads)
            finally:
                sys.stdout = old
        print("  control step 1, one sector byte changed in the log: %s" % ("caught" if e1 else "NOT CAUGHT"))
        missed += 0 if e1 else 1
        src = open(cdt.SRC).read()
        names = ("tick_16_always adj_no_14 no_plus16 crn_ignored status_before_latency read_no_index "
                 "same_lba_no_120 lookup_cache_wrong extent_end sdrd_always_cached seek_class5_bound "
                 "seek_group_spr win_readf_no_selbuf win_readf_no_back").split()
        for name, a, b in [m for m in cdt.MUTANTS if m[0] in names]:
            if src.count(a) != 1:
                print("  %s: pattern found %d times" % (name, src.count(a)))
                missed += 1
                continue
            msrc = os.path.join(work, "mut_" + name + ".asm")
            open(msrc, "w").write(src.replace(a, b))
            e = step2("mutant " + name, 8, "pieces", src=msrc, quiet=True)
            os.remove(msrc)
            print("  control step 2, %s: %s" % (name, "caught" if e else "not caught"))
            missed += 0 if e else 1
        print("CONTROLS: %s" % ("PASS" if not missed else "%d not caught" % missed))
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
