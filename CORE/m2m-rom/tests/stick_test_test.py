#!/usr/bin/env python3
"""
padkit: headless test of the stick test screen (stick_test.asm) in the QNICE
emulator.

The testbed takes stick_test.asm as it is, with five names pointed at its own
memory: the register (PT_REGS), the two planes of the VRAM (PT_VRAM_C,
PT_VRAM_A), the device and window selectors and the CSR. Stubs stand in for
the Shell: FRAME_FULLSCR clears the planes, SCR$PRINTSTRXY writes into them,
M2M$GET_SETTING reads the settings of the case, HANDLE_IO counts the turns of
the loop (it logs the CSR and register 7, can change the words of the
register, the keys too, at a given turn, and calls PT_CORE_IO, as a core's
HANDLE_CORE_IO does), KEYB$GETKEY gives the keys of the case, one per turn
from a given turn on. Two hooks, the only other change to the code, log the
state when PT_CORE_IO and _PT_SETTLE run. The part of the core comes from the
case: PT_KEYCOUNT (0 to 12 keys), the key lists and the names of the buttons.

The screen that the code leaves in the planes (characters and reversed cells)
is compared with a model of the layout, cell by cell: one page with the KEYS
block under PORT 2 on 40 x 30 (the Lynx: 5 keys), 40 x 33 (8 keys) and 40 x
37 (12 keys); two pages on 32 x 24 (the SMS: 1, 3, 5 and 12 keys), 32 x 28
(the PC Engine: 3 and 8 keys) and 40 x 32 (8 keys), ending on either page
after F1 presses; one page without the block (no keys); with the OSM moved,
and the KEYS block drawn alone from row 3 (_PT_KSTATIC, _PT_KDRAW) with 3, 5
and 8 keys. Rows below the screen must stay untouched. Also checked: only
Run/Stop and Help close the screen, from either page (the other keys of the
Shell come first in the cases), and F1 switches the pages only when there are
two; the register (test on during the screen, off after); the CSR at each
turn: the joystick bits on, the keyboard bit on while the KEYS block shows and
as before while it does not; register 7 equal to the CSR at each turn
(PT_CORE_IO); the order: the test on before the CSR bits (in the source),
PT_CORE_IO never sees a bit of the screen with the test off; when the page of
the keys is left, the keyboard bit as before in the CSR and in register 7,
then a wait; at the end the CSR as before and in register 7, then the wait of
three ticks of IO$CYC_MID or more with the test still on, then the test off;
the device selection (restored); the names from the lists of the menu (up to
11 characters). Then each mutant of the code must make a check fail.

First the source itself: no .EQU whose value is a symbol in the files of the
screen (qasm assembles it as 0xFFFF, without a warning: the P4B screen read the
Shell ROM on hardware), M2M$RAMROM_DATA and the CSR bits of the framework are
the numbers that stick_test.asm writes, and the real source (without the
memory of the testbed) assembles PT_REGS, PT_VRAM_C and PT_VRAM_A as 0x7000.

Instruction counts (the emulator's cycle counter counts instructions): one
redraw of a port (_PT_DRAW), one poll without and with changes (_PT_POLL),
the KEYS block (_PT_KSTATIC and _PT_KDRAW with 3, 5 and 8 keys, a poll with
only the keys changed, a poll without change with the block), a switch of the
pages each way (_PT_F1 without the wait, then the first poll of the page;
the stub of FRAME_FULLSCR on its own), the whole screen without and with the
KEYS block (PT_RUN, without the wait) and the wait. The deepest stack the
screen uses: a sentinel below the stack, with the stubs of the Shell.

Usage:  python3 stick_test_test.py [--mutants] [-q]
        (ends with "RESULT: PASS")
Files:  stick_test.asm and stick_test_vars.asm next to this file or one
        folder up (a core: CORE/m2m-rom/tests/ and CORE/m2m-rom/); the QNICE
        tools and M2M/rom of the core (CORE/../M2M), or of the folder given
        in PADKIT_M2M (in padkit: ../Lynx-MEGA65/M2M by default).

Paolo Pisati, 2026, GPL v3
"""

import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def first(paths):
    for p in paths:
        if os.path.exists(p):
            return os.path.abspath(p)
    sys.exit("not found: " + " or ".join(paths))


SRC = first([os.path.join(HERE, "stick_test.asm"), os.path.join(HERE, "..", "stick_test.asm")])
VARS = os.path.join(os.path.dirname(SRC), "stick_test_vars.asm")
M2M = os.environ.get("PADKIT_M2M") or first([os.path.join(HERE, "..", "..", "..", "M2M", "rom", "sysdef.asm"),
                                              os.path.join(HERE, "..", "..", "Lynx-MEGA65", "M2M", "rom",
                                                           "sysdef.asm")])
if M2M.endswith("sysdef.asm"):
    M2M = os.path.dirname(os.path.dirname(M2M))
QNICE = os.path.join(M2M, "QNICE")
ASM = os.path.join(QNICE, "assembler", "asm")
EMU = os.path.join(QNICE, "emulator", "qnice")
MONITOR = os.path.join(QNICE, "monitor", "monitor.out")

ERRORS = []
QUIET = False
COUNTS = {}
GOT = {}

TB_REGS, TB_CHARS, TB_ATTR = 0xD000, 0xD100, 0xD800      # fixed memory of the testbed
STD, INV = 0x0B, 0x8B                                     # M2M$SA_COL_STD(_INV)

TYPE_NAMES = ["1 button", "2 buttons C64 style", "3 buttons C64 style", "5 buttons C64 style",
              "2 buttons Amiga style", "3 buttons Amiga style", "1 button", "1 button"]
TYPE_BTNS = [0x01, 0x03, 0x07, 0x1F, 0x03, 0x07, 0x01, 0x01]
BOXES = ["[Fire  ]", "[B2    ]", "[B3    ]", "[Select]", "[Start ]"]
CLASSES = {0: "-", 1: "pulled up", 2: "open", 3: "-"}
ENTRIES = ["A", "B", "Option 1", "Option 2", "Pause", "Nothing"]
# the Keys lists of the testbed: the 13 keys of the Lynx (the one-letter names with a trailing
# space, as in its menu), then a name longer than a box (cut to 6 characters)
KEY_ENTRIES = ["Z ", "X ", "C ", "V ", "A ", "S ", "D ", "Q ", "W ", "1 ", "2 ", "Space", "Return",
               "Restore"]
KN = len(KEY_ENTRIES)
KFIRST = 32                                               # the first line of the first Keys list
KEY_BTNS = ["A", "B", "Option 1", "Option 2", "Pause"]   # PT_KEYBTNS of the testbed (5 keys)
LYNX_KSEL = (1, 0, 9, 10, 12)                             # X, Z, 1, 2, Return: the Lynx's defaults
ROW_KEYS, ROW_FOOT, ROW_KFOOT, KEYS_DY = 21, 21, 28, 30
ROW_KPAGE = 3                                             # the page of the keys
FOOT = "Run/Stop: back to the menu"
F1_KEYS, F1_STICKS = "F1: keys", "F1: sticks"
NAME_MAX = 11                                             # PT_NAME_SIZE - 1
STACK_LOW = 0xFAE0                                        # the sentinel below the stack (0xFEE0)


def sysdef_equs(path):
    return {m.group(1): int(m.group(2), 16)
            for m in re.finditer(r"^(\S+)\s+\.EQU\s+0x([0-9A-Fa-f]+)", open(path).read(), re.M)}


SYSDEF = sysdef_equs(os.path.join(M2M, "rom", "sysdef.asm"))
KEY = {n[8:]: v for n, v in SYSDEF.items() if n.startswith("M2M$KEY_")}
KEYNAME = {v: n for n, v in KEY.items()}


def check(ok, what):
    if not QUIET:
        print(("  ok    " if ok else "  FAIL  ") + what)
    if not ok:
        ERRORS.append(what)


def stat(pad=0, c9=0, c5=0, i9=0, i5=0):
    return pad | c9 << 9 | c5 << 11 | i9 << 13 | i5 << 14


def bits(*names):
    pos = dict(up=0, down=1, left=2, right=3, fire=4, b2=5, b3=6, select=7, start=8)
    return sum(1 << pos[n] for n in names)


# the menu of the testbed: a headline, the lists of Fire, B2, B3, Select and Start, six entries
# each (lines 1-6, 7-12, ...), a headline, the Keys lists of the case (lines 32-45, 46-59, ...),
# a last line
def kcounts_of(case):
    return case.get("kcounts", (KN,) * 5)


def menu_lines(case):
    return (["Controls"] + list(case.get("entries", ENTRIES)) * 5 + ["Keys"] + KEY_ENTRIES * len(kcounts_of(case))
            + ["Back"])


def lists(counts=(6, 6, 6, 6, 6)):
    return [(1 + 6 * k, counts[k]) for k in range(5)]


def klists(kcounts=(KN,) * 5):
    return [(KFIRST + KN * k, kcounts[k]) for k in range(len(kcounts))]


def words(text):
    out = []
    for line in text:
        out += [ord(c) for c in " " + line] + [0x5C, 0x6E]
    return out + [0]


# the three windows of stick_test.asm, all M2M$RAMROM_DATA (0x7000), as the testbed gives each
# its own memory
def WINDOWS(regs, chars, attr):
    return [("PT_REGS         .EQU    0x7000", f"PT_REGS         .EQU    0x{regs:04X}"),
            ("PT_VRAM_C       .EQU    0x7000", f"PT_VRAM_C       .EQU    0x{chars:04X}"),
            ("PT_VRAM_A       .EQU    0x7000", f"PT_VRAM_A       .EQU    0x{attr:04X}")]


# the hooks: PT_CORE_IO logs the CSR and register 0 ("C") when it starts; _PT_SETTLE logs the CSR
# and register 0 ("W") and register 7 ("Y") when it starts and the ticks of IO$CYC_MID ("V") at
# its end
HOOKS = [("PT_CORE_IO      INCRB", "PT_CORE_IO      RSUB    TB_CIO, 1\n                INCRB"),
         ("_PT_SETTLE      INCRB", "_PT_SETTLE      RSUB    TB_SET0, 1\n                INCRB"),
         ("_PT_SE_3        DECRB\n                RET",
          "_PT_SE_3        DECRB\n                RSUB    TB_SET1, 1\n                RET")]


def mutate_text(s, mutant):
    """a mutant: (name, old, new) or (name, [(old, new), ...])"""
    edits = [mutant[1:]] if len(mutant) == 3 and isinstance(mutant[1], str) else mutant[1]
    for old, new in edits:
        if s.count(old) != 1:
            sys.exit(f"mutant {mutant[0]}: the text is found {s.count(old)} times: {old!r}")
        s = s.replace(old, new)
    return s


