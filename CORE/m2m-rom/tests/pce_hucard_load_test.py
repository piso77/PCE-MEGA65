#!/usr/bin/env python3
"""
P3: the HuCard load of the Shell, sector by sector against byte by byte (QNICE emulator).

LOAD_IMAGE (M2M/rom/shell.asm) copies a HuCard with LI_COPY (M2M/rom/loadcopy.asm) since the
P1 import of the framework: one byte per sector with f32_fread, the rest of the sector straight
from the data register of the SD controller (the sector path). Any other device takes the byte
path: f32_fread for every byte, which is the copy loop of the stock M2M Shell. This test copies
HuCard files of every size the core maps (128 / 256 / 384 / 512 / 768 KB, 1 MB, 2.5 MB; 384 KB,
1 MB and 2.5 MB also with the 512-byte header of a copier; small and odd sizes) through both
paths with the real LI_COPY into a model of the 4K windows of the HuCard device (pce_load.vhd:
window w, offset o = byte w * 4096 + o of the file, from window 0 as CRTROM_MAN_4KS of
globals.vhd says) and checks that both give the bytes of the file, window by window (sum and
XOR of every 4K window). It also counts the instructions of LI_COPY per byte (a second run of
the sector path without the window check, so that only LI_COPY is counted).

The testbed is M2M/rom/tests/loadcopy_test.asm (the testbed of loadcopy_test.py) with its own
file list; it is assembled in a work folder, so this test does not disturb loadcopy_test.py.

    python3 pce_hucard_load_test.py [--keep]
"""

import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
QNICE = os.path.join(REPO, "M2M", "QNICE")
ASM = os.path.join(QNICE, "assembler", "asm")
EMU = os.path.join(QNICE, "emulator", "qnice")
MONITOR = os.path.join(QNICE, "monitor", "monitor.out")
TESTS = os.path.join(REPO, "M2M", "rom", "tests")
sys.path.insert(0, os.path.join(QNICE, "test_programs"))
import fat32_chain as f32                                    # noqa: E402

KB = 1024
# (name, size): the sizes of the HuCard maps of pce_top.vhd, with and without the copier header
FILES = [("/PCE/C128K.PCE", 128 * KB), ("/PCE/C256K.PCE", 256 * KB), ("/PCE/C384K.PCE", 384 * KB),
         ("/PCE/C384KH.PCE", 384 * KB + 512), ("/PCE/C512K.PCE", 512 * KB), ("/PCE/C768K.PCE", 768 * KB),
         ("/PCE/C1M.PCE", 1024 * KB), ("/PCE/C1MH.PCE", 1024 * KB + 512),
         ("/PCE/SF2.PCE", 2560 * KB), ("/PCE/SF2H.PCE", 2560 * KB + 512),
         ("/PCE/ONE.PCE", 1), ("/PCE/S513.PCE", 513), ("/PCE/W8191.PCE", 8191)]
ERRORS = []


def check(ok, what):
    print(("  ok    " if ok else "  FAIL  ") + what)
    if not ok:
        ERRORS.append(what)


