#!/usr/bin/env python3
"""
Headless test of PCE_BRAM_AUTO (../m2m-rom.asm, P2B): the Shell mounts the
backup RAM file /pce/bram.sav at the start.

Every case builds an MBR plus FAT32 image (the builder of
M2M/rom/tests/next_disk_test.py, with real file contents here), attaches it
as the SD card of the QNICE emulator and runs PCE_BRAM_AUTO with the real
FAT32 code of the monitor (f32_mnt_sd, f32_cd, f32_fopen) and the real
PREP_LOAD_IMAGE. The Shell routines around it are stubs that log their
calls: WAIT_FOR_SD, FB_RE_INIT, VD_MOUNTED, VD_MENGRP (menu index 4),
M2M$FORCE_MENU and HANDLE_MOUNTING, which checks its input (drive 0, no key,
virtual drive mode), logs the preselected name and opens it in the active
directory of HANDLE_DEV like LOAD_IMAGE does, checks it once more like
LOAD_IMAGE (the real PREP_LOAD_IMAGE with CTX_MOUNT_DISKIMG and the
SF_CONTEXT_DATA of that moment; a rejected file is not mounted, as after the
error window of the real Shell), then marks the drive as mounted (or not, for
one case). Until V1.0 the stub did not check again, and the RC main-ff47d907
showed "A backup RAM file has exactly 2048 bytes." at every start on
hardware: in the session SF_CONTEXT_DATA was 0, so LOAD_IMAGE checked the
MB128 file against the backup RAM size.

Checked per case: the status in R8 (0 mounted, 1 no SD card, 2 no usable
file, 3 not mounted), which stubs ran with which values, that the
preselected file is /pce/bram.sav with 2048 bytes, that LOAD_IMAGE's second
check accepts it, that HM_PRESELECT and SF_CONTEXT_DATA are 0 again,
VD_SDGEN, SD_CHANGED and HANDLE_DEV. Then mutants of PCE_BRAM_AUTO
must make the test fail. At the end the QNICE instruction counts of the
cases (with the FAT32 code of the monitor; the emulator does not wait for
the SD card; the stub of HANDLE_MOUNTING opens the file once more, its
instructions are part of the counts).

Not a mutant here: the check of the error code of f32_fopen. When the open
fails, FAT32$FILE_OPEN returns R9 = 0 as the handle (fat32_library.asm,
_F32_FO_RET), so without the check PREP_LOAD_IMAGE reads the "size" from the
words 5 and 6 of the monitor ROM, which are not 2048, and rejects it: the
same result (an equivalent mutant; the case "the scratch handle holds a file
of 2048 bytes" shows that a stale handle does not matter either).

Usage:  python3 pce_bram_auto_test.py     (ends with "RESULT: PASS")
Needs:  the QNICE assembler, emulator and monitor.out, ../osm_const.asm

done by Paolo Pisati in 2026 and licensed under GPL v3
"""

import importlib.util
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pce_callbacks_test as cb                                    # noqa: E402

spec = importlib.util.spec_from_file_location(
    "next_disk_test", os.path.join(cb.REPO, "M2M", "rom", "tests", "next_disk_test.py"))
nd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(nd)

ERRORS = []
QUIET = False
MENU_IDX = 4                   # what the VD_MENGRP stub returns


def check(ok, what):
    if not QUIET:
        print(("  ok    " if ok else "  FAIL  ") + what)
    if not ok:
        ERRORS.append(what)


