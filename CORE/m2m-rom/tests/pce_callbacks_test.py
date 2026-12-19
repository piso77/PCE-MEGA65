#!/usr/bin/env python3
"""
Headless test of the PC Engine callbacks of the Shell (../m2m-rom.asm):
PREP_START, PREP_LOAD_IMAGE, FILTER_FILES and UNLOAD_CRTROM (from SMS-MEGA65
sms_callbacks_test.py).

The script cuts the callbacks out of m2m-rom.asm (START_FIRMWARE up to
END_OF_ROM), links them against stubs and runs one testbed per case in the
QNICE emulator: LOAD_HDMI_FILTER (tested in C16-MEGA65 V2.1) and
CRTROM_M_UNLD only log their calls. The results are compared with what the
callbacks have to do. Then mutants of the extracted code must make the
comparison fail.

P2B: the backup RAM file. PREP_START also starts PCE_BRAM_AUTO in a menu
session (SC$SESSION only logs its call here; PCE_BRAM_AUTO itself runs on a
real FAT32 image in pce_bram_auto_test.py), PREP_LOAD_IMAGE takes only files
of exactly 2048 bytes in the context of mounting, FILTER_FILES shows only
*.SAV files there.

CD1 S3: the line CD-ROM (CRT/ROM 2): FILTER_FILES shows only *.CUE there,
PREP_LOAD_IMAGE hands the file to CD_MOUNT and returns its result (0xFFFF:
handled, or 1 and its message), an accepted HuCard or SuperGrafx card calls
CD_OFF, and UNLOAD_CRTROM calls CD_EJECTL for the CD line. CD_MOUNT, CD_OFF
and CD_EJECTL are log stubs here (the drive has its own tests, pce_cd_test.py).

P3B: the Controls submenu (OSM_SEL_POST: Test the sticks, Default sticks, Default keys;
HANDLE_CORE_IO: PT_CORE_IO) has its own test, pce_controls_test.py; here stubs.

V1.0: HuCards only. Without "#define PCE_CD" in m2m-rom.asm (V1.0) the Shell has no CD code:
an accepted HuCard calls nothing, the group id of the old CD-ROM line (PCE_OPTM_G_CDROM) is
an ordinary line (no CD_MOUNT, no *.CUE filter) and UNLOAD_CRTROM ejects every id with
CRTROM_M_UNLD. --cd tests the CD paths of CD1 as if PCE_CD were defined (V1.1).

V1.0: one Shell for R6 and R3. The core reports its HuCard memory (PCE_HUCARD_MAX: the read-only
device C_DEV_PCE_HCMAX, a model here: 0x0028 = 2.5 MB on R6, 0x0008 = 512 KB on R3, 0xEEEE for any
other device, as the device bus of mega65.vhd): the sizes around both limits, the text of each
board ("up to 2.5 MB", "on a MEGA65 R3 ... up to 512 KB"), and the device selection of the caller
is kept. The device words are TB_DEV and TB_WIN here, the data window TB_WINDOW (one RSUB for the
MOVE of the real Shell: its cost is printed with the counts).

Usage:  python3 pce_callbacks_test.py [--cd]     (ends with "RESULT: PASS")
Needs:  the QNICE assembler, emulator and monitor.out (M2M/rom/tests/README.md)
        and ../osm_const.asm (../make_rom.sh)

done by Paolo Pisati in 2026 and licensed under GPL v3
"""

import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROMDIR = os.path.abspath(os.path.join(HERE, ".."))
REPO = os.path.abspath(os.path.join(ROMDIR, "..", ".."))
QNICE = os.path.join(REPO, "M2M", "QNICE")
ASM = os.path.join(QNICE, "assembler", "asm")
EMU = os.path.join(QNICE, "emulator", "qnice")
MONITOR = os.path.join(QNICE, "monitor", "monitor.out")

ERRORS = []
QUIET = False
# V1.0: the CD paths only with PCE_CD (a line "#define PCE_CD" of m2m-rom.asm, or --cd)
CD = ("--cd" in sys.argv[1:] or
      any(l.strip() == "#define PCE_CD" for l in open(os.path.join(ROMDIR, "m2m-rom.asm"))))
GROUPS = {"HUCARD": [".PCE", ".BIN"], "SGX": [".SGX"]}   # menu group -> extensions
if CD:
    GROUPS["CDROM"] = [".CUE"]
EXTS = [".PCE", ".BIN", ".SGX", ".CUE"]
# HuCard sizes (P2): up to 2.5 MB (Street Fighter II), or exactly 2.5 MB + the 512 byte header of
# a copier; every smaller size (with or without a header) too
SIZES = [(0x280000, True), (0x280200, True), (0x27FFFF, True), (1, True), (0x10000, True), (0x40200, True),
         (0x60000, True), (0x80000, True), (0x80200, True), (0x100000, True), (0x100200, True),
         (0x27FE00, True), (0x27FFFE, True),
         (0, False), (0x280001, False), (0x280100, False), (0x2801FF, False), (0x280201, False),
         (0x288000, False), (0x28FFFF, False), (0x290200, False), (0x300000, False), (0x300200, False),
         (0x400000, False), (0x800000, False),
         (0x80000000, False), (0xFFFFFFFF, False)]   # 2 GB and 4 GB - 1 (FAT32): the high word is unsigned
# V1.0: R3, 512 KB of BRAM: up to 512 KB, or exactly 512 KB + the header
SIZES_R3 = [(0x80000, True), (0x80200, True), (0x7FFFF, True), (1, True), (0x10000, True), (0x40200, True),
            (0x60000, True), (0x7FE00, True), (0x7FFFE, True), (0x20200, True),
            (0, False), (0x80001, False), (0x80100, False), (0x801FF, False), (0x80201, False),
            (0x88000, False), (0x8FFFF, False), (0x90200, False), (0x100000, False), (0x100200, False),
            (0x280000, False), (0x280200, False), (0x80000000, False), (0xFFFFFFFF, False)]