def source(mutant=None, real=False):
    s = open(SRC).read()
    if mutant:
        s = mutate_text(s, mutant)
    repl = [] if real else WINDOWS(TB_REGS, TB_CHARS, TB_ATTR)
    for a, b in repl:
        if s.count(a) != 1:
            sys.exit("stick_test.asm: not found once: " + a)
        s = s.replace(a, b)
    s = s.replace("M2M$RAMROM_DEV", "TB_DEV").replace("M2M$RAMROM_4KWIN", "TB_WIN")
    s = s.replace("M2M$CSR,", "TB_CSR,")
    if not real:
        for a, b in HOOKS:
            if s.count(a) == 1:
                s = s.replace(a, b)
            elif not mutant:
                sys.exit("stick_test.asm: the place of a hook is not found once: " + a.splitlines()[0])
    return s


STUBS = '''
; the Shell, as stubs
SCR$OSM_M_ON    MOVE    R8, @--SP               ; "M"
                MOVE    0x004D, R8
                RBRA    _TB_LOGR, 1
SCR$OSM_OFF     MOVE    R8, @--SP               ; "O"
                MOVE    0x004F, R8
                RBRA    _TB_LOGR, 1
OPTM_SHOW       MOVE    R8, @--SP               ; "S": the menu is drawn again
                MOVE    0x0053, R8
                RBRA    _TB_LOGR, 1
SCR$OSM_O_ON    MOVE    R8, @--SP               ; "P"
                MOVE    0x0050, R8
                RBRA    _TB_LOGR, 1
_TB_LOGR        MOVE    R9, @--SP
                XOR     R9, R9
                RSUB    TB_LOG1, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET

FRAME_FULLSCR   INCRB                           ; "F": both planes cleared
                MOVE    TB_CHARS, R0
                MOVE    TB_ATTR, R1
                MOVE    TB_CELLS, R2
                MOVE    @R2, R2
_TB_FF          MOVE    0, @R0++
                MOVE    M2M$SA_COL_STD, @R1++
                SUB     1, R2
                RBRA    _TB_FF, !Z
                DECRB
                MOVE    R8, @--SP
                MOVE    0x0046, R8
                RBRA    _TB_LOGR, 1

SCR$PRINTSTRXY  MOVE    R8, @--SP               ; string R8 at x R9, y R10
                MOVE    R9, @--SP
                MOVE    R10, @--SP
                MOVE    R11, @--SP
                INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    R10, R8
                MOVE    SCR$SYS_DX, R9
                MOVE    @R9, R9
                SYSCALL(mulu, 1)
                ADD     R1, R10
                ADD     TB_CHARS, R10
_TB_PS1         MOVE    @R0++, R2
                RBRA    _TB_PS2, Z
                MOVE    R2, @R10++
                RBRA    _TB_PS1, 1
_TB_PS2         DECRB
                MOVE    @SP++, R11
                MOVE    @SP++, R10
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET

SAVE_DEVSEL     INCRB
                MOVE    R8, R1
                MOVE    TB_DEV, R0
                MOVE    @R0, @R1++
                MOVE    TB_WIN, R0
                MOVE    @R0, @R1
                DECRB
                RET
RESTORE_DEVSEL  INCRB
                MOVE    R8, R1
                MOVE    TB_DEV, R0
                MOVE    @R1++, @R0
                MOVE    TB_WIN, R0
                MOVE    @R1, @R0
                DECRB
                RET

M2M$GET_SETTING INCRB
                MOVE    TB_SETTINGS, R0
                ADD     R8, R0
                MOVE    @R0, R9
                DECRB
                RET

; a turn of the loop: the first logs register 0, register 7 and the CSR ("T",
; "J", "K"); each logs the CSR with register 0 in bit 15 and register 7 ("Q",
; "R"); at turn TB_CHG_AT the words of TB_NEW go to the register (words 1 to 6
; and the keys, word 8); then PT_CORE_IO, as HANDLE_CORE_IO of a core. A
; screen still open at turn 100 ends the testbed (without "END").
HANDLE_IO       MOVE    R8, @--SP
                MOVE    R9, @--SP
                INCRB
                MOVE    TB_ITER, R0
                ADD     1, @R0
                MOVE    @R0, R1
                CMP     100, R1
                RBRA    _TB_HI0, N
                HALT
_TB_HI0         CMP     1, R1
                RBRA    _TB_HI1, !Z
                MOVE    0x0054, R8
                MOVE    TB_REGS, R9
                MOVE    @R9, R9
                RSUB    TB_LOG1, 1
                MOVE    0x004A, R8
                MOVE    TB_REGS, R9
                ADD     7, R9
                MOVE    @R9, R9
                RSUB    TB_LOG1, 1
                MOVE    0x004B, R8
                MOVE    TB_CSR, R9
                MOVE    @R9, R9
                RSUB    TB_LOG1, 1
_TB_HI1         MOVE    0x0051, R8
                RSUB    TB_CSR0, 1
                RSUB    TB_LOG1, 1
                MOVE    0x0052, R8
                MOVE    TB_REGS, R9
                ADD     7, R9
                MOVE    @R9, R9
                RSUB    TB_LOG1, 1
                MOVE    TB_CHG_AT, R2
                CMP     @R2, R1
                RBRA    _TB_HI3, !Z
                MOVE    TB_NEW, R2
                MOVE    TB_REGS, R3
                ADD     1, R3
                MOVE    6, R4
_TB_HI2         MOVE    @R2++, @R3++
                SUB     1, R4
                RBRA    _TB_HI2, !Z
                ADD     1, R3                   ; word 8: the keys
                MOVE    @R2, @R3
_TB_HI3         MOVE    TB_DEV, R2              ; PT_CORE_IO must keep the device
                MOVE    0x0042, @R2             ; and the window ("X" if not)
                MOVE    TB_WIN, R3
                MOVE    0x0043, @R3
                RSUB    PT_CORE_IO, 1
                CMP     0x0042, @R2
                RBRA    _TB_HI4, !Z
                CMP     0x0043, @R3
                RBRA    _TB_HI5, Z
_TB_HI4         MOVE    0x0058, R8
                XOR     R9, R9
                RSUB    TB_LOG1, 1
_TB_HI5         DECRB
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET

KEYB$SCAN       RET
KEYB$GETKEY     INCRB                           ; TB_KEYSEQ, one key per turn
                XOR     R8, R8                  ; from turn TB_KEY_AT on
                MOVE    TB_ITER, R0
                MOVE    @R0, R0
                MOVE    TB_KEY_AT, R1
                CMP     @R1, R0                 ; N: before TB_KEY_AT
                RBRA    _TB_GK, N
                SUB     @R1, R0                 ; R0: the place in the sequence
                MOVE    TB_KEYLEN, R1
                CMP     @R1, R0                 ; N: inside it
                RBRA    _TB_GK, !N
                MOVE    TB_KEYSEQ, R1
                ADD     R0, R1
                MOVE    @R1, R8
_TB_GK          DECRB
                RET

; the hooks (see HOOKS of the test): the CSR with register 0 in bit 15
TB_CIO          MOVE    R8, @--SP               ; "C": PT_CORE_IO starts
                MOVE    R9, @--SP
                MOVE    0x0043, R8
                RSUB    TB_CSR0, 1
                RSUB    TB_LOG1, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET
TB_SET0         MOVE    R8, @--SP               ; "W" and "Y": the wait starts
                MOVE    R9, @--SP
                INCRB
                MOVE    0x0057, R8
                RSUB    TB_CSR0, 1
                RSUB    TB_LOG1, 1
                MOVE    0x0059, R8              ; register 7
                MOVE    TB_REGS, R9
                ADD     7, R9
                MOVE    @R9, R9
                RSUB    TB_LOG1, 1
                MOVE    IO$CYC_LO, R0           ; the count now
                MOVE    TB_COUNT, R1
                ADD     2, R1
                MOVE    @R0++, @R1++
                MOVE    @R0, @R1
                DECRB
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET
TB_SET1         MOVE    R8, @--SP               ; "V": the ticks of IO$CYC_MID
                MOVE    R9, @--SP               ; when the wait ends
                INCRB
                MOVE    IO$CYC_LO, R0
                MOVE    TB_COUNT, R1
                ADD     4, R1
                MOVE    @R0++, @R1++
                MOVE    @R0, @R1
                MOVE    @R1, R9
                SUB     2, R1
                SUB     @R1, R9
                MOVE    0x0056, R8
                RSUB    TB_LOG1, 1
                DECRB
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET
TB_CSR0         INCRB                           ; R9: the CSR, bit 15: register 0
                MOVE    TB_CSR, R0
                MOVE    @R0, R9
                MOVE    TB_REGS, R0
                MOVE    @R0, R1
                AND     0x0001, R1
                RBRA    _TB_C01, Z
                OR      0x8000, R9
_TB_C01         DECRB
                RET

TB_LOG1         INCRB                           ; the pair R8, R9 (while there is
                MOVE    TB_LOGPTR, R0           ; room)
                MOVE    @R0, R1
                CMP     TB_LOGEND, R1
                RBRA    _TB_LG1, Z
                MOVE    R8, @R1++
                MOVE    R9, @R1++
                MOVE    0, @R1
                MOVE    R1, @R0
_TB_LG1         DECRB
                RET

TB_HEX          INCRB                           ; R0 words from R8 on, in hex
                MOVE    R8, R1
                MOVE    R9, R2
_TB_HX          MOVE    @R1++, R8
                SYSCALL(puthex, 1)
                SUB     1, R2
                RBRA    _TB_HX, !Z
                SYSCALL(crlf, 1)
                DECRB
                RET
'''

RUN_BODY = '''                MOVE    IO$CYC_STATE, R1        ; the count starts here
                MOVE    1, @R1
                RSUB    PT_RUN, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                MOVE    @R1++, @R2++
                MOVE    @R1, @R2
'''

