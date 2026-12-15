#!/usr/bin/env python3
"""
P3B: headless test of the Controls submenu in the Shell of the PC Engine core (padkit, as the
P4C callbacks of lynx_callbacks_test.py of Lynx-MEGA65): OSM_SEL_POST (Test the sticks, Default
sticks, Default keys, the HDMI filter), HANDLE_CORE_IO (CD_SERVICE, then PT_CORE_IO) and the
routines and tables of ../pce_controls.asm (PCE_DEFAULTS, PCE_PT_KEYS, PT_LISTS, PT_KEYLISTS,
PT_KEYBTNS).

The script takes OSM_SEL_POST and HANDLE_CORE_IO out of ../m2m-rom.asm and ../pce_controls.asm
as it is, with stubs for the stick test screen (its own test is stick_test_test.py of padkit:
PT_RUN logs "T" and the words of PT_KEYLISTS, PT_CORE_IO logs "P"), the menu (M2M$FORCE_MENU logs
"Z" and sets the setting, M2M$GET_SETTING reads it, OPTM_SHOW logs "W"), LOAD_HDMI_FILTER ("H"),
CD_SERVICE ("C"; it destroys R8-R12) and the device: M2M$RAMROM_DEV and _4KWIN are words of the
testbed, the data window of PCE_DEFAULTS gives the default flags of config.vhd only for the
config device and its window M2M$CFG_OPTM_STDSEL, that of PCE_PT_KEYS the 6-button word only for
PCE_PADMODE_DEV and window 0 (zeros otherwise). One testbed per case runs in the QNICE emulator;
the log, R8, R9 and the device selection are compared with a model of what the code has to do.
Then mutants of the code must make the comparison fail. Also printed: the instructions of each
path (the emulator's cycle counter counts instructions), and HANDLE_CORE_IO of P3 and of P3B with
the real PT_CORE_IO of stick_test.asm (its device words and the CSR as words of the testbed).

Static checks: PT_DEVICE and PCE_PADMODE_DEV are the ids of ../../vhdl/globals.vhd; the pairs of
PCE_DEF_STICKS, PT_LISTS and PCE_KEYLISTS are the first lines and sizes of the lists of
config.vhd; PT_KEYCOUNT is 8; the names of PT_KEYBTNS.

V1.0: HuCards only. Without "#define PCE_CD" in m2m-rom.asm (V1.0) HANDLE_CORE_IO has no
CD_SERVICE: the log is "P" alone, the CD mutants are left out and the counts show V1.0 next to
P3 and P3B. --cd (or the define) tests the CD build of the Shell as in P3B.

Usage:  python3 pce_controls_test.py [--cd]     (ends with "RESULT: PASS")
Needs:  the QNICE assembler, emulator and monitor.out (M2M/rom/tests/README.md) and
        ../osm_const.asm (../make_rom.sh)

done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
"""

import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROMDIR = os.path.abspath(os.path.join(HERE, ".."))
REPO = os.path.abspath(os.path.join(ROMDIR, "..", ".."))
VHDL = os.path.join(REPO, "CORE", "vhdl")
QNICE = os.path.join(REPO, "M2M", "QNICE")
ASM = os.path.join(QNICE, "assembler", "asm")
EMU = os.path.join(QNICE, "emulator", "qnice")
MONITOR = os.path.join(QNICE, "monitor", "monitor.out")

ERRORS = []
QUIET = False
DEV0, WIN0 = 0x1234, 0x0567                     # the device selection of the caller


def check(ok, what):
    if not QUIET:
        print(("  ok    " if ok else "  FAIL  ") + what)
    if not ok:
        ERRORS.append(what)


def osm_consts():
    out = {}
    for l in open(os.path.join(ROMDIR, "osm_const.asm")):
        f = l.split()
        if len(f) >= 3 and f[1].upper() == ".EQU":
            out[f[0]] = int(f[2], 0)
    return out


C = osm_consts()


def config_menu():
    cfg = open(os.path.join(VHDL, "config.vhd"), encoding="latin-1").read()
    gtxt = cfg[cfg.index("constant OPTM_GROUPS : OPTM_GTYPE := ("):cfg.index("); -- OPTM_GROUPS")
                                                                  if "); -- OPTM_GROUPS" in cfg
                                                                  else cfg.index(") -- OPTM_GROUPS")]
    groups = [g.strip().rstrip(",").strip() for g in re.findall(r"^\s*(OPTM_G_[^-\n]*?)\s*(?:--.*)?$", gtxt, re.M)]
    body = cfg[cfg.index("constant OPTM_ITEMS"):cfg.index("constant OPTM_G_HUCARD")]
    items = [t[:-2] for t in re.findall(r'^\s*"((?:[^"\\]|\\n)*)"\s*[&;]', body, re.M)]
    return groups, items


GROUPS, ITEMS = config_menu()
N = len(GROUPS)
STDSEL = [int("OPTM_G_STDSEL" in g) for g in GROUPS]


def group_lines(g):
    return [i for i, x in enumerate(GROUPS) if x.split("+")[0].strip() == g]


# the tables of pce_controls.asm: (the osm_const name of the first line, the size, the group)
DEF_STICKS = [("PCE_OSM_PAD1_1BTN", 6, "OPTM_G_PAD_TYPE1"), ("PCE_OSM_PAD2_1BTN", 6, "OPTM_G_PAD_TYPE2"),
              ("PCE_OSM_MAP_FIRE_I", 9, "OPTM_G_MAP_FIRE"), ("PCE_OSM_MAP_B2_I", 9, "OPTM_G_MAP_B2"),
              ("PCE_OSM_MAP_B3_I", 9, "OPTM_G_MAP_B3"), ("PCE_OSM_MAP_SELECT_I", 9, "OPTM_G_MAP_SELECT"),
              ("PCE_OSM_MAP_START_I", 9, "OPTM_G_MAP_START"), ("PCE_OSM_SIX_OFF", 3, "OPTM_G_SIX_BUTTON")]
