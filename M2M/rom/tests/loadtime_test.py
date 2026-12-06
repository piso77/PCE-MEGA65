#!/usr/bin/env python3
"""
Headless test of the load timing (../loadtime.asm, only in builds with
LOAD_TIMING).

loadtime_test.asm runs the real routines in the QNICE emulator, whose cycle
counter counts instructions:
  * LT_MS2STR: ticks of 20 ns as "nnnnn.nn ms", for edge values
  * LT_NOW: read 0x40000 times in a row, over many wraps of the low word:
    never backwards (a torn read of the two words goes back by 65536)
  * LT_MARK, LT_SIZE: store what they should, keep the registers
  * LT_SHOW: without the window nothing; with it the result box, the device
    selection saved and restored, one wait for Return, registers kept
  * PC Engine: LT_WAIT (instead of HM_NET_WAIT of the C64 netshare branch):
    Return pressed and released (three calls of HANDLE_IO), HM_KEYREAD set,
    the window cleared afterwards

Run it from anywhere:   python3 loadtime_test.py [--mutants]

--mutants also runs copies of loadtime.asm with one deliberate bug each;
every one of them must make the test fail.
"""

import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
QNICE = os.path.join(REPO, "M2M", "QNICE")
ASM = os.path.join(QNICE, "assembler", "asm")
EMU = os.path.join(QNICE, "emulator", "qnice")
MONITOR = os.path.join(QNICE, "monitor", "monitor.out")
SOURCE = os.path.join(HERE, "..", "loadtime.asm")
TESTBED = "loadtime_test"

TICKS = [0, 499, 500, 50000, 131071, 15622500, 156223464, 4294967294]

# name, text in ../loadtime.asm, its replacement
MUTANTS = [
    ("torn_read", "                CMP     @R10, R9                ; still the same bits 31..16?\n"
                  "                RBRA    LT_NOW, !Z              ; no: read again\n", ""),
    ("divisor_50", "                MOVE    500, R10                ; 500 ticks: 10 microseconds\n",
                   "                MOVE    50, R10\n"),
    ("digits_swapped", "                ADD     '0', R8\n                MOVE    R8, @R7++\n"
                       "                ADD     '0', R10\n                MOVE    R10, @R7++\n",
                       "                ADD     '0', R10\n                MOVE    R10, @R7++\n"
                       "                ADD     '0', R8\n                MOVE    R8, @R7++\n"),
    ("no_window_check", "                AND     M2M$CSR_OSM, R8\n                RBRA    _LTS_RET, Z\n", ""),
    ("mark_loses_r9", "                MOVE    R0, R8\n                MOVE    R1, R9\n                MOVE    R2, R10\n"
                      "                DECRB\n                RET\n\n; ----------------------------------------------------------------------------\n"
                      "; LT_SIZE",
                      "                MOVE    R0, R8\n                MOVE    R2, R10\n"
                      "                DECRB\n                RET\n\n; ----------------------------------------------------------------------------\n"
                      "; LT_SIZE"),
    ("copy_minus_wrong", "                MOVE    LT_C0, R7\n                SUB     @R7++, R8\n                SUBC    @R7, R9\n",
                         "                MOVE    LT_C0, R7\n                SUB     @R7++, R8\n"),
    # PC Engine: LT_WAIT
    ("wait_no_release", "                RBRA    _LTW_REL, Z             ; and for its release\n", ""),
    ("wait_no_keyread", "                MOVE    1, @R0                  ; shell_vars.asm)\n", "                MOVE    0, @R0\n"),
    ("wait_no_clear", "                RBRA    _LTW_REL, Z             ; and for its release\n                RSUB    SCR$CLRINNER, 1\n",
     "                RBRA    _LTW_REL, Z             ; and for its release\n"),
    ("wait_r0_lost", "LT_WAIT         INCRB\n", "LT_WAIT         MOVE    R0, R0\n"),
    ("size_hi_lost", "                ADD     FAT32$FDH_SIZE_HI, R0\n                MOVE    @R0, @R1\n",
                     "                ADD     FAT32$FDH_SIZE_HI, R0\n"),
]


def ms_text(t):
    h = t // 500
    return f"{h // 100:5d}.{h % 100:02d} ms"