# V1.0: the HuCard memory that the core reports (C_DEV_PCE_HCMAX), its sizes and the text of "too big"
BOARDS = {"R6": (0x0028, SIZES, "big"), "R3": (0x0008, SIZES_R3, "big_r3")}
HCMAX_DEV = 0x0109
DEV0, WIN0 = 0x1234, 0x0056          # the device selection of the caller (kept by PCE_HUCARD_MAX)
# P2B: backup RAM files (the context of mounting): exactly 2048 bytes
BRAM_SIZES = [(0x800, True), (0, False), (1, False), (0x7FF, False), (0x801, False), (0x1000, False),
              (0x400, False), (0x10800, False), (0x8000800, False), (0xFFFF0800, False), (0xFFFFFFFF, False)]
# P3: the MB128 line: exactly 131072 bytes (high word 2, low word 0)
MB128_SIZES = [(0x20000, True), (0, False), (0x800, False), (0x1FFFF, False), (0x20001, False), (0x10000, False),
               (0x30000, False), (0x2FFFF, False), (0x120000, False), (0xFFFF0000, False)]
CTX_OTHER = "0x0400"   # a context that the Shell does not have: neither checked nor filtered


def check(ok, what):
    if not QUIET:
        print(("  ok    " if ok else "  FAIL  ") + what)
    if not ok:
        ERRORS.append(what)


def extract(mutant=None):
    src = open(os.path.join(ROMDIR, "m2m-rom.asm")).read()
    s = src[src.index("START_FIRMWARE  RBRA"):src.index("END_OF_ROM      .DW 0")]
    # the HDMI filter code has its own tests (C16-MEGA65 V2.1): a stub logs the call
    f1 = s.rindex("; ----", 0, s.index("; HDMI Filter (from C64MEGA65)"))
    f2 = s.index("\n", s.index("VFILTERS_DEV        .EQU")) + 1
    s = s[:f1] + s[f2:]
    s = s.replace('#include "shortcuts_pce.asm"', f'#include "{ROMDIR}/shortcuts_pce.asm"')
    s = s.replace('#include "osm_const.asm"', f'#include "{ROMDIR}/osm_const.asm"')
    # CD1: the CD-ROM drive has its own tests (pce_cd_test.py): its entry points as stubs
    s = s.replace('#include "pce_cd.asm"', 'CD_INIT         RET\nCD_SERVICE      RET\n' + CD_STUBS)
    # P3B: the Controls submenu has its own test (pce_controls_test.py): its entry points as stubs
    s = s.replace('#include "pce_controls.asm"', CONTROLS_STUBS)
    if mutant:
        if s.count(mutant[1]) != 1:
            sys.exit(f"mutant {mutant[0]}: pattern found {s.count(mutant[1])} times")
        s = s.replace(mutant[1], mutant[2])
    # V1.0: the device registers of PCE_HUCARD_MAX are words of the testbed, its data window
    # TB_WINDOW (after the mutant: a mutant of these lines sees the text of m2m-rom.asm)
    a = s.index("\nPCE_HUCARD_MAX  ") + 1
    b = s.index("                RET\n", a)
    blk = s[a:b].replace("M2M$RAMROM_DEV", "TB_DEV").replace("M2M$RAMROM_4KWIN", "TB_WIN")
    blk = blk.replace("MOVE    M2M$RAMROM_DATA, R0", "RSUB    TB_WINDOW, 1   ")
    s = s[:a] + blk + s[b:]
    # the define is above START_FIRMWARE: with --cd or a defining m2m-rom.asm, the testbed needs it
    return ("#define PCE_CD\n" if CD else "") + s


def devsel():
    """V1.0: SAVE_DEVSEL and RESTORE_DEVSEL of M2M/rom/tools.asm, on TB_DEV and TB_WIN"""
    t = open(os.path.join(REPO, "M2M", "rom", "tools.asm")).read()
    a = t.index("SAVE_DEVSEL     INCRB")
    return t[a:t.index("\n; ---", a)].replace("M2M$RAMROM_DEV", "TB_DEV").replace("M2M$RAMROM_4KWIN", "TB_WIN")


# P3B: what OSM_SEL_POST and HANDLE_CORE_IO call of pce_controls.asm and stick_test.asm (they do
# not run here: pce_controls_test.py)
CONTROLS_STUBS = """PT_RUN          HALT
PT_CORE_IO      RET
PCE_PT_KEYS     HALT
PCE_DEFAULTS    HALT
OPTM_SHOW       HALT
PCE_DEF_STICKS  .DW     0
PCE_DEF_STICKS_N .EQU   8
PCE_KEYLISTS    .DW     0
PT_KEYCOUNT     .EQU    8
"""


# S3: CD_MOUNT logs M (the file handle) and returns TB_MRES (R8, R9); CD_OFF logs O, CD_EJECTL E
CD_STUBS = """CD_MOUNT        MOVE    R8, R9
                MOVE    0x004D, R8
                RSUB    TB_LOG, 1
                MOVE    TB_MRES, R9
                MOVE    @R9++, R8
                MOVE    @R9, R9
                RET
""" + "\n".join(["""CD_OFF          MOVE    R8, @--SP
                MOVE    R9, @--SP
                MOVE    R8, R9
                MOVE    0x004F, R8
                RSUB    TB_LOG, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET""", """CD_EJECTL       MOVE    R8, @--SP
                MOVE    R9, @--SP
                MOVE    R8, R9
                MOVE    0x0045, R8
                RSUB    TB_LOG, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET"""])


def chk_ext():
    t = open(os.path.join(REPO, "M2M", "rom", "tools.asm")).read()
    a = t.index("M2M$CHK_EXT     INCRB")
    return t[a:t.index("\n; ---", a)]


def log_stub(label, tag):
    return f'''{label} MOVE    R8, @--SP
                MOVE    R9, @--SP
                MOVE    R8, R9
                MOVE    0x{ord(tag):04X}, R8
                RSUB    TB_LOG, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET'''