KEYLISTS = [("PCE_OSM_KEY_I_FOL", 14, "OPTM_G_KEY_I"), ("PCE_OSM_KEY_II_FOL", 14, "OPTM_G_KEY_II"),
            ("PCE_OSM_KEY_III_Z", 13, "OPTM_G_KEY_III"), ("PCE_OSM_KEY_IV_Z", 13, "OPTM_G_KEY_IV"),
            ("PCE_OSM_KEY_V_Z", 13, "OPTM_G_KEY_V"), ("PCE_OSM_KEY_VI_Z", 13, "OPTM_G_KEY_VI"),
            ("PCE_OSM_KEY_SELECT_Z", 13, "OPTM_G_KEY_SELECT"), ("PCE_OSM_KEY_RUN_Z", 13, "OPTM_G_KEY_RUN")]
KEYBTNS = ["I", "II", "III", "IV", "V", "VI", "Select", "Run"]


# V1.0: CD_SERVICE only with PCE_CD (a line "#define PCE_CD" of m2m-rom.asm, or --cd)
CD = ("--cd" in sys.argv[1:] or
      any(l.strip() == "#define PCE_CD" for l in open(os.path.join(ROMDIR, "m2m-rom.asm"))))


def extract_text(src, start, end):
    a = src.index(start)
    return src[a:src.index(end, a)]


PT_STUBS = '''PT_RUN          INCRB                           ; "T", then the words of PT_KEYLISTS
                MOVE    R8, R1
                MOVE    R9, R2
                MOVE    0x0054, R8
                XOR     R9, R9
                RSUB    TB_LOG, 1
                MOVE    PT_KEYLISTS, R3
                MOVE    16, R4
_TB_PTR_1       MOVE    0x006B, R8
                MOVE    @R3++, R9
                RSUB    TB_LOG, 1
                SUB     1, R4
                RBRA    _TB_PTR_1, !Z
                MOVE    R1, R8
                MOVE    R2, R9
                DECRB
                RET
PT_CORE_IO      INCRB                           ; "P"; keeps every register
                MOVE    R8, R1
                MOVE    R9, R2
                MOVE    0x0050, R8
                XOR     R9, R9
                RSUB    TB_LOG, 1
                MOVE    R1, R8
                MOVE    R2, R9
                DECRB
                RET'''


def code_under_test(mutant=None, real_core_io=False):
    src = open(os.path.join(ROMDIR, "m2m-rom.asm")).read()
    hcio = extract_text(src, "HANDLE_CORE_IO  SYSCALL(enter, 1)", "\n; OSM_SEL_POST callback function")
    post = extract_text(src, "OSM_SEL_POST    INCRB", "\n; OSM_SEL_PRE callback function")
    ctl = open(os.path.join(ROMDIR, "pce_controls.asm")).read()
    if real_core_io:
        st = open(os.path.join(ROMDIR, "stick_test.asm")).read()
        core_io = extract_text(st, "PT_CORE_IO      INCRB", "\n; ----")
        core_io = (core_io.replace("M2M$RAMROM_DEV", "TB_DEV").replace("M2M$RAMROM_4KWIN", "TB_WIN")
                   .replace("M2M$CSR", "TB_CSR").replace("PT_REGS", "TB_PADREGS"))
        stubs = PT_STUBS[:PT_STUBS.index("PT_CORE_IO      INCRB")] + core_io + "\nPT_R_CSR        .EQU    0x0007\n"
    else:
        stubs = PT_STUBS
    ctl = ctl.replace('#include "stick_test.asm"', stubs)
    ctl = ctl.replace("M2M$RAMROM_DEV", "TB_DEV").replace("M2M$RAMROM_4KWIN", "TB_WIN")
    # the data windows: PCE_DEFAULTS (the default flags), PCE_PT_KEYS (the 6-button word)
    for old, new in (("MOVE    M2M$RAMROM_DATA, R4", "RSUB    TB_WINDOW, 1   "),
                     ("MOVE    M2M$RAMROM_DATA, R0", "RSUB    TB_PADWIN, 1   ")):
        if ctl.count(old) != 1:
            sys.exit(f"pce_controls.asm: '{old}' found {ctl.count(old)} times")
        ctl = ctl.replace(old, new)
    s = ("#define PCE_CD\n" if CD else "") + hcio + "\n" + post + "\n" + ctl
    if mutant:
        if s.count(mutant[1]) != 1:
            sys.exit(f"mutant {mutant[0]}: pattern found {s.count(mutant[1])} times")
        s = s.replace(mutant[1], mutant[2])
    return s


def devsel():
    t = open(os.path.join(REPO, "M2M", "rom", "tools.asm")).read()
    a = t.index("SAVE_DEVSEL     INCRB")
    return t[a:t.index("\n; ---", a)].replace("M2M$RAMROM_DEV", "TB_DEV").replace("M2M$RAMROM_4KWIN", "TB_WIN")


def words(name, values):
    rows = [", ".join(f"0x{v:04X}" for v in values[i:i + 12]) for i in range(0, len(values), 12)]
    return f"{name:15s} .DW     " + "\n                .DW     ".join(rows)