# the counts of the parts: _PT_DRAW, _PT_POLL without and with changes (no KEYS block)
PARTS_BODY = '''                MOVE    PT_KROW, R0             ; no KEYS block
                MOVE    0, @R0
                MOVE    PT_PAGE, R0             ; one page
                MOVE    0, @R0
                MOVE    PT_TYPES, R0            ; as PT_RUN does
                MOVE    {t0}, @R0++
                MOVE    {t1}, @R0
                RSUB    _PT_NAMES, 1
                RSUB    FRAME_FULLSCR, 1
                MOVE    PT_LAST, R0             ; port 1 as in the register
                MOVE    TB_REGS, R1
                ADD     1, R1
                MOVE    @R1++, @R0++
                MOVE    @R1++, @R0++
                ADD     1, R1
                MOVE    @R1++, @R0++
                MOVE    @R1, @R0
                MOVE    IO$CYC_STATE, R1        ; 1: _PT_DRAW of port 1
                MOVE    1, @R1
                XOR     R8, R8
                RSUB    _PT_DRAW, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                MOVE    @R1, @R2
                MOVE    IO$CYC_STATE, R1        ; 2: _PT_POLL, nothing changed
                MOVE    1, @R1
                RSUB    _PT_POLL, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     1, R2
                MOVE    @R1, @R2
                MOVE    PT_LAST, R0             ; 3: _PT_POLL, both ports changed
                MOVE    0xFFFF, @R0++
                MOVE    0xFFFF, @R0++
                MOVE    0xFFFF, @R0++
                MOVE    0xFFFF, @R0
                MOVE    IO$CYC_STATE, R1
                MOVE    1, @R1
                RSUB    _PT_POLL, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     2, R2
                MOVE    @R1, @R2
'''

# the KEYS block from row {krow}, as another page would draw it: _PT_KSTATIC, _PT_KDRAW, then
# _PT_POLL with only the keys changed and with nothing changed
KPARTS_BODY = '''                MOVE    PT_KROW, R0             ; no KEYS block yet
                MOVE    0, @R0
                MOVE    PT_PAGE, R0             ; one page
                MOVE    0, @R0
                MOVE    PT_TYPES, R0
                MOVE    {t0}, @R0++
                MOVE    {t1}, @R0
                RSUB    FRAME_FULLSCR, 1
                MOVE    PT_LAST, R0             ; drawn: the register
                MOVE    TB_REGS, R1
                ADD     1, R1
                MOVE    @R1++, @R0++
                MOVE    @R1++, @R0++
                ADD     1, R1
                MOVE    @R1++, @R0++
                MOVE    @R1, @R0++
                MOVE    TB_REGS, R1
                ADD     8, R1
                MOVE    @R1, @R0
                MOVE    IO$CYC_STATE, R1        ; 1: _PT_KSTATIC
                MOVE    1, @R1
                MOVE    {krow}, R8
                RSUB    _PT_KSTATIC, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                MOVE    @R1, @R2
                MOVE    IO$CYC_STATE, R1        ; 2: _PT_KDRAW
                MOVE    1, @R1
                MOVE    {krow}, R8
                RSUB    _PT_KDRAW, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     1, R2
                MOVE    @R1, @R2
                MOVE    PT_KROW, R0             ; 3: _PT_POLL, the keys changed
                MOVE    {krow}, @R0
                MOVE    PT_LAST, R0
                ADD     4, R0
                MOVE    0xFFFF, @R0
                MOVE    IO$CYC_STATE, R1
                MOVE    1, @R1
                RSUB    _PT_POLL, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     2, R2
                MOVE    @R1, @R2
                MOVE    IO$CYC_STATE, R1        ; 4: _PT_POLL, nothing changed
                MOVE    1, @R1
                RSUB    _PT_POLL, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     3, R2
                MOVE    @R1, @R2
'''

# a switch of the pages each way on a screen of two (as PT_RUN sets it up): the stub of
# FRAME_FULLSCR alone (1), F1 on the sticks (2) and the first poll on the keys (3), F1 on the
# keys with the wait (4, 32 bits; the hooks give the wait) and the first poll on the sticks (5),
# another key (6)
FPARTS_BODY = '''                MOVE    PT_TYPES, R0            ; two pages, the sticks
                MOVE    {t0}, @R0++
                MOVE    {t1}, @R0
                MOVE    PT_KROW, R0
                MOVE    0, @R0
                MOVE    PT_PAGE, R0
                MOVE    1, @R0
                MOVE    PT_FOOT, R0
                MOVE    {foot}, @R0
                MOVE    TB_CSR, R1              ; the CSR before, the joysticks on
                MOVE    @R1, R2
                AND     0x0038, R2
                MOVE    PT_CSRSAVE, R0
                MOVE    R2, @R0
                OR      0x0030, @R1
                RSUB    _PT_NAMES, 1
                RSUB    _PT_SCREEN, 1
                RSUB    _PT_POLL, 1
                MOVE    IO$CYC_STATE, R1        ; 1: the stub of FRAME_FULLSCR
                MOVE    1, @R1
                RSUB    FRAME_FULLSCR, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                MOVE    @R1, @R2
                RSUB    _PT_SCREEN, 1           ; (the sticks again)
                RSUB    _PT_POLL, 1
                MOVE    IO$CYC_STATE, R1        ; 2: F1 on the sticks
                MOVE    1, @R1
                MOVE    M2M$KEY_F1, R8
                RSUB    _PT_F1, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     1, R2
                MOVE    @R1, @R2
                MOVE    IO$CYC_STATE, R1        ; 3: the first poll on the keys
                MOVE    1, @R1
                RSUB    _PT_POLL, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     8, R2
                MOVE    @R1, @R2
                MOVE    IO$CYC_STATE, R1        ; 4: F1 on the keys, with the wait
                MOVE    1, @R1
                MOVE    M2M$KEY_F1, R8
                RSUB    _PT_F1, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     6, R2
                MOVE    @R1++, @R2++
                MOVE    @R1, @R2
                MOVE    IO$CYC_STATE, R1        ; 5: the first poll on the sticks
                MOVE    1, @R1
                RSUB    _PT_POLL, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     9, R2
                MOVE    @R1, @R2
                MOVE    IO$CYC_STATE, R1        ; 6: another key: nothing
                MOVE    1, @R1
                MOVE    M2M$KEY_RETURN, R8
                RSUB    _PT_F1, 1
                MOVE    IO$CYC_LO, R1
                MOVE    TB_COUNT, R2
                ADD     10, R2
                MOVE    @R1, @R2
'''


def testbed(case, mutant=None, real=False):
    dx, dy = case["screen"]
    sentinel_cells = dx * (dy + 2)
    keys = case.get("keys", 0)
    regs = [0] + [case["regs"][0][0], case["regs"][0][1], case["types"][0],
                  case["regs"][1][0], case["regs"][1][1], case["types"][1], 0, keys]
    new = case.get("new", case["regs"])
    new7 = [new[0][0], new[0][1], case["types"][0], new[1][0], new[1][1], case["types"][1],
            case.get("newkeys", keys)]
    settings = [0] * 256
    for k, sel in enumerate(case["sel"]):
        if sel is not None:
            settings[1 + 6 * k + sel] = 1
    kc = kcounts_of(case)
    for k, sel in enumerate(case.get("ksel", (None,) * len(kc))):
        if sel is not None:
            settings[KFIRST + KN * k + sel] = 1
    lst = ", ".join(f"{a}, {n}" for a, n in lists(case.get("counts", (6, 6, 6, 6, 6))))
    klst = ", ".join(f"{a}, {n}" for a, n in klists(kc)) or "0"
    kbtns = case.get("kbtns", KEY_BTNS)
    kbl = ", ".join(f"TB_KB{k}" for k in range(len(kc))) or "0"
    kbs = "\n".join(f'{"TB_KB" + str(k):16s}.ASCII_W "{kbtns[k]}"' for k in range(len(kc)))
    seq = list(case.get("seq", (KEY["RUNSTOP"],)))
    t = dict(t0=case["types"][0], t1=case["types"][1], krow=case.get("krow", 0), foot=ROW_FOOT)
    body = {"run": RUN_BODY, "parts": PARTS_BODY, "kparts": KPARTS_BODY,
            "fparts": FPARTS_BODY}[case["kind"]].format(**t)
    return f'''#include "{QNICE}/dist_kit/sysdef.asm"
#include "{QNICE}/dist_kit/monitor.def"
#include "{M2M}/rom/sysdef.asm"

                .ORG    0x8000
                MOVE    0xFEE0, SP
                MOVE    TB_CHARS, R0            ; both planes: the sentinel
                MOVE    TB_ATTR, R1
                MOVE    {sentinel_cells}, R2
_TB_SENT        MOVE    0xEEEE, @R0++
                MOVE    0xEEEE, @R1++
                SUB     1, R2
                RBRA    _TB_SENT, !Z
                MOVE    TB_REGS, R0             ; the register
                MOVE    TB_REGS0, R1
                MOVE    9, R2
_TB_REGS        MOVE    @R1++, @R0++
                SUB     1, R2
                RBRA    _TB_REGS, !Z
                MOVE    0x{STACK_LOW:04X}, R0         ; the stack below 0xFEE0: the sentinel
                MOVE    0x{0xFEE0 - STACK_LOW:04X}, R2
_TB_SSTK        MOVE    0xEEEE, @R0++
                SUB     1, R2
                RBRA    _TB_SSTK, !Z
{body}
                MOVE    0x{STACK_LOW:04X}, R0         ; the deepest word of the stack used
_TB_DSTK        CMP     0xEEEE, @R0
                RBRA    _TB_DSTK2, !Z
                ADD     1, R0
                CMP     0xFEE0, R0
                RBRA    _TB_DSTK, !Z
_TB_DSTK2       MOVE    TB_STACK, R1
                MOVE    R0, @R1
                MOVE    TB_S_R, R8
                SYSCALL(puts, 1)
                MOVE    TB_REGS, R8
                MOVE    9, R9
                RSUB    TB_HEX, 1
                MOVE    TB_S_K, R8
                SYSCALL(puts, 1)
                MOVE    TB_CSR, R8
                MOVE    3, R9                   ; the CSR, the device, the window
                RSUB    TB_HEX, 1
                MOVE    TB_S_I, R8              ; the last turn of the loop
                SYSCALL(puts, 1)
                MOVE    TB_ITER, R8
                MOVE    1, R9
                RSUB    TB_HEX, 1
                MOVE    TB_S_W, R8              ; the words of stick_test.asm
                SYSCALL(puts, 1)
                MOVE    TB_PT_END, R8
                SUB     TB_PT_START, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_S_N, R8
                SYSCALL(puts, 1)
                MOVE    TB_COUNT, R8
                MOVE    12, R9
                RSUB    TB_HEX, 1
                MOVE    TB_S_S, R8              ; the stack
                SYSCALL(puts, 1)
                MOVE    TB_STACK, R8
                MOVE    1, R9
                RSUB    TB_HEX, 1
                MOVE    TB_CHARS, R0
                MOVE    {dy + 2}, R1
_TB_DC          MOVE    TB_S_C, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                MOVE    {dx}, R9
                RSUB    TB_HEX, 1
                ADD     {dx}, R0
                SUB     1, R1
                RBRA    _TB_DC, !Z
                MOVE    TB_ATTR, R0
                MOVE    {dy + 2}, R1
_TB_DA          MOVE    TB_S_A, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                MOVE    {dx}, R9
                RSUB    TB_HEX, 1
                ADD     {dx}, R0
                SUB     1, R1
                RBRA    _TB_DA, !Z
                MOVE    TB_LOGBUF, R0
_TB_DL          CMP     0, @R0
                RBRA    _TB_DE, Z
                MOVE    TB_S_L, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                MOVE    2, R9
                RSUB    TB_HEX, 1
                ADD     2, R0
                RBRA    _TB_DL, 1
_TB_DE          MOVE    TB_S_END, R8
                SYSCALL(puts, 1)
                HALT

; ---------------------------------------------------------------------------
TB_PT_START
{source(mutant, real)}
TB_PT_END
{STUBS}
; the part of the core
PT_DEVICE       .EQU    0x0105
PT_LISTS        .DW     {lst}
PT_KEYCOUNT     .EQU    {len(kc)}
PT_KEYLISTS     .DW     {klst}
PT_KEYBTNS      .DW     {kbl}
{kbs}
OPTM_IR_ITEMS   .EQU    {optm_ir_items()}

TB_REGS         .EQU    0x{TB_REGS:04X}
TB_CHARS        .EQU    0x{TB_CHARS:04X}
TB_ATTR         .EQU    0x{TB_ATTR:04X}
TB_S_R          .ASCII_W "R "
TB_S_K          .ASCII_W "K "
TB_S_I          .ASCII_W "I "
TB_S_N          .ASCII_W "N "
TB_S_S          .ASCII_W "S "
TB_S_W          .ASCII_W "W "
TB_S_C          .ASCII_W "C "
TB_S_A          .ASCII_W "A "
TB_S_L          .ASCII_W "L "
TB_S_END        .ASCII_W "END\\n"
TB_CSR          .DW     0x{case["csr"]:04X}
TB_DEV          .DW     0x1234
TB_WIN          .DW     0x5678
TB_REGS0        .DW     {", ".join(f"0x{w:04X}" for w in regs)}
TB_NEW          .DW     {", ".join(f"0x{w:04X}" for w in new7)}
TB_CHG_AT       .DW     {case.get("chg_at", 0)}
TB_KEY_AT       .DW     {case.get("key_at", 2)}
{dw("TB_KEYSEQ", seq)}
TB_KEYLEN       .DW     {len(seq)}
TB_ITER         .DW     0
TB_COUNT        .DW     0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
TB_STACK        .DW     0
TB_CELLS        .DW     {dx * dy}
SCR$SYS_DX      .DW     {dx}
SCR$OSM_M_X     .DW     {case.get("origin", (0, 0))[0]}
SCR$OSM_M_Y     .DW     {case.get("origin", (0, 0))[1]}
SCR$OSM_M_DY    .DW     {case.get("osm_dy", dy)}
{dw("TB_SETTINGS", settings)}
{dw("TB_ITEMS", words(menu_lines(case)))}
OPTM_DATA       .DW     TB_RECORD
TB_RECORD       .BLOCK  {optm_ir_items()}
                .DW     TB_ITEMS
TB_LOGPTR       .DW     TB_LOGBUF
TB_LOGBUF       .BLOCK  1024
TB_LOGEND       .BLOCK  2
#include "{VARS}"
'''


