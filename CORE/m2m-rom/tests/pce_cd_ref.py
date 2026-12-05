#!/usr/bin/env python3
"""
Reference models of the CD drive of the PC Engine port (CD1), written as literal ports of
Main_MiSTer support/pcecd (pcecdd.cpp, pcecd.cpp, seektime.cpp; MiSTer-devel/Main_MiSTer
f47acd3), for the tests of the Shell drive in ../pce_cd.asm:

  parse_cue(text, sizes)   pcecdd_t::LoadCUE + Load: the TOC from a .cue sheet and the sizes
                           of its files (MiSTer opens every file to learn its size)
  Drive                    pcecdd_t (CommandExec, Update, Reset, the sense data, GETDIRINFO,
                           READSUBQ, SAPSP/SAPEP/PAUSE without CD-DA data) and pcecd_poll (the
                           tick of 13, 13, 14 ms or 16 ms while data is read, the status and
                           data request at the tick, the events of the core)

Where the Shell deviates on purpose (each one a case of the tests):
  * a .cue that MiSTer would load half (a FILE that is not BINARY, a TRACK mode other than
    AUDIO, MODE1/2352 and MODE1/2048) is refused; MiSTer refuses only unknown FILE types
  * GETDIRINFO for track 0 or above 100 (MiSTer reads outside its array): start 0, type 0
  * the Shell keeps LBAs and the TOC in 32 bits; MiSTer in C ints: the same for every disc

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import re

import pce_cd_seek

IDLE, NODISC, READ, PLAY, PAUSE = 0, 1, 2, 3, 4
SILENT, LOOP, INTERRUPT, NORMAL = 0, 1, 2, 3


class CueError(Exception):
    pass


def _sgets(text):
    """MiSTer's sgets: lines without CR, at most 127 characters, empty lines skipped"""
    for raw in text.split("\0")[0].split("\n"):
        line = raw.replace("\r", "")[:127]
        if line:
            yield line


def _int2(s, pos):
    """sscanf %02d at pos: optional spaces, an optional sign, at most 2 digits"""
    while pos < len(s) and s[pos] in " \t":
        pos += 1
    m = re.match(r"[+-]?\d{1,2}", s[pos:])
    if not m:
        return None, pos
    return int(m.group(0)), pos + len(m.group(0))


def _scan(line, fmt):
    """a small sscanf for the formats of LoadCUE: literals, ' ' (any white space) and %02d,
    %d; returns the list of the numbers read before the first mismatch"""
    out, pos, i = [], 0, 0
    while i < len(fmt):
        if fmt.startswith("%02d", i) or fmt.startswith("%d", i):
            if fmt.startswith("%02d", i):
                v, pos = _int2(line, pos)
                i += 4
            else:
                while pos < len(line) and line[pos] in " \t":
                    pos += 1
                m = re.match(r"[+-]?\d+", line[pos:])
                v = int(m.group(0)) if m else None
                if m:
                    pos += len(m.group(0))
                i += 2
            if v is None:
                return out
            out.append(v)
        elif fmt[i] == " ":
            while pos < len(line) and line[pos] in " \t\n":
                pos += 1
            i += 1
        else:
            if pos >= len(line) or line[pos] != fmt[i]:
                return out
            pos += 1
            i += 1
    return out