def testbed(code, settings, padmode=0, mutant=None, real_core_io=False):
    return f'''#include "{QNICE}/dist_kit/sysdef.asm"
#include "{QNICE}/dist_kit/monitor.def"
#include "{REPO}/M2M/rom/sysdef.asm"

                .ORG    0x8000
                MOVE    0xFEE0, SP
                MOVE    IO$CYC_STATE, R0        ; count the instructions of the case
                MOVE    1, @R0
                MOVE    0x1A1A, R10             ; R10 - R12: must be kept
                MOVE    0x2B2B, R11
                MOVE    0x3C3C, R12
{code}
                MOVE    IO$CYC_LO, R3           ; instructions so far
                MOVE    @R3, R3
                MOVE    R8, R0
                MOVE    R9, R1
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
                MOVE    R10, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    R11, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    R12, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_S_I, R8
                SYSCALL(puts, 1)
                MOVE    R3, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_S_D, R8              ; the device selection, the register of the screen
                SYSCALL(puts, 1)
                MOVE    TB_DEV, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    TB_WIN, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    TB_PADREGS, R8
                ADD     7, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_S_G, R8              ; the calls of M2M$GET_SETTING
                SYSCALL(puts, 1)
                MOVE    TB_GETS, R8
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

; log: tag (R8) and value (R9); keeps every register
TB_LOG          INCRB
                MOVE    TB_LOGPTR, R0
                MOVE    @R0, R1
                MOVE    R8, @R1++
                MOVE    R9, @R1++
                MOVE    0, @R1
                MOVE    R1, @R0
                DECRB
                RET
TB_TAG          INCRB                           ; log tag R8 with value 0; keeps every register
                MOVE    R9, R1
                XOR     R9, R9
                RSUB    TB_LOG, 1
                MOVE    R1, R9
                DECRB
                RET
M2M$FORCE_MENU  INCRB                           ; "Z": line << 1 | value; the setting is set
                MOVE    TB_SETTINGS, R0
                ADD     R8, R0
                MOVE    R9, @R0
                MOVE    R8, R1
                MOVE    R9, R2
                SHL     1, R8
                OR      R8, R9
                MOVE    0x005A, R8
                RSUB    TB_LOG, 1
                MOVE    R1, R8
                MOVE    R2, R9
                DECRB
                RET
M2M$GET_SETTING INCRB                           ; counted in TB_GETS (no log)
                MOVE    TB_SETTINGS, R0
                ADD     R8, R0
                MOVE    @R0, R9
                MOVE    TB_GETS, R0
                ADD     1, @R0
                DECRB
                RET
OPTM_SHOW       MOVE    R8, @--SP               ; "W": the menu drawn again
                MOVE    0x0057, R8
                RSUB    TB_TAG, 1
                MOVE    @SP++, R8
                RET
LOAD_HDMI_FILTER MOVE   R8, @--SP               ; "H"
                MOVE    0x0048, R8
                RSUB    TB_TAG, 1
                MOVE    @SP++, R8
                RET
CD_SERVICE      MOVE    0x0043, R8              ; "C"; destroys R8 - R12, as it may
                RSUB    TB_TAG, 1
                MOVE    0xDEAD, R8
                MOVE    0xDEAD, R9
                MOVE    0xDEAD, R10
                MOVE    0xDEAD, R11
                MOVE    0xDEAD, R12
                RET
; the data window of PCE_DEFAULTS: R4 = TB_STDSEL (the default flags of config.vhd) for the
; config device and its window M2M$CFG_OPTM_STDSEL, else TB_ZEROS
TB_WINDOW       MOVE    R5, @--SP
                MOVE    TB_ZEROS, R4
                MOVE    TB_DEV, R5
                CMP     M2M$CONFIG, @R5
                RBRA    _TB_WIN_R, !Z
                MOVE    TB_WIN, R5
                CMP     M2M$CFG_OPTM_STDSEL, @R5
                RBRA    _TB_WIN_R, !Z
                MOVE    TB_STDSEL, R4
_TB_WIN_R       MOVE    @SP++, R5
                RET
; the data window of PCE_PT_KEYS: R0 = TB_PADMODE for the device 0x0108 (C_DEV_PCE_PADMODE),
; window 0, else TB_ZEROS
TB_PADWIN       MOVE    R5, @--SP
                MOVE    TB_ZEROS, R0
                MOVE    TB_DEV, R5
                CMP     0x0108, @R5
                RBRA    _TB_PW_R, !Z
                MOVE    TB_WIN, R5
                CMP     0, @R5
                RBRA    _TB_PW_R, !Z
                MOVE    TB_PADMODE, R0
_TB_PW_R        MOVE    @SP++, R5
                RET
{devsel()}
; HANDLE_CORE_IO of P3 (main-69155f29), for the instruction counts
TB_P3_HCIO      SYSCALL(enter, 1)
                RSUB    CD_SERVICE, 1
                SYSCALL(leave, 1)
                RET
#include "{ROMDIR}/osm_const.asm"
{code_under_test(mutant, real_core_io)}

TB_S_R          .ASCII_W "R "
TB_S_I          .ASCII_W "I "
TB_S_D          .ASCII_W "D "
TB_S_L          .ASCII_W "L "
TB_S_G          .ASCII_W "G "
TB_GETS         .DW     0
TB_S_SP         .ASCII_W " "
TB_S_END        .ASCII_W "END\\n"
TB_DEV          .DW     0x{DEV0:04X}
TB_WIN          .DW     0x{WIN0:04X}
TB_CSR          .DW     0x00FF
TB_PADMODE      .DW     0x{padmode:04X}
TB_PADREGS      .BLOCK  16
TB_ZEROS        .BLOCK  {N + 16}
{words("TB_STDSEL", STDSEL)}
{words("TB_SETTINGS", settings)}
PT_KEYLISTS     .BLOCK  16
TB_LOGPTR       .DW     TB_LOGBUF
TB_LOGBUF       .DW     0
'''


def run_case(code, settings, padmode=0, mutant=None, real_core_io=False):
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "tb.asm"), "w").write(testbed(code, settings, padmode, mutant, real_core_io))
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
        regs = [int(x, 16) for x in next(l for l in lines if l.startswith("R ")).split()[1:]]
        ins = int(next(l for l in lines if l.startswith("I ")).split()[1], 16)
        dev = [int(x, 16) for x in next(l for l in lines if l.startswith("D ")).split()[1:]]
        log = [(chr(int(l.split()[1], 16)), int(l.split()[2], 16)) for l in lines if l.startswith("L ")]
        gets = int(next(l for l in lines if l.startswith("G ")).split()[1], 16)
        return {"r8": regs[0], "r9": regs[1], "r10_12": regs[2:5], "ins": ins, "dev": dev[:2], "csr7": dev[2],
                "log": log, "gets": gets}


def defaults():
    return list(STDSEL)


def select(settings, first, count, k):
    for i in range(count):
        settings[first + i] = 1 if i == k else 0


def sel_post(group, value=1):
    return f'''                MOVE    {group}, R8
                MOVE    {value}, R9
                MOVE    M2M$KEY_RETURN, R10
                RSUB    OSM_SEL_POST, 1
                MOVE    0x1A1A, R10             ; (R10 is an input of OSM_SEL_POST)'''


def z(line, value):
    return ("Z", line << 1 | value)