def dw(label, values, per_line=8):
    """.DW lines of at most per_line words (cpp and the assembler cut long lines)"""
    out = []
    for i in range(0, len(values), per_line):
        part = ", ".join(f"0x{v:04X}" for v in values[i:i + per_line])
        out.append(f"{(label if i == 0 else ''):16s}.DW     {part}")
    return "\n".join(out)


def optm_ir_items():
    t = open(os.path.join(M2M, "rom", "menu.asm")).read()
    a = t.index("OPTM_IR_ITEMS   .EQU")
    return int(t[a:t.index("\n", a)].split()[2])


def run_case(case, mutant=None):
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "tb.asm"), "w").write(testbed(case, mutant))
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

    def hexes(l):
        t = l[2:].replace(" ", "")
        return [int(t[i:i + 4], 16) for i in range(0, len(t), 4)]
    res = {"regs": hexes(next(l for l in lines if l.startswith("R "))),
           "csr": hexes(next(l for l in lines if l.startswith("K "))),
           "iter": hexes(next(l for l in lines if l.startswith("I ")))[0],
           "count": hexes(next(l for l in lines if l.startswith("N "))),
           "words": hexes(next(l for l in lines if l.startswith("W ")))[0],
           "stack": 0xFEE0 - hexes(next(l for l in lines if l.startswith("S ")))[0],
           "chars": [hexes(l) for l in lines if l.startswith("C ")],
           "attrs": [hexes(l) for l in lines if l.startswith("A ")],
           "log": [tuple(hexes(l)) for l in lines if l.startswith("L ")]}
    return res


def layout(case):
    """(pages, krow, extra): one page or two; the first row of the KEYS block of one page (0:
    none); the rows past 5 keys"""
    kc = kcounts_of(case)
    extra = max(0, len(kc) - 5)
    if not any(kc):
        return 1, 0, extra
    dy = case.get("osm_dy", case["screen"][1])
    return (1, ROW_KEYS, extra) if dy >= KEYS_DY + extra else (2, 0, extra)


def plan(case):
    """The pages of a run: shown[t], the page while turn t runs (0: the only one, 1: the
    sticks, 2: the keys); switches: (turn, from, to) after the key of that turn; the last turn;
    the page on the screen at the end"""
    if case["kind"] == "fparts":
        return dict(shown={}, switches=[], last=0, final=1)
    pages = layout(case)[0]
    seq = case.get("seq", (KEY["RUNSTOP"],))
    key_at = case.get("key_at", 2)
    stop = next(i for i, k in enumerate(seq) if k in (KEY["RUNSTOP"], KEY["HELP"]))
    last = key_at + stop
    page = 0 if pages == 1 else 1
    shown, switches = {}, []
    for t in range(1, last + 1):
        shown[t] = page
        i = t - key_at
        if 0 <= i < stop and seq[i] == KEY["F1"] and pages == 2:
            switches.append((t, page, 3 - page))
            page = 3 - page
    return dict(shown=shown, switches=switches, last=last, final=page)


def model(case):
    """The screen as stick_test.asm should leave it: {(x, y): char}, {reversed (x, y)}"""
    ox, oy = case.get("origin", (0, 0))
    chars, inv = {}, set()

    def put(x, y, s):
        for i, c in enumerate(s):
            chars[(ox + x + i, oy + y)] = c

    def rev(x, y, n):
        inv.update((ox + x + i, oy + y) for i in range(n))

    def dpad(r, st):
        put(5, r + 1, "U")
        put(3, r + 2, "L")
        put(7, r + 2, "R")
        put(5, r + 3, "D")
        for bit, (x, y) in ((0, (4, 1)), (2, (2, 2)), (3, (6, 2)), (1, (4, 3))):
            if st >> bit & 1:
                rev(x, r + y, 3)

    def keys_block(r, keys):
        put(2, r, "KEYS")
        dpad(r, keys)
        kc = kcounts_of(case)
        ks = case.get("ksel", (None,) * len(kc))
        kb = case.get("kbtns", KEY_BTNS)
        for k in range(len(kc)):
            if kc[k]:
                name = KEY_ENTRIES[ks[k] if ks[k] is not None else 0]
                put(11, r + 1 + k, "[" + name[:6].ljust(6) + "]")
                put(20, r + 1 + k, kb[k])
                if keys >> (4 + k) & 1:
                    rev(11, r + 1 + k, 8)

    pages, krow, extra = layout(case)
    if case["kind"] == "kparts":
        keys_block(case["krow"], case.get("keys", 0))
        return chars, inv
    page = plan(case)["final"]
    names = []
    counts = case.get("counts", (6, 6, 6, 6, 6))
    ents = case.get("entries", ENTRIES)
    for k, sel in enumerate(case["sel"]):
        names.append("" if counts[k] == 0 else ents[sel if sel is not None else 0][:NAME_MAX])
    put(2, 1, "Stick test")
    put(2, ROW_KFOOT + extra if krow else ROW_FOOT, FOOT)
    if page:
        put(2, ROW_FOOT + 1, F1_KEYS if page == 1 else F1_STICKS)
    keys = case.get("newkeys", case.get("keys", 0))
    if page == 2:
        keys_block(ROW_KPAGE, keys)
        return chars, inv
    for p in (0, 1):
        r = 3 if p == 0 else 12
        t = case["types"][p]
        st, raw = case.get("new", case["regs"])[p]
        put(2, r, f"PORT {p + 1}")
        put(10, r, TYPE_NAMES[t])
        dpad(r, st)
        b = TYPE_BTNS[t]
        for k in range(5):
            if b >> k & 1:
                put(11, r + 1 + k, BOXES[k])
                put(20, r + 1 + k, names[k])
                if st >> (4 + k) & 1:
                    rev(11, r + 1 + k, 8)
        if b & 2:
            put(20, r + 2, ("ignored" if st >> 13 & 1 else names[1]).ljust(NAME_MAX))
        if b & 4:
            put(20, r + 3, ("ignored" if st >> 14 & 1 else names[2]).ljust(NAME_MAX))
        put(2, r + 6, "pin 9")
        put(2, r + 7, "pin 5")
        put(8, r + 6, f"{raw & 255:3d}")
        put(12, r + 6, CLASSES[st >> 9 & 3].ljust(9))
        put(8, r + 7, f"{raw >> 8:3d}")
        put(12, r + 7, CLASSES[st >> 11 & 3].ljust(9))
    if krow:
        keys_block(krow, keys)
    return chars, inv


def render(res, dx, dy):
    out = []
    for y in range(dy):
        row = "".join(" " if c in (0, 0x20) else (chr(c) if 32 < c < 127 else "?") for c in res["chars"][y])
        out.append(row.rstrip())
    return out


def compare(case, res, tag):
    dx, dy = case["screen"]
    chars, inv = model(case)
    bad = []
    for y in range(dy + 2):
        for x in range(dx):
            c = res["chars"][y][x]
            a = res["attrs"][y][x]
            if y >= dy:
                if c != 0xEEEE or a != 0xEEEE:
                    bad.append(f"({x},{y}) written below the screen")
                continue
            want = chars.get((x, y), " ")
            got = " " if c in (0, 0x20) else chr(c) if c < 0x110000 else "?"
            if got != want:
                bad.append(f"({x},{y}) '{got}' not '{want}'")
            wa = INV if (x, y) in inv else STD
            if a != wa:
                bad.append(f"({x},{y}) attribute {a:02X} not {wa:02X}")
            if (x in (0, dx - 1) or y in (0, dy - 1)) and (c != 0 or a != STD):
                bad.append(f"({x},{y}) on the frame")
    check(not bad, f"{tag}: the screen ({dx} x {dy})" + ("" if not bad else ": " + "; ".join(bad[:4])))
    return bad


