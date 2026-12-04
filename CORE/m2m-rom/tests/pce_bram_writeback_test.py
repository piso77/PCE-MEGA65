#!/usr/bin/env python3
"""
Headless test and QNICE instruction counts of the save path of the backup
RAM in the Shell (P2B): the real HANDLE_IO, HANDLE_DRV_RD, HANDLE_DRV_WR and
FLUSH_CACHE of M2M/rom/shell.asm and the VD_* register routines of
M2M/rom/vdrives.asm, run in the QNICE emulator on a FAT32 image (the builder
of next_disk_test.py) that holds /pce/bram.sav with 2048 bytes.

The emulator has no device windows: 0x7000..0x7FFF is plain RAM, whatever
device and window are selected. So the testbed assembles the code with a copy
of M2M/rom/sysdef.asm in which the registers of vdrives.vhd are moved: the
control and data registers (window 0) to 0x7E00, the registers of drive 0
(window 1) to 0x7F00. The mount buffer (the first 2048 bytes of window 0 of
the buffer device) stays at 0x7000..0x77FF. The file is copied into the
mount buffer by the real LI_COPY of LOAD_IMAGE (M2M/rom/loadcopy.asm), so the
file position is at its end afterwards, as in the Shell. The testbed plays
vdrives.vhd: it sets sd_rd or sd_wr with the size and the window, ends the
request after the call, sets "dirty" after a write (vdrives.vhd does that
when the Shell acknowledges a write) and "flush start" when the
anti-thrashing delay is over (2 s, VD_ANTI_THRASHING_DELAY of config.vhd). The values of the core that
HANDLE_DRV_WR reads (B_DIN) are one register here, so the buffer gets the same
byte 2048 times; then the testbed puts a pattern into the buffer, as if the
core had sent it, before the flush.

Steps, each with its QNICE instruction count (the overhead of the
measurement, "cal", is subtracted):
  load   LI_COPY: the 2048 bytes of the file into the mount buffer (each
         mount of a file, a part of LOAD_IMAGE)
  idle0  HANDLE_IO without a virtual drive: the PC Engine before P2B
  idle   HANDLE_IO without a request: every iteration of the main loop pays
         this since P2B (one virtual drive)
  rd     HANDLE_IO with sd_rd: HANDLE_DRV_RD copies 2048 bytes of the mount
         buffer into the core (after each mount of a file)
  wr     HANDLE_IO with sd_wr: HANDLE_DRV_WR copies 2048 bytes of the core
         into the mount buffer (each save)
  wait   HANDLE_IO, cache dirty, the delay is not over yet
  flush  HANDLE_IO until the cache is clean: FLUSH_CACHE starts (seek to 0),
         writes 100 bytes (VD_ITERATION_SIZE of config.vhd) per call into
         the file and at the end flushes the sector buffer of FAT32
  after  HANDLE_IO without a request again

Checked: the mount buffer after LI_COPY (the file, a guard word after it
untouched); the last byte and address that HANDLE_DRV_RD gave to the core,
WREN and ACK at the end; that HANDLE_DRV_WR filled exactly 2048 bytes (a
guard word after them); that "wait" starts no flush; the number of calls of
the flush; that /pce/bram.sav in the image holds the 2048 bytes of the buffer
afterwards and that nothing else in the image changed; the block reads and
writes of the SD card during the flush (QNICE_SD_LOG, after a marker: an SD
reset command, which only leaves the error state). Then mutants of the Shell
code must make the test fail.

Usage:  python3 pce_bram_writeback_test.py     (ends with "RESULT: PASS")
Needs:  the QNICE assembler, emulator and monitor.out

done by Paolo Pisati in 2026 and licensed under GPL v3
"""

import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pce_bram_auto_test as at                                    # noqa: E402