def model_keylists(settings, six):
    pairs = [(C[n], size) for n, size, _ in KEYLISTS]
    if settings[C["PCE_OSM_KEY_I_FOL"]]:
        pairs[0] = (C["PCE_OSM_KEY_I_FOL"] + 2 + six, 1)       # X, with the protocol C
    if settings[C["PCE_OSM_KEY_II_FOL"]]:
        pairs[1] = (C["PCE_OSM_KEY_II_FOL"] + 1 + six, 1)      # Z, with the protocol X
    if not six:
        for k in range(2, 6):
            pairs[k] = (pairs[k][0], 0)
    return [w for p in pairs for w in p]


def model_defaults(settings, table):
    out = []
    for name, size, _ in table:
        first = C[name]
        d = [first + i for i in range(size) if STDSEL[first + i]]
        if d and not settings[d[0]]:
            out.append(z(d[0], 1))
    return out


def ok_common(r, what):
    return (r is not None and r["r8"] == 0 and r["r9"] == 0 and r["r10_12"] == [0x1A1A, 0x2B2B, 0x3C3C]
            and r["dev"] == [DEV0, WIN0])


# the settings of the cases: (what, changes: (osm name of the first line, size, the selected entry))
CHANGED_STICKS = [("Port 1 3 btn Amiga, Fire VI, B3 Nothing, 6-button On",
                   [("PCE_OSM_PAD1_1BTN", 6, 5), ("PCE_OSM_MAP_FIRE_I", 9, 5), ("PCE_OSM_MAP_B3_I", 9, 8),
                    ("PCE_OSM_SIX_OFF", 3, 2)]),
                  ("Port 2 1 button, B2 I, Select Run, Start Nothing, 6-button Off",
                   [("PCE_OSM_PAD2_1BTN", 6, 0), ("PCE_OSM_MAP_B2_I", 9, 0), ("PCE_OSM_MAP_SELECT_I", 9, 7),
                    ("PCE_OSM_MAP_START_I", 9, 8), ("PCE_OSM_SIX_OFF", 3, 0)]),
                  ("every list changed", [(n, s, (s - 1) if s > 1 else 0) for n, s, _ in DEF_STICKS])]
CHANGED_KEYS = [("I Space, II Q, III C, Run A", [("PCE_OSM_KEY_I_FOL", 14, 12), ("PCE_OSM_KEY_II_FOL", 14, 8),
                                                ("PCE_OSM_KEY_III_Z", 13, 2), ("PCE_OSM_KEY_RUN_Z", 13, 4)]),
                ("IV W, V 1, VI 2, Select V", [("PCE_OSM_KEY_IV_Z", 13, 8), ("PCE_OSM_KEY_V_Z", 13, 9),
                                               ("PCE_OSM_KEY_VI_Z", 13, 10), ("PCE_OSM_KEY_SELECT_Z", 13, 3)]),
                ("every list on its first key", [(n, s, 1 if s == 14 else 0) for n, s, _ in KEYLISTS]),
                ("every list on Return", [(n, s, s - 1) for n, s, _ in KEYLISTS])]


def settings_with(changes):
    s = defaults()
    for name, size, k in changes:
        select(s, C[name], size, k)
    return s