# qasm assembles an .EQU whose value is a symbol as 0xFFFF, without a warning or an error (P4B on
# hardware, 2026-12-14: PT_REGS, PT_VRAM_C and PT_VRAM_A were ".EQU M2M$RAMROM_DATA", the screen
# read the Shell ROM and drew into it, and the sticks never reached the Lynx; the testbed had
# replaced those lines with its own numbers, so nothing here saw it)
EQU_SYMBOL = re.compile(r"^[ \t]*[A-Za-z_$][A-Za-z0-9_$.]*[ \t]+\.EQU[ \t]+[A-Za-z_$].*$", re.I | re.M)


def equ_symbols(text):
    """The .EQU lines whose value is a symbol"""
    return [m.group(0).strip() for m in EQU_SYMBOL.finditer(text)]


def listing_equs(text):
    """{name: value} of the EQU-list of a qasm listing"""
    a = text.find("EQU-list:")
    b = text.find("Label-list:", a)
    part = text[a:b] if a >= 0 else ""
    return {n: int(v, 16) for n, v in re.findall(r"([A-Za-z_$][A-Za-z0-9_$.]*)\s+:\s+0x([0-9A-Fa-f]{4})", part)}


def check_source():
    for f in (SRC, VARS):
        bad = equ_symbols(open(f).read())
        check(not bad, f"{os.path.basename(f)}: no .EQU whose value is a symbol"
              + ("" if not bad else ": " + "; ".join(bad)))
    check(equ_symbols("X               .EQU    M2M$RAMROM_DATA ; c\nY .EQU 0x7000\n; Z .EQU W\n")
          == ["X               .EQU    M2M$RAMROM_DATA ; c"], "the .EQU check finds an .EQU with a symbol")
    window = SYSDEF.get("M2M$RAMROM_DATA")
    check(window == 0x7000, f"M2M$RAMROM_DATA of the framework is 0x7000, the number in stick_test.asm ({window})")
    # the bits of the CSR, as numbers in stick_test.asm
    pt = sysdef_equs(SRC)
    joy = SYSDEF.get("M2M$CSR_JOY1", 0) | SYSDEF.get("M2M$CSR_JOY2", 0)
    kbd = SYSDEF.get("M2M$CSR_KBD", 0)
    check(pt.get("PT_CSR_JOY") == joy and joy == 0x0030,
          f"PT_CSR_JOY is M2M$CSR_JOY1 | M2M$CSR_JOY2 ({pt.get('PT_CSR_JOY')}, {joy})")
    check(pt.get("PT_CSR_ALL") == SYSDEF.get("M2M$CSR_KBD_JOY") == kbd | joy,
          f"PT_CSR_ALL is M2M$CSR_KBD_JOY = M2M$CSR_KBD | the joysticks ({pt.get('PT_CSR_ALL')})")
    check(pt.get("PT_CSR_UNALL") == SYSDEF.get("M2M$CSR_UN_KBD_JOY") == 0xFFFF ^ (kbd | joy),
          f"PT_CSR_UNALL is M2M$CSR_UN_KBD_JOY ({pt.get('PT_CSR_UNALL')})")
    check(pt.get("PT_CSR_KBD") == kbd == 0x0008, f"PT_CSR_KBD is M2M$CSR_KBD ({pt.get('PT_CSR_KBD')})")
    check(pt.get("PT_CSR_UNKBD") == SYSDEF.get("M2M$CSR_UN_KBD") == 0xFFFF ^ kbd,
          f"PT_CSR_UNKBD is M2M$CSR_UN_KBD ({pt.get('PT_CSR_UNKBD')})")
    # the real source, without the windows of the testbed: assembled with a listing
    case = next(c for n, c in cases())
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "tb.asm"), "w").write(testbed(case, real=True))
        pre = subprocess.run(["gcc", "-xc", "-E", "tb.asm"], cwd=d, capture_output=True, text=True)
        open(os.path.join(d, "pre.asm"), "w").write("\n".join(l for l in pre.stdout.splitlines()
                                                              if not l.startswith("#")) + "\n")
        subprocess.run([os.path.join(QNICE, "assembler", "qasm"), "pre.asm", "pre.out", "pre.lis"], cwd=d,
                       capture_output=True, text=True)
        lis = open(os.path.join(d, "pre.lis")).read() if os.path.exists(os.path.join(d, "pre.lis")) else ""
    equs = listing_equs(lis)
    for n in ("PT_REGS", "PT_VRAM_C", "PT_VRAM_A"):
        check(equs.get(n) == 0x7000, f"the real source assembles {n} as 0x7000 ({equs.get(n)})")
    ffff = sorted(n for n, v in equs.items() if v == 0xFFFF and n.startswith("PT_"))
    check(not ffff, "no PT_ name is 0xFFFF in the listing" + ("" if not ffff else ": " + ", ".join(ffff)))


def order_events(text):
    """PT_RUN in the order of its source: "test<n>" (word n to register 0), "csr" (a change of
    the CSR), "io" (PT_CORE_IO), "settle" (_PT_SETTLE)"""
    a = text.find("\nPT_RUN ")
    b = text.find("\nPT_CORE_IO ", a + 1)
    r0, ev = None, []
    for line in text[a:b].splitlines():
        m = re.match(r"^\S*\s+([A-Za-z]+)\s+(.*)$", line.split(";")[0].rstrip())
        if not m:
            continue
        op, args = m.group(1).upper(), [x.strip() for x in m.group(2).split(",")]
        if op == "RSUB":
            ev += {"PT_CORE_IO": ["io"], "_PT_SETTLE": ["settle"]}.get(args[0], [])
            continue
        if len(args) != 2:
            continue
        if args[1] == "R0":
            r0 = args[0] if op == "MOVE" else None
        elif args[1] == "@R0":
            if op == "MOVE" and r0 == "PT_REGS":
                ev.append("test" + args[0])
            elif op in ("OR", "AND", "MOVE") and r0 in ("M2M$CSR", "TB_CSR"):
                ev.append("csr")
    return ev


def order_errors(text):
    """the test on before the first change of the CSR; at the end the last change of the CSR,
    PT_CORE_IO, the wait, then the test off"""
    ev = order_events(text)

    def last(e):
        return max((i for i, x in enumerate(ev) if x == e), default=-1)
    err = []
    if "test1" not in ev or "csr" not in ev or ev.index("test1") > ev.index("csr"):
        err.append("the test is not on before the CSR bits")
    if not (0 <= last("csr") < last("io") < last("settle") < last("test0")) or ev.count("settle") != 1:
        err.append("not: the CSR as before, PT_CORE_IO, one wait, then the test off")
    return err, ev