def log_stub2(label, tag, tag2):
    """P3: logs R8 with tag, then R9 with tag2 (SC$SESSION: the routine and its argument)"""
    return f'''{label} MOVE    R8, @--SP
                MOVE    R9, @--SP
                MOVE    R8, R9
                MOVE    0x{ord(tag):04X}, R8
                RSUB    TB_LOG, 1
                MOVE    @SP, R9
                MOVE    0x{ord(tag2):04X}, R8
                RSUB    TB_LOG, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET'''


def testbed(code, data, mutant=None, mres=(0xFFFF, 0), board="R6"):
    return f'''#include "{QNICE}/dist_kit/sysdef.asm"
#include "{QNICE}/dist_kit/monitor.def"
#include "{REPO}/M2M/rom/sysdef.asm"

                .ORG    0x8000
                MOVE    0xFEE0, SP
                MOVE    IO$CYC_STATE, R0        ; count the instructions of the case
                MOVE    1, @R0
{code}
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    SR, R2
                MOVE    IO$CYC_LO, R3           ; instructions so far (the emulator counts
                MOVE    @R3, R3                 ; instructions in the cycle counter)
                MOVE    TB_S_R, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    R2, R8
                AND     0x0004, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_S_I, R8
                SYSCALL(puts, 1)
                MOVE    R3, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_S_A, R8              ; the addresses of the error strings
                SYSCALL(puts, 1)
                MOVE    PCE_S_TOO_BIG, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    PCE_S_EMPTY, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    PCE_S_BRAM_SIZE, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    PCE_S_MB128_SIZE, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    PCE_BRAM_AUTO, R8       ; the routine of the menu session
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    TB_FDHA, R8             ; S3: the file handle of size_case
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    PCE_S_TOO_BIG_R3, R8    ; V1.0: the text of R3
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_S_D, R8              ; V1.0: the device selection after the case
                SYSCALL(puts, 1)
                MOVE    TB_DEV, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    TB_WIN, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_LOGBUF, R0
_TB_DUMP        CMP     @R0, 0
                RBRA    _TB_END, Z
                MOVE    TB_S_L, R8
                SYSCALL(puts, 1)
                MOVE    @R0++, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    @R0++, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    _TB_DUMP, 1
_TB_END         MOVE    TB_S_END, R8
                SYSCALL(puts, 1)
                HALT
; log: tag (R8) and value (R9)
TB_LOG          INCRB
                MOVE    TB_LOGPTR, R0
                MOVE    @R0, R1
                MOVE    R8, @R1++
                MOVE    R9, @R1++
                MOVE    0, @R1
                MOVE    R1, @R0
                DECRB
                RET
START_SHELL     HALT
; V1.0: the data window of the HuCard limit: TB_HCMAX for the device 0x{HCMAX_DEV:04X} (any window,
; as the device bus of mega65.vhd), else a word 0xEEEE (an unknown device)
TB_WINDOW       MOVE    R1, @--SP
                MOVE    TB_EEEE, R0
                MOVE    TB_DEV, R1
                CMP     0x{HCMAX_DEV:04X}, @R1
                RBRA    _TB_WIN_R, !Z
                MOVE    TB_HCMAX, R0
_TB_WIN_R       MOVE    @SP++, R1
                RET
{devsel()}
{log_stub("LOAD_HDMI_FILTER", "H")}
{log_stub("CRTROM_M_UNLD  ", "U")}
{log_stub2("SC$SESSION     ", "S", "a")}
; P2B: what PCE_BRAM_AUTO calls and uses (it does not run here: pce_bram_auto_test.py)
HANDLE_MOUNTING HALT
VD_MOUNTED      HALT
VD_MENGRP       HALT
M2M$FORCE_MENU  HALT
FB_RE_INIT      HALT
WAIT_FOR_SD     HALT
SD_CHANGED      .DW     0
VD_SDGEN        .DW     0
HM_PRESELECT    .DW     0
SF_CONTEXT_DATA .DW     0               ; V1.0: PCE_BRAM_AUTO sets it around HANDLE_MOUNTING
HANDLE_DEV      .BLOCK  FAT32$DEV_STRUCT_SIZE
_DIRBR_FH       .BLOCK  FAT32$FDH_STRUCT_SIZE
{chk_ext()}
{extract(mutant)}
{data}
TB_S_R          .ASCII_W "R "
TB_S_A          .ASCII_W "A "
TB_S_I          .ASCII_W "I "
TB_S_L          .ASCII_W "L "
TB_S_SP         .ASCII_W " "
TB_S_END        .ASCII_W "END\\n"
TB_MRES         .DW     0x{mres[0]:04X}, 0x{mres[1]:04X}
TB_S_D          .ASCII_W "D "
TB_DEV          .DW     0x{DEV0:04X}
TB_WIN          .DW     0x{WIN0:04X}
TB_HCMAX        .DW     0x{BOARDS[board][0]:04X}
TB_EEEE         .DW     0xEEEE
TB_FDHA         .DW     {"TB_FDH" if "TB_FDH " in data else "0"}
TB_LOGPTR       .DW     TB_LOGBUF
TB_LOGBUF       .DW     0
'''


def run_case(code, data="", mutant=None, mres=(0xFFFF, 0), board="R6"):
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "tb.asm"), "w").write(testbed(code, data, mutant, mres, board))
        r = subprocess.run([ASM, "tb.asm"], cwd=d, capture_output=True, text=True)
        out = os.path.join(d, "tb.out")
        if r.returncode or not os.path.exists(out):
            if mutant:
                return None
            print(r.stdout[-3000:], r.stderr[-2000:])
            sys.exit("assembly failed")
        try:
            r = subprocess.run([EMU, "-b", "0x8000", MONITOR, out], capture_output=True, text=True,
                               timeout=120, stdin=subprocess.DEVNULL)
        except subprocess.TimeoutExpired:
            return None
        lines = [l.strip().upper() for l in r.stdout.replace("\r", "").splitlines() if l.strip()]
        if "END" not in lines:
            return None
        r8, r9, c = (int(x, 16) for x in next(l for l in lines if l.startswith("R ")).split()[1:])
        big, empty, bram, mb128, auto, fdh, big_r3 = (int(x, 16) for x in next(l for l in lines if l.startswith("A ")).split()[1:])
        dev = [int(x, 16) for x in next(l for l in lines if l.startswith("D ")).split()[1:]]
        log = [(chr(int(l.split()[1], 16)), int(l.split()[2], 16)) for l in lines if l.startswith("L ")]
        ins = int(next(l for l in lines if l.startswith("I ")).split()[1], 16)
        return r8, r9, c != 0, log, {"big": big, "empty": empty, "bram": bram, "mb128": mb128, "auto": auto, "fdh": fdh,
                                     "ins": ins, "big_r3": big_r3, "dev": dev}