def run_all(mutant=None):
    # Test the sticks: the line cleared at once, the Keys lists of the moment, then the screen
    for what, changes, padmodes in (
            ("the default keys", [], (0x0000, 0x0001, 0xFFFE, 0x0003)),
            ("I Space, II Q (no follow line)", [("PCE_OSM_KEY_I_FOL", 14, 12), ("PCE_OSM_KEY_II_FOL", 14, 8)],
             (0x0000, 0x0001)),
            ("I on its follow line, II Return", [("PCE_OSM_KEY_II_FOL", 14, 13)], (0x0000, 0x0001)),
            ("I X, II on its follow line, III Q", [("PCE_OSM_KEY_I_FOL", 14, 2), ("PCE_OSM_KEY_III_Z", 13, 7)],
             (0x0000, 0x0001))):
        for pm in padmodes:
            s = settings_with(changes)
            r = run_case(sel_post("PCE_OPTM_G_PAD_TEST"), s, pm, mutant)
            six = pm & 1
            exp = [z(C["PCE_OSM_PAD_TEST"], 0), ("T", 0)] + [("k", w) for w in model_keylists(s, six)]
            good = ok_common(r, what) and r["log"] == exp
            check(good, f"Test the sticks, {what}, 6-button word {pm:04X}: line {C['PCE_OSM_PAD_TEST']} cleared, "
                        f"PT_KEYLISTS {model_keylists(s, six)}, then PT_RUN; device and registers kept"
                        + ("" if good or r is None else f" (got {r['log']}, R8 {r['r8']:04X} R9 {r['r9']:04X} "
                                                       f"dev {r['dev']})"))
    # Default sticks: the line cleared, Turbo Tap and Flip off, the lists back to their defaults
    # (only those that are not there), the submenu drawn again
    for what, changes in [("everything at its default", [])] + CHANGED_STICKS:
        s = settings_with(changes)
        for tt, fl in ((0, 0), (1, 1), (1, 0)):
            s2 = list(s)
            s2[C["PCE_OSM_TURBOTAP"]], s2[C["PCE_OSM_FLIP_JOYS"]] = tt, fl
            r = run_case(sel_post("PCE_OPTM_G_DEF_STICKS"), s2, 0, mutant)
            exp = ([z(C["PCE_OSM_DEF_STICKS"], 0), z(C["PCE_OSM_TURBOTAP"], 0), z(C["PCE_OSM_FLIP_JOYS"], 0)]
                   + model_defaults(s2, DEF_STICKS) + [("W", 0)])
            good = ok_common(r, what) and r["log"] == exp
            check(good, f"Default sticks, {what}, Turbo Tap {tt} Flip {fl}: {len(exp) - 4} lists set back, "
                        "Turbo Tap and Flip off, the menu drawn again"
                        + ("" if good or r is None else f" (got {r['log']}, expected {exp})"))
    # Default keys
    for what, changes in [("everything at its default", [])] + CHANGED_KEYS:
        s = settings_with(changes)
        r = run_case(sel_post("PCE_OPTM_G_DEF_KEYS"), s, 0, mutant)
        exp = [z(C["PCE_OSM_DEF_KEYS"], 0)] + model_defaults(s, KEYLISTS) + [("W", 0)]
        good = ok_common(r, what) and r["log"] == exp
        check(good, f"Default keys, {what}: {len(exp) - 2} lists set back, the menu drawn again"
                    + ("" if good or r is None else f" (got {r['log']}, expected {exp})"))
    # a list without a line selected (the Shell between two values) gets its default too
    s = defaults()
    select(s, C["PCE_OSM_KEY_RUN_Z"], 13, 99)
    r = run_case(sel_post("PCE_OPTM_G_DEF_KEYS"), s, 0, mutant)
    check(ok_common(r, "") and r["log"] == [z(C["PCE_OSM_DEF_KEYS"], 0), z(C["PCE_OSM_KEY_RUN_Z"] + 12, 1), ("W", 0)],
          "Default keys: the list of Run without a selected line gets Return")
    # the HDMI filter as before; every other line: nothing
    r = run_case(sel_post("PCE_OPTM_G_HDMI_FILTER"), defaults(), 0, mutant)
    check(ok_common(r, "") and r["log"] == [("H", 0)], "OSM_SEL_POST HDMI filter: LOAD_HDMI_FILTER, R8 = R9 = 0")
    for g in ("PCE_OPTM_G_TURBOTAP", "PCE_OPTM_G_FLIP_JOYS", "PCE_OPTM_G_PAD_TYPE1", "PCE_OPTM_G_MAP_FIRE",
              "PCE_OPTM_G_KEY_I", "PCE_OPTM_G_SIX_BUTTON", "PCE_OPTM_G_MB128", "PCE_OPTM_G_CD_FAST"):
        r = run_case(sel_post(g), defaults(), 0, mutant)
        check(ok_common(r, "") and r["log"] == [], f"OSM_SEL_POST {g}: nothing, R8 = R9 = 0")
    # HANDLE_CORE_IO: the drive first (as in P3), then the CSR to the register; R8 - R12 kept
    # (V1.0 without the CD: the sticks alone)
    r = run_case('''                MOVE    0x0808, R8
                MOVE    0x0909, R9
                RSUB    HANDLE_CORE_IO, 1''', defaults(), 0, mutant)
    exp = [("C", 0), ("P", 0)] if CD else [("P", 0)]
    check(r is not None and r["log"] == exp and r["r8"] == 0x0808 and r["r9"] == 0x0909
          and r["r10_12"] == [0x1A1A, 0x2B2B, 0x3C3C] and r["dev"] == [DEV0, WIN0],
          ("HANDLE_CORE_IO: CD_SERVICE, then PT_CORE_IO" if CD else "HANDLE_CORE_IO (V1.0, no CD): PT_CORE_IO alone")
          + "; R8 - R12 kept")
    # PCE_DEFAULTS alone: R8 and R9 kept, the device selection kept
    s = settings_with([("PCE_OSM_MAP_FIRE_I", 9, 3)])
    r = run_case('''                MOVE    PCE_DEF_STICKS, R8
                MOVE    PCE_DEF_STICKS_N, R9
                RSUB    PCE_DEFAULTS, 1
                CMP     PCE_DEF_STICKS, R8
                RBRA    _TB_BAD, !Z
                CMP     PCE_DEF_STICKS_N, R9
                RBRA    _TB_BAD, !Z
                XOR     R8, R8
                XOR     R9, R9
                RBRA    _TB_OK, 1
_TB_BAD         MOVE    0xBAD0, R8
_TB_OK          NOP''', s, 0, mutant)
    check(ok_common(r, "") and r["log"] == [z(C["PCE_OSM_MAP_FIRE_I"], 1)],
          "PCE_DEFAULTS: Fire back to I, R8 and R9 kept, the device selection kept")
    # PCE_PT_KEYS alone: R8 - R12 and the device selection kept
    r = run_case('''                MOVE    0x0808, R8
                MOVE    0x0909, R9
                RSUB    PCE_PT_KEYS, 1
                CMP     0x0808, R8
                RBRA    _TB_BAD, !Z
                CMP     0x0909, R9
                RBRA    _TB_BAD, !Z
                XOR     R8, R8
                XOR     R9, R9
                RBRA    _TB_OK, 1
_TB_BAD         MOVE    0xBAD0, R8
_TB_OK          NOP''', defaults(), 1, mutant)
    check(ok_common(r, "") and r["log"] == [], "PCE_PT_KEYS: R8 - R12 kept, the device selection kept")


