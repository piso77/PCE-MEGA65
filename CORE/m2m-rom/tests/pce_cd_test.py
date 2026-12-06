#!/usr/bin/env python3
"""
CD1: tests of the Shell drive (../pce_cd.asm) in the QNICE emulator, against the reference
models of pce_cd_ref.py (MiSTer's pcecdd/pcecd) and pce_cd_seek.py (seektime.cpp):

  cues        every real .cue of the CD collection (extracted by cue_extract.py into ~/builds/pce/cd1-work/cues
              with the sizes of their .bin files): FAT32 images with all files (sparse, long
              names, 4 KB / 32 KB clusters, contiguous or interleaved), CD_PARSE of each .cue:
              TOC, files and extents against parse_cue and the cluster chains of the image
  synth       synthetic .cue sheets: one .bin for all tracks, PREGAP, INDEX 00, MODE1/2048,
              tabs, quotes, and every refused case (with its message)
  drive       scenarios: a disc with pattern data, commands and can-read-next events every ms
              (the times wrap at 65536), every status, data request and data byte against the
              reference drive (sectors through fragmented extents of 512-byte clusters)
  seek        CD_SEEK against get_cd_seek_ms / 13.33 for boundary, quirk and random pairs
  mount       CD_MOUNT: the System Card load through the Shell routines (stubs), the menu lines
  count       instruction counts (build without the test hooks): per sector, seek, mount
  mutants     faults in pce_cd.asm that the tests above must catch

Usage: python3 -I pce_cd_test.py [cues|synth|drive|seek|mount|count|mutants|all] [work dir]
The real .cue files and the System Card are never copied into the repository.

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import json
import os
import random
import re
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pce_cd_ref as ref      # noqa: E402
import pce_cd_seek as seek    # noqa: E402

REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(REPO, "M2M", "rom", "tests"))
from next_disk_test import _entry, _lfn_entries, _short_raw   # noqa: E402

QNICE = os.path.join(REPO, "M2M", "QNICE")
ASM = os.path.join(QNICE, "assembler", "asm")
EMU = os.path.join(QNICE, "emulator", "qnice")
MONITOR = os.path.join(QNICE, "monitor", "monitor.out")
SRC = os.path.join(HERE, "..", "pce_cd.asm")
VARS = os.path.join(HERE, "..", "pce_cd_vars.asm")
CUES = os.path.expanduser("~/builds/pce/cd1-work/cues")

SECTOR = 512
MAXEXT = 384                    # CD_MAXEXT
PART_START = 2048
RSVD = 32
ATTR_DIR, ATTR_ARCHIVE = 0x10, 0x20
ERRS = {"0": None, "N": "file", "T": "type", "M": "mode", "F": "files", "G": "frag", "C": "chain",
        "K": "notrack"}


def pat(f, o):
    """the byte at offset o of the pattern file f"""
    return (o * 131 + (o >> 11) * 7 + (o >> 19) + f * 29) & 0xFF


def pat_bytes(f, o, n):
    return bytes(pat(f, x) for x in range(o, o + n))


# ------------------------------------------------------------------------------------------------
# FAT32 images: folders of files in the root, sparse files, interleaved clusters on request
# ------------------------------------------------------------------------------------------------

class Vol:
    def __init__(self, spc, interleave=None, seed=1):
        """interleave: None (every file contiguous), (lo, hi) (chunks of lo .. hi clusters, the
        files in turn, holes between) or "pieces" (2 to 4 chunks per file)"""
        self.spc, self.interleave, self.rnd = spc, interleave, random.Random(seed)
        self.folders = []           # (name, [file dicts])
        self.sc = 0

    def add(self, folder, files):
        """files: dicts name, size, data (bytes for small files), pat (pattern file id)"""
        self.folders.append((folder, files))

    def _short(self):
        self.sc += 1
        return ("N%05d~1" % self.sc + "LFN").encode()

    def _dir(self, entries, own=None, parent=None):
        out = bytearray()
        if own is not None:
            out += _entry(_short_raw("."), ATTR_DIR, own, 0)
            out += _entry(_short_raw(".."), ATTR_DIR, parent or 0, 0)
        for name, attr, clus, size in entries:
            raw = self._short()
            out += _lfn_entries(name, raw) + _entry(raw, attr, clus, size)
        return bytes(out)

    def build(self, path):
        cb = self.spc * SECTOR
        files = [f for _, fl in self.folders for f in fl]
        need = {id(f): -(-f["size"] // cb) for f in files}
        nfolder = len(self.folders)
        dir_clus = [-(-((2 + sum(1 + -(-(len(f["name"]) + 1) // 13) for f in fl)) * 32) // cb)
                    for _, fl in self.folders]
        root_clus = -(-(sum(1 + -(-(len(n) + 1) // 13) for n, _ in self.folders) * 32 + 32) // cb)
        total = root_clus + sum(dir_clus) + sum(need.values())
        nxt = [2]

        def alloc(n):
            c = list(range(nxt[0], nxt[0] + n))
            nxt[0] += n
            return c
        root = alloc(root_clus)
        dirs = [alloc(n) for n in dir_clus]
        chains = {id(f): [] for f in files}
        if self.interleave:
            left = {id(f): need[id(f)] for f in files}
            while any(left.values()):
                for f in files:
                    if self.interleave == "pieces":
                        lo, hi = max(1, need[id(f)] // 4), max(1, need[id(f)] // 2)
                    else:
                        lo, hi = self.interleave
                    k = min(left[id(f)], self.rnd.randint(lo, hi))
                    if k:
                        chains[id(f)] += alloc(k)
                        left[id(f)] -= k
                        nxt[0] += self.rnd.randint(0, 1)        # holes
        else:
            for f in files:
                chains[id(f)] = alloc(need[id(f)])
        nclus = max(nxt[0] + 16, 65600)
        self.fat_sec = -(-(nclus + 2) * 4 // SECTOR)
        self.fat_lba = PART_START + RSVD
        self.data_lba = self.fat_lba + 2 * self.fat_sec
        self.part_sec = RSVD + 2 * self.fat_sec + nclus * self.spc
        fat = bytearray(self.fat_sec * SECTOR)
        for ch in [root] + dirs + list(chains.values()):
            for a, b in zip(ch, ch[1:]):
                struct.pack_into("<I", fat, a * 4, b)
            if ch:
                struct.pack_into("<I", fat, ch[-1] * 4, 0x0FFFFFFF)
        struct.pack_into("<I", fat, 0, 0x0FFFFFF8)
        struct.pack_into("<I", fat, 4, 0x0FFFFFFF)
        writes = []

        def put_chain(ch, data, off=0):
            """data at byte off of the chain"""
            pos = 0
            while pos < len(data):
                o = off + pos
                c = ch[o // cb]
                k = min(len(data) - pos, cb - o % cb)
                writes.append(((self.data_lba + (c - 2) * self.spc) * SECTOR + o % cb, data[pos:pos + k]))
                pos += k
        put_chain(root, self._dir([(n, ATTR_DIR, d[0], 0) for (n, _), d in zip(self.folders, dirs)]))
        for (n, fl), d in zip(self.folders, dirs):
            put_chain(d, self._dir([(f["name"], ATTR_ARCHIVE, chains[id(f)][0] if chains[id(f)] else 0,
                                     f["size"]) for f in fl], own=d[0], parent=0))
            for f in fl:
                if f.get("data") is not None:
                    put_chain(chains[id(f)], f["data"])
                elif f.get("pat") is not None:
                    for o in range(0, f["size"], 1 << 16):
                        put_chain(chains[id(f)], pat_bytes(f["pat"], o, min(1 << 16, f["size"] - o)), o)
        for f in files:
            f["chain"] = chains[id(f)]
        bs = bytearray(SECTOR)
        bs[0:3] = b"\xEB\x58\x90"
        bs[3:11] = b"PCECD1TB"
        struct.pack_into("<HBHB", bs, 11, SECTOR, self.spc, RSVD, 2)
        bs[21] = 0xF8
        struct.pack_into("<HHI", bs, 24, 63, 255, PART_START)
        struct.pack_into("<II", bs, 32, self.part_sec, self.fat_sec)
        struct.pack_into("<IHH", bs, 44, root[0], 1, 6)
        bs[64], bs[66] = 0x80, 0x29
        bs[71:82] = b"PCECD1     "
        bs[82:90] = b"FAT32   "
        bs[510:512] = b"\x55\xAA"
        fs = bytearray(SECTOR)
        struct.pack_into("<I", fs, 0, 0x41615252)
        struct.pack_into("<III", fs, 484, 0x61417272, 0xFFFFFFFF, 0xFFFFFFFF)
        fs[510:512] = b"\x55\xAA"
        mbr = bytearray(SECTOR)
        mbr[446:462] = bytes([0, 1, 1, 0, 0x0C, 0xFE, 0xFF, 0xFF]) + struct.pack("<II", PART_START,
                                                                                 self.part_sec)
        mbr[510:512] = b"\x55\xAA"
        with open(path, "wb") as fo:
            fo.truncate((PART_START + self.part_sec) * SECTOR)
            for lba, data in [(0, mbr), (PART_START, bs), (PART_START + 1, fs), (PART_START + 6, bs)]:
                fo.seek(lba * SECTOR)
                fo.write(data)
            for k in range(2):
                fo.seek((self.fat_lba + k * self.fat_sec) * SECTOR)
                fo.write(fat)
            for pos, data in writes:
                fo.seek(pos)
                fo.write(data)

    def extents(self, f):
        """the extents of a file as CD_MAPF makes them: (first block, blocks)"""
        out = []
        for c in f["chain"]:
            if out and c == out[-1][2] + 1:
                out[-1][1] += 1
                out[-1][2] = c
            else:
                out.append([c, 1, c])
        return [((self.data_lba + (a - 2) * self.spc), n * self.spc) for a, n, _ in out]


# ------------------------------------------------------------------------------------------------
# The testbed
# ------------------------------------------------------------------------------------------------

TB_HEAD = r'''#include "{q}/dist_kit/sysdef.asm"
#include "{q}/dist_kit/monitor.def"
#include "{sysdef}"
{define}
; the windows: the emulator has no devices; M2M$RAMROM_DEV and _4KWIN are RAM
; here (the sysdef.asm of this build) and TB_BANK shows in 0x7000 .. 0x7FFF
; what they select (bank 0, 1: cd_link window 0, 1; bank 2: another device)
TB_POISON       .EQU    0xEEEE                  ; what another device shows
TB_SDEV         .EQU    0x0102                  ; the device and window of the
TB_SWIN         .EQU    0x0005                  ; Shell around a call of the drive
TB_BW1          .EQU    0x5000                  ; bank 1 while not shown (0x020 ..)
TB_BW0          .EQU    0x6000                  ; bank 0: the buffer
TB_BREGS        .EQU    0x6800                  ; the registers of cd_link

                .ORG    0x8000
                MOVE    0xFEE0, SP
                RSUB    TB_BINIT, 1
                MOVE    HANDLE_DEV, R8
                MOVE    1, R9
                SYSCALL(f32_mnt_sd, 1)
                MOVE    R9, R8
                MOVE    TB_S_MNT, R9
                RSUB    TB_LINE1, 1
                RSUB    TB_OTHER, 1
                RSUB    CD_INIT, 1
                RSUB    TB_BACK, 1
                MOVE    TB_PROG, R6
TB_LOOP         MOVE    @R6++, R0
                RBRA    TB_END, Z
                CMP     1, R0
                RBRA    TB_MOUNT, Z
                CMP     2, R0
                RBRA    TB_POLL, Z
                CMP     3, R0
                RBRA    TB_SEEK, Z
                CMP     4, R0
                RBRA    TB_ACT, Z
                CMP     5, R0
                RBRA    TB_RUN, Z
                CMP     6, R0
                RBRA    TB_EJECT, Z
                CMP     7, R0
                RBRA    TB_FULL, Z
                CMP     8, R0
                RBRA    TB_SDCHG, Z
                CMP     9, R0
                RBRA    TB_DUMP, Z
                CMP     10, R0
                RBRA    TB_CAL, Z
                CMP     11, R0
                RBRA    TB_OFF, Z
TB_END          MOVE    TB_S_END, R8
                SYSCALL(puts, 1)
                HALT

TB_DUMP         MOVE    TB_S_V, R8              ; V: the drive, CDV_STATE .. CDV_CFIRST
                SYSCALL(puts, 1)
                MOVE    CDV_STATE, R0
                MOVE    20, R1
                RSUB    TB_WORDS, 1
                RBRA    TB_LOOP, 1
TB_ACT          MOVE    CDV_ACTIVE, R0
                MOVE    1, @R0
                RBRA    TB_LOOP, 1
TB_EJECT        RSUB    TB_OTHER, 1
                RSUB    CD_EJECT, 1
                RSUB    TB_BACK, 1
                RBRA    TB_LOOP, 1

; OFF: CD_OFF, then CTRL and CDV_ACTIVE, CDV_LOADED
TB_OFF          RSUB    TB_OTHER, 1
                RSUB    CD_OFF, 1
                RSUB    TB_BACK, 1
                MOVE    TB_S_OFF, R8
                SYSCALL(puts, 1)
                MOVE    CDL_CTRL, R0
                MOVE    1, R1
                RSUB    TB_WORDS, 1
                MOVE    TB_S_STATE, R8
                SYSCALL(puts, 1)
                MOVE    CDV_ACTIVE, R0
                MOVE    2, R1
                RSUB    TB_WORDS, 1
                RBRA    TB_LOOP, 1

; CAL: the instructions of TB_BANK are not counted: an empty measurement, then
; one with three calls of TB_BANK (two switch) and two MOVEs: 2 more
TB_CAL          RSUB    TB_C0, 1
                RSUB    TB_C1, 1
                MOVE    TB_S_CAL, R8
                SYSCALL(puts, 1)
                RSUB    TB_CYCP, 1
                SYSCALL(crlf, 1)
                MOVE    M2M$RAMROM_4KWIN, R0
                RSUB    TB_C0, 1
                RSUB    TB_BANK, 1
                MOVE    0, @R0
                RSUB    TB_BANK, 1
                MOVE    1, @R0
                RSUB    TB_BANK, 1
                RSUB    TB_C1, 1
                MOVE    TB_S_CAL, R8
                SYSCALL(puts, 1)
                RSUB    TB_CYCP, 1
                SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1
TB_SDCHG        MOVE    SD_CHANGED, R0
                MOVE    1, @R0
                RBRA    TB_LOOP, 1

; MOUNT folder, .cue: CD_PARSE, its result, cycles, the TOC, files, extents
TB_MOUNT        MOVE    HANDLE_DEV, R8
                MOVE    @R6++, R9
                XOR     R10, R10
                SYSCALL(f32_cd, 1)
                MOVE    R9, R8
                MOVE    TB_S_CD, R9
                RSUB    TB_LINE1, 1
                MOVE    HANDLE_DEV, R8
                MOVE    TB_CUEFH, R9
                MOVE    @R6++, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                MOVE    R10, R8
                MOVE    TB_S_OPEN, R9
                RSUB    TB_LINE1, 1
                MOVE    TB_CUEFH, R8
                RSUB    TB_C0, 1
                RSUB    CD_PARSE, 1
                RSUB    TB_C1, 1
                RSUB    TB_CHK1, 1
                MOVE    R8, R1
                MOVE    TB_S_M, R8
                SYSCALL(puts, 1)
                MOVE    TB_ERRTAB, R2
TB_M1           MOVE    @R2++, R3
                MOVE    @R2++, R4
                CMP     0xFFFF, R3
                RBRA    TB_M2, Z
                CMP     R3, R1
                RBRA    TB_M1, !Z
                MOVE    R4, R8
                SYSCALL(putc, 1)
                RBRA    TB_M3, 1
TB_M2           MOVE    R1, R8
                SYSCALL(puthex, 1)
TB_M3           RSUB    TB_CYCP, 1
                SYSCALL(crlf, 1)
                RSUB    TB_DUMPT, 1
                RBRA    TB_LOOP, 1

; TB_DUMPT: the tables (window 1): N, T rows, F, X rows
TB_DUMPT        MOVE    TB_S_N, R8
                SYSCALL(puts, 1)
                MOVE    CDV_NTRK, R0
                MOVE    5, R1
                RSUB    TB_WORDS, 1             ; NTRK, ENDLO, ENDHI, NFILES, NEXT
                MOVE    CDV_NTRK, R5
                MOVE    @R5, R5
                ADD     1, R5                   ; with tracks[last]
                MOVE    CDV_TOC, R0
TB_M4           MOVE    TB_S_T, R8
                SYSCALL(puts, 1)
                MOVE    8, R1
                RSUB    TB_WORDS, 1
                SUB     1, R5
                RBRA    TB_M4, !Z
                MOVE    TB_S_F, R8
                SYSCALL(puts, 1)
                MOVE    CDV_FX, R0
                MOVE    CDV_NFILES, R1
                MOVE    @R1, R1
                ADD     1, R1
                RSUB    TB_WORDS, 1
                MOVE    CDV_NEXT, R5
                MOVE    @R5, R5
                MOVE    CDV_EXT, R0
                CMP     0, R5
                RBRA    TB_M6, Z
TB_M5           MOVE    TB_S_X, R8
                SYSCALL(puts, 1)
                MOVE    4, R1
                RSUB    TB_WORDS, 1
                SUB     1, R5
                RBRA    TB_M5, !Z
TB_M6           RET

; FULL: CD_MOUNT (the System Card through the stubs), its result
TB_FULL         MOVE    HANDLE_DEV, R8
                MOVE    @R6++, R9
                XOR     R10, R10
                SYSCALL(f32_cd, 1)
                MOVE    HANDLE_DEV, R8
                MOVE    TB_CUEFH, R9
                MOVE    @R6++, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                MOVE    TB_CUEFH, R8
                RSUB    TB_OTHER, 1
                RSUB    CD_MOUNT, 1
                RSUB    TB_BACK, 1
                MOVE    R9, R1
                MOVE    TB_S_MF, R9
                RSUB    TB_LINE1, 1
                MOVE    R1, R8
                MOVE    1, R2
                CMP     CD_S_BIOS, R8
                RBRA    TB_F0, Z
                MOVE    2, R2
                CMP     CD_S_BIOSSZ, R8
                RBRA    TB_F0, Z
                MOVE    3, R2
                CMP     CD_S_BIOSRD, R8
                RBRA    TB_F1, !Z
TB_F0           MOVE    TB_S_BIOSE, R8
                SYSCALL(puts, 1)
                MOVE    TB_S_BM, R8
                SYSCALL(puts, 1)
                MOVE    R2, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
TB_F1           MOVE    TB_S_STATE, R8
                SYSCALL(puts, 1)
                MOVE    CDV_ACTIVE, R0
                MOVE    2, R1
                RSUB    TB_WORDS, 1
                MOVE    TB_S_LDF, R8
                SYSCALL(puts, 1)
                MOVE    CRTROM_MAN_LDF, R0
                MOVE    3, R1
                RSUB    TB_WORDS, 1
                MOVE    TB_S_CTRL, R8
                SYSCALL(puts, 1)
                MOVE    CDL_CTRL, R0
                MOVE    1, R1
                RSUB    TB_WORDS, 1
                RSUB    TB_DUMPT, 1
                RBRA    TB_LOOP, 1

; POLL time, events [, 14 command bytes]: CD_SERVICE
TB_POLL         MOVE    CDL_MS, R0
                MOVE    @R6++, @R0
                MOVE    @R6++, R1
                MOVE    CDL_EVENTS, R0
                OR      R1, @R0
                AND     1, R1
                RBRA    TB_P1, Z
                MOVE    CDL_COMM, R0
                MOVE    14, R2
TB_P0           MOVE    @R6++, @R0++
                SUB     1, R2
                RBRA    TB_P0, !Z
TB_P1           RSUB    TB_SVC, 1
                RBRA    TB_LOOP, 1

; RUN from, to: CD_SERVICE at every ms from .. to, without events
TB_RUN          MOVE    @R6++, R1
                MOVE    @R6++, R2
                ADD     1, R2
TB_R1           MOVE    CDL_MS, R0
                MOVE    R1, @R0
                RSUB    TB_SVC, 1
                ADD     1, R1
                CMP     R1, R2
                RBRA    TB_R1, !Z
                RBRA    TB_LOOP, 1

TB_SVC          INCRB
                RSUB    TB_OTHER, 1
                RSUB    TB_C0, 1
                RSUB    CD_SERVICE, 1
                RSUB    TB_C1, 1
                RSUB    TB_BACK, 1
                MOVE    CDL_EVENTS, R0          ; the events are taken (the ACK of
                AND     0xFFF0, @R0             ; cd_link; also without the hooks)
                MOVE    TB_CYCN, R0             ; cycles: 1 = of the calls that do
                CMP     0, @R0                  ; work (400 or more), 2 = of all
                RBRA    TB_SV1, Z
                CMP     2, @R0
                RBRA    TB_SV2, Z
                MOVE    TB_CYC, R0
                CMP     0, @R0++
                RBRA    TB_SV2, !Z
                CMP     400, @R0
                RBRA    TB_SV1, N
TB_SV2          MOVE    TB_S_C, R8
                SYSCALL(puts, 1)
                MOVE    CDL_MS, R8
                MOVE    @R8, R8
                RSUB    TB_HEX, 1
                RSUB    TB_CYCP, 1
                SYSCALL(crlf, 1)
TB_SV1          DECRB
                RET

; SEEK from lo, hi, to lo, hi: CD_SEEK
TB_SEEK         MOVE    @R6++, R8
                MOVE    @R6++, R9
                MOVE    @R6++, R10
                MOVE    @R6++, R11
                RSUB    TB_C0, 1
                RSUB    CD_SEEK, 1
                RSUB    TB_C1, 1
                MOVE    R8, R1                  ; K ticks, instructions (hi, lo)
                MOVE    TB_S_K, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                RSUB    TB_HEX, 1
                RSUB    TB_CYCP, 1
                SYSCALL(crlf, 1)
                RBRA    TB_LOOP, 1

; the cycle counter (the emulator counts instructions)
TB_C0           INCRB
                MOVE    TB_HOOK, R0
                MOVE    0, @R0++
                MOVE    0, @R0
                MOVE    IO$CYC_STATE, R0
                MOVE    1, @R0
                DECRB
                RET
TB_C1           INCRB
                MOVE    IO$CYC_MID, R0
                MOVE    IO$CYC_LO, R1
                MOVE    TB_CYC, R2
                MOVE    @R0, R4                 ; R4: the high word
                MOVE    @R1, R5                 ; R5: the low word
                MOVE    TB_HOOK, R3             ; minus the instructions of TB_BANK,
                SUB     @R3++, R5               ; 32 bits (nothing between SUB
                SUBC    @R3, R4                 ; and SUBC: the borrow)
                MOVE    R4, @R2++
                MOVE    R5, @R2
                DECRB
                RET

; ----------------------------------------------------------------------------
; The banks of the window
; ----------------------------------------------------------------------------
; TB_BINIT: another device shown; the block RAM of cd_link holds anything (the
; Shell may start again without a new bitstream): poison in the tables too
TB_BINIT        INCRB
                MOVE    0x7000, R0
                MOVE    0x1000, R1
_TBI_1          MOVE    TB_POISON, @R0++
                SUB     1, R1
                RBRA    _TBI_1, !Z
                MOVE    TB_BW1, R0
                MOVE    0x1800, R1              ; TB_BW1 and TB_BW0
_TBI_2          MOVE    TB_POISON, @R0++
                SUB     1, R1
                RBRA    _TBI_2, !Z
                MOVE    TB_CURB, R0
                MOVE    2, @R0
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    TB_SDEV, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    TB_SWIN, @R0
                DECRB
                RET

; TB_OTHER: the Shell has another device selected before it calls the drive
TB_OTHER        INCRB
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    TB_SDEV, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    TB_SWIN, @R0
                RSUB    TB_BANK, 1
                DECRB
                RET

; TB_BACK: after a call: the device and window of the Shell must be there
; again (else a line WE device window); then cd_link window 1 for the testbed
TB_BACK         INCRB
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    M2M$RAMROM_4KWIN, R1
                CMP     TB_SDEV, @R0
                RBRA    _TBK_E, !Z
                CMP     TB_SWIN, @R1
                RBRA    _TBK_OK, Z
_TBK_E          RSUB    TB_WERR, 1
_TBK_OK         MOVE    CD_DEV, @R0
                MOVE    1, @R1
                RSUB    TB_BANK, 1
                DECRB
                RET

; TB_CHK1: inside the drive: cd_link window 1 (else a line WE)
TB_CHK1         INCRB
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    M2M$RAMROM_4KWIN, R1
                CMP     CD_DEV, @R0
                RBRA    _TBC_E, !Z
                CMP     1, @R1
                RBRA    _TBC_OK, Z
_TBC_E          RSUB    TB_WERR, 1
_TBC_OK         DECRB
                RET

; TB_WERR: WE @R0 @R1 (registers kept)
TB_WERR         MOVE    R8, @--SP
                MOVE    TB_S_WE, R8
                SYSCALL(puts, 1)
                MOVE    @R0, R8
                RSUB    TB_HEX, 1
                MOVE    @R1, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                MOVE    @SP++, R8
                RET

; TB_VBUF, TB_VBACK: the testbed looks at the buffer (window 0), then shows
; what was selected before again
TB_VBUF         INCRB
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    M2M$RAMROM_4KWIN, R1
                MOVE    TB_VSAV, R2
                MOVE    @R0, @R2++
                MOVE    @R1, @R2
                MOVE    CD_DEV, @R0
                MOVE    0, @R1
                RSUB    TB_BANK, 1
                DECRB
                RET
TB_VBACK        INCRB
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    M2M$RAMROM_4KWIN, R1
                MOVE    TB_VSAV, R2
                MOVE    @R2++, @R0
                MOVE    @R2, @R1
                RSUB    TB_BANK, 1
                DECRB
                RET

; TB_BANK: 0x7000 .. 0x7FFF as M2M$RAMROM_DEV and _4KWIN select: cd_link
; window 0 (bank 0: the registers, zeros, the buffer), window 1 (bank 1: the
; registers, the tables), anything else (bank 2: TB_POISON, the registers
; too). The banks not shown are kept at TB_BW0, TB_BW1 and TB_BREGS. All
; registers and the flags are kept. Its instructions go to TB_HOOK (TB_C1
; subtracts them): the drive is measured as if TB_BANK was not there.
TB_BANK         MOVE    SR, @--SP
                INCRB
                MOVE    IO$CYC_LO, R0
                MOVE    @R0, R1                 ; R1: the counter (with these 5)
                MOVE    2, R2                   ; R2: the bank to show
                MOVE    M2M$RAMROM_DEV, R3
                CMP     CD_DEV, @R3
                RBRA    _TBB_1, !Z
                MOVE    M2M$RAMROM_4KWIN, R3
                MOVE    @R3, R3
                CMP     R3, 1
                RBRA    _TBB_1, N               ; (window > 1)
                MOVE    R3, R2
_TBB_1          MOVE    TB_CURB, R3
                MOVE    @R3, R4                 ; R4: the bank shown
                CMP     R4, R2
                RBRA    _TBB_RET, Z
                MOVE    R2, @R3
                CMP     2, R4                   ; keep the bank shown
                RBRA    _TBB_S2, Z
                CMP     1, R4
                RBRA    _TBB_S1, Z
                MOVE    0x7800, R5              ; bank 0: the buffer
                MOVE    TB_BW0, R6
                MOVE    0x0800, R7
                RSUB    TB_MCOPY, 1
                RBRA    _TBB_SR, 1
_TBB_S1         MOVE    0x7020, R5              ; bank 1: the tables
                MOVE    TB_BW1, R6
                MOVE    0x0FE0, R7
                RSUB    TB_MCOPY, 1
_TBB_SR         CMP     2, R2                   ; to bank 2: the registers too
                RBRA    _TBB_S2, !Z
                MOVE    0x7000, R5
                MOVE    TB_BREGS, R6
                MOVE    0x0020, R7
                RSUB    TB_MCOPY, 1
_TBB_S2         CMP     2, R2                   ; show the new bank
                RBRA    _TBB_L, !Z
                MOVE    0x7000, R5              ; bank 2: poison
                MOVE    0x1000, R7
_TBB_P          MOVE    TB_POISON, @R5++
                SUB     1, R7
                RBRA    _TBB_P, !Z
                RBRA    _TBB_RET, 1
_TBB_L          CMP     2, R4                   ; from bank 2: the registers
                RBRA    _TBB_L1, !Z
                MOVE    TB_BREGS, R5
                MOVE    0x7000, R6
                MOVE    0x0020, R7
                RSUB    TB_MCOPY, 1
_TBB_L1         CMP     1, R2
                RBRA    _TBB_L0, !Z
                MOVE    TB_BW1, R5              ; bank 1
                MOVE    0x7020, R6
                MOVE    0x0FE0, R7
                RSUB    TB_MCOPY, 1
                RBRA    _TBB_RET, 1
_TBB_L0         MOVE    0x7020, R5              ; bank 0: zeros, the buffer
                MOVE    0x07E0, R7
_TBB_Z          MOVE    0, @R5++
                SUB     1, R7
                RBRA    _TBB_Z, !Z
                MOVE    TB_BW0, R5
                MOVE    0x7800, R6
                MOVE    0x0800, R7
                RSUB    TB_MCOPY, 1
_TBB_RET        MOVE    @R0, R2                 ; the counter
                SUB     R1, R2
                ADD     13, R2                  ; and the 13 instructions around
                MOVE    TB_HOOK, R3
                ADD     R2, @R3++
                ADDC    0, @R3
                DECRB
                MOVE    @SP++, SR
                RET
; TB_MCOPY: R7 words from R5 to R6
TB_MCOPY        MOVE    @R5++, @R6++
                SUB     1, R7
                RBRA    TB_MCOPY, !Z
                RET
TB_CYCP         INCRB
                MOVE    R8, R0
                MOVE    TB_CYC, R1
                MOVE    @R1++, R8
                RSUB    TB_HEX, 1
                MOVE    @R1, R8
                RSUB    TB_HEX, 1
                MOVE    R0, R8
                DECRB
                RET

; TB_LINE1: R9: a tag, R8: a word: tag word
TB_LINE1        INCRB
                MOVE    R8, R1
                MOVE    R9, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                MOVE    R1, R8
                DECRB
                RET
; TB_WORDS: R1 words from R0 (R0 behind them afterwards), then a new line
TB_WORDS        MOVE    @R0++, R8
                RSUB    TB_HEX, 1
                SUB     1, R1
                RBRA    TB_WORDS, !Z
                SYSCALL(crlf, 1)
                RET
TB_HEX          MOVE    R8, @--SP
                MOVE    TB_S_SP, R8
                SYSCALL(puts, 1)
                MOVE    @SP++, R8
                SYSCALL(puthex, 1)
                RET

; the hooks of pce_cd.asm: every register kept
TB_LOG_S        INCRB
                MOVE    R8, R0
                MOVE    TB_S_S, R8
                RSUB    TB_TIME, 1
                MOVE    R0, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                MOVE    R0, R8
                DECRB
                RET
TB_LOG_Q        INCRB
                MOVE    R8, R0
                MOVE    TB_S_Q, R8
                RSUB    TB_TIME, 1
                SYSCALL(crlf, 1)
                MOVE    R0, R8
                DECRB
                RET
TB_LOG_D        INCRB
                MOVE    R8, R0
                RSUB    TB_VBUF, 1
                MOVE    TB_S_D, R8
                RSUB    TB_TIME, 1
                MOVE    R0, R8
                RSUB    TB_HEX, 1
                MOVE    CDL_BUF, R1             ; sum and h = 31 h + byte
                MOVE    R0, R2
                XOR     R3, R3
                XOR     R4, R4
TB_D1           MOVE    @R1++, R5
                AND     0x00FF, R5
                ADD     R5, R3
                MOVE    R4, R7
                ADD     R7, R7
                ADD     R7, R7
                ADD     R7, R7
                ADD     R7, R7
                ADD     R7, R7
                SUB     R4, R7
                ADD     R5, R7
                MOVE    R7, R4
                SUB     1, R2
                RBRA    TB_D1, !Z
                MOVE    R3, R8
                RSUB    TB_HEX, 1
                MOVE    R4, R8
                RSUB    TB_HEX, 1
                MOVE    CDL_BUF, R1             ; the first 18 bytes
                MOVE    R0, R2
                CMP     R2, 18
                RBRA    TB_D2, !N
                MOVE    18, R2
TB_D2           MOVE    @R1++, R8
                AND     0x00FF, R8
                RSUB    TB_HEX, 1
                SUB     1, R2
                RBRA    TB_D2, !Z
                SYSCALL(crlf, 1)
                RSUB    TB_VBACK, 1
                MOVE    R0, R8
                DECRB
                RET
TB_ACK          INCRB
                MOVE    R8, R0
                NOT     R0, R0
                MOVE    CDL_EVENTS, R1
                AND     R0, @R1
                DECRB
                RET
TB_TIME         SYSCALL(puts, 1)
                MOVE    R8, @--SP
                MOVE    CDL_MS, R8
                MOVE    @R8, R8
                RSUB    TB_HEX, 1
                MOVE    @SP++, R8
                RET

; the Shell routines that CD_MOUNT, CD_BIOS and CD_LINE0 call
CRTROM_M_GI     MOVE    100, R9
                ADD     R8, R9
                OR      0x0004, SR
                RET
OPTM_SET        INCRB
                MOVE    R8, R0
                MOVE    TB_S_O, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                RSUB    TB_HEX, 1
                MOVE    R9, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                MOVE    R0, R8
                DECRB
                RET
; CRTROM_CSR_W: logs W device register value (with the test hooks); without
; them (the counts) it is the routine of the framework (8 instructions) and
; TB_BANK, whose instructions are not counted
CRTROM_CSR_W    INCRB
#ifdef PCE_CD_TB
                MOVE    R8, R0
                MOVE    TB_S_W, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                RSUB    TB_HEX, 1
                MOVE    R9, R8
                RSUB    TB_HEX, 1
                MOVE    R10, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                RSUB    TB_CSRDEV, 1
                MOVE    R0, R8
#else
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    R8, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    0xFFFF, @R0
                RSUB    TB_BANK, 1
                MOVE    R10, @R9
#endif
                DECRB
                RET
LI_COPY         INCRB
                MOVE    R8, R0
                MOVE    TB_S_L, R8
                SYSCALL(puts, 1)
                MOVE    R9, R8
                RSUB    TB_HEX, 1
                MOVE    R10, R8
                RSUB    TB_HEX, 1
                MOVE    LI_PERIOD, R1
                MOVE    @R1++, R8
                RSUB    TB_HEX, 1
                MOVE    @R1, R8
                RSUB    TB_HEX, 1
                MOVE    R0, R1
                ADD     FAT32$FDH_SIZE_LO, R1
                MOVE    @R1++, R8
                RSUB    TB_HEX, 1
                MOVE    @R1, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                MOVE    M2M$RAMROM_DEV, R1      ; LI_COPY selects the device
                MOVE    R9, @R1
                MOVE    M2M$RAMROM_4KWIN, R1
                MOVE    R10, @R1
                RSUB    TB_BANK, 1
                MOVE    TB_LIRES, R8
                MOVE    @R8, R8
                DECRB
                RET
HANDLE_CRTROM_M INCRB
                MOVE    R8, R0
                MOVE    TB_S_H, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                RSUB    TB_HEX, 1
                MOVE    R9, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                RSUB    TB_CSRDEV, 1
                MOVE    CRTROM_MAN_LDF, R1
                ADD     R9, R1
                MOVE    1, @R1
                XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET
; TB_CSRDEV: the CSR window of device R0 selected, as CRTROM_CSR_W does
TB_CSRDEV       INCRB
                MOVE    R0, R1
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    R1, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    0xFFFF, @R0
                RSUB    TB_BANK, 1
                DECRB
                RET

#include "{src}"

TB_S_MNT        .ASCII_W "SD"
TB_S_CD         .ASCII_W "CD"
TB_S_OPEN       .ASCII_W "OPEN"
TB_S_M          .ASCII_W "M "
TB_S_MF         .ASCII_W "MF"
TB_S_N          .ASCII_W "N"
TB_S_T          .ASCII_W "T"
TB_S_F          .ASCII_W "F"
TB_S_X          .ASCII_W "X"
TB_S_S          .ASCII_W "S"
TB_S_D          .ASCII_W "D"
TB_S_Q          .ASCII_W "Q"
TB_S_K          .ASCII_W "K"
TB_S_V          .ASCII_W "V"
TB_S_C          .ASCII_W "C"
TB_S_O          .ASCII_W "O"
TB_S_W          .ASCII_W "W"
TB_S_L          .ASCII_W "L"
TB_S_H          .ASCII_W "H"
TB_S_STATE      .ASCII_W "A"
TB_S_LDF        .ASCII_W "LDF"
TB_S_CTRL       .ASCII_W "CTRL"
TB_S_BIOSE      .ASCII_W "BIOSERR\n"
TB_S_BM         .ASCII_W "BM"
TB_S_SP         .ASCII_W " "
TB_S_END        .ASCII_W "END\n"
TB_S_WE         .ASCII_W "WE"
TB_S_CAL        .ASCII_W "CAL"
TB_S_OFF        .ASCII_W "OFF"
TB_ERRTAB       .DW     0, 0x0030, CD_S_NOFILE, 0x004E, CD_S_FTYPE, 0x0054, CD_S_MODE, 0x004D
                .DW     CD_S_FILES, 0x0046, CD_S_FRAG, 0x0047, CD_S_CHAIN, 0x0043
                .DW     CD_S_NOTRK, 0x004B, 0xFFFF, 0xFFFF
HNDL_RM_FILES   .DW     TB_FH0, TB_FH1, TB_FH2
CRTROM_MAN_DEV  .DW     0x0100, 0x0101, 0x0105
CRTROM_MAN_4KS  .DW     0x0000, 0x0000, 0x0000
TB_LIRES        .DW     {lires}
TB_CYCN         .DW     {cycn}
{data}
CRTROM_MAN_LDF  .BLOCK  3
LI_PERIOD       .BLOCK  2
SD_CHANGED      .BLOCK  1
TB_CYC          .BLOCK  2
TB_HOOK         .BLOCK  2
TB_CURB         .BLOCK  1
TB_VSAV         .BLOCK  2
HANDLE_DEV      .BLOCK  18
TB_CUEFH        .BLOCK  12
TB_FH0          .BLOCK  12
TB_FH1          .BLOCK  12
TB_FH2          .BLOCK  12
#include "{vars}"
'''


def asm_str(label, s):
    """a zero-terminated string as .DW words (any characters)"""
    w = [str(ord(c)) for c in s] + ["0"]
    lines = []
    for i in range(0, len(w), 16):
        lines.append(("%-15s .DW     " % (label if i == 0 else "")) + ", ".join(w[i:i + 16]))
    return "\n".join(lines)


class Prog:
    def __init__(self):
        self.words, self.strings, self.n = [], [], 0

    def s(self, text):
        self.n += 1
        lab = "TB_STR%d" % self.n
        self.strings.append(asm_str(lab, text))
        return lab

    def op(self, *w):
        self.words += [str(x) if not isinstance(x, int) else "0x%04X" % (x & 0xFFFF) for x in w]

    def text(self):
        out = []
        ws = self.words + ["0x0000"]
        for i in range(0, len(ws), 12):
            out.append(("%-15s .DW     " % ("TB_PROG" if i == 0 else "")) + ", ".join(ws[i:i + 12]))
        return "\n".join(out + self.strings)


LT_STUBS = r'''
; S3: LOAD_TIMING (loadtime.asm) as log stubs: LM the mark (0: LT_C0, 2: LT_C1), LZ the size
LT_MARK         INCRB
                MOVE    R8, R0
                MOVE    TB_S_LM, R8
                SYSCALL(puts, 1)
                MOVE    R0, R8
                SUB     LT_C0, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                MOVE    R0, R8
                DECRB
                RET
LT_SIZE         INCRB
                MOVE    R8, R0
                MOVE    TB_S_LZ, R8
                SYSCALL(puts, 1)
                MOVE    R0, R1
                ADD     FAT32$FDH_SIZE_LO, R1
                MOVE    @R1++, R8
                RSUB    TB_HEX, 1
                MOVE    @R1, R8
                RSUB    TB_HEX, 1
                SYSCALL(crlf, 1)
                MOVE    R0, R8
                DECRB
                RET
TB_S_LM         .ASCII_W "LM"
TB_S_LZ         .ASCII_W "LZ"
LT_C0           .BLOCK  2
LT_C1           .BLOCK  2
'''


def run_tb(prog, img=None, hooks=True, src=None, lires=0, cycn=0, timeout=600, lt=False):
    """assembles and runs a testbed: the output lines (None: assembly failed or no END);
    lt: with LOAD_TIMING (its routines as log stubs)"""
    src = src or SRC
    with tempfile.TemporaryDirectory() as d:
        sysdef = os.path.join(d, "sysdef_tb.asm")
        open(sysdef, "w").write(sysdef_tb())
        define = "#define PCE_CD_BANK\n#define PCE_CD_TB" if hooks else "#define PCE_CD_BANK"
        tb = TB_HEAD.format(q=QNICE, r=REPO, src=src, vars=VARS, data=prog.text() + (LT_STUBS if lt else ""),
                            lires=lires, cycn=cycn, sysdef=sysdef,
                            define=define + ("\n#define LOAD_TIMING" if lt else ""))
        open(os.path.join(d, "tb.asm"), "w").write(tb)
        r = subprocess.run([ASM, "tb.asm"], cwd=d, capture_output=True, text=True)
        out = os.path.join(d, "tb.out")
        if r.returncode or not os.path.exists(out):
            if src == SRC:
                print(r.stdout[-4000:], r.stderr[-2000:])
            return None
        cmd = [EMU] + (["-a", img] if img else []) + ["-b", "0x8000", MONITOR, out]
        try:
            r = subprocess.run(["bash", "-c", "ulimit -v 8000000; exec nice -n 10 \"$@\"", "x"] + cmd,
                               capture_output=True, timeout=timeout, stdin=subprocess.DEVNULL)
        except subprocess.TimeoutExpired:
            return None
        text = r.stdout.decode("latin-1")
        lines = [l.strip() for l in text.replace("\r", "").splitlines() if l.strip()]
        if "END" not in lines:
            return None
        lines = lines[:lines.index("END")]
        we = [l for l in lines if l.startswith("WE")]
        if we:
            if src == SRC:
                print("  the window of the Shell not restored (device, window):", we[:3])
            return None
        return lines


def sysdef_tb():
    """M2M/rom/sysdef.asm with M2M$RAMROM_DEV and M2M$RAMROM_4KWIN in RAM: the emulator has no
    devices; the testbed (TB_BANK) shows in 0x7000 .. 0x7FFF the window that they select"""
    text = open(os.path.join(REPO, "M2M", "rom", "sysdef.asm")).read()
    out, n = [], 0
    for line in text.split("\n"):
        m = re.match(r"(M2M\$RAMROM_(DEV|4KWIN))\s+\.EQU\s+0x[0-9A-Fa-f]+(.*)$", line)
        if m:
            line = "%-19s .EQU 0x%04X%s" % (m.group(1), 0x6FF0 if m.group(2) == "DEV" else 0x6FF1, m.group(3))
            n += 1
        out.append(line)
    assert n == 2, "sysdef.asm: M2M$RAMROM_DEV / _4KWIN not found"
    return "\n".join(out)


def words(line):
    return [int(x, 16) for x in line.split()[1:]]


# ------------------------------------------------------------------------------------------------
# cues and synth: CD_PARSE against parse_cue
# ------------------------------------------------------------------------------------------------

def parse_dump(lines):
    """the mounts of a testbed run: list of dicts"""
    res, cur = [], None
    for l in lines:
        tag = l.split()[0]
        if tag == "M":
            cur = {"err": l.split()[1], "T": [], "X": [], "cyc": (int(l.split()[2], 16) << 16) | int(l.split()[3], 16)}
            res.append(cur)
        elif tag == "N" and cur is not None:
            cur["N"] = words(l)
        elif tag == "T" and cur is not None:
            cur["T"].append(words(l))
        elif tag == "F" and cur is not None:
            cur["F"] = words(l)
        elif tag == "X" and cur is not None:
            cur["X"].append(words(l))
        elif tag in ("CD", "OPEN") and words(l)[0] != 0:
            res.append({"err": "open %s" % l})
            cur = None
    return res


class _Rec(dict):
    """the sizes of the files: records the names parse_cue looks up (= the files CD_PFILE opens)"""
    def __init__(self, d):
        super().__init__(d)
        self.seen = []

    def get(self, k, default=None):
        self.seen.append(k)
        return super().get(k, default)


def expect_parse(text, vol, files_by_name):
    """the expected dump: (error letter, N, T rows, F, X rows) from the reference parser"""
    sizes = _Rec({n: f["size"] for n, f in files_by_name.items()})
    try:
        tracks, tend, files = ref.parse_cue(text, sizes)
        err = None
    except ref.CueError as e:
        err = e
    n = 0                                   # CD_PFILE maps each file at its FILE line: too
    for name in sizes.seen:                 # many extents end the parse there
        if name in files_by_name:
            n += len(vol.extents(files_by_name[name]))
            if n > MAXEXT:
                return "G", None
    if err is not None:
        m = str(err)
        letter = ("N" if m.startswith("file not found") or m.startswith("INDEX before FILE") else
                  "T" if m.startswith("not BINARY") else "F" if m.startswith("more than 99") else
                  "K" if m == "no track" else "M")
        return letter, None
    fx, ext = [0], []
    for n in files:
        ext += vol.extents(files_by_name[n])
        fx.append(len(ext))
    if len(ext) > MAXEXT:
        return "G", None
    rows = []
    for t in tracks:
        fl = t["type"] | (2 if t["ssize"] == 2048 else 0) | 4 | 8
        rows.append([t["start"] & 0xFFFF, t["start"] >> 16, t["end"] & 0xFFFF, t["end"] >> 16,
                     t["base"] & 0xFFFF, (t["base"] >> 16) & 0xFFFF, fl, t["file"]])
    rows.append([tend & 0xFFFF, tend >> 16, 0, 0, 0, 0, 0, 0])
    xs = [[b & 0xFFFF, b >> 16, n & 0xFFFF, n >> 16] for b, n in ext]
    return "0", {"N": [len(tracks), tend & 0xFFFF, tend >> 16, len(files), len(ext)], "T": rows,
                 "F": fx, "X": xs}


def check_mounts(cases, vol, lines, label):
    got = parse_dump(lines)
    errors = 0
    if len(got) != len(cases):
        print("  %s: %d mounts in the output, %d expected" % (label, len(got), len(cases)))
        return len(cases)
    for (name, text, fbn), g in zip(cases, got):
        letter, exp = expect_parse(text, vol, fbn)
        if g["err"] != letter:
            print("  %s: %s: result %s, expected %s" % (label, name, g["err"], letter))
            errors += 1
            continue
        if exp is None:
            continue
        for k in ("N", "T", "F", "X"):
            if g.get(k) != exp[k]:
                print("  %s: %s: %s differs:\n    got %s\n    exp %s" % (label, name, k, str(g.get(k))[:300],
                                                                     str(exp[k])[:300]))
                errors += 1
                break
    return errors


def test_cues(work, limit=None, batch=45):
    meta = json.load(open(os.path.join(CUES, "members.json")))
    keys = sorted(meta)[:limit]
    errors = n = 0
    cyc = []
    for bi in range(0, len(keys), batch):
        part = keys[bi:bi + batch]
        spc = (8, 64, 32, 16)[(bi // batch) % 4]
        inter = "pieces" if (bi // batch) % 2 == 1 else None
        vol = Vol(spc, interleave=inter, seed=bi)
        prog, cases = Prog(), []
        for i, k in enumerate(part):
            v = meta[k]
            text = open(os.path.join(CUES, v["cue"]), "rb").read().decode("latin-1")
            files = [{"name": m, "size": s} for m, s in v["members"].items() if m != v["cue"]]
            files.append({"name": v["cue"], "size": len(text.encode("latin-1")),
                          "data": text.encode("latin-1")})
            folder = "D%04d" % i
            vol.add(folder, files)
            fbn = {f["name"]: f for f in files}
            prog.op(1, prog.s("/" + folder), prog.s(v["cue"]))
            cases.append((k, text, fbn))
        img = os.path.join(work, "cues.img")
        vol.build(img)
        lines = run_tb(prog, img)
        if lines is None:
            print("  batch %d: no END" % bi)
            errors += 1
            continue
        e = check_mounts(cases, vol, lines, "spc %d%s" % (spc, " interleaved" if inter else ""))
        errors += e
        n += len(part)
        cyc += [(m["cyc"], len(m.get("T", [])) - 1, m.get("N", [0] * 5)[4]) for m in parse_dump(lines)
                if "cyc" in m]
        os.remove(img)
        print("  cues %d-%d (spc %d%s): %d errors" % (bi, bi + len(part) - 1, spc,
                                                       ", interleaved" if inter else "", e))
    print("cues: %d .cue files, %d errors: %s" % (n, errors, "PASS" if not errors else "FAIL"))
    return errors, cyc


SYNTH = [
    # name, cue text, {file: size}
    ("single3", 'FILE "game.bin" BINARY\r\n  TRACK 01 AUDIO\r\n    INDEX 01 00:00:00\r\n'
     '  TRACK 02 MODE1/2352\r\n    INDEX 00 00:30:00\r\n    INDEX 01 00:32:00\r\n'
     '  TRACK 03 AUDIO\r\n    PREGAP 00:02:00\r\n    INDEX 01 01:00:00\r\n', {"game.bin": 2352 * 9000}),
    ("unquoted", "FILE game.bin BINARY\nTRACK 01 MODE1/2048\nINDEX 01 00:00:00\n"
     "TRACK 02 AUDIO\nINDEX 00 00:10:00\nINDEX 01 00:12:00\n", {"game.bin": 2048 * 2000}),
    ("tabs", 'FILE "a b.bin" BINARY\n\tTRACK 01 MODE1/2352\n\tINDEX 01 00:00:00\n'
     'FILE "c.bin" BINARY\n\tTRACK 02 AUDIO\n\tINDEX 0 00:00:00\n\tINDEX 1 00:02:00\n',
     {"a b.bin": 2352 * 1000, "c.bin": 2352 * 500 + 7}),
    ("pregap_multi", 'FILE "1.bin" BINARY\nTRACK 01 MODE1/2352\nINDEX 01 00:00:00\nFILE "2.bin" BINARY\n'
     "TRACK 02 AUDIO\nPREGAP 00:02:00\nINDEX 01 00:00:00\nFILE \"3.bin\" BINARY\nTRACK 03 MODE1/2048\n"
     "INDEX 01 00:00:00\nREM INDEX 01 05:00:00\nFLAGS DCP\n", {"1.bin": 2352 * 300, "2.bin": 2352 * 100,
                                                             "3.bin": 2048 * 50}),
    ("stop_at_gap", 'FILE "1.bin" BINARY\nTRACK 01 MODE1/2352\nINDEX 01 00:00:00\nFILE "2.bin" BINARY\n'
     "TRACK 03 AUDIO\nINDEX 01 00:00:00\n", {"1.bin": 2352 * 30, "2.bin": 2352 * 10}),
    ("empty_lines", '\n\n\r\nFILE "e.bin" BINARY\r\n\r\n  TRACK 01 MODE1/2352\n\n  INDEX 01 00:00:00\n',
     {"e.bin": 2352 * 20}),
    ("missing", 'FILE "nothere.bin" BINARY\nTRACK 01 MODE1/2352\nINDEX 01 00:00:00\n', {}),
    ("wave", 'FILE "w.wav" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:00:00\n', {"w.wav": 1000}),
    ("mode2", 'FILE "m.bin" BINARY\nTRACK 01 MODE2/2352\nINDEX 01 00:00:00\n', {"m.bin": 2352 * 10}),
    ("notrack", 'FILE "n.bin" BINARY\nREM nothing\n', {"n.bin": 2352 * 10}),
    ("index_first", 'TRACK 01 MODE1/2352\nINDEX 01 00:00:00\nFILE "n.bin" BINARY\n', {"n.bin": 2352}),
    ("no_track_line", 'FILE "n.bin" BINARY\nINDEX 01 00:00:00\n', {"n.bin": 2352}),
    ("empty_file", 'FILE "z.bin" BINARY\nTRACK 01 AUDIO\nINDEX 01 00:00:00\nFILE "y.bin" BINARY\n'
     'TRACK 02 MODE1/2352\nINDEX 01 00:00:00\n', {"z.bin": 0, "y.bin": 2352 * 3}),
    ("nul_end", 'FILE "u.bin" BINARY\nTRACK 01 MODE1/2352\nINDEX 01 00:00:00\n\0TRACK 02 AUDIO\n'
     'INDEX 01 00:01:00\n', {"u.bin": 2352 * 300}),
    ("long_line", 'FILE "' + "L" * 90 + '.bin" BINARY   ' + "x" * 60 + '\nTRACK 01 MODE1/2352\n'
     'INDEX 01 00:00:00\n', {"L" * 90 + ".bin": 2352 * 5}),
]


def test_synth(work):
    errors = 0
    for spc, inter in ((1, (1, 3)), (64, None), (8, "pieces")):
        vol, prog, cases = Vol(spc, interleave=inter, seed=spc), Prog(), []
        for i, (name, text, sizes) in enumerate(SYNTH):
            files = [{"name": n, "size": s} for n, s in sizes.items()]
            files.append({"name": "disc.cue", "size": len(text.encode("latin-1")), "data": text.encode("latin-1")})
            folder = "S%02d" % i
            vol.add(folder, files)
            prog.op(1, prog.s("/" + folder), prog.s("disc.cue"))
            cases.append((name, text, {f["name"]: f for f in files}))
        # 100 files: more than 99
        names = ["f%03d.bin" % k for k in range(100)]
        text = "".join('FILE "%s" BINARY\nTRACK %02d AUDIO\nINDEX 01 00:00:00\n' % (n, (k % 99) + 1)
                       for k, n in enumerate(names))
        files = [{"name": n, "size": 2352} for n in names] + [{"name": "disc.cue", "size": len(text),
                                                                "data": text.encode()}]
        vol.add("S99", files)
        prog.op(1, prog.s("/S99"), prog.s("disc.cue"))
        cases.append(("files100", text, {f["name"]: f for f in files}))
        img = os.path.join(work, "synth.img")
        vol.build(img)
        lines = run_tb(prog, img)
        if lines is None:
            print("  synth: no END")
            errors += 1
            continue
        e = check_mounts(cases, vol, lines, "synth spc %d" % spc)
        print("  synth (spc %d): %d cases, %d errors" % (spc, len(cases), e))
        errors += e
    print("synth: %d errors: %s" % (errors, "PASS" if not errors else "FAIL"))
    return errors


# ------------------------------------------------------------------------------------------------
# drive: scenarios against the reference drive
# ------------------------------------------------------------------------------------------------

DISC_A = ('FILE "Disc A (Track 01).bin" BINARY\n  TRACK 01 AUDIO\n    INDEX 01 00:00:00\n'
          'FILE "Disc A (Track 02).bin" BINARY\n  TRACK 02 MODE1/2352\n    INDEX 00 00:00:00\n'
          '    INDEX 01 00:02:00\nFILE "Disc A (Track 03).bin" BINARY\n  TRACK 03 AUDIO\n'
          '    INDEX 00 00:00:00\n    INDEX 01 00:02:00\nFILE "Disc A (Track 04).bin" BINARY\n'
          '  TRACK 04 MODE1/2352\n    INDEX 01 00:00:00\n')
SIZES_A = [300, 420, 400, 120]
DISC_B = ('FILE "b.bin" BINARY\nTRACK 01 MODE1/2048\nINDEX 01 00:00:00\nTRACK 02 AUDIO\n'
          'INDEX 00 00:04:00\nINDEX 01 00:06:00\nTRACK 03 MODE1/2048\nPREGAP 00:01:00\nINDEX 01 00:09:00\n')


def cmd(*b):
    return list(b) + [0] * (14 - len(b))


def scenario_a():
    """(time offset, command bytes) of disc A: tracks at 0, 450 (data, 150 pregap), 870 (audio,
    150), 1270 (data); the end at 1390"""
    c = []
    t = 5
    def at(dt, *b):
        nonlocal t
        t += dt
        c.append((t, b[0] if isinstance(b[0], str) else cmd(*b)))
    at(0, 0x00)                                    # TEST UNIT READY: GOOD
    at(20, 0xDE, 0)                                # GETDIRINFO: tracks
    at(20, 0xDE, 1)                                # the end
    for trk in (0x01, 0x02, 0x04, 0x05, 0x00, 0x99, 0x10):
        at(20, 0xDE, 2, trk)
    # tracks: 1 audio [0, 300), 2 data [450, 720) (base 300), 3 audio [870, 1120) (base 720),
    # 4 data [1120, 1240); the end 1240
    at(30, 0x08, 0x00, 0x01, 0xC2, 12)             # READ6 lba 450, 12 sectors (seek from 0)
    at(800, 0x08, 0x00, 0x01, 0xCE, 120)           # the same lba (462), 120 sectors: latency 0
    at(2400, 0x08, 0x00, 0x02, 0x46, 252)          # the same lba (582), 252: latency 5; into
                                                   # track 3 at 720 (audio: no can-read-next)
    at(2600, 0x08, 0x00, 0x02, 0xBC, 2)            # 700: a later extent of the file
    at(300, 0x08, 0x00, 0x01, 0xC4, 2)             # 452: back to an earlier extent (seek 28
                                                   # ticks, 373 ms)
    at(700, 0x08, 0x00, 0x02, 0xCB, 6)             # 715 .. 720: the index steps to track 3
    at(300, 0x08, 0x00, 0x03, 0x5E, 3)             # 862 .. 864 (audio)
    at(200, 0x08, 0x00, 0x04, 0xD3, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0x80)  # 1235, fast seek: 5
                                                   # sectors, then the end: IDLE, no status
    at(300, 0x08, 0x00, 0x04, 0xFA, 0)             # 1274: 256 sectors: beyond the end: IDLE
    at(1500, 0x12)                                 # an unknown command: CHECK CONDITION
    at(20, 0x03)                                   # REQUEST SENSE: ILLEGAL REQUEST
    at(20, 0x03)                                   # again: no sense
    at(20, 0x15, 0, 0, 0, 0)                       # MODESELECT6 without data: GOOD
    at(20, 0x15, 0, 0, 0, 8)                       # with data: data request
    at(40, "dout")
    at(20, 0xD8, 0, 0, 0x00, 0x03, 0x66, 0, 0, 0, 0x00)       # SAPSP lba 870 silent: PAUSE
    at(300, 0xDD)                                  # READSUBQ in PAUSE
    at(40, 0xD9, 3, 0x04, 0, 0, 0, 0, 0, 0, 0x80)  # SAPEP track 4, normal: PLAY
    at(60, 0xDD)                                   # READSUBQ in PLAY
    at(200, 0xDA)                                  # PAUSE
    at(30, 0xDD)
    at(30, 0xD8, 3, 0x00, 0x02, 0x00, 0, 0, 0, 0, 0x40)       # SAPSP MSF 00:02:00 (lba 0), play
    at(10, 0xD9, 2, 0x00, 0x00, 0x00, 0x32, 0, 0, 0, 0x00)    # SAPEP lba 50, interrupt
    at(2200, 0xD8, 3, 0x02, 0, 0, 0, 0, 0, 0, 0x80)  # SAPSP track 2 (a data track): play ends
    at(400, 0xD8, 1, 0x00, 0x00, 0x00, 0x14, 0, 0, 0, 0x00)   # SAPSP lba 20, loop
    at(10, 0xD9, 1, 0x00, 0x00, 0x00, 0x1A, 0, 0, 0, 0x00)    # SAPEP lba 26, loop
    at(500, 0xDD)
    at(30, 0xD8, 3, 0x00, 0x00, 0x00, 0, 0, 0, 0, 0x40)       # SAPSP MSF 00:00:00: lba -150
    at(400, 0xDD)                                  # READSUBQ: a negative position
    at(30, 0xDA)                                   # PAUSE
    at(30, 0xD8, 3, 0x00, 0x00, 0x00, 0, 0, 0, 0, 0xC0)       # SAPSP lba 0 (mode C0)
    at(5, "reset")                                 # the core resets the drive
    at(60, 0xDD)                                   # READSUBQ in IDLE
    at(40, 0xD9, 0, 0x63, 0, 0, 0, 0, 0, 0, 0x80)  # SAPEP track 99: the end, silent: IDLE
    at(40, 0x08, 0x00, 0x00, 0x00, 1)              # READ6 lba 0: an audio track (no data)
    at(300, "eject")
    at(20, 0x00)                                   # no disc: CHECK CONDITION
    at(20, 0x03)                                   # NOT READY, NO DISC
    at(20, 0xDE, 0)
    return c, t + 100


def run_scenario(sched, tend, tracks, toc_end, read_sector, t0, crn_delay):
    """the reference drive over the schedule; returns (TB program ops, reference outputs)"""
    d = ref.Drive(read_sector)
    d.mount(tracks, toc_end)
    pending = {}
    for tt, c in sched:
        pending.setdefault(tt, []).append(c)
    crn = {}
    ops = []
    run_from = None
    for t in range(tend):
        now = (t0 + t) & 0xFFFF
        ev = []
        evbits, comm = 0, None
        for c in pending.get(t, []):
            if c == "eject":
                if run_from is not None:            # the calls before it first
                    ops.append(("run", run_from, (t0 + t - 1) & 0xFFFF))
                    run_from = None
                ops.append(("eject",))
                d.eject()
            elif c == "dout":
                ev.append("dout")
                evbits |= 2
            elif c == "reset":
                ev.append("reset")
                evbits |= 8
            else:
                ev.insert(0, ("cmd", c))
                evbits |= 1
                comm = c
        if t in crn:
            ev.append("crn")
            evbits |= 4
        order = [e for e in ev if isinstance(e, tuple)] + [e for e in ev if e == "dout"] + \
                [e for e in ev if e == "crn"] + [e for e in ev if e == "reset"]
        n0 = len(d.out)
        d.poll(now, order)
        for o in d.out[n0:]:
            if o[0] == "D" and len(o[3]) == 2048:
                crn[t + crn_delay] = True
        if evbits:
            if run_from is not None:
                ops.append(("run", run_from, (t0 + t - 1) & 0xFFFF))
                run_from = None
            ops.append(("poll", now, evbits, comm))
        elif run_from is None:
            run_from = now
    if run_from is not None:
        ops.append(("run", run_from, (t0 + tend - 1) & 0xFFFF))
    return ops, d.out


def drive_disc_a(work, spc=1, inter=(8, 40)):
    names = ["Disc A (Track %02d).bin" % (k + 1) for k in range(4)]
    files = [{"name": n, "size": SIZES_A[k] * 2352, "pat": k} for k, n in enumerate(names)]
    files.append({"name": "Disc A.cue", "size": len(DISC_A), "data": DISC_A.encode()})
    vol = Vol(spc, interleave=inter, seed=7)
    vol.add("Disc A", files)
    img = os.path.join(work, "drive_a.img")
    vol.build(img)
    tracks, tend, flist = ref.parse_cue(DISC_A, {f["name"]: f["size"] for f in files})

    def read_sector(i, lba):
        t = tracks[i]
        o = (lba - t["base"]) * t["ssize"] + (16 if t["ssize"] == 2352 else 0)
        return pat_bytes(t["file"], o, 2048)
    return vol, img, tracks, tend, read_sector


def drive_disc_b(work, spc=8):
    size = 2048 * 600
    files = [{"name": "b.bin", "size": size, "pat": 5},
             {"name": "b.cue", "size": len(DISC_B), "data": DISC_B.encode()}]
    vol = Vol(spc, interleave="pieces")
    vol.add("B", files)
    img = os.path.join(work, "drive_b.img")
    vol.build(img)
    tracks, tend, flist = ref.parse_cue(DISC_B, {"b.bin": size})

    def read_sector(i, lba):
        t = tracks[i]
        o = (lba - t["base"]) * t["ssize"] + (16 if t["ssize"] == 2352 else 0)
        return pat_bytes(5, o, 2048)
    return vol, img, tracks, tend, read_sector


def scenario_b():
    c = []
    t = 5
    for dt, b in ((0, cmd(0xDE, 0)), (20, cmd(0xDE, 2, 0x03)), (20, cmd(0xDE, 1)),
                  (20, cmd(0x08, 0, 0, 0, 5)), (300, cmd(0x08, 0, 0x02, 0x00, 3)),    # 0, 512
                  (300, cmd(0x08, 0, 0x02, 0xB2, 2)),                                 # lba 690 (track 3)
                  (300, cmd(0xD8, 0, 0, 0, 0x02, 0x58, 0, 0, 0, 0)), (100, cmd(0xDD))):
        t += dt
        c.append((t, b))
    return c, t + 400


def tb_ops(prog, ops):
    for o in ops:
        if o[0] == "run":
            prog.op(5, o[1], o[2])
        elif o[0] == "eject":
            prog.op(6)
        else:
            prog.op(2, o[1], o[2], *(o[3] if o[3] is not None else []))


def compare_out(lines, out, label):
    got = []
    for l in lines:
        tag = l.split()[0]
        if tag in ("S", "Q", "D"):
            got.append(l)
    exp = []
    for o in out:
        if o[0] == "S":
            exp.append("S %04X %04X" % (o[1], o[2]))
        elif o[0] == "Q":
            exp.append("Q %04X" % o[1])
        else:
            data = o[3]
            s, h = 0, 0
            for b in data:
                s = (s + b) & 0xFFFF
                h = (h * 31 + b) & 0xFFFF
            exp.append("D %04X %04X %04X %04X " % (o[1], len(data), s, h) +
                       " ".join("%04X" % b for b in data[:18]))
    errors = 0
    for i, (g, e) in enumerate(zip(got, exp)):
        if g.upper() != e.strip().upper():
            print("  %s: output %d: got %s\n  %s  expected %s" % (label, i, g[:100], " " * len(label), e[:100]))
            errors += 1
            if errors > 5:
                break
    if len(got) != len(exp):
        print("  %s: %d outputs, %d expected" % (label, len(got), len(exp)))
        errors += 1
    return errors, len(exp)


def test_drive(work, src=SRC, quiet=False):
    errors = 0
    total = 0
    for label, disc, scen, t0, crn in (("disc A, 512-byte clusters, interleaved", lambda: drive_disc_a(work),
                                        scenario_a, 63000, 2),
                                       ("disc A, 32 KB clusters", lambda: drive_disc_a(work, 64, None),
                                        scenario_a, 100, 5),
                                       ("disc B (one .bin, MODE1/2048)", lambda: drive_disc_b(work),
                                        scenario_b, 65400, 3)):
        vol, img, tracks, tend, rs = disc()
        sched, tmax = scen()
        ops, out = run_scenario(sched, tmax, tracks, tend, rs, t0, crn)
        prog = Prog()
        folder = "/Disc A" if "A" in label.split(",")[0] else "/B"
        cue = "Disc A.cue" if folder == "/Disc A" else "b.cue"
        prog.op(1, prog.s(folder), prog.s(cue))
        prog.op(4)
        tb_ops(prog, ops)
        lines = run_tb(prog, img, src=src)
        if lines is None:
            if not quiet:
                print("  %s: no END" % label)
            errors += 1
            continue
        e, n = compare_out(lines, out, label) if not quiet else _quiet(compare_out, lines, out, label)
        total += n
        errors += e
        if not quiet:
            print("  %s: %d outputs (%d sectors), %d errors" % (label, n, sum(1 for o in out if o[0] == "D" and
                                                                             len(o[3]) == 2048), e))
    if not quiet:
        print("drive: %d outputs, %d errors: %s" % (total, errors, "PASS" if not errors else "FAIL"))
    return errors


def _quiet(f, *a):
    import io
    import contextlib
    with contextlib.redirect_stdout(io.StringIO()):
        return f(*a)


# ------------------------------------------------------------------------------------------------
# seek, mount, count
# ------------------------------------------------------------------------------------------------

def seek_pairs(n_random=2500, seed=3):
    rnd = random.Random(seed)
    pairs = []
    ends = [g[2] for g in seek.GROUPS]
    starts = [g[1] for g in seek.GROUPS]
    for s in [0, 1, 3, 4, 6, 7, 100, 12572, 12573, 30244, 161 * 10, 330668, 333012, 333013, 340000,
              359999, 360000, 360001, 0xFFFFFF6A]:
        for t in [0, 3, 6, 7, 80 * 10, 81 * 10, 160 * 10, 161 * 10, 644 * 10, 645 * 10, 12572, 70408,
                  333012, 333013, 360000, 360001]:
            pairs.append((s, t))
    for i in range(14):
        for j in range(14):
            pairs.append((starts[i], ends[j]))
            pairs.append((ends[i], starts[j]))
    pairs += [(261588, 21758), (261589, 21758), (264906, 23492), (264386, 23223)]
    for _ in range(n_random):
        pairs.append((rnd.randint(0, 345000), rnd.randint(0, 345000)))
    for _ in range(200):
        a = rnd.randint(0, 340000)
        pairs.append((a, a + rnd.randint(-700, 700)))
    return [(s & 0xFFFFFFFF, t & 0xFFFFFFFF) for s, t in pairs if t >= 0]


def c_ticks_signed(s, t):
    s = s - (1 << 32) if s & 0x80000000 else s
    t = t - (1 << 32) if t & 0x80000000 else t
    return seek.c_ticks(s, t)


def test_seek(src=SRC, quiet=False):
    pairs = seek_pairs()
    prog = Prog()
    for s, t in pairs:
        prog.op(3, s & 0xFFFF, s >> 16, t & 0xFFFF, t >> 16)
    lines = run_tb(prog, None, src=src)
    if lines is None:
        if not quiet:
            print("seek: no END")
        return 1, []
    got = [l for l in lines if l.startswith("K")]
    errors = 0
    for (s, t), l in zip(pairs, got):
        w = words(l)
        if w[0] != c_ticks_signed(s, t):
            errors += 1
            if errors <= 5 and not quiet:
                print("  seek %d -> %d: %d ticks, expected %d" % (s, t, w[0], c_ticks_signed(s, t)))
    if len(got) != len(pairs):
        errors += 1
    if not quiet:
        cyc = [(words(l)[1] << 16) | words(l)[2] for l in got]
        print("seek: CD_SEEK instructions: min %d, max %d, mean %d" % (min(cyc), max(cyc), sum(cyc) // len(cyc)))
        print("seek: %d pairs, %d errors: %s" % (len(pairs), errors, "PASS" if not errors else "FAIL"))
    return errors, []


def test_mount(work):
    """CD_MOUNT with the System Card: the Shell calls, the menu lines, the CD mode"""
    errors = 0
    text = 'FILE "m.bin" BINARY\nTRACK 01 MODE1/2352\nINDEX 01 00:00:00\n'
    # S3: the System Card through its own loader (CD_SYSDEV 0x0106, CRT/ROM id 2 for
    # HANDLE_CRTROM_M), the CSR of the line CD-ROM (cd_link 0x0105: 0 at CD_INIT and at every
    # CD_EJECT, 3 after a mount), a message per failure (BM 1 missing, 2 size, 3 read), the
    # status error after a failed copy; with LOAD_TIMING the marks around the copy
    for case, bios_size, lires, exp_ok in (("ok", 262144, 0, True), ("header", 262656, 0, True),
                                           ("small", 131072, 0, False), ("missing", None, 0, False),
                                           ("copy_fails", 262144, 0xEE10, False), ("plus1", 262145, 0, False),
                                           ("plus513", 262657, 0, False), ("320k", 0x50000, 0, False),
                                           ("192k", 0x30000, 0, False), ("ok_lt", 262144, 0, True)):
        vol = Vol(8)
        vol.add("G", [{"name": "m.bin", "size": 2352 * 10}, {"name": "m.cue", "size": len(text),
                                                              "data": text.encode()}])
        if bios_size:
            vol.add("pce", [{"name": "cd_bios.rom", "size": bios_size}])
        img = os.path.join(work, "mount.img")
        vol.build(img)
        prog = Prog()
        prog.op(7, prog.s("/G"), prog.s("m.cue"))
        prog.op(11)
        lines = run_tb(prog, img, lires=lires, lt=case.endswith("_lt"))
        if lines is None:
            print("  mount %s: no END" % case)
            errors += 1
            continue
        # the tables that CD_MOUNT left in window 1: as CD_PARSE alone gives them (a run of
        # its own), or tracks[0] zero after a failure
        tabs = [l for l in lines if l.split()[0] in ("N", "T", "F", "X")]
        if exp_ok:
            p2 = Prog()
            p2.op(1, p2.s("/G"), p2.s("m.cue"))
            l2 = run_tb(p2, img, lires=lires) or []
            ref_tabs = [l for l in l2 if l.split()[0] in ("N", "T", "F", "X")]
            if not ref_tabs or tabs != ref_tabs:
                print("  mount %s: the tables after CD_MOUNT differ from CD_PARSE: %s / %s" %
                      (case, tabs[:3], ref_tabs[:3]))
                errors += 1
        else:
            trows = [words(l) for l in tabs if l.startswith("T")]
            if not trows or trows[0] != [0] * 8:
                print("  mount %s: tracks[0] after the failure: %s" % (case, trows[:1]))
                errors += 1
        off = [l for l in lines if l.startswith("OFF")]
        st_off = [l for l in lines if l.startswith("A ")]
        if not off or words(off[0]) != [0] or len(st_off) < 2 or words(st_off[-1]) != [0, 0]:
            print("  mount %s: CD_OFF: %s %s" % (case, off, st_off))
            errors += 1
        lines = lines[:max(i for i, l in enumerate(lines) if l.startswith("CTRL")) + 1]
        mf = [l for l in lines if l.startswith("MF")]
        st = [l for l in lines if l.startswith("A ")]
        ldf = [l for l in lines if l.startswith("LDF")]
        ctrl = [l for l in lines if l.startswith("CTRL")]
        calls = [l for l in lines if (l[0] in "WLHO" and not l.startswith("LDF")) or l[:2] in ("LM", "LZ")]
        r = words(mf[0])[0] if mf else None
        bm = [words(l)[0] for l in lines if l.startswith("BM")]
        csr0 = "W 0105 7000 0000"            # CD_INIT, and CD_EJECT at the start of CD_PARSE
        size_words = "%04X %04X" % ((bios_size or 0) & 0xFFFF, (bios_size or 0) >> 16)
        if exp_ok:
            copy = ["L 0106 0000 0000 0000 " + size_words]
            if case.endswith("_lt"):
                copy = ["LM 0000"] + copy + ["LM 0002", "LZ " + size_words]
            exp_calls = [csr0, csr0, "W 0106 7000 0001"] + copy + ["H 0106 0002", "O 0064 0000", "O 0065 0000",
                                                                   "W 0105 7000 0003"]
            ok = (r == 0xFFFF and words(st[0]) == [1, 1] and words(ldf[0]) == [0, 0, 1]
                  and words(ctrl[0]) == [1] and calls == exp_calls and not bm)
        else:
            exp_bm = {"missing": 1, "copy_fails": 3}.get(case, 2)
            ok = (r == 1 and "BIOSERR" in lines and bm == [exp_bm] and words(st[0])[1] == 0
                  and words(ldf[0])[2] == 0)
            if case == "copy_fails":
                ok = ok and words(ctrl[0]) == [1] and calls == [
                    csr0, csr0, "W 0106 7000 0001", "L 0106 0000 0000 0000 " + size_words, "W 0106 7000 0002", csr0]
            else:
                ok = ok and calls == [csr0, csr0, csr0]
        if not ok:
            print("  mount %s: %s" % (case, " | ".join(l for l in lines if l[:2] in ("MF", "A ", "LD", "CT", "BM")
                                                       or l[0] in "WLHO")))
            errors += 1
    print("mount: 10 cases (and CD_OFF after each), %d errors: %s" % (errors, "PASS" if not errors else "FAIL"))
    return errors


def test_count(work):
    """instruction counts without the test hooks (TB_BANK, which shows the windows, subtracts its
    own instructions; the CAL op proves it)"""
    res = {}
    prog = Prog()
    prog.op(10)
    lines = run_tb(prog, None, hooks=False)
    cal = [(words(l)[0] << 16) | words(l)[1] for l in (lines or []) if l.startswith("CAL")]
    if len(cal) != 2 or cal[1] != cal[0] + 2:
        print("count: the calibration of TB_BANK failed: %s" % cal)
        res["CALIBRATION FAILED"] = [1]
    else:
        print("count: TB_BANK not counted (calibration: %d, %d)" % tuple(cal))
    vol, img, tracks, tend, rs = drive_disc_a(work, 64, None)
    for label, sched in (("sector, 32 KB clusters", [(5, cmd(0x08, 0x00, 0x01, 0xC2, 60))]),
                         ("seek", [(5 + 40 * k, cmd(0x08, 0x00, (lba >> 8) & 0xFF, lba & 0xFF, 1, 0, 0, 0, 0,
                                                    0, 0, 0, 0, 0x80))
                                   for k, lba in enumerate((450, 900, 1300, 460, 1280))])):
        ops, out = run_scenario(sched, 1300, tracks, tend, rs, 1000, 2)
        prog = Prog()
        prog.op(1, prog.s("/Disc A"), prog.s("Disc A.cue"))
        prog.op(4)
        tb_ops(prog, ops)
        lines = run_tb(prog, img, hooks=False, cycn=1)
        cyc = [words(l) for l in lines if l.startswith("C ")]
        res[label] = [(w[1] << 16) | w[2] for w in cyc]
        res[label + " mount"] = [m["cyc"] for m in parse_dump(lines)]
    vol, img, tracks, tend, rs = drive_disc_a(work, 1, (8, 40))
    ops, out = run_scenario([(5, cmd(0x08, 0x00, 0x01, 0xC2, 60))], 1300, tracks, tend, rs, 1000, 2)
    prog = Prog()
    prog.op(1, prog.s("/Disc A"), prog.s("Disc A.cue"))
    prog.op(4)
    tb_ops(prog, ops)
    lines = run_tb(prog, img, hooks=False, cycn=1)
    res["sector, 512-byte clusters interleaved"] = [(words(l)[1] << 16) | words(l)[2] for l in lines
                                                     if l.startswith("C ")]
    vol, img, tracks, tend, rs = drive_disc_a(work, 64, None)
    prog = Prog()                                   # no command: every call
    prog.op(1, prog.s("/Disc A"), prog.s("Disc A.cue"))
    prog.op(4)
    prog.op(5, 0, 299)
    lines = run_tb(prog, img, hooks=False, cycn=2)
    res["idle (every call, 300 ms)"] = [(words(l)[1] << 16) | words(l)[2] for l in lines if l.startswith("C ")]
    return res


# ------------------------------------------------------------------------------------------------
# mutants
# ------------------------------------------------------------------------------------------------

MUTANTS = [
    ("tick_16_always", "                ADD     16, @R2\n                RBRA    _CT_OUT, 1",
     "                ADD     13, @R2\n                RBRA    _CT_OUT, 1"),
    ("adj_no_14", "                ADD     1, @R2\n_CT_A1", "                ADD     0, @R2\n_CT_A1"),
    ("no_plus16", "                ADD     16, R4\n                ADDC    0, R5\n                MOVE    R4, R8",
     "                ADD     0, R4\n                ADDC    0, R5\n                MOVE    R4, R8"),
    ("crn_ignored", "                MOVE    CDV_CRN, R0\n                MOVE    1, @R0\n_CS_E3",
     "                MOVE    CDV_CRN, R0\n                MOVE    0, @R0\n_CS_E3"),
    ("status_before_latency", "_CT_OUT         CMP     0, R0\n                RBRA    _CT_UPD, !Z",
     "_CT_OUT         CMP     0, R0\n                RBRA    _CT_UPD, 1"),
    ("read_no_index", "_CU_R5          MOVE    CDV_INDEX, R1\n                ADD     1, @R1",
     "_CU_R5          MOVE    CDV_INDEX, R1\n                ADD     0, @R1"),
    ("same_lba_no_120", "                CMP     120, R4", "                CMP     121, R4"),
    ("fast_seek_ignored", "                AND     0x0080, R1              ; fast seek\n                RBRA    _CX_R5, !Z",
     "                AND     0x0000, R1              ; fast seek\n                RBRA    _CX_R5, !Z"),
    ("lookup_cache_wrong", "                CMP     R0, R2\n                RBRA    _LK_SCAN, !N",
     "                CMP     R0, R2\n                RBRA    _LK_SCAN, 1"),
    ("extent_end", "                CMP     0x0200, R7\n                RBRA    _CMF_ENT, !Z",
     "                CMP     0x0100, R7\n                RBRA    _CMF_ENT, !Z"),
    ("sdrd_always_cached", "                CMP     @R0++, R8\n                RBRA    _CSR_GO, !Z",
     "                CMP     @R0++, R8\n                RBRA    _CSR_GO, Z"),
    ("pregap_ignored", "                ADD     R9, @R0++\n                ADDC    R10, @R0",
     "                ADD     0, @R0++\n                ADDC    0, @R0"),
    ("index00_ignored", "                CMP     2, R9\n                RBRA    _CPA_LINE, !N",
     "                CMP     1, R9\n                RBRA    _CPA_LINE, !N"),
    ("sector_size_2048", "                MOVE    2352, R10\n                MOVE    R6, R0",
     "                MOVE    2048, R10\n                MOVE    R6, R0"),
    ("track_end_not_reset", "                ADD     CD_T_END, R8\n                MOVE    0, @R8++\n                MOVE    0, @R8\n                XOR     R8, R8\n_CPT_RET",
     "                ADD     CD_T_END, R8\n                XOR     R8, R8\n_CPT_RET"),
    ("no_mode_check", "                MOVE    CD_S_MODE, R8\n                CMP     0, R10\n                RBRA    _CPT_RET, Z",
     "                MOVE    CD_S_MODE, R8\n                CMP     0, R10\n                RBRA    _CPT_3, Z"),
    ("binary_not_checked", "                MOVE    CD_S_FTYPE, R8\n                CMP     0, R10\n                RBRA    _CPF_RET, Z",
     "                MOVE    CD_S_FTYPE, R8\n                CMP     0, R10\n                RBRA    _CPF_RET, 0"),
    ("bcd_wrong", "                SUB     10, R8\n                ADD     1, R0", "                SUB     10, R8\n                ADD     2, R0"),
    ("msf_no_150", "_CX_GD3         ADD     150, R8", "_CX_GD3         ADD     0, R8"),
    ("sense_kept", "                MOVE    @R1, @R2                ; key\n                MOVE    0, @R1++",
     "                MOVE    @R1, @R2                ; key\n                MOVE    @R1, @R1++"),
    ("subq_rel_abs", "                ADD     150, R4\n                ADDC    0, R5", "                ADD     0, R4\n                ADDC    0, R5"),
    ("play_one_sector", "                ADD     1, R3\n                MOVE    0, @R2", "                ADD     0, R3\n                MOVE    0, @R2"),
    ("loop_ignored", "                CMP     CD_CM_LOOP, @R1\n                RBRA    _CU_PIDLE, !Z",
     "                CMP     CD_CM_LOOP, @R1\n                RBRA    _CU_PIDLE, 1"),
    ("int_pend_ignored", "                MOVE    CDV_INTP, R0\n                MOVE    1, @R0\n                RBRA    _CX_RET, 1",
     "                MOVE    CDV_INTP, R0\n                MOVE    0, @R0\n                RBRA    _CX_RET, 1"),
    ("reset_keeps_timer", "                RSUB    CD_DRVRESET, 1\n                MOVE    CDV_ARMED, R0\n                MOVE    0, @R0",
     "                RSUB    CD_DRVRESET, 1\n                MOVE    CDV_ARMED, R0\n                MOVE    1, @R0"),
    ("seek_quirk_exception", "                MOVE    144, R4", "                MOVE    143, R4"),
    ("seek_class5_bound", "                CMP     R8, 644", "                CMP     R8, 643"),
    ("seek_group_spr", "                ADD     10, R10\n                MOVE    R9, R0", "                ADD     11, R10\n                MOVE    R9, R0"),
    ("track_by_lba_unsigned", "                RBRA    _SGT_Y, V", "                RBRA    _SGT_Y, N"),
    ("sapsp_status_now", "_CX_SP6         MOVE    CDV_HASST, R0", "_CX_SP6         RBRA    _CX_GOOD, 1\n                MOVE    CDV_HASST, R0"),
    ("bios_size_any", "                CMP     4, @R1\n                RBRA    _CB_RET, !Z", "                CMP     4, @R1\n                RBRA    _CB_RET, 0"),
    ("bios_no_cd_mode", "                MOVE    CDL_CTRL, R1\n                MOVE    1, @R1", "                MOVE    CDL_CTRL, R1\n                MOVE    0, @R1"),
    # S3: the System Card through its own loader, the CSR of the line CD-ROM, the messages, LOAD_TIMING
    ("bios_dev_hucard", "CD_SYSDEV       .EQU    0x0106", "CD_SYSDEV       .EQU    0x0100"),
    ("bios_crid_0", "_CB_COPIED      MOVE    R2, R8\n                MOVE    CD_CRID, R9\n",
     "_CB_COPIED      MOVE    R2, R8\n                XOR     R9, R9\n"),
    ("bios_size_msg", "                MOVE    CD_S_BIOSSZ, R8\n", "                MOVE    CD_S_BIOS, R8\n"),
    ("bios_read_msg", "                MOVE    CD_S_BIOSRD, R8\n                RBRA    _CB_RET, 1\n",
     "                MOVE    CD_S_BIOS, R8\n                RBRA    _CB_RET, 1\n"),
    ("bios_no_err_status", "                MOVE    CRTROM_CSR_ST_ERR, R10\n                RSUB    CRTROM_CSR_W, 1\n", ""),
    ("bios_window_1", "                XOR     R10, R10                ; from window 0\n", "                MOVE    1, R10\n"),
    ("bios_plus_lo_any", "                CMP     0x0200, R1\n                RBRA    _CB_RET, !Z\n", ""),
    ("bios_csr_ok_missing", "                RSUB    CD_CSROK, 1             ; the line CD-ROM: a disc\n", ""),
    ("bios_csr_ok_value", "CD_CSROK        INCRB\n                MOVE    CRTROM_CSR_ST_OK, R0\n",
     "CD_CSROK        INCRB\n                MOVE    CRTROM_CSR_ST_LDNG, R0\n"),
    ("bios_csr_dev", "                MOVE    CD_DEV, R8\n                MOVE    CRTROM_CSR_STATUS, R9\n                MOVE    R0, R10\n",
     "                MOVE    CD_SYSDEV, R8\n                MOVE    CRTROM_CSR_STATUS, R9\n                MOVE    R0, R10\n"),
    ("bios_eject_csr_missing", "                RBRA    _CDE_Z, !Z\n                RSUB    CD_CSRIDLE, 1           ; the line CD-ROM: no disc\n",
     "                RBRA    _CDE_Z, !Z\n"),
    ("bios_init_csr_missing", "                RBRA    _CDI_Z, !Z\n                RSUB    CD_CSRIDLE, 1           ; the line CD-ROM: no disc\n",
     "                RBRA    _CDI_Z, !Z\n"),
    ("bios_lt_c0_missing", "                MOVE    LT_C0, R8               ; load timing: the copy starts\n                RSUB    LT_MARK, 1\n", ""),
    ("bios_lt_size_missing", "                MOVE    R0, R8\n                RSUB    LT_SIZE, 1\n", ""),
    ("bios_hucard_kept", "                MOVE    CRTROM_MAN_LDF, R1      ; no HuCard in the menu\n                MOVE    0, @R1++",
     "                MOVE    CRTROM_MAN_LDF, R1      ; no HuCard in the menu\n                MOVE    1, @R1++"),
    # the windows of cd_link (2026-12-06): restores, selects, the buffer brackets
    ('win_service_no_restore',
     '_CS_DONE        MOVE    CDV_SAVDEV, R1\n                MOVE    M2M$RAMROM_DEV, R0\n                MOVE    @R1++, @R0\n                MOVE    M2M$RAMROM_4KWIN, R0\n                MOVE    @R1, @R0\n',
     '_CS_DONE        MOVE    CDV_SAVDEV, R1\n'),
    ('win_service_window_1',
     '                MOVE    @R1++, @R0\n                MOVE    M2M$RAMROM_4KWIN, R0\n                MOVE    @R1, @R0\n',
     '                MOVE    @R1++, @R0\n                MOVE    M2M$RAMROM_4KWIN, R0\n                MOVE    1, @R0\n'),
    ('win_service_no_sel',
     '                MOVE    @R0, @R1\n                RSUB    CD_SELDEV, 1\n                MOVE    SD_CHANGED, R0',
     '                MOVE    @R0, @R1\n                MOVE    SD_CHANGED, R0'),
    ('win_init_no_restore',
     '                RBRA    _CDI_Z, !Z\n                RSUB    CD_CSRIDLE, 1           ; the line CD-ROM: no disc\n                MOVE    R3, @R2\n                MOVE    R5, @R4\n',
     '                RBRA    _CDI_Z, !Z\n                RSUB    CD_CSRIDLE, 1           ; the line CD-ROM: no disc\n'),
    ('win_init_no_sel',
     '                MOVE    @R4, R5\n                RSUB    CD_SELDEV, 1\n                MOVE    CDV_ZTRK, R0\n',
     '                MOVE    @R4, R5\n                MOVE    CDV_ZTRK, R0\n'),
    ('win_eject_no_restore',
     '                RBRA    _CDE_Z, !Z\n                RSUB    CD_CSRIDLE, 1           ; the line CD-ROM: no disc\n                MOVE    R3, @R2\n                MOVE    R5, @R4\n',
     '                RBRA    _CDE_Z, !Z\n                RSUB    CD_CSRIDLE, 1           ; the line CD-ROM: no disc\n'),
    ('bios_eject_no_sel',
     '                MOVE    @R4, R5\n                RSUB    CD_SELDEV, 1\n                MOVE    CDV_TOC, R0             ; tracks[0]: the end, 0\n',
     '                MOVE    @R4, R5\n                MOVE    CDV_TOC, R0             ; tracks[0]: the end, 0\n'),
    ('bios_win_no_restore',
     '_CM_RET         MOVE    M2M$RAMROM_DEV, R0\n                MOVE    R4, @R0\n                MOVE    M2M$RAMROM_4KWIN, R0\n                MOVE    R5, @R0\n',
     '_CM_RET         MOVE    M2M$RAMROM_DEV, R0\n'),
    ('bios_win_no_sel',
     '                RSUB    CD_SELDEV, 1\n                RSUB    CD_PARSE, 1\n',
     '                RSUB    CD_PARSE, 1\n'),
    ('bios_off_no_restore',
     '                MOVE    0, @R4\n                MOVE    R1, @R0\n                MOVE    R3, @R2\n',
     '                MOVE    0, @R4\n'),
    ('bios_off_no_sel',
     '                MOVE    @R2, R3\n                RSUB    CD_SELDEV, 1\n                MOVE    CDL_CTRL, R4\n',
     '                MOVE    @R2, R3\n                MOVE    CDL_CTRL, R4\n'),
    ('win_readf_no_selbuf',
     '                RBRA    _RF_RET, !Z\n                RSUB    CD_SELBUF, 1            ; the copies: window 0\n',
     '                RBRA    _RF_RET, !Z\n'),
    ('win_readf_no_back',
     '_RF_RET         RSUB    CD_SELDEV, 1            ; window 1 again\n',
     '_RF_RET         MOVE    R0, R0\n'),
    ('win_readf_lk_no_sel',
     '_RF_LK          RSUB    CD_SELDEV, 1            ; the next extent (window 1)\n',
     '_RF_LK          MOVE    R0, R0\n'),
    ('win_readf_lk_no_selbuf',
     '                RBRA    _RF_RET, !Z\n                RSUB    CD_SELBUF, 1\n                RBRA    _RF_BLK, 1\n',
     '                RBRA    _RF_RET, !Z\n                RBRA    _RF_BLK, 1\n'),
    ('win_subq_no_selbuf',
     '                RSUB    CD_WAITIDLE, 1\n                RSUB    CD_SELBUF, 1\n                MOVE    CDV_Q, R0\n',
     '                RSUB    CD_WAITIDLE, 1\n                MOVE    CDV_Q, R0\n'),
    ('win_sense_no_selbuf',
     '_CX_RS          RSUB    CD_WAITIDLE, 1          ; REQUEST SENSE: 18 bytes\n                RSUB    CD_SELBUF, 1\n',
     '_CX_RS          RSUB    CD_WAITIDLE, 1          ; REQUEST SENSE: 18 bytes\n'),
    ('win_gdi_selbuf_early',
     '_CX_GDI         RSUB    CD_WAITIDLE, 1          ; GETDIRINFO: 4 bytes\n',
     '_CX_GDI         RSUB    CD_WAITIDLE, 1          ; GETDIRINFO: 4 bytes\n                RSUB    CD_SELBUF, 1\n'),
    ('win_gdi_no_back',
     '_CX_GD4         RSUB    CD_SELDEV, 1\n',
     '_CX_GD4         MOVE    R0, R0\n'),
    ('win_selbuf_window_1',
     'CD_SELBUF       INCRB\n                XOR     R1, R1\n',
     'CD_SELBUF       INCRB\n                MOVE    1, R1\n'),
    ('win_sel_no_dev',
     '_CSD_SET        MOVE    M2M$RAMROM_DEV, R0\n                MOVE    CD_DEV, @R0\n',
     '_CSD_SET        MOVE    M2M$RAMROM_DEV, R0\n'),
]


def test_mutants(work):
    src = open(SRC).read()
    caught = 0
    flt = re.compile(sys.argv[3]) if len(sys.argv) > 3 else None
    muts = [m for m in MUTANTS if flt is None or flt.search(m[0])]
    for name, a, b in muts:
        if src.count(a) != 1:
            print("  %s: pattern found %d times" % (name, src.count(a)))
            continue
        msrc = os.path.join(work, "mut_" + name + ".asm")
        open(msrc, "w").write(src.replace(a, b))
        if name.startswith("seek"):
            e, _ = test_seek(src=msrc, quiet=True)
        elif name.startswith("bios"):
            e = _quiet(test_mount_src, work, msrc)
        elif name in ("pregap_ignored", "index00_ignored", "sector_size_2048", "track_end_not_reset",
                      "no_mode_check", "binary_not_checked", "extent_end"):
            e = _quiet(test_synth_src, work, msrc)
        else:
            e = test_drive(work, src=msrc, quiet=True)
        os.remove(msrc)
        print("  %s: %s" % (name, "caught" if e else "NOT CAUGHT"))
        caught += 1 if e else 0
    print("mutants: %d of %d caught" % (caught, len(muts)))
    return len(muts) - caught


def test_synth_src(work, src):
    global SRC
    old, SRC = SRC, src
    try:
        return test_synth(work)
    finally:
        SRC = old


def test_mount_src(work, src):
    global SRC
    old, SRC = SRC, src
    try:
        return test_mount(work)
    finally:
        SRC = old


def main():
    what = sys.argv[1] if len(sys.argv) > 1 else "all"
    work = sys.argv[2] if len(sys.argv) > 2 else tempfile.mkdtemp(prefix="pcecd_")
    os.makedirs(work, exist_ok=True)
    errors = 0
    if what in ("synth", "all"):
        errors += test_synth(work)
    if what in ("seek", "all"):
        errors += test_seek()[0]
    if what in ("mount", "all"):
        errors += test_mount(work)
    if what in ("drive", "all"):
        errors += test_drive(work)
    if what in ("cues", "all"):
        e, cyc = test_cues(work)
        errors += e
        if cyc:
            big = max(cyc, key=lambda x: x[0])
            print("cues: CD_PARSE instructions: max %d (%d tracks, %d extents), mean %d" %
                  (big[0], big[1], big[2], sum(c[0] for c in cyc) // len(cyc)))
    if what in ("count", "all"):
        for k, v in test_count(work).items():
            if v:
                print("count: %s: %d calls, min %d, max %d, mean %d" % (k, len(v), min(v), max(v), sum(v) // len(v)))
    if what in ("mutants",):
        errors += test_mutants(work)
    print("RESULT: %d errors: %s" % (errors, "PASS" if not errors else "FAIL"))
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