def size_case(group, size, ctx="CTX_LOAD_ROM"):
    data = f'''TB_FDH          .BLOCK  5
                .DW     0x{size & 0xFFFF:04X}, 0x{size >> 16:04X}
                .BLOCK  10'''
    code = f'''                MOVE    TB_FDH, R8
                MOVE    {ctx}, R9
                MOVE    {group if isinstance(group, int) else "PCE_OPTM_G_" + group}, R10
                RSUB    PREP_LOAD_IMAGE, 1'''
    return code, data


def filter_case(group, name, is_dir=0, ctx="CTX_LOAD_ROM"):
    words = ", ".join(f"0x{ord(c):04X}" for c in name) + ", 0"
    code = f'''                MOVE    TB_NAME, R8
                MOVE    {is_dir}, R9
                MOVE    {ctx}, R10
                MOVE    PCE_OPTM_G_{group}, R11
                RSUB    FILTER_FILES, 1'''
    return code, f"TB_NAME         .DW     {words}"


MUTANTS = [
    ("no_hdmi_filter_at_start", "                RSUB    LOAD_HDMI_FILTER, 1\n                MOVE    PCE_BRAM_AUTO, R8", "                MOVE    PCE_BRAM_AUTO, R8"),
    # V1.0: PCE_MAX_HI only chooses the text (the limit comes from the core)
    ("limit_hi_wrong", "PCE_MAX_HI      .EQU    0x0028", "PCE_MAX_HI      .EQU    0x0030"),
    ("limit_hi_p1", "PCE_MAX_HI      .EQU    0x0028", "PCE_MAX_HI      .EQU    0x0008"),
    ("limit_hi_one_less", "PCE_MAX_HI      .EQU    0x0028", "PCE_MAX_HI      .EQU    0x0027"),
    ("header_size_wrong", "PCE_HDR_LO      .EQU    0x0200", "PCE_HDR_LO      .EQU    0x0201"),
    ("no_header_case", "                CMP     PCE_HDR_LO, R0          ; exactly the limit + header\n                RBRA    _PLI_HOK, Z\n", ""),
    ("no_exact_limit", "                CMP     0, R0                   ; exactly the limit\n                RBRA    _PLI_HOK, Z\n", ""),
    ("any_low_word", "                CMP     0, R0                   ; exactly the limit\n", "                RBRA    _PLI_HOK, 1\n"),
    # V1.0: the HuCard memory of the core (PCE_HUCARD_MAX) and the text of R3
    ("limit_of_core_ignored", "_PLI_LIMIT      RSUB    PCE_HUCARD_MAX, 1       ; R8: the limit (high word)\n",
     "_PLI_LIMIT      MOVE    PCE_MAX_HI, R8\n"),
    ("limit_r3_everywhere", "_PLI_LIMIT      RSUB    PCE_HUCARD_MAX, 1       ; R8: the limit (high word)\n",
     "_PLI_LIMIT      MOVE    0x0008, R8\n"),
    ("hcmax_wrong_device", "                MOVE    PCE_HCMAX_DEV, @R0\n", "                MOVE    0x0108, @R0\n"),
    ("hcmax_dev_id", "PCE_HCMAX_DEV   .EQU    0x0109", "PCE_HCMAX_DEV   .EQU    0x010A"),
    ("hcmax_devsel_lost", "                MOVE    SP, R8\n                RSUB    RESTORE_DEVSEL, 1\n                ADD     2, SP\n                MOVE    R1, R8\n",
     "                ADD     2, SP\n                MOVE    R1, R8\n"),
    ("hcmax_result_lost", "                ADD     2, SP\n                MOVE    R1, R8\n", "                ADD     2, SP\n"),
    ("hcmax_size_clobbered", "PCE_HUCARD_MAX  INCRB\n", "PCE_HUCARD_MAX  XOR     R1, R1\n                INCRB\n"),
    ("r6_text_on_r3", "                MOVE    PCE_S_TOO_BIG_R3, R9\n", ""),
    ("text_choice_inverted", "                RBRA    _PLI_BIG1, Z\n", "                RBRA    _PLI_BIG1, !Z\n"),
    ("r3_text_everywhere", "                CMP     PCE_MAX_HI, R8          ; not the 2.5 MB of R6: R3\n                RBRA    _PLI_BIG1, Z\n", ""),
    ("hi_signed", "                RBRA    _PLI_HOK, N             ; high word below the limit\n",
     "                RBRA    _PLI_HOK, V             ; high word below the limit\n"),
    ("empty_accepted", "                RBRA    _PLI_EMPTY, Z\n", "                NOP\n"),
    ("other_context_checked", "                CMP     CTX_LOAD_ROM, R9\n                RBRA    _PLI_OK, !Z\n", ""),
    ("filter_bin_missing", "                MOVE    PCE_EXT_BIN, R9\n", "                MOVE    PCE_EXT_PCE, R9\n"),
    ("filter_pce_missing", "                MOVE    PCE_EXT_PCE, R9         ; HuCard: .PCE or .BIN\n                RSUB    M2M$CHK_EXT, 1\n                RBRA    _FF_SHOW, C\n", ""),
    ("filter_sgx_wrong_ext", "                MOVE    PCE_EXT_SGX, R9\n", "                MOVE    PCE_EXT_PCE, R9\n"),
    ("filter_hucard_not_checked", "                CMP     PCE_OPTM_G_HUCARD, R11\n                RBRA    _FF_SHOW, !Z\n", ""),
    ("filter_folders", "                CMP     1, R9                   ; do not filter directories\n                RBRA    _FF_SHOW, Z\n", ""),
    ("eject_without_carry", "                RSUB    CRTROM_M_UNLD, 1\n#ifdef PCE_CD\n",
     "                RSUB    CRTROM_M_UNLD, 1\n                AND     0xFFFB, SR\n                RET\n#ifdef PCE_CD\n"),
    ("eject_missing", "                RSUB    CRTROM_M_UNLD, 1\n#ifdef PCE_CD\n", "#ifdef PCE_CD\n"),
    # P2B
    ("no_bram_auto", "                XOR     R9, R9                  ; R9: its argument: drive 0\n                RSUB    SC$SESSION, 1\n", ""),
    ("bram_auto_other_routine", "                MOVE    PCE_BRAM_AUTO, R8       ; R8: routine of the session",
     "                MOVE    PCE_BRAM_DIR, R8"),
    # P3
    ("no_mb128_auto", "                MOVE    PCE_BRAM_AUTO, R8\n                MOVE    1, R9                   ; drive 1: the MB128 file\n                RSUB    SC$SESSION, 1\n", ""),
    ("mb128_auto_drive0", "                MOVE    1, R9                   ; drive 1: the MB128 file\n", "                XOR     R9, R9\n"),
    ("mb128_line_not_checked", "_PLI_BRAM       CMP     PCE_OPTM_G_MB128_FILE, R10\n                RBRA    _PLI_MB128, Z\n", "_PLI_BRAM       NOP\n"),
    ("mb128_line_is_bram", "_PLI_BRAM       CMP     PCE_OPTM_G_MB128_FILE, R10\n", "_PLI_BRAM       CMP     PCE_OPTM_G_BRAM, R10\n"),
    ("mb128_hi_ignored", "                CMP     PCE_MB128_HI, @R1       ; high word of the size: 2\n                RBRA    _PLI_MSIZE, !Z\n", ""),
    ("mb128_hi_value", "PCE_MB128_HI    .EQU    0x0002", "PCE_MB128_HI    .EQU    0x0001"),
    ("mb128_lo_ignored", "                CMP     0, @R0                  ; low word: 0\n                RBRA    _PLI_OK, Z\n", "                RBRA    _PLI_OK, 1\n"),
    ("mb128_wrong_message", "                MOVE    PCE_S_MB128_SIZE, R9\n", "                MOVE    PCE_S_BRAM_SIZE, R9\n"),
    ("bram_size_not_checked", "                CMP     CTX_MOUNT_DISKIMG, R9   ; backup RAM file?\n                RBRA    _PLI_BRAM, Z\n", ""),
    ("bram_any_low_word", "                CMP     PCE_BRAM_SIZE, @R0      ; low word: 2048\n                RBRA    _PLI_OK, Z\n",
     "                RBRA    _PLI_OK, 1\n"),
    ("bram_high_word_ignored", "                CMP     0, @R1                  ; high word of the size: 0\n                RBRA    _PLI_BSIZE, !Z\n", ""),
    ("bram_size_1k", "PCE_BRAM_SIZE   .EQU    0x0800", "PCE_BRAM_SIZE   .EQU    0x0400"),
    ("bram_wrong_message", "                MOVE    PCE_S_BRAM_SIZE, R9\n", "                MOVE    PCE_S_EMPTY, R9\n"),
    ("filter_sav_missing", "                MOVE    PCE_EXT_SAV, R9         ; backup RAM file: .SAV\n                CMP     CTX_MOUNT_DISKIMG, R10\n                RBRA    _FF_CHECK, Z\n", ""),
    ("filter_sav_wrong_ext", "                MOVE    PCE_EXT_SAV, R9         ; backup RAM file: .SAV\n", "                MOVE    PCE_EXT_PCE, R9\n"),
]
# CD1 S3: the line CD-ROM (only with PCE_CD; V1.0 has none of this code)
CD_MUTANTS = [
    ("filter_cue_missing", "                MOVE    PCE_EXT_CUE, R9         ; CD1: a disc\n                CMP     PCE_OPTM_G_CDROM, R11\n                RBRA    _FF_CHECK, Z\n", ""),
    ("filter_cue_wrong_ext", "                MOVE    PCE_EXT_CUE, R9         ; CD1: a disc\n", "                MOVE    PCE_EXT_BIN, R9\n"),
    ("cd_line_not_checked", "                CMP     PCE_OPTM_G_CDROM, R10   ; CD1: a disc?\n                RBRA    _PLI_HUCARD, !Z\n", ""),
    ("cd_line_is_hucard", "                CMP     PCE_OPTM_G_CDROM, R10   ; CD1: a disc?\n", "                CMP     PCE_OPTM_G_HUCARD, R10\n"),
    ("cd_mount_missing", "                RSUB    CD_MOUNT, 1             ; R8: 0xFFFF or 1, R9: message\n", "                XOR     R8, R8\n"),
    ("cd_mount_result_lost", "                RSUB    CD_MOUNT, 1             ; R8: 0xFFFF or 1, R9: message\n                RBRA    _PLI_RET, 1\n",
     "                RSUB    CD_MOUNT, 1             ; R8: 0xFFFF or 1, R9: message\n                RBRA    _PLI_OK, 1\n"),
    ("cd_off_missing", "                RSUB    CD_OFF, 1               ; CD1: a HuCard, no CD-ROM\n", "                NOP\n"),
    ("cd_off_for_any_ok", "                RSUB    CD_OFF, 1               ; CD1: a HuCard, no CD-ROM\n#endif\n_PLI_OK         XOR     R8, R8",
     "                NOP\n#endif\n_PLI_OK         RSUB    CD_OFF, 1\n                XOR     R8, R8"),
    ("cd_off_before_check", "_PLI_HUCARD     MOVE    R8, R0\n", "_PLI_HUCARD     RSUB    CD_OFF, 1\n                MOVE    R8, R0\n"),
    ("unload_cd_is_hucard", "                CMP     PCE_CR_CD, R8\n", "                CMP     PCE_CR_SGX, R8\n"),
    ("unload_cd_not_checked", "                CMP     PCE_CR_CD, R8\n                RBRA    _UC_CD, Z\n", "                NOP\n"),
    ("unload_cd_also_unld", "_UC_CD          RSUB    CD_EJECTL, 1\n", "_UC_CD          RSUB    CRTROM_M_UNLD, 1\n                RSUB    CD_EJECTL, 1\n"),
    ("unload_cd_no_carry", "_UC_CD          RSUB    CD_EJECTL, 1\n#endif\n_UC_RET         OR      0x0004, SR              ; Carry = 1\n",
     "_UC_CD          RSUB    CD_EJECTL, 1\n                AND     0xFFFB, SR\n                RET\n#endif\n_UC_RET         OR      0x0004, SR              ; Carry = 1\n"),
]
if CD:
    MUTANTS += CD_MUTANTS