def static_checks():
    glb = open(os.path.join(VHDL, "globals.vhd")).read()
    ctl = open(os.path.join(ROMDIR, "pce_controls.asm")).read()
    vhd = lambda n: int(re.search(r'constant %s\s*:\s*std_logic_vector\(15 downto 0\) := x"([0-9A-Fa-f]{4})"' % n,
                                  glb).group(1), 16)
    asm = lambda n: int(re.search(r"^%s\s+\.EQU\s+(0x[0-9A-Fa-f]+|\d+)" % n, ctl, re.M).group(1), 0)
    check(asm("PT_DEVICE") == vhd("C_DEV_PCE_PAD"), f"PT_DEVICE {asm('PT_DEVICE'):#06x} = C_DEV_PCE_PAD of globals.vhd")
    check(asm("PCE_PADMODE_DEV") == vhd("C_DEV_PCE_PADMODE"),
          f"PCE_PADMODE_DEV {asm('PCE_PADMODE_DEV'):#06x} = C_DEV_PCE_PADMODE of globals.vhd")
    check(asm("PT_KEYCOUNT") == len(KEYLISTS) == 8 and asm("PCE_DEF_STICKS_N") == len(DEF_STICKS),
          f"PT_KEYCOUNT {asm('PT_KEYCOUNT')} (8 keys), PCE_DEF_STICKS_N {asm('PCE_DEF_STICKS_N')}")

    def table(label, n):
        a = ctl.index(label)
        rows = re.findall(r"\.DW\s+(\w+),\s*(\d+)", ctl[a:])[:n]
        return [(x, int(y)) for x, y in rows]
    st = table("PCE_DEF_STICKS  .DW", len(DEF_STICKS))
    check(st == [(n, s) for n, s, _ in DEF_STICKS] and re.search(
          r"PCE_DEF_STICKS  \.DW     PCE_OSM_PAD1_1BTN, 6\n\s+\.DW     PCE_OSM_PAD2_1BTN, 6\nPT_LISTS", ctl),
          f"PCE_DEF_STICKS: the two stick types, then PT_LISTS (five lists), then the 6-button pad: {st}")
    kl = table("PCE_KEYLISTS    .DW", len(KEYLISTS))
    check(kl == [(n, s) for n, s, _ in KEYLISTS], f"PCE_KEYLISTS: the eight Keys lists in the order of register 8: {kl}")
    for n, size, g in DEF_STICKS + KEYLISTS:
        lines = group_lines(g)
        check(lines and lines[0] == C[n] and len(lines) == size and lines == list(range(C[n], C[n] + size)),
              f"{n} = {C[n]}, {size} lines: the lines of {g} in config.vhd ({ITEMS[C[n]].strip()!r} first)")
    for n, off, key in (("PCE_OSM_KEY_I_FOL", 2, "X"), ("PCE_OSM_KEY_I_FOL", 3, "C"), ("PCE_OSM_KEY_II_FOL", 1, "Z"),
                        ("PCE_OSM_KEY_II_FOL", 2, "X")):
        check(ITEMS[C[n] + off].strip() == key, f"PCE_PT_KEYS: line {n} + {off} is the key {key}")
    names = re.findall(r'^PT_KB_\w+\s+\.ASCII_W\s+"([^"]*)"', ctl, re.M)
    btns = re.search(r"^PT_KEYBTNS\s+\.DW\s+(.*?)\n(?:\s+\.DW\s+(.*?)\n)?", ctl, re.M)
    order = [x.strip() for part in btns.groups() if part for x in part.split(",")]
    check(names == KEYBTNS and len(order) == 8 and all(len(x) <= 11 for x in names),
          f"PT_KEYBTNS: {names} (at most 11 characters), {len(order)} pointers")
    check(not re.search(r"^\s*[A-Za-z_$][\w$.]*\s+\.EQU\s+[A-Za-z_$]", ctl, re.M | re.I),
          "pce_controls.asm: no .EQU whose value is a symbol")