cb = at.cb
nd = at.nd
ERRORS = []
QUIET = False
SIZE = 2048
ITER = 100                       # VD_ITERATION_SIZE, config.vhd
MIPS = 13.0                      # QNICE at 50 MHz (QNICE doc/MIPS.md)
P0 = at.bram()                   # the file before
P2 = bytes((k * 5 + 11) & 0xFF for k in range(SIZE))   # the mount buffer for the flush (sent by the core)
B_DIN = 0x5A


def check(ok, what):
    if not QUIET:
        print(("  ok    " if ok else "  FAIL  ") + what)
    if not ok:
        ERRORS.append(what)


def shell_code(mutant=None):
    sh = open(os.path.join(cb.REPO, "M2M", "rom", "shell.asm")).read()
    a = sh.index("HANDLE_IO       SYSCALL(enter, 1)")
    end = "_FC_RET         SYSCALL(leave, 1)\n                RET\n"
    s = sh[a:sh.index(end, a) + len(end)]
    vd = open(os.path.join(cb.REPO, "M2M", "rom", "vdrives.asm")).read()
    b = vd.index("VD_CAD_READ     INCRB")
    s += "\n" + vd[b:vd.index("\n; ---", vd.index("VD_DRV_WRITE    INCRB"))] + "\n"
    if mutant:
        for old, new in (mutant[1] if isinstance(mutant[1], list) else [mutant[1:]]):
            if s.count(old) != 1:
                sys.exit(f"mutant {mutant[0]}: pattern found {s.count(old)} times")
            s = s.replace(old, new)
    return s


def sysdef_moved():
    """M2M/rom/sysdef.asm with the registers of vdrives.vhd moved (see above)."""
    t = open(os.path.join(cb.REPO, "M2M", "rom", "sysdef.asm")).read()
    a = t.index("; VD_WIN_CAD: control and data registers")
    b = t.index("; VD_WIN_DRV (and onwards)")
    c = t.index("\n", t.index("VD_CACHE_FLUSH_DE"))
    cad, drv = t[a:b], t[b:c]
    assert cad.count(".EQU 0x70") == 11 and drv.count(".EQU 0x70") == 16
    return t[:a] + cad.replace(".EQU 0x70", ".EQU 0x7E") + drv.replace(".EQU 0x70", ".EQU 0x7F") + t[c:]


def count(tag):
    return f'''                MOVE    IO$CYC_STATE, R0        ; restart the instruction counter
                MOVE    1, @R0
                RSUB    HANDLE_IO, 1
                MOVE    TB_T_{tag}, R8
                RSUB    TB_COUNT, 1
'''


def value(name, addr):
    return f'''                MOVE    TB_V_{name}, R8
                MOVE    {addr}, R9
                RSUB    TB_VALUE, 1
'''


def pattern(label, mult, add, verify):
    """R3 = (k * mult + add) & 0xFF for k = R1 = 0..2047 over the mount buffer: written, or the words
    that differ counted in TB_BAD"""
    adds = "".join("                ADD     R1, R3\n" for _ in range(mult - 1))
    body = ("                CMP     R3, @R0++\n                RBRA    _TB_{l}_1, Z\n"
            "                ADD     1, R2\n_TB_{l}_1       ADD     1, R1\n" if verify else
            "                MOVE    R3, @R0++\n                ADD     1, R1\n").format(l=label)
    return f'''                MOVE    M2M$RAMROM_DATA, R0
                XOR     R1, R1
                XOR     R2, R2
_TB_{label}       MOVE    R1, R3
{adds}                ADD     {add}, R3
                AND     0x00FF, R3
{body}                CMP     {SIZE}, R1
                RBRA    _TB_{label}, !Z
                MOVE    TB_BAD, R3
                MOVE    R2, @R3
'''


TAGS = ["CAL", "IDLE0", "LOAD", "IDLE", "RD", "WR", "WAIT", "FLUSH", "AFTER"]
VALUES = ["LICRES", "LOADBAD", "GUARDL", "BADDR", "BDOUT", "BWREN", "ACKRD", "N5A", "GUARD", "ACKWR", "DIRTYW",
          "FLINGW", "CALLS", "DIRTYF"]