class Image(nd.Image):
    """next_disk_test.Image, plus files with given contents: F(...) with "data"."""

    def layout(self, node, is_root, parent_clus):
        for ch in node["children"]:
            if ch["dir"]:
                size = self.dir_size(ch, False)
                ch["chain"] = self.alloc(-(-size // nd.CLUS_BYTES))
                ch["cluster"] = ch["chain"][0]
            elif "data" in ch and len(ch["data"]) == 0 or ch.get("empty"):
                ch["size"] = 0
                ch["chain"] = []
                ch["cluster"] = 0
            elif "data" in ch:
                ch["size"] = len(ch["data"])
                ch["chain"] = self.alloc(-(-ch["size"] // nd.CLUS_BYTES))
                ch["cluster"] = ch["chain"][0]
                self.put_chain(ch["chain"], ch["data"])
            else:
                ch["size"] = 100 + len(ch["name"])
                ch["chain"] = self.alloc(1)
                ch["cluster"] = ch["chain"][0]
                self.put_chain(ch["chain"], ch["name"].encode())
        own = None if is_root else node["cluster"]
        self.put_chain(node["chain"], self.dir_bytes(node, own, None if is_root else parent_clus))
        for ch in node["children"]:
            if ch["dir"]:
                self.layout(ch, False, own)


def F(name, data=None):
    f = nd.F(name)
    if data is not None:
        f["data"] = data
    return f


D = nd.D


def bram(n=2048):
    return bytes((k * 7 + 1) & 0xFF for k in range(n))


GAMES = D("games", [F("Bomberman 94.pce"), F("Street Fighter II.pce")])
MANY = [F(f"A long name of a backup RAM file number {i:02d}.sav", bram()) for i in range(40)]

# name, tree (None: no SD card), setup, expected status, extra checks
#   setup: "changed" SD_CHANGED = 1 and HANDLE_DEV mounted before, "mounted" HANDLE_DEV mounted
#   before (and the active directory /games), "stale" HANDLE_DEV mounted before and the scratch file
#   handle _DIRBR_FH filled by an open of /pce/other.sav (2048 bytes: FAT32$FILE_OPEN leaves the size
#   of a handle as it was when it fails), "nomount" the HANDLE_MOUNTING stub does not mount
CASES = [
    ("no SD card", None, "", 1),
    ("/pce/bram.sav, 2048 bytes", [GAMES, D("pce", [F("bram.sav", bram())])], "", 0),
    ("/PCE/BRAM.SAV (upper case names)", [D("PCE", [F("BRAM.SAV", bram())])], "", 0),
    ("/pce/bram.sav after 40 other files (folder of several clusters)", [D("pce", MANY + [F("bram.sav", bram())])], "", 0),
    ("/pce/bram.sav, 2047 bytes", [D("pce", [F("bram.sav", bram(2047))])], "", 2),
    ("/pce/bram.sav, 2049 bytes", [D("pce", [F("bram.sav", bram(2049))])], "", 2),
    ("/pce/bram.sav, 4096 bytes", [D("pce", [F("bram.sav", bram(4096))])], "", 2),
    ("/pce/bram.sav, empty", [D("pce", [F("bram.sav", b"")])], "", 2),
    ("no /pce", [GAMES, F("bram.sav", bram())], "", 2),
    ("/pce without bram.sav", [D("pce", [F("other.sav", bram()), F("bram.sav.bak", bram())])], "", 2),
    ("/pce/bram.sav is a folder", [D("pce", [D("bram.sav", [F("x.sav", bram())])])], "", 2),
    ("/pce is a file", [F("pce", bram())], "", 2),
    ("SD card changed (SD_CHANGED): mounted again", [GAMES, D("pce", [F("bram.sav", bram())])], "changed", 0),
    ("SD card mounted already, active directory /games", [GAMES, D("pce", [F("bram.sav", bram())])], "mounted", 0),
    ("HANDLE_MOUNTING does not mount", [D("pce", [F("bram.sav", bram())])], "nomount", 3),
    ("/pce without bram.sav, the scratch handle holds a file of 2048 bytes", [D("pce", [F("other.sav", bram())])], "stale", 2),
]

# P3: the MB128 file /pce/mb128.sav as drive 1 (PCE_BRAM_AUTO with R8 = 1)
MB = 131072


def mb128(n=MB):
    return bytes((k * 37 + 11) & 0xFF for k in range(n))


CASES_MB = [
    ("MB128: /pce/mb128.sav, 131072 bytes", [GAMES, D("pce", [F("bram.sav", bram()), F("mb128.sav", mb128())])], "", 0),
    ("MB128: /PCE/MB128.SAV (upper case names)", [D("PCE", [F("MB128.SAV", mb128())])], "", 0),
    ("MB128: /pce/mb128.sav, 131071 bytes", [D("pce", [F("mb128.sav", mb128(MB - 1))])], "", 2),
    ("MB128: /pce/mb128.sav, 131073 bytes", [D("pce", [F("mb128.sav", mb128(MB + 1))])], "", 2),
    ("MB128: /pce/mb128.sav, 2048 bytes", [D("pce", [F("mb128.sav", bram())])], "", 2),
    ("MB128: /pce with bram.sav only", [D("pce", [F("bram.sav", bram())])], "", 2),
    ("MB128: no SD card", None, "", 1),
    ("MB128: SD card mounted already, active directory /games", [GAMES, D("pce", [F("mb128.sav", mb128())])], "mounted", 0),
    ("MB128: HANDLE_MOUNTING does not mount", [D("pce", [F("mb128.sav", mb128())])], "nomount", 3),
]

MUTANTS = [
    ("no_cd", "                SYSCALL(f32_cd, 1)              ; R9: error code, 0 = OK\n",
     "                XOR     R9, R9\n"),
    ("cd_error_ignored", "                SYSCALL(f32_cd, 1)              ; R9: error code, 0 = OK\n                CMP     0, R9\n                RBRA    _PBA_RET, !Z\n",
     "                SYSCALL(f32_cd, 1)              ; R9: error code, 0 = OK\n"),
    ("no_size_check", "                RSUB    PREP_LOAD_IMAGE, 1\n                CMP     0, R8\n", "                XOR     R8, R8\n                CMP     0, R8\n"),
    ("preselect_kept", "                MOVE    0, @R0                  ; the preselection is used up\n", ""),
    ("no_preselect", "                MOVE    @R5, @R0\n", ""),
    # (P3B: OSM_SEL_POST calls M2M$FORCE_MENU too, so the pattern names the call of the drive)
    ("no_force_menu", "                RSUB    M2M$FORCE_MENU, 1\n                XOR     R6, R6",
     "                XOR     R6, R6"),
    ("force_menu_off", "                MOVE    R9, R8\n                MOVE    1, R9\n                RSUB    M2M$FORCE_MENU, 1\n",
     "                MOVE    R9, R8\n                MOVE    0, R9\n                RSUB    M2M$FORCE_MENU, 1\n"),
    ("no_sdgen", "                MOVE    VD_SDGEN, R0            ; a new mount of the card\n                ADD     1, @R0\n", ""),
    ("sd_changed_ignored", "                MOVE    SD_CHANGED, R0\n                CMP     0, @R0\n                RBRA    _PBA_MNT, Z\n",
     "                MOVE    SD_CHANGED, R0\n                RBRA    _PBA_MNT, 1\n"),
    ("mount_error_ignored", "                CMP     0, R9                   ; R9: error code, 0 = OK\n                RBRA    _PBA_CD, Z\n",
     "                RBRA    _PBA_CD, 1\n"),
    ("status_mounted_missing", "                XOR     R6, R6                  ; R6: status: mounted\n", ""),
    ("wrong_drive", "                MOVE    R7, R8                  ; R8: the drive\n", "                XOR     R8, R8\n"),
    ("no_mounted_check", "                RSUB    VD_MOUNTED, 1           ; Carry = 1: the drive is mounted\n                RBRA    _PBA_RET, !C\n", ""),
    # P3
    ("mb128_name_is_bram", "                .DW     PCE_MB128_NAME, PCE_OPTM_G_MB128_FILE\n", "                .DW     PCE_BRAM_NAME, PCE_OPTM_G_MB128_FILE\n"),
    ("mb128_group_is_bram", "                .DW     PCE_MB128_NAME, PCE_OPTM_G_MB128_FILE\n", "                .DW     PCE_MB128_NAME, PCE_OPTM_G_BRAM\n"),
    ("table_stride_1", "                ADD     R8, R5\n                ADD     PCE_AUTO_TAB, R5", "                ADD     PCE_AUTO_TAB, R5"),
    ("group_not_from_table", "                MOVE    R5, R10\n                ADD     1, R10\n                MOVE    @R10, R10               ; R10: menu group\n",
     "                MOVE    PCE_OPTM_G_BRAM, R10\n"),
    ("mounted_check_drive0", "                MOVE    R7, R8\n                RSUB    VD_MOUNTED, 1", "                XOR     R8, R8\n                RSUB    VD_MOUNTED, 1"),
    ("wrong_folder", 'PCE_BRAM_DIR    .ASCII_W "/pce"', 'PCE_BRAM_DIR    .ASCII_W "/games"'),
    # V1.0: the menu group for LOAD_IMAGE's second check (the boot error of the RC main-ff47d907)
    ("context_data_not_set", "                MOVE    @R3, @R1\n", ""),
    ("context_data_not_restored", "                MOVE    R2, @R1                 ; SF_CONTEXT_DATA as before\n", ""),
]


def testbed(setup, mutant=None, drive=0):
    pre = ""
    if setup in ("changed", "mounted", "stale"):
        pre = '''                MOVE    HANDLE_DEV, R8          ; the SD card mounted before
                MOVE    1, R9
                SYSCALL(f32_mnt_sd, 1)
                MOVE    HANDLE_DEV, R8
                MOVE    TB_GAMES, R9
                XOR     R10, R10
                SYSCALL(f32_cd, 1)
'''
    if setup == "changed":
        pre += '''                MOVE    SD_CHANGED, R0
                MOVE    1, @R0
'''
    if setup == "stale":
        pre += '''                MOVE    HANDLE_DEV, R8
                MOVE    _DIRBR_FH, R9
                MOVE    TB_STALE, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                CMP     0, R10
                RBRA    _TB_STALE_OK, Z
                HALT                            ; no END: the case fails
_TB_STALE_OK    MOVE    R9, R0
                ADD     FAT32$FDH_SIZE_LO, R0
                CMP     2048, @R0
                RBRA    _TB_STALE_OK2, Z
                HALT
_TB_STALE_OK2
'''
    mount_ok = 0 if setup == "nomount" else 1
    return f'''#include "{cb.QNICE}/dist_kit/sysdef.asm"
#include "{cb.QNICE}/dist_kit/monitor.def"
#include "{cb.REPO}/M2M/rom/sysdef.asm"

                .ORG    0x8000
                MOVE    0xFEE0, SP
{pre}
                MOVE    IO$CYC_STATE, R0        ; count the instructions of PCE_BRAM_AUTO
                MOVE    1, @R0
                MOVE    {drive}, R8
                RSUB    PCE_BRAM_AUTO, 1
                MOVE    R8, R4
_TB_CYC         MOVE    IO$CYC_MID, R5          ; bits 31..16 and 15..0 of the counter,
                MOVE    @R5, R5                 ; read again if bits 31..16 changed
                MOVE    IO$CYC_LO, R3
                MOVE    @R3, R3
                MOVE    IO$CYC_MID, R6
                CMP     @R6, R5
                RBRA    _TB_CYC, !Z
                MOVE    TB_S_R, R8
                SYSCALL(puts, 1)
                MOVE    R4, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    VD_SDGEN, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    SD_CHANGED, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    HM_PRESELECT, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    HANDLE_DEV, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    {"PCE_BRAM_NAME" if drive == 0 else "PCE_MB128_NAME"}, R8
                SYSCALL(puthex, 1)
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    SF_CONTEXT_DATA, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    TB_S_I, R8
                SYSCALL(puts, 1)
                MOVE    R5, R8
                SYSCALL(puthex, 1)
                MOVE    R3, R8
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
LOAD_HDMI_FILTER HALT
CRTROM_M_UNLD   HALT
SC$SESSION      HALT

WAIT_FOR_SD     MOVE    R8, @--SP
                MOVE    R9, @--SP
                MOVE    0x0057, R8              ; W
                XOR     R9, R9
                RSUB    TB_LOG, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET

FB_RE_INIT      MOVE    R8, @--SP
                MOVE    R9, @--SP
                MOVE    0x0046, R8              ; F
                XOR     R9, R9
                RSUB    TB_LOG, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET

; HANDLE_MOUNTING(R8 drive, R9 key, R10 mode): logs M (the preselected name) and A (R8 | R9 | R10:
; 0 for drive 0, no key, virtual drive mode), then opens the preselected name in the active
; directory like LOAD_IMAGE: O (the error code) and Z (the low word of the size); then marks the
; drive mounted if TB_MOUNT_OK
HANDLE_MOUNTING INCRB
                MOVE    R8, R0
                OR      R9, R0
                OR      R10, R0
                MOVE    HM_PRESELECT, R1
                MOVE    0x004D, R8              ; M
                MOVE    @R1, R9
                RSUB    TB_LOG, 1
                MOVE    0x0041, R8              ; A
                MOVE    R0, R9
                RSUB    TB_LOG, 1
                MOVE    @R1, R10
                RBRA    _TB_HM_RET, Z           ; no preselected name
                MOVE    HANDLE_DEV, R8
                MOVE    TB_FH, R9
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                MOVE    R10, R9
                MOVE    0x004F, R8              ; O
                RSUB    TB_LOG, 1
                MOVE    TB_FH, R9
                ADD     FAT32$FDH_SIZE_LO, R9
                MOVE    @R9, R9
                MOVE    0x005A, R8              ; Z
                RSUB    TB_LOG, 1
                MOVE    TB_FH, R8               ; as LOAD_IMAGE: PREP_LOAD_IMAGE(handle,
                MOVE    CTX_MOUNT_DISKIMG, R9   ; SF_CONTEXT, SF_CONTEXT_DATA)
                MOVE    SF_CONTEXT_DATA, R10
                MOVE    @R10, R10
                RSUB    PREP_LOAD_IMAGE, 1
                MOVE    R8, R9
                MOVE    0x0045, R8              ; E: 0 = accepted, else the error window
                RSUB    TB_LOG, 1
                CMP     0, R9
                RBRA    _TB_HM_RET, !Z          ; rejected: not mounted
                MOVE    TB_MOUNTED, R0
                MOVE    {mount_ok}, @R0
_TB_HM_RET      DECRB
                RET

; VD_MOUNTED(R8 drive): Carry = TB_MOUNTED (drive 0 only); logs V (R8); R8 and R9 kept
VD_MOUNTED      INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    R8, R9
                MOVE    0x0056, R8              ; V
                RSUB    TB_LOG, 1
                MOVE    R0, R8
                MOVE    R1, R9
                CMP     {drive}, R0                   ; the drive of the case only
                RBRA    _TB_VDM_C0, !Z
                MOVE    TB_MOUNTED, R2
                CMP     0, @R2
                RBRA    _TB_VDM_C0, Z
                OR      0x0004, SR              ; set Carry (as vdrives.asm)
                RBRA    _TB_VDM_RET, 1
_TB_VDM_C0      AND     0xFFFB, SR              ; clear Carry
_TB_VDM_RET     DECRB
                RET

; VD_MENGRP(R8 drive): Carry = 1, R8 = the group, R9 = the menu index {MENU_IDX}; logs G (R8)
VD_MENGRP       MOVE    R8, R9
                MOVE    0x0047, R8              ; G
                RSUB    TB_LOG, 1
                MOVE    {"PCE_OPTM_G_BRAM" if drive == 0 else "PCE_OPTM_G_MB128_FILE"}, R8
                MOVE    {MENU_IDX + drive}, R9
                OR      0x0004, SR
                RET

; M2M$FORCE_MENU(R8 index, R9 value): logs Q (R8) and P (R9)
M2M$FORCE_MENU  MOVE    R8, @--SP
                MOVE    R9, @--SP
                MOVE    R8, R9
                MOVE    0x0051, R8              ; Q
                RSUB    TB_LOG, 1
                MOVE    @SP, R9
                MOVE    0x0050, R8              ; P
                RSUB    TB_LOG, 1
                MOVE    @SP++, R9
                MOVE    @SP++, R8
                RET

SD_CHANGED      .DW     0
VD_SDGEN        .DW     0
HM_PRESELECT    .DW     0
SF_CONTEXT_DATA .DW     0
TB_MOUNTED      .DW     0
HANDLE_DEV      .BLOCK  FAT32$DEV_STRUCT_SIZE
_DIRBR_FH       .BLOCK  FAT32$FDH_STRUCT_SIZE
TB_FH           .BLOCK  FAT32$FDH_STRUCT_SIZE
TB_GAMES        .ASCII_W "/games"
TB_STALE        .ASCII_W "/pce/other.sav"
{cb.chk_ext()}
{extract(mutant)}
; V1.0: what PCE_HUCARD_MAX of the extracted Shell needs (pce_callbacks_test.py maps its device
; words to TB_DEV / TB_WIN and its data MOVE to TB_WINDOW); PCE_BRAM_AUTO does not call it
TB_WINDOW       MOVE    TB_HCMAX, R0
                RET
{cb.devsel()}
TB_DEV          .DW     0
TB_WIN          .DW     0
TB_HCMAX        .DW     0x0028
TB_S_R          .ASCII_W "R "
TB_S_I          .ASCII_W "I "
TB_S_L          .ASCII_W "L "
TB_S_SP         .ASCII_W " "
TB_S_END        .ASCII_W "END\\n"
TB_MRES         .DW     0xFFFF, 0x0000          ; CD1: the stub of CD_MOUNT (pce_callbacks_test.py)
TB_LOGPTR       .DW     TB_LOGBUF
TB_LOGBUF       .DW     0
'''


def extract(mutant=None):
    s = cb.extract()
    if mutant:
        if s.count(mutant[1]) != 1:
            sys.exit(f"mutant {mutant[0]}: pattern found {s.count(mutant[1])} times")
        s = s.replace(mutant[1], mutant[2])
    return s


def run(tree, setup, mutant=None, drive=0):
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "tb.asm"), "w").write(testbed(setup, mutant, drive))
        r = subprocess.run([cb.ASM, "tb.asm"], cwd=d, capture_output=True, text=True)
        out = os.path.join(d, "tb.out")
        if r.returncode or not os.path.exists(out):
            if mutant:
                return None
            print(r.stdout[-3000:], r.stderr[-2000:])
            sys.exit("assembly failed")
        cmd = [cb.EMU]
        if tree is not None:
            img = os.path.join(d, "sd.img")
            Image().build(img, tree)
            cmd += ["-a", img]
        try:
            r = subprocess.run(cmd + ["-b", "0x8000", cb.MONITOR, out], capture_output=True, text=True,
                               timeout=120, stdin=subprocess.DEVNULL)
        except subprocess.TimeoutExpired:
            return None
        lines = [l.strip().upper() for l in r.stdout.replace("\r", "").splitlines() if l.strip()]
        if "END" not in lines:
            return None
        st, sdgen, changed, presel, dev, name, ctxd = (int(x, 16) for x in next(l for l in lines if l.startswith("R ")).split()[1:])
        ins = int(next(l for l in lines if l.startswith("I ")).split()[1], 16)
        log = [(chr(int(l.split()[1], 16)), int(l.split()[2], 16)) for l in lines if l.startswith("L ")]
        return {"st": st, "sdgen": sdgen, "changed": changed, "presel": presel, "dev": dev, "name": name,
                "ctxd": ctxd, "ins": ins, "log": log}


def run_all(mutant=None):
    counts = {}
    for name, tree, setup, want, drive in [c + (0,) for c in CASES] + [c + (1,) for c in CASES_MB]:
        r = run(tree, setup, mutant, drive)
        if r is None:
            check(False, f"{name}: the testbed did not finish")
            continue
        counts[name] = r["ins"]
        tags = [t for t, _ in r["log"]]
        val = {t: v for t, v in r["log"]}
        ok = r["st"] == want and r["presel"] == 0 and r["ctxd"] == 0
        why = [f"status {r['st']} (expected {want})"]
        # the SD card: mounted by PCE_BRAM_AUTO unless it was mounted already (and not changed)
        fresh = setup not in ("mounted", "stale")
        ok &= (r["sdgen"] == (1 if fresh else 0)) and r["changed"] == 0
        ok &= ("W" in tags) == fresh
        ok &= ("F" in tags) == (setup == "changed")
        ok &= (r["dev"] != 0) == (tree is not None)
        if want in (0, 3):
            # HANDLE_MOUNTING: drive 0, no key, vdrive mode, bram.sav preselected and found in the
            # active directory with 2048 bytes; VD_MOUNTED asked for drive 0
            ok &= val.get("M") == r["name"] and val.get("A") == drive and val.get("O") == 0
            ok &= val.get("Z") == (2048 if drive == 0 else MB & 0xFFFF)
            ok &= val.get("V") == drive
            ok &= val.get("E") == 0             # LOAD_IMAGE's second check accepts the file
            why.append(f"HANDLE_MOUNTING {val.get('M', 'not called')!s}, A {val.get('A')}, opened {val.get('O')}, size {val.get('Z')}, "
                       f"second check {val.get('E')}")
        else:
            ok &= "M" not in tags
            why.append("HANDLE_MOUNTING " + ("called" if "M" in tags else "not called"))
        if want == 0:
            ok &= val.get("G") == drive and val.get("Q") == MENU_IDX + drive and val.get("P") == 1
            why.append(f"menu line {val.get('Q')} set to {val.get('P')}")
        else:
            ok &= "Q" not in tags
        why.append(f"VD_SDGEN {r['sdgen']}, SD_CHANGED {r['changed']}, HM_PRESELECT {r['presel']:04X}, "
                   f"SF_CONTEXT_DATA {r['ctxd']:04X}, log {''.join(tags)}")
        check(ok, f"{name}: " + "; ".join(why))
    return counts


def main():
    global ERRORS, QUIET
    if not os.path.exists(os.path.join(cb.ROMDIR, "osm_const.asm")):
        sys.exit("run ../make_rom.sh first (osm_const.asm)")
    counts = run_all()
    if ERRORS:
        print(f"RESULT: FAIL ({len(ERRORS)})")
        return 1
    print("QNICE instructions of PCE_BRAM_AUTO (with the FAT32 code of the monitor, without the waits for the SD card):")
    for name, n in counts.items():
        print(f"  {n:7d}  {name}")
    QUIET = True
    missed = []
    print("mutants (each must make the test fail):")
    for m in MUTANTS:
        ERRORS = []
        run_all(m)
        print(f"  {'ok  ' if ERRORS else 'FAIL'}  {m[0]}" + (f": caught by: {ERRORS[0]}" if ERRORS else ": not caught"))
        if not ERRORS:
            missed.append(m[0])
    ERRORS = [f"mutant {n} not caught" for n in missed]
    print(f"{len(MUTANTS) - len(missed)} of {len(MUTANTS)} mutants caught")
    print("RESULT: PASS" if not ERRORS else f"RESULT: FAIL ({len(ERRORS)})")
    return 0 if not ERRORS else 1


if __name__ == "__main__":
    sys.exit(main())