MUTANTS = [
    ("pad_test_line_kept", "_OSM_SEL_PADT   MOVE    PCE_OSM_PAD_TEST, R8\n                XOR     R9, R9\n                RSUB    M2M$FORCE_MENU, 1\n",
     "_OSM_SEL_PADT   MOVE    PCE_OSM_PAD_TEST, R8\n                XOR     R9, R9\n"),
    ("pad_test_no_keys", "                RSUB    PCE_PT_KEYS, 1\n                RSUB    PT_RUN, 1", "                RSUB    PT_RUN, 1"),
    ("pad_test_wrong_group", "CMP     PCE_OPTM_G_PAD_TEST, R8", "CMP     PCE_OPTM_G_PAD_TYPE1, R8"),
    ("pad_test_falls_through", "                RSUB    PT_RUN, 1\n                RBRA    _OSM_SEL_PST_R, 1", "                RSUB    PT_RUN, 1"),
    ("def_keys_group_swapped", "CMP     PCE_OPTM_G_DEF_KEYS, R8", "CMP     PCE_OPTM_G_DEF_STICKS, R8"),
    ("def_sticks_line_kept", "_OSM_SEL_DSTK   MOVE    PCE_OSM_DEF_STICKS, R8\n                XOR     R9, R9\n                RSUB    M2M$FORCE_MENU, 1\n",
     "_OSM_SEL_DSTK   MOVE    PCE_OSM_DEF_STICKS, R8\n                XOR     R9, R9\n"),
    ("def_keys_line_kept", "_OSM_SEL_DKEY   MOVE    PCE_OSM_DEF_KEYS, R8\n                XOR     R9, R9\n                RSUB    M2M$FORCE_MENU, 1\n",
     "_OSM_SEL_DKEY   MOVE    PCE_OSM_DEF_KEYS, R8\n                XOR     R9, R9\n"),
    ("def_no_redraw", "_OSM_SEL_DEF    RSUB    PCE_DEFAULTS, 1\n                RSUB    OPTM_SHOW, 1\n", "_OSM_SEL_DEF    RSUB    PCE_DEFAULTS, 1\n"),
    ("turbotap_kept", "                MOVE    PCE_OSM_TURBOTAP, R8            ; R9 = 0: off\n                RSUB    M2M$FORCE_MENU, 1\n", ""),
    ("flip_kept", "                MOVE    PCE_OSM_FLIP_JOYS, R8\n                RSUB    M2M$FORCE_MENU, 1\n", ""),
    ("def_sticks_no_six", "PCE_DEF_STICKS_N .EQU   8", "PCE_DEF_STICKS_N .EQU   7"),
    ("def_keys_seven", "                MOVE    PCE_KEYLISTS, R8                ; the eight Keys lists\n                MOVE    PT_KEYCOUNT, R9",
     "                MOVE    PCE_KEYLISTS, R8                ; the eight Keys lists\n                MOVE    7, R9"),
    ("def_sticks_from_lists", "                MOVE    PCE_DEF_STICKS, R8              ; the stick types, the",
     "                MOVE    PT_LISTS, R8"),
    ("def_wrong_window", "MOVE    M2M$CFG_OPTM_STDSEL, @R4", "MOVE    M2M$CFG_OPTM_GROUPS, @R4"),
    ("def_wrong_device", "MOVE    M2M$CONFIG, @R4", "MOVE    PT_DEVICE, @R4"),
    ("def_set_off", "                MOVE    1, R9\n                RSUB    M2M$FORCE_MENU, 1\n\n_PCE_DEF_NEXT",
     "                XOR     R9, R9\n                RSUB    M2M$FORCE_MENU, 1\n\n_PCE_DEF_NEXT"),
    ("def_always_set", "                CMP     0, R9\n                RBRA    _PCE_DEF_NEXT, !Z\n", ""),
    ("def_devsel_lost", "                MOVE    SP, R8\n                RSUB    RESTORE_DEVSEL, 1\n                ADD     2, SP\n                SYSCALL(leave, 1)\n                RET\n\n; ----",
     "                ADD     2, SP\n                SYSCALL(leave, 1)\n                RET\n\n; ----"),
    ("b3_list_short", "                .DW     PCE_OSM_MAP_B3_I, 9", "                .DW     PCE_OSM_MAP_B3_I, 7"),
    ("run_keys_short", "                .DW     PCE_OSM_KEY_RUN_Z, 13", "                .DW     PCE_OSM_KEY_RUN_Z, 12"),
    ("keylists_swapped", "PCE_KEYLISTS    .DW     PCE_OSM_KEY_I_FOL, 14\n                .DW     PCE_OSM_KEY_II_FOL, 14",
     "PCE_KEYLISTS    .DW     PCE_OSM_KEY_II_FOL, 14\n                .DW     PCE_OSM_KEY_I_FOL, 14"),
    ("ppk_six_inverted", "_PPK_SIX        CMP     0, R3                   ; the protocol: III-VI as they are\n                RBRA    _PPK_RET, !Z",
     "_PPK_SIX        CMP     0, R3                   ; the protocol: III-VI as they are\n                RBRA    _PPK_RET, Z"),
    ("ppk_six_ignored", "                ADD     2, R8                   ; the list: it, Z, X, C, ...: X,\n                ADD     R3, R8",
     "                ADD     2, R8                   ; the list: it, Z, X, C, ...: X,\n                NOP"),
    ("ppk_i_offset", "                ADD     2, R8                   ; the list: it, Z, X, C, ...: X,",
     "                ADD     1, R8                   ; the list: it, Z, X, C, ...: X,"),
    ("ppk_ii_offset", "                ADD     1, R8                   ; Z, with the protocol X",
     "                ADD     2, R8                   ; Z, with the protocol X"),
    ("ppk_ii_six_ignored", "                ADD     1, R8                   ; Z, with the protocol X\n                ADD     R3, R8",
     "                ADD     1, R8                   ; Z, with the protocol X\n                NOP"),
    ("ppk_i_follow_ignored", "                CMP     0, R9\n                RBRA    _PPK_II, Z", "                CMP     0, R9\n                RBRA    _PPK_II, 1"),
    ("ppk_i_always", "                CMP     0, R9\n                RBRA    _PPK_II, Z", "                CMP     0, R9\n                NOP"),
    ("ppk_ii_follow_ignored", "                CMP     0, R9\n                RBRA    _PPK_SIX, Z", "                CMP     0, R9\n                RBRA    _PPK_SIX, 1"),
    ("ppk_i_size", "                MOVE    PT_KEYLISTS, R0\n                MOVE    R8, @R0++\n                MOVE    1, @R0\n\n_PPK_II",
     "                MOVE    PT_KEYLISTS, R0\n                MOVE    R8, @R0++\n                MOVE    14, @R0\n\n_PPK_II"),
    ("ppk_ii_pair", "                MOVE    PT_KEYLISTS, R0\n                ADD     2, R0\n                MOVE    R8, @R0++",
     "                MOVE    PT_KEYLISTS, R0\n                ADD     4, R0\n                MOVE    R8, @R0++"),
    ("ppk_padmode_dev", "PCE_PADMODE_DEV .EQU    0x0108", "PCE_PADMODE_DEV .EQU    0x0107"),
    # (the device words of the testbed: M2M$RAMROM_DEV and _4KWIN are TB_DEV and TB_WIN here)
    ("ppk_padmode_window", "                MOVE    PCE_PADMODE_DEV, @R0\n                MOVE    TB_WIN, R0\n                MOVE    0, @R0",
     "                MOVE    PCE_PADMODE_DEV, @R0\n                MOVE    TB_WIN, R0\n                MOVE    1, @R0"),
    ("ppk_padmode_all_bits", "                MOVE    @R0, R3\n                AND     0x0001, R3", "                MOVE    @R0, R3"),
    ("ppk_nobox_three", "                MOVE    4, R2\n_PPK_NOBOX", "                MOVE    3, R2\n_PPK_NOBOX"),
    ("ppk_nobox_offset", "                ADD     5, R0                   ; pairs of III, IV, V and VI",
     "                ADD     4, R0                   ; pairs of III, IV, V and VI"),
    ("ppk_copy_short", "                MOVE    PT_KEYCOUNT, R2\n_PPK_COPY", "                MOVE    7, R2\n_PPK_COPY"),
    ("ppk_devsel_lost", "                RSUB    RESTORE_DEVSEL, 1\n                ADD     2, SP\n\n                MOVE    PCE_OSM_KEY_I_FOL, R8",
     "                ADD     2, SP\n\n                MOVE    PCE_OSM_KEY_I_FOL, R8"),
    ("core_io_no_sticks", "                RSUB    PT_CORE_IO, 1           ; P3B: the sticks (pce_controls.asm)\n", ""),
    ("hdmi_filter_lost", "                RSUB    LOAD_HDMI_FILTER, 1             ; reset\n", ""),
    ("result_not_cleared", "_OSM_SEL_PST_R  XOR     R8, R8\n", "_OSM_SEL_PST_R  NOP\n"),
]
# V1.0: with the CD (PCE_CD) the drive comes first
CD_MUTANTS = [
    ("core_io_sticks_first", "                RSUB    CD_SERVICE, 1           ; CD1: the CD-ROM drive (pce_cd.asm)\n#endif\n"
                             "                RSUB    PT_CORE_IO, 1           ; P3B: the sticks (pce_controls.asm)",
     "#endif\n                RSUB    PT_CORE_IO, 1           ; P3B: the sticks (pce_controls.asm)\n#ifdef PCE_CD\n"
     "                RSUB    CD_SERVICE, 1           ; CD1: the CD-ROM drive (pce_cd.asm)\n#endif"),
    ("core_io_no_cd", "                RSUB    CD_SERVICE, 1           ; CD1: the CD-ROM drive (pce_cd.asm)\n", ""),
]
if CD:
    MUTANTS += CD_MUTANTS