def windows(data):
    """the W lines of loadcopy_test.asm: one per full 4K window, then the (maybe empty) last one"""
    out = []
    for k in range(0, len(data) // 4096 * 4096 + 1, 4096):
        chunk = data[k:k + 4096]
        if len(chunk) == 4096 and k + 4096 == len(data):
            out.append(chunk)
            out.append(b"")
            break
        out.append(chunk)
    res = []
    for c in out:
        x = 0
        for b in c:
            x ^= b
        res.append(f"W {sum(c) & 0xFFFF:04X} {x:04X}")
    return res


def build_image(work):
    img = f32.Image(64)                                      # 32 KB clusters, as SD cards have
    sub = img.add_dir(img.root, "PCE", "PCE", 1)
    files = []
    for i, (path, size) in enumerate(FILES):
        data = bytes(((x * 1103515245 + 12345 + i * 7919) >> 16) & 0xFF for x in range(size))
        name = path.rsplit("/", 1)[1]
        sname, sext = name.split(".")
        img.add_file(path, sub, name, sname, sext, data)
        local = os.path.join(work, "f%02d.bin" % i)
        open(local, "wb").write(data)
        files.append((path, local))
    path = os.path.join(work, "sd.img")
    img.write(path)
    return files, path


def testbed(work, files, count_only):
    """loadcopy_test.asm with this file list in the work folder; count_only: no window check"""
    src = open(os.path.join(TESTS, "loadcopy_test.asm")).read()
    src = src.replace('#include "../../QNICE/dist_kit/', '#include "' + os.path.join(QNICE, "dist_kit") + '/')
    if count_only:
        # LI_NEXTWIN of LI_COPY goes straight to the real one (no print, no clear) and only
        # the sector path runs: the instruction count is that of LI_COPY alone
        old = "LI_NEXTWIN      MOVE    R8, @--SP\n"
        assert src.count(old) == 1
        src = src.replace(old, "LI_NEXTWIN      RBRA    LI_NEXTWIN_HW, 1\n                MOVE    R8, @--SP\n")
        old = "                MOVE    HANDLE_GEN, R8\n                MOVE    0x0047, R9              ; \"G\"\n                RSUB    ALL_FILES, 1\n"
        assert src.count(old) == 1
        src = src.replace(old, "")
    open(os.path.join(work, "tb.asm"), "w").write(src)
    gen = ["TB_LAST_LO      .EQU    0x0000", "TB_LAST_HI      .EQU    0x0000"]
    refs = [f"TBF{i}" for i in range(len(files))] + ["0"]
    for k in range(0, len(refs), 8):
        gen.append(("TB_FILES" if k == 0 else "").ljust(16) + ".DW     " + ", ".join(refs[k:k + 8]))
    for i, (fat, _) in enumerate(files):
        words = [f"0x{ord(c):04X}" for c in fat] + ["0x0000"]
        for k in range(0, len(words), 8):
            gen.append((f"TBF{i}" if k == 0 else "").ljust(16) + ".DW     " + ", ".join(words[k:k + 8]))
    open(os.path.join(work, "loadcopy_test_gen.asm"), "w").write("\n".join(gen) + "\n")
    lc = open(os.path.join(REPO, "M2M", "rom", "loadcopy.asm")).read()
    for old, new in [("M2M$RAMROM_DEV", "TB_RAMROM_DEV"), ("M2M$RAMROM_4KWIN", "TB_4KWIN"),
                     ("M2M$RAMROM_DATA", "TB_MB"), ("LI_NEXTWIN      ADD", "LI_NEXTWIN_HW   ADD")]:
        assert old in lc
        lc = lc.replace(old, new)
    open(os.path.join(work, "loadcopy_tb.asm"), "w").write(lc)
    r = subprocess.run([ASM, "tb.asm"], cwd=work, capture_output=True, text=True)
    if r.returncode or not os.path.exists(os.path.join(work, "tb.out")):
        print(r.stdout[-2000:], r.stderr[-2000:])
        sys.exit("assembly failed")
    t0 = time.time()
    r = subprocess.run([EMU, "-a", os.path.join(work, "sd.img"), "-b", "0x8000", MONITOR,
                        os.path.join(work, "tb.out")], capture_output=True, text=True, timeout=7200,
                       stdin=subprocess.DEVNULL)
    lines = [l.strip().upper() for l in r.stdout.replace("\r", "").splitlines() if l.strip()]
    if "END" not in lines:
        print("\n".join(lines[-15:]))
        sys.exit("the testbed did not finish")
    runs, cur = [], None
    for l in lines:
        if l.startswith("F "):
            cur = {"dev": l.split()[1], "idx": int(l.split()[2], 16), "w": [], "d": None}
            runs.append(cur)
        elif l.startswith("W ") and cur:
            cur["w"].append(l)
        elif l.startswith("D ") and cur:
            cur["d"] = [int(x, 16) for x in l.split()[1:]]
    return runs, time.time() - t0


def main():
    keep = "--keep" in sys.argv
    work = tempfile.mkdtemp(prefix="pce_hucard_load_test.")
    try:
        files, img = build_image(work)
        total = sum(os.path.getsize(f) for _, f in files)
        print(f"FAT32 image: {len(files)} HuCard files, {total:,} bytes, 32 KB clusters")
        runs, secs = testbed(work, files, False)
        print(f"copies with the window check: {len(runs)} ({secs:.0f} s in the emulator)")
        res = {}
        for dev, name in (("S", "sector path (SD card, LI_COPY)"), ("G", "byte path (f32_fread per byte, the stock loop)")):
            rs = [x for x in runs if x["dev"] == dev]
            bad_w = bad_d = 0
            for x in rs:
                data = open(files[x["idx"]][1], "rb").read()
                res[(dev, x["idx"])] = x["w"]
                if x["w"] != windows(data):
                    bad_w += 1
                    print(f"        {files[x['idx']][0]}: windows differ")
                d = x["d"]
                if not d or d[0] != 0 or d[1] != 1 or (d[2] << 16 | d[3]) != len(data):
                    bad_d += 1
            check(len(rs) == len(files), f"{name}: all {len(files)} files copied")
            check(bad_w == 0, f"{name}: every 4K window holds the bytes of the file ({bad_w} files differ)")
            check(bad_d == 0, f"{name}: no error, the device selected at the end, progress = file size ({bad_d} wrong)")
        same = sum(1 for i in range(len(files)) if res.get(("S", i)) is not None and res.get(("S", i)) == res.get(("G", i)))
        check(same == len(files), f"sector path = byte path, window by window, for {same} of {len(files)} files")
        for x in runs:
            if x["dev"] == "G" and FILES[x["idx"]][0] == "/PCE/SF2.PCE" and x["d"]:
                n = x["d"][4] << 16 | x["d"][5]
                print(f"        byte path, SF2.PCE: {n:,} instructions with the window check, {n / FILES[x['idx']][1]:.1f} per byte")
        runs, secs = testbed(work, files, True)
        print(f"sector path without the window check (LI_COPY alone, {secs:.0f} s in the emulator):")
        print("        file                 bytes   instructions   per byte   at 13 MIPS")
        for x in runs:
            n = x["d"][4] << 16 | x["d"][5]
            size = FILES[x["idx"]][1]
            print(f"        {FILES[x['idx']][0]:16s} {size:9,d} {n:14,d} {n / size:10.2f} {n / 13e6:10.3f} s")
        check(all(x["d"] and x["d"][0] == 0 for x in runs), "the count run: every file copied without an error")
    finally:
        if keep:
            print("work folder kept:", work)
        else:
            shutil.rmtree(work, ignore_errors=True)
    print("RESULT: PASS" if not ERRORS else f"RESULT: FAIL ({len(ERRORS)})")
    return 0 if not ERRORS else 1


if __name__ == "__main__":
    sys.exit(main())