def cases():
    K = KEY
    p1 = stat(bits("left", "b2"), c9=1, c5=1, i5=1)             # the mockup: L, B2, B3 ignored
    p2 = stat(0, c9=2, c5=2)
    yield "mockup_sms", dict(kind="run", screen=(32, 24), types=(2, 0), sel=(0, 1, 2, 3, 4), ksel=LYNX_KSEL,
                             regs=((p1, 0 << 8 | 2), (p2, 0xFFFF)), keys=bits("up", "fire"), csr=0x0004,
                             seq=(K["RETURN"], K["SPACE"], K["HELP"]))
    yield "mockup_lynx", dict(kind="run", screen=(40, 30), types=(2, 0), sel=(0, 1, 2, 3, 4), ksel=LYNX_KSEL,
                              regs=((p1, 0 << 8 | 2), (p2, 0xFFFF)), keys=bits("left", "start"), csr=0x0004,
                              seq=tuple(K[n] for n in ("UP", "DOWN", "LEFT", "RIGHT", "RETURN", "SPACE", "F1",
                                                       "F3", "F9", "F11", "F13", "SHIFT", "RUNSTOP")))
    q1 = stat(bits("select", "start", "fire", "b3"), c9=2, c5=1)
    q2 = stat(bits("up", "right"), c9=1, c5=1, i9=1)
    yield "five_and_amiga", dict(kind="run", screen=(32, 24), types=(3, 4), sel=(4, 3, 5, 3, 4),
                                 regs=((q1, 37 << 8 | 255), (q2, 0 << 8 | 49)), csr=0x0014)
    yield "three_amiga_105", dict(kind="run", screen=(32, 24), types=(5, 1), sel=(1, 0, 2, 3, 4),
                                  regs=((stat(bits("down", "b2"), c9=2, c5=0), 105 << 8 | 199),
                                        (stat(bits("b2"), c9=1, c5=2), 255 << 8 | 10)), csr=0x0034,
                                  seq=(K["HELP"],))
    yield "change", dict(kind="run", screen=(32, 24), types=(1, 2), sel=(0, 1, 2, 3, 4),
                         regs=((stat(0, c9=2, c5=2, i9=1), 0xFFFF), (stat(0, c9=2, c5=1, i5=1), 31 << 8 | 255)),
                         new=((stat(bits("b2", "fire"), c9=1, c5=2), 255 << 8 | 50),
                              (stat(bits("left"), c9=2, c5=1, i5=1), 32 << 8 | 255)),
                         chg_at=3, key_at=6, csr=0x0004)
    # a core without keys on a tall OSM: no KEYS block, the keyboard bit stays as it is; the last
    # list without a selection (its first entry, not the line after the list)
    yield "names_and_origin", dict(kind="run", screen=(40, 30), types=(3, 6), sel=(4, None, 1, 0, None),
                                   counts=(6, 6, 6, 0, 6), kcounts=(0, 0, 0, 0, 0), origin=(2, 1),
                                   regs=((stat(bits("start"), c9=2, c5=2), 0xFFFF), (0, 0)),
                                   keys=bits("fire", "down"), csr=0x0000)
    # the keys change while the screen is open; a key name longer than the box; the keyboard was
    # on before
    yield "keys_change", dict(kind="run", screen=(40, 30), types=(1, 3), sel=(0, 1, 2, 3, 4),
                              ksel=(13, 0, 11, 12, None),
                              regs=((stat(0, c9=2, c5=2), 0xFFFF), (stat(0, c9=1, c5=1), 0)),
                              new=((stat(bits("fire"), c9=2, c5=2), 0xFFFF), (stat(bits("select"), c9=1, c5=1), 0)),
                              keys=0, newkeys=bits("down", "right", "b2", "select"),
                              chg_at=3, key_at=5, csr=0x000C, seq=(K["RETURN"], K["RUNSTOP"]))
    # two buttons without a key list: no box, their keys reverse nothing
    yield "keys_partial", dict(kind="run", screen=(40, 30), types=(0, 0), sel=(0, 1, 2, 3, 4), ksel=LYNX_KSEL,
                               kcounts=(KN, 0, KN, 0, KN), regs=((0, 0xFFFF), (0, 0xFFFF)),
                               keys=bits("fire", "b2", "b3", "select", "start", "up"), csr=0x0030,
                               seq=(K["HELP"],))
    # the OSM moved on a larger screen, with the KEYS block
    yield "keys_origin", dict(kind="run", screen=(42, 32), osm_dy=30, origin=(1, 1), types=(0, 4),
                              sel=(0, 1, 2, 3, 4), ksel=LYNX_KSEL,
                              regs=((0, 0xFFFF), (stat(bits("b2"), c9=1, c5=2), 255 << 8 | 0)),
                              keys=bits("down", "b3"), csr=0x0008, seq=(K["SHIFT"], K["F13"], K["RUNSTOP"]))
    # the KEYS block from row 3 (as another page would draw it), and the counts of its parts
    yield "keys_row_3", dict(kind="kparts", screen=(40, 30), krow=3, types=(3, 3), sel=(0, 1, 2, 3, 4),
                             ksel=LYNX_KSEL, regs=((0, 0xFFFF), (0, 0xFFFF)),
                             keys=bits("up", "right", "fire", "start"), csr=0)
    # --- two pages (F1) and other numbers of keys
    sms = dict(kcounts=(KN,) * 3, kbtns=("1", "2", "Pause/Start"),
               entries=("1 ", "2 ", "Pause/Start", "Nothing", "Twelve chars", "X "))
    pce = dict(kcounts=(KN,) * 8, kbtns=("I", "II", "III", "IV", "V", "VI", "Select", "Run"),
               ksel=(0, 1, 2, 3, 4, 5, 11, 12))
    # the SMS (32 x 24, three keys): F1 to the keys, other keys of the Shell there, the keys
    # change, back to the sticks, to the keys again, Help closes from there; a key bit past the
    # three (no box)
    yield "sms_pages", dict(kind="run", screen=(32, 24), types=(3, 1), sel=(0, 1, 2, 3, 4), ksel=(0, 1, 12),
                            regs=((stat(bits("fire", "start"), c9=1, c5=1), 0), (stat(bits("b2"), c9=1, c5=2), 255 << 8 | 3)),
                            keys=bits("up"), newkeys=bits("left", "fire", "b3", "select"), chg_at=4, csr=0x0004,
                            seq=(K["F1"], K["RETURN"], K["SPACE"], K["F1"], K["F1"], K["HELP"]), **sms)
    # twice there and back, Run/Stop on the sticks; the keyboard bit was on before (it stays on);
    # the names of the lists: 11 characters, and one of 12 cut
    yield "sms_sticks_again", dict(kind="run", screen=(32, 24), types=(3, 5), sel=(0, 1, 2, 3, 4), ksel=(None, 1, 12),
                                   regs=((stat(bits("b3"), c9=1, c5=1), 3 << 8 | 2), (stat(0, c9=2, c5=1, i9=1), 7 << 8 | 255)),
                                   keys=bits("fire", "b2", "b3"), csr=0x0008,
                                   seq=(K["F1"], K["F1"], K["F1"], K["F1"], K["RUNSTOP"]), **sms)
    # Run/Stop on the page of the keys
    yield "sms_runstop_keys", dict(kind="run", screen=(32, 24), types=(0, 0), sel=(0, 1, 2, 3, 4), ksel=(0, 1, 12),
                                   regs=((0, 0xFFFF), (0, 0xFFFF)), keys=bits("b2", "down"), csr=0x0014,
                                   seq=(K["F1"], K["RUNSTOP"]), **sms)
    # the PC Engine (32 x 28, eight keys: bits 4 to 11; bit 12 has no box), closed on the keys
    yield "pce_pages", dict(kind="run", screen=(32, 28), types=(1, 0), sel=(0, 1, 2, 3, 4),
                            regs=((0, 0xFFFF), (0, 0xFFFF)), keys=1 << 9 | 1 << 11 | 1 << 12 | bits("down", "fire"),
                            csr=0x0004, seq=(K["F1"], K["UP"], K["DOWN"], K["RUNSTOP"]), **pce)
    # three keys on 32 x 28: they need 30 rows (not 28), so two pages; no F1: the sticks
    yield "pce_3keys", dict(kind="run", screen=(32, 28), types=(2, 4), sel=(0, 1, 2, 3, 4), ksel=(0, 1, 12),
                            regs=((stat(bits("up"), c9=1, c5=1), 0), (0, 0xFFFF)), csr=0x0000,
                            seq=(K["RETURN"], K["RUNSTOP"]), **sms)
    # eight keys: one page on 40 x 33 (the footer at row 31), two on 40 x 32
    yield "tall_8keys_one_page", dict(kind="run", screen=(40, 33), types=(0, 0), sel=(0, 1, 2, 3, 4),
                                      regs=((0, 0xFFFF), (0, 0xFFFF)), keys=1 << 11 | 1 << 4 | bits("left"),
                                      csr=0x0004, seq=(K["F1"], K["RUNSTOP"]), **pce)
    yield "tall_8keys_paged", dict(kind="run", screen=(40, 32), types=(0, 0), sel=(0, 1, 2, 3, 4),
                                   regs=((0, 0xFFFF), (0, 0xFFFF)), keys=1 << 10 | bits("right"),
                                   csr=0x0004, seq=(K["F1"], K["HELP"]), **pce)
    # one key; twelve keys (bits 4 to 15) on two pages and on one (40 x 37)
    yield "one_key", dict(kind="run", screen=(32, 24), types=(0, 0), sel=(0, 1, 2, 3, 4), kcounts=(KN,),
                          kbtns=("Fire",), ksel=(1,), regs=((0, 0xFFFF), (0, 0xFFFF)), keys=bits("fire", "b2"),
                          csr=0x0004, seq=(K["F1"], K["F3"], K["RUNSTOP"]))
    twelve = dict(kcounts=(KN,) * 12, kbtns=tuple(f"Key {k}" for k in range(1, 13)), ksel=tuple(range(12)))
    yield "twelve_keys", dict(kind="run", screen=(32, 24), types=(0, 0), sel=(0, 1, 2, 3, 4),
                              regs=((0, 0xFFFF), (0, 0xFFFF)), keys=1 << 15 | 1 << 4 | bits("right"),
                              csr=0x0004, seq=(K["F1"], K["RUNSTOP"]), **twelve)
    yield "twelve_one_page", dict(kind="run", screen=(40, 37), types=(0, 0), sel=(0, 1, 2, 3, 4),
                                  regs=((0, 0xFFFF), (0, 0xFFFF)), keys=0xF0F0, csr=0x0004, **twelve)
    # a core without keys (PT_KEYCOUNT 0) on 32 x 24: one page, F1 does nothing
    yield "no_keys_small", dict(kind="run", screen=(32, 24), types=(1, 1), sel=(0, 1, 2, 3, 4), kcounts=(),
                                regs=((stat(bits("fire"), c9=1, c5=1), 0), (0, 0xFFFF)), csr=0x0004,
                                seq=(K["F1"], K["RUNSTOP"]))
    # the Lynx: one page, F1 does nothing
    yield "lynx_f1", dict(kind="run", screen=(40, 30), types=(1, 2), sel=(0, 1, 2, 3, 4), ksel=LYNX_KSEL,
                          regs=((0, 0xFFFF), (stat(bits("b3"), c9=1, c5=1), 0)), keys=bits("b2"), csr=0x0004,
                          seq=(K["F1"], K["F1"], K["F1"], K["HELP"]))
    # the KEYS block alone with 3 and 8 keys, and the switch each way (the counts)
    yield "keys3_row_3", dict(kind="kparts", screen=(32, 24), krow=3, types=(0, 0), sel=(0, 1, 2, 3, 4),
                              regs=((0, 0xFFFF), (0, 0xFFFF)), keys=bits("down", "b2"), csr=0,
                              ksel=(0, 1, 12), kcounts=(KN,) * 3, kbtns=("1", "2", "Pause/Start"))
    yield "keys8_row_3", dict(kind="kparts", screen=(32, 28), krow=3, types=(0, 0), sel=(0, 1, 2, 3, 4),
                              regs=((0, 0xFFFF), (0, 0xFFFF)), keys=1 << 11 | 1 << 8 | bits("up"), csr=0, **pce)
    yield "sms_switch", dict(kind="fparts", screen=(32, 24), types=(3, 1), sel=(0, 1, 2, 3, 4), ksel=(0, 1, 12),
                             regs=((stat(bits("fire"), c9=1, c5=1), 0), (0, 0xFFFF)), keys=bits("fire"), csr=0x0004,
                             **sms)
    yield "pce_switch", dict(kind="fparts", screen=(32, 28), types=(3, 1), sel=(0, 1, 2, 3, 4),
                             regs=((stat(bits("fire"), c9=1, c5=1), 0), (0, 0xFFFF)), keys=bits("fire"), csr=0x0004,
                             **pce)