def parse_cue(text, sizes):
    """The TOC of a .cue: (tracks, end); tracks: dicts start, end, type (1 data, 0 audio),
    ssize (2352 or 2048), file (index in the list files), base (disc LBA of the first sector
    of the file: file offset = (lba - base) * ssize), and the list of the file names.
    sizes: name -> size in bytes (None: the file does not exist). Raises CueError."""
    tracks = [dict(start=0, end=0, type=0, ssize=0, file=-1, base=0, opened=False)
              for _ in range(101)]
    last = 0
    tend = 0
    files = []
    pregap = 0
    cur_file = -1
    for line in _sgets(text):
        lp = line.lstrip(" ")
        if lp.startswith("FILE"):
            rest = lp[4:].lstrip(" ")
            if rest.startswith('"'):
                j = rest.find('"', 1)
                name = rest[1:j] if j >= 0 else rest[1:]
                after = rest[j:] if j >= 0 else ""
            else:
                j = rest.find(" ")
                name = rest if j < 0 else rest[:j]
                after = "" if j < 0 else rest[j:]
            if "BINARY" not in after:                   # the order of CD_PFILE
                raise CueError("not BINARY: " + name)
            if len(files) == 99:
                raise CueError("more than 99 files")
            if sizes.get(name) is None:
                raise CueError("file not found: " + name)
            files.append(name)
            cur_file = len(files) - 1
            tracks[last]["opened"] = True
            tracks[last]["file"] = cur_file
            tracks[last]["fsize"] = sizes[name]
            pregap = 0
            tracks[last]["base"] = 0
            continue
        v = _scan(lp, "TRACK %02d")
        if not v:
            v = _scan(lp, "TRACK %d")
        if v:
            bb = v[0]
            if bb != last + 1:
                break
            if "MODE1/2048" in lp:
                tracks[last]["ssize"], tracks[last]["type"] = 2048, 1
            elif "MODE1/2352" in lp:
                tracks[last]["ssize"], tracks[last]["type"] = 2352, 1
            elif "AUDIO" in lp:
                tracks[last]["ssize"], tracks[last]["type"] = 2352, 0
            else:
                raise CueError("track mode")
            if last and not tracks[last]["opened"]:
                tracks[last - 1]["end"] = 0
            continue
        v = _scan(lp, "PREGAP %02d:%02d:%02d")
        if len(v) == 3:
            pregap += v[2] + v[1] * 75 + v[0] * 60 * 75
            continue
        v = _scan(lp, "INDEX 00 %02d:%02d:%02d")
        if len(v) != 3:
            v = _scan(lp, "INDEX 0 %02d:%02d:%02d")
        if len(v) == 3:
            if last and not tracks[last - 1]["end"]:
                tracks[last - 1]["end"] = v[2] + v[1] * 75 + v[0] * 60 * 75 + pregap
            continue
        v = _scan(lp, "INDEX 01 %02d:%02d:%02d")
        if len(v) != 3:
            v = _scan(lp, "INDEX 1 %02d:%02d:%02d")
        if len(v) == 3:
            msf = v[2] + v[1] * 75 + v[0] * 60 * 75
            t = tracks[last]
            if cur_file < 0:
                raise CueError("INDEX before FILE")
            if not t["opened"]:
                t["opened"] = True
                t["file"] = cur_file
                t["start"] = msf + pregap
                t["base"] = pregap            # MiSTer: offset = pregap * sector_size
                if last and not tracks[last - 1]["end"]:
                    tracks[last - 1]["end"] = t["start"]
            else:
                t["start"] = tend + pregap
                t["base"] = t["start"]        # offset = start * sector_size
                if t["ssize"] == 0:
                    raise CueError("INDEX before TRACK")
                t["end"] = t["start"] + (t["fsize"] + t["ssize"] - 1) // t["ssize"]
                t["start"] += msf
                tend = t["end"]
            last += 1
            if last == 99:
                break
    if last and not tracks[last - 1]["end"]:
        tend += pregap
        tracks[last - 1]["end"] = tend
    if last == 0:
        raise CueError("no track")
    tracks[last]["start"] = tend
    out = []
    for i in range(last):
        t = tracks[i]
        if t["ssize"] == 0:
            raise CueError("track without TRACK")
        out.append(dict(start=t["start"], end=t["end"], type=t["type"], ssize=t["ssize"],
                        file=t["file"], base=t["base"]))
    return out, tend, files


# ----------------------------------------------------------------------------------------------
# The drive: pcecdd_t and pcecd_poll
# ----------------------------------------------------------------------------------------------