def testbed(mutant=None, sysdef="sysdef_moved.asm"):
    return f'''#include "{cb.QNICE}/dist_kit/sysdef.asm"
#include "{cb.QNICE}/dist_kit/monitor.def"
#include "{sysdef}"

                .ORG    0x8000
                MOVE    0xFEE0, SP

                ; the SD card and the file, as the Shell has them after the mount of /pce/bram.sav
                MOVE    HANDLE_DEV, R8
                MOVE    1, R9
                SYSCALL(f32_mnt_sd, 1)
                CMP     0, R9
                RBRA    _TB_1, Z
                HALT
_TB_1           MOVE    HANDLE_DEV, R8
                MOVE    HANDLE_VD_FILE1, R9
                MOVE    TB_NAME, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                CMP     0, R10
                RBRA    _TB_2, Z
                HALT

                ; a guard word after the 2048 bytes of the mount buffer
_TB_2           MOVE    M2M$RAMROM_DATA, R0
                ADD     {SIZE}, R0
                MOVE    0xA5A5, @R0

                ; cal: the overhead of the measurement
                MOVE    IO$CYC_STATE, R0
                MOVE    1, @R0
                MOVE    TB_T_CAL, R8
                RSUB    TB_COUNT, 1

                ; idle0: HANDLE_IO without a virtual drive (the PC Engine before P2B)
                MOVE    VDRIVES_NUM, R0
                MOVE    0, @R0
{count("IDLE0")}
                MOVE    VDRIVES_NUM, R0
                MOVE    1, @R0

                ; load: LOAD_IMAGE copies the file into the mount buffer
                MOVE    IO$CYC_STATE, R0
                MOVE    1, @R0
                MOVE    HANDLE_VD_FILE1, R8
                MOVE    0x0103, R9              ; C_DEV_PCE_MOUNT
                XOR     R10, R10
                RSUB    LI_COPY, 1
                MOVE    R8, R4
                MOVE    TB_T_LOAD, R8
                RSUB    TB_COUNT, 1
                MOVE    TB_LICRES, R0
                MOVE    R4, @R0
{value("LICRES", "TB_LICRES")}
{pattern("CHK0", 7, 1, True)}
{value("LOADBAD", "TB_BAD")}
{value("GUARDL", "0x7800")}

                ; idle: no request
{count("IDLE")}
                ; rd: vdrives.vhd asks for 2048 bytes (LBA 0) into its buffer
                MOVE    VD_SIZEB, R0
                MOVE    {SIZE}, @R0
                MOVE    VD_4K_WIN, R0
                MOVE    0, @R0
                MOVE    VD_4K_OFFS, R0
                MOVE    0, @R0
                MOVE    VD_RD, R0
                MOVE    1, @R0
{count("RD")}
                MOVE    VD_RD, R0               ; the request ends with the ack
                MOVE    0, @R0
{value("BADDR", "VD_B_ADDR")}
{value("BDOUT", "VD_B_DOUT")}
{value("BWREN", "VD_B_WREN")}
{value("ACKRD", "VD_ACK")}
                ; wr: vdrives.vhd sends its 2048 bytes (LBA 0)
                MOVE    VD_B_DIN, R0
                MOVE    0x{B_DIN:04X}, @R0
                MOVE    VD_BYTES_L, R0
                MOVE    0, @R0
                MOVE    VD_BYTES_H, R0
                MOVE    0, @R0
                MOVE    VD_WR, R0
                MOVE    1, @R0
{count("WR")}
                MOVE    VD_WR, R0
                MOVE    0, @R0
                ; vdrives.vhd: the ack of the write makes the cache dirty, stops a flush and
                ; restarts the delay
                MOVE    VD_CACHE_DIRTY, R0
                MOVE    1, @R0
                MOVE    VD_CACHE_FLUSHING, R0
                MOVE    0, @R0
                MOVE    VD_CACHE_FLUSH_ST, R0
                MOVE    0, @R0
                ; how many words of the buffer have the byte of the core
                MOVE    M2M$RAMROM_DATA, R0
                XOR     R1, R1
                XOR     R2, R2
_TB_N5A         CMP     0x{B_DIN:04X}, @R0++
                RBRA    _TB_N5A_1, !Z
                ADD     1, R2
_TB_N5A_1       ADD     1, R1
                CMP     {SIZE}, R1
                RBRA    _TB_N5A, !Z
                MOVE    TB_N5A, R0
                MOVE    R2, @R0
{value("N5A", "TB_N5A")}
{value("GUARD", "0x7800")}
{value("ACKWR", "VD_ACK")}
                ; the core sent pattern 2
{pattern("FILL2", 5, 11, False)}
                ; wait: dirty, the delay is not over
{count("WAIT")}
{value("DIRTYW", "VD_CACHE_DIRTY")}
{value("FLINGW", "VD_CACHE_FLUSHING")}
                ; the marker in the SD log, then the flush
                MOVE    IO$SD_CSR, R0
                MOVE    0, @R0
                MOVE    VD_CACHE_FLUSH_ST, R0
                MOVE    1, @R0
_TB_FL
{count("FLUSH")}
                MOVE    TB_CALLS, R0
                ADD     1, @R0
                MOVE    VD_CACHE_DIRTY, R0
                CMP     0, @R0
                RBRA    _TB_FL_DONE, Z
                MOVE    TB_CALLS, R0
                CMP     200, @R0
                RBRA    _TB_FL, !Z
_TB_FL_DONE
{value("CALLS", "TB_CALLS")}
{value("DIRTYF", "VD_CACHE_DIRTY")}
{count("AFTER")}
                MOVE    TB_S_END, R8
                SYSCALL(puts, 1)
                HALT

; prints "C <tag> <instructions so far, 8 hex digits>"; tag string in R8
TB_COUNT        INCRB
_TB_CNT_RD      MOVE    IO$CYC_MID, R0
                MOVE    @R0, R0
                MOVE    IO$CYC_LO, R1
                MOVE    @R1, R1
                MOVE    IO$CYC_MID, R2
                CMP     @R2, R0
                RBRA    _TB_CNT_RD, !Z
                MOVE    R8, R2
                MOVE    TB_S_C, R8
                SYSCALL(puts, 1)
                MOVE    R2, R8
                SYSCALL(puts, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                MOVE    R1, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                DECRB
                RET

; prints "V <name> <the word at R9>"; name string in R8
TB_VALUE        INCRB
                MOVE    R9, R0
                MOVE    R8, R1
                MOVE    TB_S_V, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                SYSCALL(puts, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    @R0, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                DECRB
                RET

; the rest of the Shell that the code needs
LI_PROG         RET                             ; the progress bar of LOAD_IMAGE
ROSM_INTEGRITY  RET
HANDLE_CORE_IO  RET                             ; as m2m-rom.asm of the PC Engine
FATAL           MOVE    TB_S_FATAL, R8          ; no END: the test fails
                SYSCALL(puts, 1)
                HALT

{shell_code(mutant)}
#include "{cb.REPO}/M2M/rom/loadcopy.asm"

VDRIVES_NUM     .DW     1
VDRIVES_DEVICE  .DW     0x0102                  ; C_DEV_PCE_VDRIVES
VDRIVES_BUFS    .DW     0x0103                  ; C_DEV_PCE_MOUNT
VDRIVES_ITERSIZ .DW     {ITER}
VDRIVES_FLUSH_L .DW     0
VDRIVES_FLUSH_H .DW     0
VDRIVES_FL_4K   .DW     0
VDRIVES_FL_OFS  .DW     0
SD_CHANGED      .DW     0
SD_ACTIVE       .DW     0
HNDL_VD_FILES   .DW     HANDLE_VD_FILE1
HANDLE_VD_FILE1 .BLOCK  FAT32$FDH_STRUCT_SIZE
HANDLE_DEV      .BLOCK  FAT32$DEV_STRUCT_SIZE
TB_CALLS        .DW     0
TB_N5A          .DW     0
TB_BAD          .DW     0
TB_LICRES       .DW     0
ERR_FATAL_FZERO .ASCII_W "FZERO"
ERR_FATAL_SEEK  .ASCII_W "SEEK"
ERR_FATAL_WRITE .ASCII_W "WRITE"
ERR_FATAL_FLUSH .ASCII_W "FLUSH"
TB_NAME         .ASCII_W "/pce/bram.sav"
TB_S_C          .ASCII_W "C "
TB_S_V          .ASCII_W "V "
TB_S_SP         .ASCII_W " "
TB_S_FATAL      .ASCII_W "FATAL\\n"
TB_S_END        .ASCII_W "END\\n"
''' + "".join(f'TB_T_{t:<11s} .ASCII_W "{t}"\n' for t in TAGS) + \
        "".join(f'TB_V_{v:<11s} .ASCII_W "{v}"\n' for v in VALUES)