def run(mutant=None):
    """assemble and run the testbed with loadtime.asm (or a mutant); a list of errors"""
    src = open(SOURCE).read()
    if mutant:
        name, old, new = mutant
        if src.count(old) != 1:
            sys.exit(f"mutant {name}: text not found exactly once")
        src = src.replace(old, new)
    open(os.path.join(HERE, "loadtime_tb.asm"), "w").write(src)
    out = os.path.join(HERE, TESTBED + ".out")
    if os.path.exists(out):
        os.remove(out)
    r = subprocess.run([ASM, TESTBED + ".asm"], cwd=HERE, capture_output=True, text=True)
    if r.returncode or not os.path.exists(out):
        print(r.stdout[-2000:], r.stderr[-2000:])
        sys.exit("assembly failed")
    try:
        r = subprocess.run([EMU, "-b", "0x8000", MONITOR, out], capture_output=True, text=True,
                           timeout=300, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return ["emulator: timeout"]
    text = r.stdout.replace("\r", "")
    lines = text.splitlines()
    errors = []

    def check(ok, what):
        if not ok:
            errors.append(what)

    if "END" not in [l.strip() for l in lines]:
        return ["the testbed did not finish"] + lines[-10:]

    # LT_MS2STR
    ms = [l for l in lines if l.startswith("M ")]
    check(len(ms) == len(TICKS), f"LT_MS2STR: {len(ms)} results, {len(TICKS)} expected")
    for t, l in zip(TICKS, ms):
        want = f"M {t >> 16:04X} {t & 0xFFFF:04X} {ms_text(t)} | 0001"
        check(l == want, f"LT_MS2STR {t}: {l!r}, expected {want!r}")

    # LT_NOW
    n = next((l for l in lines if l.startswith("N ")), "")
    check(n == "N 0004 0000 0001", f"LT_NOW: {n!r} (reads, backward steps, registers kept)")

    # LT_MARK, LT_SIZE
    k = next((l for l in lines if l.startswith("K ")), "")
    check(k == "K 0001 0001", f"LT_MARK: {k!r} (registers kept, counter stored)")
    s = next((l for l in lines if l.startswith("S ")), "")
    check(s == "S 0002 AB00 0001", f"LT_SIZE: {s!r}")

    # LT_SHOW without the window: nothing between "X 0000" and "X end"
    i0 = text.find("X 0000\n")
    i1 = text.find("X end ", i0)
    check(i0 >= 0 and i1 > i0, "LT_SHOW without the window: markers missing")
    if i0 >= 0 and i1 > i0:
        between = text[i0 + len("X 0000\n"):i1].lstrip("\n")
        check(between == "", f"LT_SHOW without the window printed {between!r}")
        check(text[i1:].startswith("X end 0001"), "LT_SHOW without the window: registers not kept")

    # LT_SHOW with the window
    i2 = text.find("X 0104\n")
    i3 = text.find("X end ", i2)
    check(i2 >= 0 and i3 > i2, "LT_SHOW with the window: markers missing")
    if i2 >= 0 and i3 > i2:
        box = text[i2 + len("X 0104\n"):i3].lstrip("\n")
        pat = (r"<SAVE><CLR>Load time\n\n"
               r"  total  (?P<total> {0,4}\d+\.\d\d ms)\n"
               r"  copy   (?P<copy>.*)\n"
               r"  bytes  (?P<bytes>.*)\n\n"
               r"Return: continue<WAIT>\n<CLR><RESTORE>")
        m = re.fullmatch(pat, box)
        check(m is not None, f"LT_SHOW box: {box!r}")
        if m:
            check(m["copy"] == ms_text(15622500), f"LT_SHOW copy: {m['copy']!r}")
            check(m["bytes"] == "174848", f"LT_SHOW bytes: {m['bytes']!r}")
            total = float(m["total"].split()[0])
            check(total < 1, f"LT_SHOW total: {m['total']!r} (a few hundred instructions)")
        check(text[i3:].startswith("X end 0001 0001 0003"),
              "LT_SHOW with the window: registers not kept, HM_KEYREAD not set or not three HANDLE_IO: %r"
              % text[i3:i3 + 24])
    check("<BADSEL>" not in text, "LT_SHOW: device selection saved to the wrong place")
    return errors


def main():
    try:
        return tests()
    finally:                                    # remove what the run generated
        for f in ("loadtime_tb.asm", TESTBED + ".out", TESTBED + ".lis", TESTBED + ".def"):
            if os.path.exists(os.path.join(HERE, f)):
                os.remove(os.path.join(HERE, f))


def tests():
    errors = run()
    if errors:
        print("\n".join(errors))
        print("LOADTIME TEST FAILED")
        return 1
    print("loadtime: all checks passed")
    rc = 0
    if "--mutants" in sys.argv:
        for m in MUTANTS:
            e = run(m)
            print(f"  mutant {m[0]:18s} {'caught' if e else 'NOT CAUGHT'}" + (f": {e[0]}" if e else ""))
            if not e:
                rc = 1
    print("LOADTIME TEST OK" if rc == 0 else "LOADTIME TEST FAILED: a mutant was not caught")
    return rc


if __name__ == "__main__":
    sys.exit(main())