def run_all(mutant=None):
    got = {}
    order, ev = order_errors(source(mutant))
    check(not order, "the order in PT_RUN (" + " ".join(ev) + ")" + ("" if not order else ": " + "; ".join(order)))
    for name, case in cases():
        res = run_case(case, mutant)
        if res is None:
            if mutant:
                return False
            check(False, f"{name}: the testbed did not end")
            continue
        got[name] = res
        dx, dy = case["screen"]
        n0 = len(ERRORS)
        compare(case, res, name)
        if case["kind"] != "run":
            if mutant is None and len(ERRORS) > n0:
                print("\n".join(render(res, dx, dy)))
            continue
        c0 = case["csr"]
        pages, krow, extra = layout(case)
        pl = plan(case)
        on = 0x0038 if krow else 0x0030
        regs, (csr, dev, win) = res["regs"], res["csr"]
        check(regs[0] == 0, f"{name}: register 0 (test on) is 0 after the screen")
        check(csr == c0, f"{name}: the CSR as before ({csr:04X})")
        check(regs[7] == c0, f"{name}: register 7 has the CSR after the screen ({regs[7]:04X})")
        check((dev, win) == (0x1234, 0x5678), f"{name}: the device and window as before")
        log = res["log"]
        first = {t: v for t, v in reversed(log)}
        check(first.get(0x54) == 1, f"{name}: register 0 (test on) is 1 during the screen")
        what = "the joystick ports and the keyboard" if krow else "the joystick ports (not the keyboard)"
        check(first.get(0x4B) == c0 | on, f"{name}: {what} on during the screen ({first.get(0x4B, 0):04X})")
        check(first.get(0x4A) == c0 | on, f"{name}: register 7 has them during the screen")
        seq = case.get("seq", (KEY["RUNSTOP"],))
        stop = next(i for i, k in enumerate(seq) if k in (KEY["RUNSTOP"], KEY["HELP"]))
        want = case.get("key_at", 2) + stop
        check(res["iter"] == want, f"{name}: only Run/Stop and Help close the screen (closed at turn "
              f"{res['iter']}, expected {want}: {' '.join(KEYNAME[k] for k in seq[:stop + 1])})")
        cio = [(v & 0x7FFF, v >> 15) for t, v in log if t == 0x43]
        bad = [c for c, r0 in cio if c & ~c0 & 0x0038 and r0 != 1]
        check(len(cio) >= 2 and not bad, f"{name}: PT_CORE_IO never sees a CSR bit of the screen with the test off")
        check(cio[:1] == [(c0 | on, 1)], f"{name}: the first PT_CORE_IO: the bits on, the test on ({cio[:1]})")
        check(cio[-1:] == [(c0, 1)], f"{name}: the last PT_CORE_IO: the CSR as before, the test still on "
              f"({cio[-1:]})")
        w = [(v & 0x7FFF, v >> 15) for t, v in log if t == 0x57]
        y = [v for t, v in log if t == 0x59]
        ticks = [v for t, v in log if t == 0x56]
        leaves = [t for t, a, b in pl["switches"] if a == 2]
        if not leaves:
            check(w == [(c0, 1)], f"{name}: one wait; when it starts the CSR is as before, the test still on ({w})")
            check(y == [c0], f"{name}: register 7 has the CSR as before when the wait starts ({y})")
            check(len(ticks) == 1 and ticks[0] >= 3, f"{name}: the wait lasts three ticks of IO$CYC_MID ({ticks})")
        else:
            want_w = [(c0 | 0x0030, 1)] * len(leaves) + [(c0, 1)]
            check(w == want_w, f"{name}: a wait each time the page of the keys is left (the keyboard bit as before), "
                  f"one at the end (the CSR as before), the test still on ({w})")
            check(y == [c for c, _ in want_w], f"{name}: register 7 has the CSR when each wait starts ({y})")
            check(len(ticks) == len(want_w) and min(ticks) >= 3,
                  f"{name}: each wait lasts three ticks of IO$CYC_MID ({ticks})")
        tags = "".join(chr(t) for t, v in log)
        check("W" in tags and "V" in tags and tags.rfind("C") < tags.rfind("W") < tags.rfind("V") < tags.rfind("S"),
              f"{name}: the last PT_CORE_IO, the wait, then the menu again")
        check("X" not in tags, f"{name}: PT_CORE_IO keeps the device and the window")
        mfosp = "M" + "F" * (1 + len(pl["switches"])) + "OSP"
        check("".join(t for t in tags if t in "MFOSP") == mfosp,
              f"{name}: main OSM, frame, then off, the menu again, its OSM ({''.join(t for t in tags if t in 'MFOSP')})")
        # each turn: the keyboard bit only while the KEYS block shows, register 7 as the CSR
        q = [(v & 0x7FFF, v >> 15) for t, v in log if t == 0x51]
        r7 = [v for t, v in log if t == 0x52]
        turns = range(1, pl["last"] + 1)
        want_q = [(c0 | 0x0030 | (0x0008 if krow or pl["shown"][t] == 2 else 0), 1) for t in turns]
        check(q == want_q, f"{name}: at each turn the joystick bits on, the keyboard bit on while the KEYS block "
              f"shows and as before otherwise, the test on (pages "
              f"{''.join(str(pl['shown'][t]) for t in turns)}; {' '.join(f'{c:02X}' for c, _ in q)})")
        check(len(r7) == len(q) and r7 == [c for c, _ in q], f"{name}: register 7 has the CSR at each turn")
        if mutant is None and len(ERRORS) > n0:
            print("\n".join(render(res, dx, dy)))
    if mutant is None:
        GOT.update(got)
        for nm, key in (("change", "run"), ("keys_change", "run_keys")):
            if nm in got:
                c = got[nm]["count"]
                settle = (c[4] | c[5] << 16) - (c[2] | c[3] << 16)
                COUNTS[key] = (c[0] | c[1] << 16) - settle
                COUNTS["settle"] = settle
        if "run" in COUNTS and "run_keys" in COUNTS:
            print(f"  instructions: PT_RUN without the wait: the case change (32 x 24, two pages, 6 turns of the loop, "
                  f"one change) {COUNTS['run']}, the case keys_change (40 x 30 with the KEYS block, 6 turns, one "
                  f"change) {COUNTS['run_keys']}; the wait (3 ticks of IO$CYC_MID) {COUNTS['settle']}")
        for nm, (dx, dy) in (("mockup_sms", (32, 24)), ("mockup_lynx", (40, 30)), ("sms_pages", (32, 24)),
                             ("pce_pages", (32, 28))):
            if nm in got:
                print(f"  the screen of {nm} ({dx} x {dy}):")
                for line in render(got[nm], dx, dy):
                    print("   |" + line)
    return True


def counts():
    p = stat(bits("left", "select", "b2"), c9=1, c5=2)
    case = dict(kind="parts", screen=(32, 24), types=(3, 3), sel=(0, 1, 2, 3, 4),
                regs=((p, 255 << 8 | 105), (p, 255 << 8 | 105)), csr=0)
    res = run_case(case)
    if res is None:
        check(False, "counts: the testbed did not end")
        return
    draw, idle, both = res["count"][:3]
    print(f"  instructions: one redraw of a port (_PT_DRAW, 5 buttons) {draw}, "
          f"a poll without change (_PT_POLL, no KEYS block) {idle}, a poll with both ports drawn {both}")
    COUNTS.update(draw=draw, idle=idle, both=both, words=res["words"])
    for nm, n in (("keys_row_3", 5), ("keys3_row_3", 3), ("keys8_row_3", 8)):
        if nm in GOT:
            kstatic, kdraw, kpoll, kidle = GOT[nm]["count"][:4]
            COUNTS.update({f"kstatic{n}": kstatic, f"kdraw{n}": kdraw, f"kpoll{n}": kpoll, f"kidle{n}": kidle})
            print(f"  instructions: the KEYS block with {n} keys: _PT_KSTATIC {kstatic}, _PT_KDRAW {kdraw}, a poll with "
                  f"only the keys changed {kpoll}, a poll without change {kidle}")
    for nm in ("sms_switch", "pce_switch"):
        if nm in GOT:
            c = GOT[nm]["count"]
            settle = (c[4] | c[5] << 16) - (c[2] | c[3] << 16)
            back = (c[6] | c[7] << 16) - settle
            COUNTS.update({nm: (c[0], c[1], c[8], back, c[9], c[10])})
            print(f"  instructions: {nm}: F1 to the keys {c[1]} (of which the stub of FRAME_FULLSCR {c[0]}), its first "
                  f"poll {c[8]}; F1 back to the sticks {back} without the wait (stub {c[0]}), its first poll {c[9]}; "
                  f"another key {c[10]}")
    deep = max((r["stack"] for r in GOT.values()), default=0)
    print(f"  stack: the screen goes at most {deep} words deep (from the caller of PT_RUN, the stubs of the "
          f"Shell included)")
    COUNTS["stack"] = deep
    ram = sum(int(n) for n in re.findall(r"\.BLOCK\s+(\d+)", open(VARS).read()))
    COUNTS["ram"] = ram
    print(f"  ROM: stick_test.asm takes {res['words']} words (code, strings, tables); "
          f"stick_test_vars.asm {ram} words of RAM")