def bcd(v):
    v &= 0xFF
    return (((v // 10) << 4) | (v % 10)) & 0xFF


def u8(v):
    return ((v & 0xF0) >> 4) * 10 + (v & 0x0F)


def cdiv(a, b):
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b >= 0) else -q


def cmod(a, b):
    return a - cdiv(a, b) * b


def lba_to_msf(lba):
    """LBAToMSF with C semantics (negative LBAs: truncation, then uint8_t)"""
    return cdiv(cdiv(lba, 75), 60) & 0xFF, cmod(cdiv(lba, 75), 60) & 0xFF, cmod(lba, 75) & 0xFF


class Drive:
    """pcecdd_t + pcecd_poll; out collects ("S", t, status), ("D", t, lenword, bytes),
    ("Q", t) in the order the Shell produces them. read_sector(track, lba) gives 2048 bytes."""

    def __init__(self, read_sector=None):
        self.read_sector = read_sector
        self.out = []
        self.now = 0
        self.tracks, self.tend, self.last = [], 0, 0
        self.loaded = 0
        self.latency = self.audiodelay = 0
        self.state = NODISC
        self.index = self.lba = self.cnt = 0
        self.has_status = 0
        self.data_req = False
        self.can_read_next = False
        self.cdda_start = self.cdda_end = self.cdda_first = 0
        self.cdda_mode = SILENT
        self.subq_pend = self.int_pend = False
        self.sense = [0, 0, 0, 0]
        self.stat = 0
        self.comm = [0] * 14
        self.poll_timer = None
        self.adj = 0

    # --- the TOC -------------------------------------------------------------------------
    def tr(self, i):
        """tracks[i]; tracks[last] is the sentinel (start = end of the disc), above: zero"""
        if 0 <= i < self.last:
            return self.tracks[i]
        if i == self.last:
            return dict(start=self.tend, end=0, type=0)
        return dict(start=0, end=0, type=0)

    def mount(self, tracks, tend):
        """pcecd_set_image with a good image: Unload, Load, IDLE, latency 10"""
        self.tracks, self.tend, self.last = tracks, tend, len(tracks)
        self.loaded = 1
        self.state = IDLE
        self.latency = 10

    def eject(self):
        self.tracks, self.tend, self.last = [], 0, 0
        self.loaded = 0
        self.state = NODISC

    def track_by_lba(self, lba):
        i = 0
        while self.tr(i)["end"] <= lba and i < self.last:
            i += 1
        return i

    # --- the outputs ---------------------------------------------------------------------
    def send_status(self, st):
        self.out.append(("S", self.now, st & 0xFFFF))

    def send_data(self, data):
        self.out.append(("D", self.now, 0x8000 | len(data), bytes(data)))

    def pend_status(self, st):
        self.stat = st
        self.has_status = 1

    def command_error(self, key, asc, ascq=0, fru=0):
        self.sense = [key, asc, ascq, fru]

    # --- pcecdd_t ------------------------------------------------------------------------
    def reset(self):
        self.latency = self.audiodelay = 0
        self.index = self.lba = 0
        self.state = IDLE if self.loaded else NODISC
        self.has_status = 0
        self.data_req = False
        self.can_read_next = False
        self.cdda_start = self.cdda_end = 0
        self.cdda_mode = SILENT
        self.int_pend = self.subq_pend = False
        self.stat = 0

    def seek_ticks(self, frm, to):
        return pce_cd_seek.c_ticks(frm, to)

    def command_exec(self):
        c = self.comm
        self.int_pend = False
        op = c[0]
        if op == 0x00:
            if self.state == NODISC:
                self.command_error(0x2, 0x0B)
                self.send_status(1)
            else:
                self.send_status(0)
        elif op == 0x03:
            d = [0] * 18
            d[0] = 0x70
            d[2] = self.sense[0]
            d[7] = 0x0A
            d[12], d[13], d[14] = self.sense[1], self.sense[2], self.sense[3]
            self.sense = [0, 0, 0, 0]
            self.send_data(d)
            self.send_status(0)
        elif op == 0xDE:
            if c[1] == 1:
                m, s, f = lba_to_msf(self.tend + 150)
                d = [bcd(m), bcd(s), bcd(f), 0]
            elif c[1] == 2:
                track = u8(c[2])
                t = self.tr(track - 1) if 1 <= track <= 100 else dict(start=0, type=0)
                m, s, f = lba_to_msf(t["start"] + 150)
                d = [bcd(m), bcd(s), bcd(f), (t["type"] << 2) & 0xFF]
            else:
                d = [1, bcd(self.last), 0, 0]
            self.send_data(d)
            self.send_status(0)
        elif op == 0x08:
            new_lba = ((c[1] << 16) | (c[2] << 8) | c[3]) & 0x1FFFFF
            cnt = c[4] if c[4] else 256
            self.index = self.track_by_lba(new_lba)
            if self.lba == new_lba and cnt == 120:
                self.latency = 0
            elif self.lba == new_lba and cnt == 252:
                self.latency = 5
            elif c[13] & 0x80:
                self.latency = 0
            else:
                self.latency = self.seek_ticks(self.lba, new_lba)
                self.audiodelay = 0
            self.lba = new_lba
            self.cnt = cnt
            self.can_read_next = True
            self.state = READ
        elif op == 0x15:
            if c[4]:
                self.data_req = True
            else:
                self.send_status(0)
        elif op == 0xD8:
            new_lba = self._sap_lba(c)
            if (c[9] & 0xC0) == 0x80:
                track = u8(c[2])
                if not track:
                    track = 1
                elif track > self.last:
                    track = self.last
                new_lba = self.tr(track - 1)["start"]
            if c[13] & 0x80:
                self.latency = 0
                self.audiodelay = 0
            else:
                tl = self.seek_ticks(self.lba, new_lba)
                self.audiodelay = 16
                if tl > self.audiodelay:
                    self.latency = tl - self.audiodelay
                else:
                    self.latency = tl
                    self.audiodelay = 0
            self.lba = new_lba
            self.index = self.track_by_lba(new_lba)
            self.cdda_start = new_lba
            self.cdda_end = self.tend
            self.cdda_mode = c[1]
            self.cdda_first = 1
            self.state = PAUSE if self.cdda_mode == SILENT else PLAY
            self.pend_status(0)
        elif op == 0xD9:
            new_lba = self._sap_lba(c)
            if (c[9] & 0xC0) == 0x80:
                track = u8(c[2])
                if not track:
                    track = 1
                new_lba = self.tend if track - 1 >= self.last else self.tr(track - 1)["start"]
            self.cdda_mode = c[1]
            self.cdda_end = new_lba
            self.state = IDLE if self.cdda_mode == SILENT else PLAY
            if self.cdda_mode == INTERRUPT:
                self.int_pend = True
            else:
                self.send_status(0)
        elif op == 0xDA:
            self.state = PAUSE
            self.send_status(0)
        elif op == 0xDD:
            self.subq_pend = True
        else:
            self.command_error(0x5, 0x20)
            self.has_status = 0
            self.send_status(1)

    @staticmethod
    def _sap_lba(c):
        sel = c[9] & 0xC0
        if sel == 0x40:
            return u8(c[4]) + u8(c[3]) * 75 + u8(c[2]) * 60 * 75 - 150
        return (c[3] << 16) | (c[4] << 8) | c[5]

    def subq_bytes(self):
        st = 2 if self.state == PAUSE else (0 if self.state == PLAY else 3)
        m, s_, f = lba_to_msf(self.lba - self.tr(self.index)["start"])
        am, as_, af = lba_to_msf(self.lba + 150)
        return [st, 0, bcd(self.index + 1), 1, bcd(m), bcd(s_), bcd(f), bcd(am), bcd(as_), bcd(af)]

    def update(self):
        q = self.subq_bytes()
        subq_send = False
        if self.state == READ:
            if self.latency > 0:
                self.latency -= 1
                return
            if self.index >= self.last:
                self.state = IDLE
                return
            if not self.can_read_next:
                return
            self.can_read_next = False
            if self.tr(self.index)["type"]:
                self.send_data(self.read_sector(self.index, self.lba))
            self.cnt -= 1
            if not self.cnt:
                self.pend_status(0)
                self.state = IDLE
            self.lba += 1
            if self.lba >= self.tr(self.index)["end"]:
                self.index += 1
            return
        elif self.state == PLAY:
            if self.latency > 0:
                self.latency -= 1
            elif self.audiodelay > 0:
                self.audiodelay -= 1
            else:
                self.index = self.track_by_lba(self.lba)
                for _ in range(self.cdda_first + 1):
                    self.lba += 1          # CD1: no CD-DA data, the position moves on
                self.cdda_first = 0
                if self.lba > self.cdda_end or self.tr(self.index)["type"] or self.index > self.last:
                    if self.cdda_mode == LOOP:
                        self.lba = self.cdda_start
                    else:
                        self.state = IDLE
                    if self.int_pend:
                        self.send_status(0)
                    self.int_pend = False
            if self.subq_pend:
                self.subq_pend = False
                subq_send = True
        elif self.state == PAUSE:
            subq_send = self.subq_pend
            self.subq_pend = False
            if self.latency > 0:
                self.latency -= 1
        else:
            subq_send = self.subq_pend
            self.subq_pend = False
        if subq_send:
            self.send_data(q)
            self.send_status(0)

    # --- pcecd_poll ----------------------------------------------------------------------
    def poll(self, now, events=()):
        """one call of the Shell at time now (ms), as pcecd_poll: the timer armed if it is not,
        the tick if it is due, then the events of the core in this order: ("cmd", bytes),
        "dout", "crn", and last "reset" (MiSTer: need_reset at the end of the poll)"""
        self.now = now
        if self.poll_timer is None:
            self.poll_timer = (now + 13) & 0xFFFF
        if ((now - self.poll_timer) & 0x8000) == 0:
            if not self.latency and self.state == READ:
                self.poll_timer = (self.poll_timer + 16) & 0xFFFF
            else:
                self.poll_timer = (self.poll_timer + 13 + (1 if self.adj == 3 else 0)) & 0xFFFF
                if self.adj > 3:
                    self.adj = 3
                self.adj = (self.adj - 1) & 0xFF
                if self.adj == 0:
                    self.adj = 3
            if self.has_status and not self.latency:
                self.send_status(self.stat)
                self.has_status = 0
            elif self.data_req and not self.latency:
                self.out.append(("Q", self.now))
                self.data_req = False
            self.update()
        reset = False
        for e in events:
            if e == "reset":
                reset = True
            elif e == "dout":
                self.send_status(0)
            elif e == "crn":
                self.can_read_next = True
            else:
                self.comm = list(e[1]) + [0] * (14 - len(e[1]))
                self.command_exec()
        if reset:
            self.reset()
            self.poll_timer = None