def instruction_counts():
    base = run_case("", defaults())["ins"]
    s_changed = settings_with(CHANGED_STICKS[2][1])
    k_changed = settings_with(CHANGED_KEYS[2][1])
    # the stubs of the Shell, each with its RSUB (a call costs that much in the counts below)
    stub = {"Z": run_case("                XOR     R8, R8\n                XOR     R9, R9\n"
                          "                RSUB    M2M$FORCE_MENU, 1", defaults())["ins"] - base - 2,
            "G": run_case("                XOR     R8, R8\n                RSUB    M2M$GET_SETTING, 1", defaults())["ins"] - base - 1,
            "W": run_case("                RSUB    OPTM_SHOW, 1", defaults())["ins"] - base,
            "T": run_case("                RSUB    PT_RUN, 1", defaults())["ins"] - base,
            "H": run_case("                RSUB    LOAD_HDMI_FILTER, 1", defaults())["ins"] - base}
    print("QNICE instructions of the stubs of the testbed, each with its RSUB: M2M$FORCE_MENU %(Z)d, "
          "M2M$GET_SETTING %(G)d, OPTM_SHOW %(W)d, PT_RUN %(T)d, LOAD_HDMI_FILTER %(H)d" % stub)
    cases = [
        ("OSM_SEL_POST Test the sticks, 6-button off", sel_post("PCE_OPTM_G_PAD_TEST"), defaults(), 0),
        ("OSM_SEL_POST Test the sticks, 6-button on", sel_post("PCE_OPTM_G_PAD_TEST"), defaults(), 1),
        ("PCE_PT_KEYS, the default keys, 6-button off", "                RSUB    PCE_PT_KEYS, 1", defaults(), 0),
        ("PCE_PT_KEYS, the default keys, 6-button on", "                RSUB    PCE_PT_KEYS, 1", defaults(), 1),
        ("OSM_SEL_POST Default sticks, all at the defaults", sel_post("PCE_OPTM_G_DEF_STICKS"), defaults(), 0),
        ("OSM_SEL_POST Default sticks, all eight lists changed", sel_post("PCE_OPTM_G_DEF_STICKS"), s_changed, 0),
        ("OSM_SEL_POST Default keys, all at the defaults", sel_post("PCE_OPTM_G_DEF_KEYS"), defaults(), 0),
        ("OSM_SEL_POST Default keys, all eight lists changed", sel_post("PCE_OPTM_G_DEF_KEYS"), k_changed, 0),
        ("OSM_SEL_POST HDMI filter", sel_post("PCE_OPTM_G_HDMI_FILTER"), defaults(), 0),
        ("OSM_SEL_POST another line (Turbo Tap)", sel_post("PCE_OPTM_G_TURBOTAP"), defaults(), 0),
    ]
    print(f"QNICE instructions (testbed overhead of {base} removed; OSM_SEL_POST with its RSUB, without the 4 "
          "MOVEs of the call): own = without the stubs, then the calls of the stubs")
    for name, code, s, pm in cases:
        r = run_case(code, s, pm)
        total = r["ins"] - base - (4 if "OSM_SEL_POST" in code else 0)
        calls = {k: sum(1 for t, _ in r["log"] if t == k) for k in "ZWTH"}
        calls["G"] = r["gets"]
        own = total - sum(n * stub[k] for k, n in calls.items())
        print(f"  {own:6d} own, {total:6d} with the stubs  {name}  (FORCE_MENU x{calls['Z']}, GET_SETTING x{calls['G']}, "
              f"OPTM_SHOW x{calls['W']}, PT_RUN x{calls['T']}, LOAD_HDMI_FILTER x{calls['H']})")
    # HANDLE_CORE_IO with an empty CD_SERVICE: P3 and P3B with the real PT_CORE_IO
    p3 = '''                RSUB    TB_P3_HCIO, 1'''
    p3b = '''                RSUB    HANDLE_CORE_IO, 1'''
    stub_cd = run_case('''                RSUB    CD_SERVICE, 1''', defaults(), 0, None, True)["ins"] - base
    rp3 = run_case(p3, defaults(), 0, None, True)
    rp3b = run_case(p3b, defaults(), 0, None, True)
    ok = rp3b is not None and rp3b["csr7"] == 0x00FF and rp3b["dev"] == [DEV0, WIN0]
    check(ok, "HANDLE_CORE_IO with the real PT_CORE_IO: the CSR (0x00FF) in register 7, the device selection kept")
    print(f"  {rp3['ins'] - base - stub_cd:6d}  HANDLE_CORE_IO of P3 without CD_SERVICE (its stub of {stub_cd} removed)")
    if CD:
        print(f"  {rp3b['ins'] - base - stub_cd:6d}  HANDLE_CORE_IO of P3B without CD_SERVICE: + RSUB PT_CORE_IO and the real "
              f"PT_CORE_IO ({rp3b['ins'] - rp3['ins']} more per HANDLE_IO)")
    else:
        # V1.0: no RSUB CD_SERVICE at all (1 instruction less than P3B, and no CD_SERVICE)
        print(f"  {rp3b['ins'] - base:6d}  HANDLE_CORE_IO of V1.0 (no CD): RSUB PT_CORE_IO and the real PT_CORE_IO, "
              f"no CD_SERVICE at all (the CD build: run with --cd)")


def main():
    global ERRORS, QUIET
    if not os.path.exists(os.path.join(ROMDIR, "osm_const.asm")):
        sys.exit("run ../make_rom.sh first (osm_const.asm)")
    static_checks()
    run_all()
    if ERRORS:
        print(f"RESULT: FAIL ({len(ERRORS)})")
        return 1
    instruction_counts()
    if ERRORS:
        print(f"RESULT: FAIL ({len(ERRORS)})")
        return 1
    print("mode: " + ("the CD build of the Shell (PCE_CD)" if CD else "V1.0, HuCards only (no PCE_CD)"))
    QUIET = True
    missed = []
    print(f"mutants ({len(MUTANTS)}; each must make the test fail):")
    for m in MUTANTS:
        ERRORS = []
        run_all(m)
        print(f"  {'ok  ' if ERRORS else 'FAIL'}  {m[0]}" + (f": caught by: {ERRORS[0].splitlines()[0][:120]}" if ERRORS else ": not caught"))
        if not ERRORS:
            missed.append(m[0])
    ERRORS = [f"mutant {n} not caught" for n in missed]
    print("RESULT: PASS" if not ERRORS else f"RESULT: FAIL ({len(ERRORS)})")
    return 0 if not ERRORS else 1


if __name__ == "__main__":
    sys.exit(main())