MUTANTS = [
    ("ignored_bits_swapped", "AND     0x2000, R9              ; pin 9 ignored", "AND     0x4000, R9"),
    ("csr_not_restored", "                OR      @R1, @R0\n                RSUB    PT_CORE_IO, 1",
     "                RSUB    PT_CORE_IO, 1"),
    ("test_not_off", "                MOVE    0, @R0\n                MOVE    PT_DEVSEL, R8",
     "                MOVE    1, @R0\n                MOVE    PT_DEVSEL, R8"),
    ("test_not_on", "                MOVE    PT_REGS, R0             ; PT_R_CTL\n                MOVE    1, @R0",
     "                MOVE    PT_REGS, R0\n                MOVE    0, @R0"),
    ("joysticks_not_on", "                OR      R4, @R0\n", ""),
    ("no_core_io", "                MOVE    @R4, @R5\n", ""),
    ("label_next_line", "                MOVE    R8, R1                  ; R1: lines to skip",
     "                MOVE    R8, R1\n                ADD     1, R1"),
    ("label_keeps_space", "_PT_LB_3        CMP     0x0020, @R0", "_PT_LB_3        CMP     0x0021, @R0"),
    ("names_next_entry", "_PT_SL_2        MOVE    R0, R8", "_PT_SL_2        MOVE    R0, R8\n                ADD     1, R8"),
    ("none_selected_not_first", "                MOVE    R2, R0                  ; none selected\n", ""),
    ("num_tens_for_hundreds", "                CMP     0, R1\n                RBRA    _PT_NU_5, Z",
     "                CMP     0, R2\n                RBRA    _PT_NU_5, Z"),
    ("class_swapped", "                MOVE    PT_S_PULLED, R8", "                MOVE    PT_S_OPEN, R8"),
    ("left_right_swapped", "                AND     0x0004, R9", "                AND     0x0008, R9"),
    ("no_redraw_on_state", "                MOVE    R5, @R2\n                MOVE    1, R4\n_PT_PO_2",
     "                MOVE    R5, @R2\n                MOVE    0, R4\n_PT_PO_2"),
    ("type2_from_type1", "ADD     PT_R_TYPE2, R0", "ADD     PT_R_TYPE1, R0"),
    ("box_too_narrow", "PT_W_BOX        .EQU    8", "PT_W_BOX        .EQU    7"),
    ("device_not_restored", "                RSUB    RESTORE_DEVSEL, 1\n", ""),
    ("core_io_keeps_device", "                MOVE    R1, @R0\n                MOVE    R3, @R2\n                DECRB",
     "                DECRB"),
    ("five_without_start", "0x0001, 0x0003, 0x0007, 0x001F,", "0x0001, 0x0003, 0x0007, 0x000F,"),
    ("pin5_class_from_pin9", "                SHR     11, R8", "                SHR     9, R8"),
    ("menu_not_drawn_again", "                RSUB    OPTM_SHOW, 1\n", ""),
    ("origin_x_ignored", "                MOVE    SCR$OSM_M_X, R8\n                MOVE    @R8, R8\n",
     "                XOR     R8, R8\n"),
    # the keys that close the screen
    ("exit_on_any_key", "                CMP     M2M$KEY_HELP, R8\n                RBRA    _PT_LOOP, !Z",
     "                CMP     0, R8\n                RBRA    _PT_LOOP, Z"),
    ("help_does_not_exit", "                CMP     M2M$KEY_HELP, R8", "                CMP     M2M$KEY_F1, R8"),
    ("return_exits", "                CMP     M2M$KEY_RUNSTOP, R8", "                CMP     M2M$KEY_RETURN, R8"),
    # the keyboard bit of the CSR, the order, the wait
    ("kbd_not_on", "                MOVE    PT_CSR_ALL, R4\n", "                MOVE    PT_CSR_JOY, R4\n"),
    ("kbd_on_without_block", "                MOVE    PT_CSR_JOY, R4          ; R4: the bits of the CSR to set",
     "                MOVE    PT_CSR_ALL, R4"),
    ("kbd_not_restored", "                AND     PT_CSR_UNALL, @R0", "                AND     0xFFCF, @R0"),
    ("kbd_not_saved", "                AND     PT_CSR_ALL, R1", "                AND     PT_CSR_JOY, R1"),
    ("no_settle", "                RSUB    _PT_SETTLE, 1\n", ""),
    ("settle_one_tick", "                MOVE    3, R2                   ; R2: changes to wait for",
     "                MOVE    1, R2"),
    ("settle_guard_short", "                MOVE    0xFFFF, R3              ; R3: turns left",
     "                MOVE    1, R3"),
    ("test_off_before_csr", "_PT_RU_3        MOVE    M2M$CSR, R0\n",
     "_PT_RU_3        MOVE    PT_REGS, R0\n                MOVE    0, @R0\n                MOVE    M2M$CSR, R0\n"),
    ("settle_after_test_off",
     "                RSUB    _PT_SETTLE, 1\n                MOVE    M2M$RAMROM_DEV, R0\n"
     "                MOVE    PT_DEVICE, @R0\n                MOVE    M2M$RAMROM_4KWIN, R0\n"
     "                MOVE    0, @R0\n                MOVE    PT_REGS, R0             ; PT_R_CTL\n"
     "                MOVE    0, @R0\n",
     "                MOVE    M2M$RAMROM_DEV, R0\n"
     "                MOVE    PT_DEVICE, @R0\n                MOVE    M2M$RAMROM_4KWIN, R0\n"
     "                MOVE    0, @R0\n                MOVE    PT_REGS, R0             ; PT_R_CTL\n"
     "                MOVE    0, @R0\n                RSUB    _PT_SETTLE, 1\n"),
    ("csr_before_test_on",
     [("                MOVE    PT_REGS, R0             ; PT_R_CTL\n                MOVE    1, @R0\n", ""),
      ("                OR      R4, @R0\n",
       "                OR      R4, @R0\n                MOVE    PT_REGS, R0\n                MOVE    1, @R0\n")]),
    # the KEYS block
    ("keys_not_polled", "                MOVE    PT_KROW, R8             ; the keys (R2: PT_LAST + 4)\n"
     "                MOVE    @R8, R8                 ; R8: the row of the KEYS block\n", "                XOR     R8, R8\n"),
    ("keys_from_reg7", "                ADD     PT_R_KEYS, R1", "                ADD     PT_R_CSR, R1"),
    ("key_name_not_cut", "                MOVE    0, @R3\n                MOVE    PT_S_KBOX, R8",
     "                MOVE    PT_S_KBOX, R8"),
    ("keys_on_small_osm", "PT_KEYS_DY      .EQU    30", "PT_KEYS_DY      .EQU    24"),
    ("box_without_list", "                RBRA    _PT_KB_2, Z\n", ""),
    # (P4C: the end of a loop of five; now one list fewer than PT_KEYCOUNT, four of the Lynx's five)
    ("kbtns_four_lists", "                MOVE    PT_KEYCOUNT, R3         ; R3: the lists left\n",
     "                MOVE    PT_KEYCOUNT, R3\n                SUB     1, R3\n"),
    ("block_without_keys", "                RBRA    _PT_RU_1, Z             ; no keys\n", ""),
    ("kstatic_ignores_row", "                MOVE    R8, R10                 ; R10: the row",
     "                MOVE    PT_ROW_KEYS, R10"),
    ("kdraw_ignores_row", "_PT_KDRAW       SYSCALL(enter, 1)\n",
     "_PT_KDRAW       SYSCALL(enter, 1)\n                MOVE    PT_ROW_KEYS, R8\n"),
    ("keys_lists_from_sticks", "                MOVE    PT_KEYLISTS, R0         ; R0: first, count of key k",
     "                MOVE    PT_LISTS, R0"),
    ("key_buttons_shifted", "                MOVE    PT_KEYBTNS, R1          ; R1: the name of button k",
     "                MOVE    PT_KEYBTNS, R1\n                ADD     1, R1"),
    ("keys_without_dpad", "                RSUB    _PT_DPAD, 1\n                MOVE    PT_KEYLISTS, R0",
     "                MOVE    PT_KEYLISTS, R0"),
    ("footer_not_moved", "                MOVE    PT_ROW_KFOOT, R10\n", ""),
    # the number of keys, the layout of one page or two
    ("fit_ignores_extra_keys", "                ADD     R2, R1\n", ""),
    ("fit_extra_negative", "                XOR     R2, R2\n_PT_RU_0", "_PT_RU_0"),
    ("kfoot_ignores_extra", "                MOVE    PT_ROW_KFOOT, R10\n                ADD     R2, R10\n",
     "                MOVE    PT_ROW_KFOOT, R10\n"),
    ("kbtns_no_guard", "                MOVE    PT_KEYCOUNT, R3         ; R3: the lists left\n                RBRA    _PT_KB_3, Z\n",
     "                MOVE    PT_KEYCOUNT, R3         ; R3: the lists left\n"),
    ("kstatic_five_boxes", "                MOVE    PT_KEYCOUNT, R2         ; (not 0: the block has keys)",
     "                MOVE    5, R2"),
    ("attrs_bit_not_advanced",
     "                SHL     1, R7\n                AND     0xFFFB, SR              ; the next button, a 0 shifted in\n",
     "                AND     0xFFFB, SR              ; the next button, a 0 shifted in\n"),
    # F1 and the pages
    ("f1_on_one_page", "                MOVE    @R0, R1                 ; R1: the page, 0: the only one\n"
     "                RBRA    _PT_F1_9, Z\n", "                MOVE    @R0, R1                 ; R1: the page, 0: the only one\n"),
    ("f1_any_key", "_PT_F1          CMP     M2M$KEY_F1, R8", "_PT_F1          CMP     M2M$KEY_RETURN, R8"),
    ("keys_page_row", "PT_ROW_KPAGE    .EQU    3", "PT_ROW_KPAGE    .EQU    4"),
    ("page2_polls_ports", "                RBRA    _PT_PO_0, !Z\n                ADD     4, R2\n"
     "                RBRA    _PT_PO_K, 1\n", ""),
    ("page2_keys_offset", "                ADD     4, R2\n                RBRA    _PT_PO_K, 1\n",
     "                ADD     3, R2\n                RBRA    _PT_PO_K, 1\n"),
    ("f1_footers_swapped", "                MOVE    PT_S_F1KEYS, R8         ; two: the key of the other one",
     "                MOVE    PT_S_F1STICKS, R8"),
    ("f1_footer_row", "_PT_SC_1        ADD     1, R10\n", "_PT_SC_1        ADD     0, R10\n"),
    ("one_page_draws_f1", "                RBRA    _PT_SC_2, Z             ; one page\n", ""),
    ("keys_page_draws_sticks", "                RBRA    _PT_SC_3, Z             ; the keys: no sticks\n", ""),
    ("leave_to_one_page", "_PT_F1_1        MOVE    1, @R0", "_PT_F1_1        MOVE    0, @R0"),
    ("krow_kept_on_sticks", "                MOVE    0, @R3                  ; before, the wait, then drawn\n", ""),
    # the keyboard bit and the wait at the switches
    ("f1_kbd_not_on", "                OR      PT_CSR_KBD, @R2\n", ""),
    ("f1_kbd_not_off", "                AND     PT_CSR_UNKBD, @R2\n", ""),
    ("f1_kbd_save_ignored", "                OR      R4, @R2\n", ""),
    ("f1_no_core_io_to_keys", "                OR      PT_CSR_KBD, @R2\n                RSUB    PT_CORE_IO, 1\n",
     "                OR      PT_CSR_KBD, @R2\n"),
    ("f1_no_core_io_to_sticks", "                OR      R4, @R2\n                RSUB    PT_CORE_IO, 1\n",
     "                OR      R4, @R2\n"),
    ("f1_no_wait", "                RSUB    _PT_SETTLE, 1           ; (every key released)\n", ""),
    ("f1_wait_with_keyboard_on",
     [("                RSUB    _PT_SETTLE, 1           ; (every key released)\n", ""),
      ("                AND     PT_CSR_UNKBD, @R2\n",
       "                RSUB    _PT_SETTLE, 1\n                AND     PT_CSR_UNKBD, @R2\n")]),
]


def main():
    global QUIET
    args = sys.argv[1:]
    QUIET = "-q" in args
    print(f"stick_test.asm: {SRC}\nM2M: {M2M}")
    check_source()
    run_all()
    counts()
    if "--mutants" in args:
        QUIET = True
        survived = []
        for mutant in MUTANTS:
            name = mutant[0]
            before = len(ERRORS)
            ok = run_all(mutant)
            killed = (not ok) or len(ERRORS) > before
            del ERRORS[before:]
            print(f"  mutant {name:26s} {'killed' if killed else 'SURVIVED'}")
            if not killed:
                survived.append(name)
        QUIET = "-q" in args
        check(not survived, f"{len(MUTANTS)} mutants, all killed" if not survived
              else "mutants survived: " + ", ".join(survived))
    print("RESULT: " + ("PASS" if not ERRORS else f"FAIL ({len(ERRORS)})"))
    return 1 if ERRORS else 0


if __name__ == "__main__":
    sys.exit(main())