TREE = lambda: [D("games", [at.F("Bomberman 94.pce")]), D("pce", [at.F("other.sav", at.bram()), at.F("bram.sav", P0)])]
D = at.D


def run(mutant=None):
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "sysdef_moved.asm"), "w").write(sysdef_moved())
        open(os.path.join(d, "tb.asm"), "w").write(testbed(mutant))
        r = subprocess.run([cb.ASM, "tb.asm"], cwd=d, capture_output=True, text=True)
        out = os.path.join(d, "tb.out")
        if r.returncode or not os.path.exists(out):
            if mutant:
                return None
            print(r.stdout[-3000:], r.stderr[-2000:])
            sys.exit("assembly failed")
        img = os.path.join(d, "sd.img")
        image = at.Image()
        root = image.build(img, TREE())
        before = open(img, "rb").read()
        f = next(c for c in next(c for c in root["children"] if c["name"] == "pce")["children"] if c["name"] == "bram.sav")
        sectors = [image.clus_lba(c) + i for c in f["chain"] for i in range(nd.SEC_PER_CLUS)]
        log = os.path.join(d, "sd.log")
        env = dict(os.environ, QNICE_SD_LOG=log)
        try:
            r = subprocess.run([cb.EMU, "-a", img, "-b", "0x8000", cb.MONITOR, out], capture_output=True,
                               text=True, timeout=300, stdin=subprocess.DEVNULL, env=env)
        except subprocess.TimeoutExpired:
            return None
        lines = [l.strip().upper() for l in r.stdout.replace("\r", "").splitlines() if l.strip()]
        if "END" not in lines:
            return None
        after = open(img, "rb").read()
        res = {"counts": {}, "flush": [], "values": {}}
        for l in lines:
            p = l.split()
            if p[0] == "C" and len(p) == 3:
                n = int(p[2], 16)
                if p[1] == "FLUSH":
                    res["flush"].append(n)
                else:
                    res["counts"][p[1]] = n
            elif p[0] == "V" and len(p) == 3:
                res["values"][p[1]] = int(p[2], 16)
        file_bytes = b"".join(after[s * nd.SECTOR:(s + 1) * nd.SECTOR] for s in sectors)[:SIZE]
        res["file"] = file_bytes
        # nothing else changed: compare with the file sectors taken out
        def strip(b):
            parts, last = [], 0
            for s in sorted(sectors):
                parts.append(b[last:s * nd.SECTOR])
                last = (s + 1) * nd.SECTOR
            parts.append(b[last:])
            return b"".join(parts)
        res["rest_same"] = len(before) == len(after) and strip(before) == strip(after)
        sd = open(log).read().split("\n") if os.path.exists(log) else []
        mark = max((i for i, l in enumerate(sd) if l.startswith("RESET")), default=None)
        res["sd_all"] = [l for l in sd if l]
        res["sd_flush"] = [l for l in sd[mark + 1:] if l] if mark is not None else None
        res["file_lbas"] = sectors
        return res