def run_all(mutant=None):
    # PREP_START: the saved HDMI filter is applied, then PCE_BRAM_AUTO runs in a menu session
    r = run_case("                RSUB    PREP_START, 1", "", mutant)
    check(r is not None and r[0] == 0 and r[1] == 0 and [t for t, _ in r[3]] == ["H", "S", "a", "S", "a"]
          and r[3][1][1] == r[4]["auto"] and r[3][2][1] == 0 and r[3][3][1] == r[4]["auto"] and r[3][4][1] == 1,
          "PREP_START: LOAD_HDMI_FILTER, then SC$SESSION with PCE_BRAM_AUTO for drive 0 and for drive 1 (P3), R8 = R9 = 0")
    # PREP_LOAD_IMAGE: sizes around the limits, for both HuCard lines, on both boards (V1.0: the
    # limit of the core and the text of the board; the device selection of the caller kept)
    for board, (hcmax, sizes, bigtext) in BOARDS.items():
        for g in ("HUCARD", "SGX"):
            for size, ok in sizes:
                r = run_case(*size_case(g, size), mutant, board=board)
                if r is None:
                    check(False, f"PREP_LOAD_IMAGE {board} {g} {size:#x}: the testbed did not finish")
                    continue
                r8, r9, c, log, addr = r
                good = (r8 == 0 and r9 == 0) if ok else (r8 == 1 and r9 == addr["empty" if size == 0 else bigtext])
                good = good and [t for t, _ in log] == (["O"] if ok and CD else [])   # S3: CD_OFF for an accepted card
                good = good and addr["dev"] == [DEV0, WIN0]
                check(good, f"PREP_LOAD_IMAGE {board} {g:6s} {size:#10x} bytes: {'accepted' + (', CD_OFF' if CD else '') if ok else 'rejected'}"
                            f"{'' if ok or size == 0 else ' (' + bigtext + ')'} (R8 {r8}, R9 {r9:04X}, log {log}, devsel {addr['dev']})")
    r = run_case(*size_case("HUCARD", 0x400000, CTX_OTHER), mutant)   # 4 MB: above the limit
    check(r is not None and r[0] == 0 and not r[3], "PREP_LOAD_IMAGE: other contexts are not checked (no CD_OFF)")
    # V1.0 (no PCE_CD): the group id of the line CD-ROM of CD1 is no special line: a file there
    # gets the HuCard size rule and nothing is called (no CD_MOUNT, no CD_OFF)
    if not CD:
        for size, ok in ((0x1C0, True), (0x400000, False)):
            r = run_case(*size_case("CDROM", size), mutant, mres=(1, 0x4321))
            good = r is not None and not r[3] and ((r[0], r[1]) == (0, 0) if ok else (r[0], r[1]) == (1, r[4]["big"]))
            check(good, f"V1.0: PREP_LOAD_IMAGE, the group of CD1's line CD-ROM, {size:#x} bytes: the HuCard rule, no CD_MOUNT"
                  + (f" (got {r[:2]}, log {r[3]})" if r else ""))
    # S3: the line CD-ROM: CD_MOUNT gets the file handle, its R8 and R9 are returned as they are
    # (0xFFFF: handled; 1 and the message), whatever the size of the .cue; no CD_OFF
    for mres, size in (((0xFFFF, 0), 0x1C0), ((1, 0x4321), 0x1C0), ((0xFFFF, 0), 0x400000), ((1, 0x1234), 0)) if CD else ():
        r = run_case(*size_case("CDROM", size), mutant, mres=mres)
        good = (r is not None and (r[0], r[1]) == mres and len(r[3]) == 1 and r[3][0][0] == "M"
                and r[3][0][1] == r[4]["fdh"])
        check(good, f"PREP_LOAD_IMAGE CD-ROM {size:#x} bytes: CD_MOUNT(the file handle) returns {mres[0]:04X} {mres[1]:04X}"
              + (f" (got {r[:2]}, log {r[3]})" if r else ""))
    for ctx, what in (("CTX_MOUNT_DISKIMG", "the context of mounting"), (CTX_OTHER, "another context")) if CD else ():
        r = run_case(*size_case("CDROM", 0x800, ctx), mutant, mres=(1, 0x4321))
        check(r is not None and not r[3], f"PREP_LOAD_IMAGE CD-ROM group in {what}: no CD_MOUNT, no CD_OFF")
    # P2B: PREP_LOAD_IMAGE, backup RAM files: exactly 2048 bytes
    for size, ok in BRAM_SIZES:
        r = run_case(*size_case("BRAM", size, "CTX_MOUNT_DISKIMG"), mutant)
        if r is None:
            check(False, f"PREP_LOAD_IMAGE backup RAM {size:#x}: the testbed did not finish")
            continue
        r8, r9, c, log, addr = r
        good = (r8 == 0 and r9 == 0) if ok else (r8 == 1 and r9 == addr["bram"])
        check(good, f"PREP_LOAD_IMAGE backup RAM file {size:#10x} bytes: {'accepted' if ok else 'rejected'} (R8 {r8}, R9 {r9:04X})")
    # P3: PREP_LOAD_IMAGE, MB128 files (the line MB128 file): exactly 131072 bytes
    for size, ok in MB128_SIZES:
        r = run_case(*size_case("MB128_FILE", size, "CTX_MOUNT_DISKIMG"), mutant)
        if r is None:
            check(False, f"PREP_LOAD_IMAGE MB128 {size:#x}: the testbed did not finish")
            continue
        r8, r9, c, log, addr = r
        good = (r8 == 0 and r9 == 0) if ok else (r8 == 1 and r9 == addr["mb128"])
        check(good, f"PREP_LOAD_IMAGE MB128 file {size:#10x} bytes: {'accepted' if ok else 'rejected'} (R8 {r8}, R9 {r9:04X})")
    # P3: the backup RAM line refuses an MB128 file; R10 = 0 (VD_NEXT_DISK) means the backup RAM rule
    for grp, size, ok, what in (("BRAM", 0x20000, False, "backup RAM line, 131072 bytes"),
                                (0, 0x800, True, "R10 = 0, 2048 bytes"), (0, 0x20000, False, "R10 = 0, 131072 bytes")):
        r = run_case(*size_case(grp, size, "CTX_MOUNT_DISKIMG"), mutant)
        good = r is not None and ((r[0] == 0 and r[1] == 0) if ok else (r[0] == 1 and r[1] == r[4]["bram"]))
        check(good, f"PREP_LOAD_IMAGE {what}: {'accepted' if ok else 'rejected as a backup RAM file'}")
    # FILTER_FILES: the extensions of the line, folders, other contexts
    for g, exts in GROUPS.items():
        for name in ["GAME" + e for e in EXTS] + ["GAME.TXT", "GAMEPCE", "GAME.PC"]:
            hidden = 0 if any(name == "GAME" + e for e in exts) else 1
            r = run_case(*filter_case(g, name), mutant)
            check(r is not None and r[0] == hidden and r[1] == 0, f"FILTER_FILES {g:6s} {name:9s}: {'hidden' if hidden else 'shown'}")
        r = run_case(*filter_case(g, "SUBFOLDER", 1), mutant)
        check(r is not None and r[0] == 0 and r[1] == 1, f"FILTER_FILES {g:6s}: folders are shown")
        r = run_case(*filter_case(g, "GAME.TXT", 0, CTX_OTHER), mutant)
        check(r is not None and r[0] == 0, f"FILTER_FILES {g:6s}: other contexts are not filtered")
    # P2B: FILTER_FILES, the context of mounting (the backup RAM file): *.SAV and folders only
    for name in ["BRAM.SAV", "GAME.SAV", "A.SAV", "BRAM.SAV.BAK", "BRAM.SA", "BRAMSAV", "GAME.PCE", "GAME.SGX", "GAME.TXT"]:
        hidden = 0 if name.endswith(".SAV") else 1
        r = run_case(*filter_case("BRAM", name, 0, "CTX_MOUNT_DISKIMG"), mutant)
        check(r is not None and r[0] == hidden and r[1] == 0, f"FILTER_FILES backup RAM {name:12s}: {'hidden' if hidden else 'shown'}")
    r = run_case(*filter_case("BRAM", "SAVES", 1, "CTX_MOUNT_DISKIMG"), mutant)
    check(r is not None and r[0] == 0 and r[1] == 1, "FILTER_FILES backup RAM: folders are shown")
    # a line that is no HuCard line (not in the menu today): its files are not filtered
    r = run_case(*filter_case("PAUSE", "GAME.TXT"), mutant)
    check(r is not None and r[0] == 0 and r[1] == 0, "FILTER_FILES other line GAME.TXT: shown")
    # V1.0 (no PCE_CD): the group id of CD1's line CD-ROM is such a line: no *.CUE filter
    for name in ("GAME.CUE", "GAME.TXT") if not CD else ():
        r = run_case(*filter_case("CDROM", name), mutant)
        check(r is not None and r[0] == 0 and r[1] == 0, f"V1.0: FILTER_FILES, the group of CD1's line CD-ROM, {name}: shown")
    # UNLOAD_CRTROM: Space ejects both HuCards; S3: on the line CD-ROM the disc (CD_EJECTL)
    # (V1.0 without PCE_CD: there is no id 2; were there one, it would get CRTROM_M_UNLD)
    for crt_id in range(3):
        r = run_case(f"                MOVE    {crt_id}, R8\n                MOVE    0x1234, R9\n                RSUB    UNLOAD_CRTROM, 1", "", mutant)
        cd_id = CD and crt_id == 2
        exp = [("E", crt_id)] if cd_id else [("U", crt_id)]
        check(r is not None and r[2] and r[3] == exp and r[0] == crt_id and r[1] == 0x1234,
              f"UNLOAD_CRTROM id {crt_id}: {'CD_EJECTL' if cd_id else 'CRTROM_M_UNLD'} (Carry = 1, R8 and R9 kept)")