def evaluate(r):
    if r is None:
        check(False, "the testbed did not finish (FATAL, halt or timeout)")
        return
    c, v = r["counts"], r["values"]
    cal = c.get("CAL", 0)
    check(v.get("LICRES") == 0 and v.get("LOADBAD") == 0 and v.get("GUARDL") == 0xA5A5,
          f"load: LI_COPY result {v.get('LICRES')}, {v.get('LOADBAD')} of {SIZE} bytes of the mount buffer differ "
          f"from the file, guard {v.get('GUARDL', 0):04X}")
    check(v.get("BADDR") == SIZE - 1 and v.get("BDOUT") == P0[-1] and v.get("BWREN") == 0 and v.get("ACKRD") == 0,
          f"rd: the core got the last byte {v.get('BDOUT', -1):02X} at address {v.get('BADDR', -1):03X} "
          f"(expected {P0[-1]:02X} at {SIZE - 1:03X}), WREN {v.get('BWREN')}, ACK {v.get('ACKRD')} at the end")
    check(v.get("N5A") == SIZE and v.get("GUARD") == 0xA5A5 and v.get("ACKWR") == 0,
          f"wr: {v.get('N5A')} bytes of the core in the mount buffer (expected {SIZE}), guard {v.get('GUARD', 0):04X}, "
          f"ACK {v.get('ACKWR')} at the end")
    check(v.get("DIRTYW") == 1 and v.get("FLINGW") == 0, f"wait: no flush before the delay is over (dirty {v.get('DIRTYW')}, flushing {v.get('FLINGW')})")
    calls = -(-SIZE // ITER) + 1
    check(v.get("CALLS") == calls and v.get("DIRTYF") == 0 and len(r["flush"]) == calls,
          f"flush: {v.get('CALLS')} calls of HANDLE_IO until the cache is clean (expected {calls}: the start and "
          f"{SIZE} bytes in steps of {ITER}), dirty {v.get('DIRTYF')}")
    diff = [k for k in range(SIZE) if r["file"][k] != P2[k]]
    check(not diff, f"/pce/bram.sav holds the 2048 bytes of the buffer" + (f" (first difference at {diff[0]}, {len(diff)} bytes)" if diff else ""))
    check(r["rest_same"], "nothing else in the image changed")
    fl = r["sd_flush"] or []
    w = [l for l in fl if l.startswith("W ")]
    lbas = {f"{s:08X}" for s in r["file_lbas"]}
    check(r["sd_flush"] is not None and len(w) == len(lbas) and {l.split()[1] for l in w} == lbas
          and not [l for l in fl if "ERR" in l or "IGN" in l],
          f"SD card in the flush: {len(w)} block writes (expected {len(lbas)}: the sectors of the file, each once), "
          f"{len([l for l in fl if l.startswith('R ')])} block reads, no errors")
    return cal


MUTANTS = [
    ("rd_wren_left_on", "                XOR     R9, R9                  ; was \"XOR 0, R9\": a no-op that\n",
     "                XOR     0, R9                   ; the old no-op of M2M issue 52\n"),
    ("wr_one_byte_short", "                XOR     R6, R6                  ; R6: transmitted bytes\n",
     "                MOVE    1, R6\n"),
    ("wr_one_byte_more", "                MOVE    R8, R3                  ; R3: to-be-written amt bytes\n",
     "                MOVE    R8, R3\n                ADD     1, R3\n"),
    # HANDLE_IO and FLUSH_CACHE both check "flush start": only without both checks it shows
    ("flush_before_delay", [("                CMP     1, R8                   ; allowed to start flushing?\n",
                             "                CMP     R8, R8\n"),
                            ("                RBRA    _FC_RET, !Z             ; no: return from FLUSH_CACHE\n", "")]),
    ("flush_no_fflush", "                MOVE    R1, R8\n                SYSCALL(f32_fflush, 1)\n", "                XOR     R9, R9\n"),
    ("flush_one_byte_short", "                CMP     0, R6\n                RBRA    _FC_2, !Z\n",
     "                CMP     1, R6\n                RBRA    _FC_2, !Z\n"),
    ("flush_no_seek", "                SYSCALL(f32_fseek, 1)\n", "                XOR     R9, R9\n"),
    ("flush_whole_file_per_call", "                CMP     R3, @R8\n                RBRA    _FC_FL, !Z              ; no: continue with iteration\n",
     "                RBRA    _FC_FL, 1\n"),
]


def main():
    global ERRORS, QUIET
    r = run()
    cal = evaluate(r)
    if ERRORS:
        print(f"RESULT: FAIL ({len(ERRORS)})")
        return 1
    c = {k: n - cal for k, n in r["counts"].items() if k != "CAL"}
    fl = [n - cal for n in r["flush"]]
    print(f"QNICE instructions (the measurement overhead of {cal} removed; time at {MIPS} MIPS, QNICE doc/MIPS.md,")
    print("without the waits for the SD card):")
    rows = [("LI_COPY, the file into the mount buffer (each mount, a part of LOAD_IMAGE)", c["LOAD"]),
            ("HANDLE_IO without a virtual drive (each main loop iteration before P2B)", c["IDLE0"]),
            ("HANDLE_IO, no request (each main loop iteration)", c["IDLE"]),
            ("HANDLE_IO + HANDLE_DRV_RD, 2048 bytes into the core (each mount)", c["RD"]),
            ("HANDLE_IO + HANDLE_DRV_WR, 2048 bytes of the core (each save)", c["WR"]),
            ("HANDLE_IO, dirty, waiting for the delay (each main loop iteration)", c["WAIT"]),
            ("HANDLE_IO + FLUSH_CACHE, the start (seek)", fl[0]),
            (f"HANDLE_IO + FLUSH_CACHE, one step of {ITER} bytes (min)", min(fl[1:-1])),
            (f"HANDLE_IO + FLUSH_CACHE, one step of {ITER} bytes (max)", max(fl[1:-1])),
            (f"HANDLE_IO + FLUSH_CACHE, the last step ({SIZE % ITER} bytes + fflush)", fl[-1]),
            (f"the whole flush ({len(fl)} calls)", sum(fl)),
            ("one save: HANDLE_DRV_WR + the whole flush", c["WR"] + sum(fl)),
            ("HANDLE_IO, no request, after the flush", c["AFTER"])]
    for name, n in rows:
        print(f"  {n:8d}  {n / MIPS / 1000:8.3f} ms  {name}")
    fls = r["sd_flush"]
    print(f"SD card in the flush: {len([l for l in fls if l.startswith('W ')])} block writes, "
          f"{len([l for l in fls if l.startswith('R ')])} block reads: " + ", ".join(fls))
    QUIET = True
    missed = []
    print("mutants (each must make the test fail):")
    for m in MUTANTS:
        ERRORS = []
        evaluate(run(m))
        print(f"  {'ok  ' if ERRORS else 'FAIL'}  {m[0]}" + (f": caught by: {ERRORS[0]}" if ERRORS else ": not caught"))
        if not ERRORS:
            missed.append(m[0])
    ERRORS = [f"mutant {n} not caught" for n in missed]
    print(f"{len(MUTANTS) - len(missed)} of {len(MUTANTS)} mutants caught")
    print("RESULT: PASS" if not ERRORS else f"RESULT: FAIL ({len(ERRORS)})")
    return 0 if not ERRORS else 1


if __name__ == "__main__":
    sys.exit(main())