def instruction_counts():
    """QNICE instructions per callback (the emulator counts instructions in its cycle
    counter), without the testbed: the call setup (MOVEs, RSUB) is included."""
    base = run_case("")[4]["ins"]
    cases = [
        ("PREP_START (LOAD_HDMI_FILTER and SC$SESSION stubbed)", ("                RSUB    PREP_START, 1", "")),
        ("PREP_LOAD_IMAGE backup RAM file 2048 bytes: accepted", size_case("BRAM", 0x800, "CTX_MOUNT_DISKIMG")),
        ("PREP_LOAD_IMAGE backup RAM file 2047 bytes: rejected", size_case("BRAM", 0x7FF, "CTX_MOUNT_DISKIMG")),
        ("PREP_LOAD_IMAGE backup RAM file 64 KB + 2048: rejected", size_case("BRAM", 0x10800, "CTX_MOUNT_DISKIMG")),
        ("PREP_LOAD_IMAGE MB128 file 131072 bytes: accepted (P3)", size_case("MB128_FILE", 0x20000, "CTX_MOUNT_DISKIMG")),
        ("PREP_LOAD_IMAGE MB128 file 131073 bytes: rejected (P3)", size_case("MB128_FILE", 0x20001, "CTX_MOUNT_DISKIMG")),
        ("FILTER_FILES backup RAM BRAM.SAV: shown", filter_case("BRAM", "BRAM.SAV", 0, "CTX_MOUNT_DISKIMG")),
        ("FILTER_FILES backup RAM GAME.PCE: hidden", filter_case("BRAM", "GAME.PCE", 0, "CTX_MOUNT_DISKIMG")),
        ("PREP_LOAD_IMAGE HuCard 512 KB: accepted", size_case("HUCARD", 0x80000)),
        ("PREP_LOAD_IMAGE HuCard 512 KB + header: accepted", size_case("HUCARD", 0x80200)),
        ("PREP_LOAD_IMAGE HuCard 2.5 MB: accepted", size_case("HUCARD", 0x280000)),
        ("PREP_LOAD_IMAGE HuCard 2.5 MB + header: accepted", size_case("HUCARD", 0x280200)),
        ("PREP_LOAD_IMAGE HuCard 2.5 MB + header + 1: too big", size_case("HUCARD", 0x280201)),
        ("PREP_LOAD_IMAGE HuCard 3 MB: too big", size_case("HUCARD", 0x300000)),
        ("PREP_LOAD_IMAGE SGX 0 bytes: empty", size_case("SGX", 0)),
        ("R3: PREP_LOAD_IMAGE HuCard 256 KB: accepted", size_case("HUCARD", 0x40000) + ("R3",)),
        ("R3: PREP_LOAD_IMAGE HuCard 512 KB: accepted", size_case("HUCARD", 0x80000) + ("R3",)),
        ("R3: PREP_LOAD_IMAGE HuCard 512 KB + header: accepted", size_case("HUCARD", 0x80200) + ("R3",)),
        ("R3: PREP_LOAD_IMAGE HuCard 512 KB + header + 1: too big (R3 text)", size_case("HUCARD", 0x80201) + ("R3",)),
        ("R3: PREP_LOAD_IMAGE HuCard 2.5 MB: too big (R3 text)", size_case("HUCARD", 0x280000) + ("R3",)),
        ("FILTER_FILES HuCard GAME.PCE: shown", filter_case("HUCARD", "GAME.PCE")),
        ("FILTER_FILES HuCard GAME.BIN: shown", filter_case("HUCARD", "GAME.BIN")),
        ("FILTER_FILES HuCard GAME.TXT: hidden", filter_case("HUCARD", "GAME.TXT")),
        ("FILTER_FILES SGX LONGER_NAME_OF_A_GAME.SGX: shown", filter_case("SGX", "LONGER_NAME_OF_A_GAME.SGX")),
        ("FILTER_FILES SGX folder: shown", filter_case("SGX", "SUBFOLDER", 1)),
        ("UNLOAD_CRTROM (CRTROM_M_UNLD stubbed)", ("                MOVE    0, R8\n                RSUB    UNLOAD_CRTROM, 1", "")),
    ]
    if CD:
        cases += [
            ("UNLOAD_CRTROM CD-ROM (CD_EJECTL stubbed, S3)", ("                MOVE    2, R8\n                RSUB    UNLOAD_CRTROM, 1", "")),
            ("PREP_LOAD_IMAGE CD-ROM (CD_MOUNT stubbed, S3)", size_case("CDROM", 0x1C0)),
            ("FILTER_FILES CD-ROM GAME.CUE: shown (S3)", filter_case("CDROM", "GAME.CUE")),
            ("FILTER_FILES CD-ROM GAME (TRACK 01).BIN: hidden (S3)", filter_case("CDROM", "GAME (TRACK 01).BIN")),
        ]
    # V1.0: TB_WINDOW (an RSUB in place of the one MOVE of the real Shell), with the device of the
    # HuCard limit selected: its cost beyond that MOVE
    win = run_case("                MOVE    TB_DEV, R0\n                MOVE    0x%04X, @R0\n"
                   "                RSUB    TB_WINDOW, 1" % HCMAX_DEV)[4]["ins"] - base - 2 - 1
    print(f"QNICE instructions per callback (testbed overhead of {base} removed; a HuCard size check includes "
          f"TB_WINDOW, {win} instructions more than the MOVE of the real Shell):")
    for name, c in cases:
        code, data = c[0], c[1]
        board = c[2] if len(c) > 2 else "R6"
        print(f"  {run_case(code, data, board=board)[4]['ins'] - base:5d}  {name}")


def main():
    global ERRORS, QUIET
    if not os.path.exists(os.path.join(ROMDIR, "osm_const.asm")):
        sys.exit("run ../make_rom.sh first (osm_const.asm)")
    print("V1.0: the CD paths of CD1 " + ("are tested (PCE_CD)" if CD else "are not built (no PCE_CD)"))
    run_all()
    if ERRORS:
        print(f"RESULT: FAIL ({len(ERRORS)})")
        return 1
    instruction_counts()
    QUIET = True
    missed = []
    print("mutants (each must make the test fail):")
    for m in MUTANTS:
        ERRORS = []
        run_all(m)
        print(f"  {'ok  ' if ERRORS else 'FAIL'}  {m[0]}" + (f": caught by: {ERRORS[0].splitlines()[0]}" if ERRORS else ": not caught"))
        if not ERRORS:
            missed.append(m[0])
    ERRORS = [f"mutant {n} not caught" for n in missed]
    print("RESULT: PASS" if not ERRORS else f"RESULT: FAIL ({len(ERRORS)})")
    return 0 if not ERRORS else 1


if __name__ == "__main__":
    sys.exit(main())
