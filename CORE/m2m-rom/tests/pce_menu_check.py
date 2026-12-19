#!/usr/bin/env python3
"""
Static check of the PC Engine menu and help screens (../../vhdl/config.vhd) and of the
menu line numbers that ../../vhdl/mega65.vhd uses (C_MENU_* and the subtypes).

  * OPTM_ITEMS and OPTM_GROUPS have OPTM_SIZE entries, one OPTM_G_START
  * every radio group has exactly one OPTM_G_STDSEL; every line fits OPTM_DX
  * the main menu and every submenu fit OPTM_DY (the OSM: 32 x 28 characters)
  * two OPTM_G_LOAD_ROM lines in the order of C_CRTROMS_MAN (globals.vhd): HuCard, SuperGrafx
    (V1.0: no CD-ROM line; CD1 had a third one, whose CSR was the one of cd_link)
  * P2B: one OPTM_G_MOUNT_DRV line (the backup RAM file) for C_VDNUM = 1 (globals.vhd), and
    it fits OPTM_DX with OPTM_S_MOUNT and OPTM_S_SAVING; P3: two lines (also the MB128 file,
    drive 1) for C_VDNUM = 2
  * each C_MENU_* constant points at the line with the expected text and group
  * the help pages fit the OSM: at most 26 lines of 30 characters, no < or >
    (the font draws them as arrows); V1.0: four pages HELP_1 .. HELP_4 (no CD-ROM page)
  * P3B: the Controls submenu (padkit): the main menu at most 24 lines; Controls holds Sticks
    and Keys; the lines of Sticks and Keys in their order; every list (stick types, the buttons
    of Fire, B2, B3, Select and Start, the keys of I .. Run) with its entries in order and its
    default; one-letter labels with a trailing space (else a stray "s" of "%s" shows); every
    opener fits OPTM_DX with its longest label; C_KEYS of main.vhd in the order of the key lists;
    the counts of radio_hold in mega65.vhd = the sizes of the lists
  * V1.0: CORE_VERSION "V1.0"; C_PCE_CD false (globals.vhd); the main menu fills OPTM_DY; no
    "CD" in any menu line or help page (HuCards only)

Usage: python3 pce_menu_check.py   (ends with "RESULT: PASS")
done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
VHDL = os.path.abspath(os.path.join(HERE, "..", "..", "vhdl"))
ERR = []


def check(ok, what):
    print(("  ok    " if ok else "  FAIL  ") + what)
    if not ok:
        ERR.append(what)


cfg = open(os.path.join(VHDL, "config.vhd"), encoding="latin-1").read()
top = open(os.path.join(VHDL, "mega65.vhd")).read()
glb = open(os.path.join(VHDL, "globals.vhd")).read()
const = lambda name, src: int(re.search(r"constant\s+%s\s*:\s*\w+\s*:=\s*(\d+)" % name, src).group(1))
size, dx, dy = const("OPTM_SIZE", cfg), const("OPTM_DX", cfg), const("OPTM_DY", cfg)
body = cfg[cfg.index("constant OPTM_ITEMS"):cfg.index("constant OPTM_G_HUCARD")]
items = [t[:-2] for t in re.findall(r'^\s*"((?:[^"\\]|\\n)*)"\s*[&;]', body, re.M)]
gtxt = cfg[cfg.index("constant OPTM_GROUPS : OPTM_GTYPE := ("):cfg.index(") -- OPTM_GROUPS") if ") -- OPTM_GROUPS" in cfg else cfg.index("); -- OPTM_GROUPS")]
groups = [g.strip().rstrip(",").strip() for g in re.findall(r"^\s*(OPTM_G_[^-\n]*?)\s*(?:--.*)?$", gtxt, re.M)]
check(len(items) == size, f"OPTM_ITEMS: {len(items)} lines, OPTM_SIZE {size}")
check(len(groups) == size, f"OPTM_GROUPS: {len(groups)} entries, OPTM_SIZE {size}")
check(sum("OPTM_G_START" in g for g in groups) == 1, "exactly one OPTM_G_START")
check(all(len(t.replace("%s", "")) <= dx for t in items), f"every line fits OPTM_DX = {dx}")
gid = {n: int(v) for n, v in re.findall(r"constant (OPTM_G_\w+)\s*:\s*integer := (\d+);", cfg)}
ver = re.search(r'constant CORE_VERSION : string := "([^"]*)";', cfg).group(1)
radio = {}
for g in groups:
    parts = [p.strip() for p in g.split("+")]
    own = [p for p in parts if p in gid]
    if own and not {"OPTM_G_SINGLESEL", "OPTM_G_LOAD_ROM", "OPTM_G_MOUNT_DRV", "OPTM_G_HELP"} & set(parts):
        radio.setdefault(own[0], []).append("OPTM_G_STDSEL" in parts)
for n, sel in sorted(radio.items()):
    check(sum(sel) == 1, f"radio group {n}: {len(sel)} items, one default")
# visible lines: the main menu, and each submenu (nested ones count in their own submenu)
def visible(start):
    lines, depth, i = 0, 0, start
    while i < size:
        g = groups[i]
        sub, close = "OPTM_G_SUBMENU" in g, "OPTM_G_CLOSE" in g
        if depth == 0:
            lines += 1
        if sub and not close:
            depth += 1
        elif sub and close:
            if depth == 0:
                return lines
            depth -= 1
        i += 1
    return lines
check(visible(0) <= dy, f"main menu: {visible(0)} lines, OPTM_DY {dy}")
for i, g in enumerate(groups):
    if g.startswith("OPTM_G_SUBMENU") and "CLOSE" not in g:
        n = visible(i + 1)
        check(n <= dy, f"submenu '{items[i].strip()}': {n} lines, OPTM_DY {dy}")
loads = [items[i].strip() for i, g in enumerate(groups) if "OPTM_G_LOAD_ROM" in g]
check(loads == ["HuCard:%s", "SuperGrafx:%s"], f"CRT/ROM lines in order: {loads}")
man = re.search(r"C_CRTROMS_MAN\s*:\s*crtrom_buf_array\s*:=\s*\((.*?)\);", glb, re.S)
check(man is not None and re.findall(r"C_DEV_PCE_\w+", man.group(1)) == ["C_DEV_PCE_HUCARD", "C_DEV_PCE_SGX"]
      and const("C_CRTROMS_MAN_NUM", glb) == 2,
      "C_CRTROMS_MAN: HuCard, SuperGrafx (the order of the menu lines), C_CRTROMS_MAN_NUM 2")
check(re.search(r"constant C_PCE_CD\s*:\s*boolean := false;", glb) is not None, "V1.0: C_PCE_CD false (no CD-ROM)")
# P2B: the backup RAM file is the only virtual drive
mounts = [items[i].strip() for i, g in enumerate(groups) if "OPTM_G_MOUNT_DRV" in g]
check(mounts == ["Backup RAM:%s", "MB128 file:%s"], f"OPTM_G_MOUNT_DRV lines: {mounts} (drive 0, drive 1)")
check(const("C_VDNUM", glb) == len(mounts), f"C_VDNUM = {const('C_VDNUM', glb)}: one drive per mount line")
sstr = lambda name: re.search(r'constant %s\s*:\s*string := "([^"]*)"' % name, cfg).group(1)
for n in ("OPTM_S_MOUNT", "OPTM_S_SAVING"):
    w = len(" Backup RAM:" + sstr(n))
    check(w <= dx, f"' Backup RAM:' + {n} '{sstr(n)}': {w} characters, OPTM_DX {dx}")
# C_MENU_* -> expected text
EXP = {"OVERSCAN": "Overscan visible", "BORDER_BLACK": "Border: Black", "SPRITES": "Sprites: No limit",
       "RAW_RGB": "Colors: Raw RGB", "BOOST_NO": "No", "BOOST_2X": "2x", "BOOST_4X": "4x", "ROM_SWAP": "ROM Data Swap",
       "SIX_OFF": "Off", "SIX_AUTO": "Auto", "SIX_ON": "On", "TURBOTAP": "Turbo Tap", "MB128": "MB128", "FLIP_JOYS": "Flip joystick ports", "PAUSE": "Pause when menu open",
       "VOLUME_100": "100%", "STEREO_MIX_FULL": "Full Stereo", "STEREO_MIX_WIDE": "Wide Stereo",
       "STEREO_MIX_NARROW": "Narrow Stereo", "STEREO_MIX_MONO": "Mono", "HDMI_16_9_50": "16:9 720p 50 Hz",
       "HDMI_16_9_60": "16:9 720p 60 Hz", "HDMI_4_3_50": "4:3  576p 50 Hz", "HDMI_5_4_50": "5:4  576p 50 Hz",
       "HDMI_640_60": "4:3  480p 60 Hz", "HDMI_720_5994": "3:2  480p 59.94 Hz", "HDMI_800_60": "4:3  600p 60 Hz",
       "HDMI_FF": "HDMI: Flicker-free", "HDMI_DVI": "HDMI: DVI (no sound)", "HDMI_FLT_NO_FILTER": "No Filter",
       "HDMI_FLT_SHARP": "Sharp Bilinear", "HDMI_FLT_BICUBIC": "Bicubic", "HDMI_FLT_SMOOTH": "Smooth",
       "HDMI_FLT_LANCZOS": "Lanczos", "HDMI_FLT_SCANLINES": "Scanlines", "HDMI_FLT_CRT_SVIDEO": "CRT (S-Video)",
       "HDMI_FLT_CRT_COMPOSITE": "CRT (Composite)", "VGA_STD": "Standard", "VGA_15KHZHSVS": "15 kHz with HS/VS",
       "VGA_15KHZCS": "15 kHz with CSYNC",
       # P3B: the Controls submenu
       "PAD1_1BTN": "1 button", "PAD2_1BTN": "1 button", "MAP_FIRE_I": "I", "MAP_B2_I": "I", "MAP_B3_I": "I",
       "MAP_SELECT_I": "I", "MAP_START_I": "I", "PAD_TEST": "Test the sticks", "DEF_STICKS": "Default sticks",
       "KEY_I_FOL": "X (C in 6-btn)", "KEY_II_FOL": "Z (X in 6-btn)", "KEY_III_Z": "Z", "KEY_IV_Z": "Z",
       "KEY_V_Z": "Z", "KEY_VI_Z": "Z", "KEY_SELECT_Z": "Z", "KEY_RUN_Z": "Z", "DEF_KEYS": "Default keys"}
# the group of a C_MENU_* line (P3B: the lines of the Controls submenu)
GRP = {"SIX_OFF": "OPTM_G_SIX_BUTTON", "SIX_AUTO": "OPTM_G_SIX_BUTTON", "SIX_ON": "OPTM_G_SIX_BUTTON",
       "TURBOTAP": "OPTM_G_TURBOTAP", "FLIP_JOYS": "OPTM_G_FLIP_JOYS", "PAD1_1BTN": "OPTM_G_PAD_TYPE1",
       "PAD2_1BTN": "OPTM_G_PAD_TYPE2", "MAP_FIRE_I": "OPTM_G_MAP_FIRE", "MAP_B2_I": "OPTM_G_MAP_B2",
       "MAP_B3_I": "OPTM_G_MAP_B3", "MAP_SELECT_I": "OPTM_G_MAP_SELECT", "MAP_START_I": "OPTM_G_MAP_START",
       "PAD_TEST": "OPTM_G_PAD_TEST", "DEF_STICKS": "OPTM_G_DEF_STICKS", "KEY_I_FOL": "OPTM_G_KEY_I",
       "KEY_II_FOL": "OPTM_G_KEY_II", "KEY_III_Z": "OPTM_G_KEY_III", "KEY_IV_Z": "OPTM_G_KEY_IV",
       "KEY_V_Z": "OPTM_G_KEY_V", "KEY_VI_Z": "OPTM_G_KEY_VI", "KEY_SELECT_Z": "OPTM_G_KEY_SELECT",
       "KEY_RUN_Z": "OPTM_G_KEY_RUN", "DEF_KEYS": "OPTM_G_DEF_KEYS"}
found = dict((n, int(v)) for n, v in re.findall(r"constant C_MENU_(\w+)\s*:\s*natural := (\d+);", top))
check(set(found) == set(EXP), "mega65.vhd: the expected C_MENU_* constants")
for n, t in sorted(EXP.items()):
    i = found.get(n, -1)
    g = f" in {GRP[n]}" if n in GRP else ""
    check(0 <= i < size and items[i].strip() == t and (n not in GRP or groups[i].split("+")[0].strip() == GRP[n]),
          f"C_MENU_{n} = {i}: '{t}'{g}")
SUB = {"C_MENU_VOLUME": ("OPTM_G_VOLUME", "100%"),
       "c_menu_osm_scaling": ("OPTM_G_OSM_MODE", "100%")}
for n, (g, first) in sorted(SUB.items()):
    m = re.search(r"subtype\s+%s is natural range (\d+) downto (\d+);" % n, top)
    idx = [i for i, x in enumerate(groups) if x.split("+")[0].strip() == g]
    check(m is not None and (int(m.group(2)), int(m.group(1))) == (min(idx), max(idx)) and items[min(idx)].strip() == first,
          f"{n}: the {len(idx)} lines of {g}, '{first}' first")
# the Master Audio Boost radio group: No, 2x, 4x in this order (mega65.vhd decodes them one by one)
bidx = [i for i, x in enumerate(groups) if x.split("+")[0].strip() == "OPTM_G_BOOST"]
check([found.get(n) for n in ("BOOST_NO", "BOOST_2X", "BOOST_4X")] == bidx, f"C_MENU_BOOST_*: the lines {bidx} of OPTM_G_BOOST")
# P3: the 6-button pad radio group: Off, Auto, On in this order in the submenu "6-button pad: %s",
# Auto the default (main.vhd gets On and Auto from these lines)
sidx = [i for i, x in enumerate(groups) if x.split("+")[0].strip() == "OPTM_G_SIX_BUTTON"]
check([found.get(n) for n in ("SIX_OFF", "SIX_AUTO", "SIX_ON")] == sidx and len(sidx) == 3
      and [("OPTM_G_STDSEL" in groups[i]) for i in sidx] == [False, True, False]
      and items[sidx[0] - 3].strip() == "6-button pad: %s" and "OPTM_G_SUBMENU" in groups[sidx[0] - 3],
      f"C_MENU_SIX_*: the lines {sidx} of OPTM_G_SIX_BUTTON (Off, Auto, On; Auto the default) in the submenu")
# ---- P3B: the Controls submenu
def lines_of(start):
    """the lines of the menu (start 0) or of the submenu whose first line is start, nested
    submenus as their opener line: (index, text, group)"""
    out, depth, i = [], 0, start
    while i < size:
        g = groups[i]
        sub, close = "OPTM_G_SUBMENU" in g, "OPTM_G_CLOSE" in g
        if depth == 0:
            out.append((i, items[i].strip(), g))
        if sub and not close:
            depth += 1
        elif sub and close:
            if depth == 0:
                return out
            depth -= 1
        i += 1
    return out
def opener(parent, text):
    for i, t, g in parent:
        if t == text and "OPTM_G_SUBMENU" in g and "OPTM_G_CLOSE" not in g:
            return i
    return None
main = lines_of(0)
check(len(main) == dy, f"V1.0: the main menu: {len(main)} lines, OPTM_DY {dy} (the same)")
for t in ("6-button pad: %s", "Turbo Tap", "Flip joystick ports"):
    check(all(x[1] != t for x in main), f"P3B: '{t}' is no longer in the main menu")
c = opener(main, "Controls")
check(c is not None, "P3B: the main menu has the submenu 'Controls'")
ctl = lines_of(c + 1) if c is not None else []
check([x[1] for x in ctl] == ["Controls", "", "Sticks", "Keys", "", "Back to main menu"],
      f"P3B: Controls: {[x[1] for x in ctl]}")
st, ke = opener(ctl, "Sticks"), opener(ctl, "Keys")
sticks = lines_of(st + 1) if st is not None else []
keys = lines_of(ke + 1) if ke is not None else []
check([x[1] for x in sticks] == ["Sticks", "", "Port 1: %s", "Port 2: %s", "", "Fire: %s", "B2: %s", "B3: %s",
                                 "Select: %s", "Start: %s", "", "6-button pad: %s", "Turbo Tap",
                                 "Flip joystick ports", "", "Test the sticks", "Default sticks", "", "Back"],
      f"P3B: Sticks: {[x[1] for x in sticks]}")
check([x[1] for x in keys] == ["Keys", "", "I: %s", "II: %s", "III (6-btn): %s", "IV (6-btn): %s", "V (6-btn): %s", "VI (6-btn): %s",
                               "Select: %s", "Run: %s", "", "Default keys", "", "Back"],
      f"P3B: Keys: {[x[1] for x in keys]}")
for t, g in (("Turbo Tap", "OPTM_G_TURBOTAP"), ("Flip joystick ports", "OPTM_G_FLIP_JOYS"),
             ("Test the sticks", "OPTM_G_PAD_TEST"), ("Default sticks", "OPTM_G_DEF_STICKS")):
    x = [y for y in sticks if y[1] == t]
    check(len(x) == 1 and x[0][2].split("+")[0].strip() == g and "OPTM_G_SINGLESEL" in x[0][2]
          and "OPTM_G_STDSEL" not in x[0][2], f"P3B: Sticks: '{t}' a {g} toggle, off by default")
x = [y for y in keys if y[1] == "Default keys"]
check(len(x) == 1 and x[0][2].split("+")[0].strip() == "OPTM_G_DEF_KEYS" and "OPTM_G_SINGLESEL" in x[0][2]
      and "OPTM_G_STDSEL" not in x[0][2], "P3B: Keys: 'Default keys' a OPTM_G_DEF_KEYS toggle, off by default")
TYPES = ["1 button", "2 btn C64", "3 btn C64", "5 btn C64", "2 btn Amiga", "3 btn Amiga"]
BTNS = ["I", "II", "III", "IV", "V", "VI", "Select", "Run", "Nothing"]
KEYS = ["Z", "X", "C", "V", "A", "S", "D", "Q", "W", "1", "2", "Space", "Return"]
LISTS = [(sticks, "Port 1: %s", "OPTM_G_PAD_TYPE1", TYPES, "2 btn C64", "PAD1_1BTN"),
         (sticks, "Port 2: %s", "OPTM_G_PAD_TYPE2", TYPES, "2 btn C64", "PAD2_1BTN"),
         (sticks, "Fire: %s", "OPTM_G_MAP_FIRE", BTNS, "I", "MAP_FIRE_I"),
         (sticks, "B2: %s", "OPTM_G_MAP_B2", BTNS, "II", "MAP_B2_I"),
         (sticks, "B3: %s", "OPTM_G_MAP_B3", BTNS, "Run", "MAP_B3_I"),
         (sticks, "Select: %s", "OPTM_G_MAP_SELECT", BTNS, "Select", "MAP_SELECT_I"),
         (sticks, "Start: %s", "OPTM_G_MAP_START", BTNS, "Run", "MAP_START_I"),
         (sticks, "6-button pad: %s", "OPTM_G_SIX_BUTTON", ["Off", "Auto", "On"], "Auto", "SIX_OFF"),
         (keys, "I: %s", "OPTM_G_KEY_I", ["X (C in 6-btn)"] + KEYS, "X (C in 6-btn)", "KEY_I_FOL"),
         (keys, "II: %s", "OPTM_G_KEY_II", ["Z (X in 6-btn)"] + KEYS, "Z (X in 6-btn)", "KEY_II_FOL"),
         (keys, "III (6-btn): %s", "OPTM_G_KEY_III", KEYS, "Z", "KEY_III_Z"),
         (keys, "IV (6-btn): %s", "OPTM_G_KEY_IV", KEYS, "A", "KEY_IV_Z"),
         (keys, "V (6-btn): %s", "OPTM_G_KEY_V", KEYS, "S", "KEY_V_Z"),
         (keys, "VI (6-btn): %s", "OPTM_G_KEY_VI", KEYS, "D", "KEY_VI_Z"),
         (keys, "Select: %s", "OPTM_G_KEY_SELECT", KEYS, "Space", "KEY_SELECT_Z"),
         (keys, "Run: %s", "OPTM_G_KEY_RUN", KEYS, "Return", "KEY_RUN_Z")]
holds = {m.group(1): int(m.group(2)) for m in
         re.finditer(r"radio_hold\(main_osm_control_i,\s*C_MENU_(\w+),\s*(\d+),", top)}
for parent, op, g, want, dflt, first in LISTS:
    o = opener(parent, op)
    sub = lines_of(o + 1) if o is not None else []
    radio_lines = [x for x in sub if x[2].split("+")[0].strip() == g]
    labels = [x[1] for x in radio_lines]
    defaults = [x[1] for x in radio_lines if "OPTM_G_STDSEL" in x[2]]
    check(labels == want and defaults == [dflt] and radio_lines[0][0] == found.get(first),
          f"P3B: '{op}': {len(labels)} entries of {g} in order, default '{dflt}', the first at C_MENU_{first}")
    raw = [items[x[0]] for x in radio_lines]
    check(all(r.endswith(" ") for r in raw if len(r.strip()) == 1),
          f"P3B: '{op}': every one-letter label ends with a space")
    w = len(items[o].replace("%s", max(want, key=len))) if o is not None else 99
    check(w <= dx, f"P3B: '{op}' with '{max(want, key=len)}': {w} characters, OPTM_DX {dx}")
    if first != "SIX_OFF":
        check(holds.get(first) == len(want), f"P3B: mega65.vhd radio_hold of C_MENU_{first}: {holds.get(first)} lines ({len(want)})")
mainvhd = open(os.path.join(VHDL, "main.vhd")).read()
ck = re.search(r"constant C_KEYS\s*:\s*t_keys := \((.*?)\);", mainvhd, re.S)
names = [n.replace("C_KEY_", "") for n in re.findall(r"C_KEY_\w+", ck.group(1))] if ck else []
check([{"SPACE": "Space", "RETURN": "Return"}.get(n, n) for n in names] == KEYS,
      f"P3B: main.vhd C_KEYS {names}: the order of the key lists")
check(ver == "V1.0", f"CORE_VERSION '{ver}' (V1.0: a new settings file)")
# the OPTM_ITEMS string is read through a 4K window: below 4096 characters
olen = sum(len(t) + 2 for t in items)
check(olen < 4096, f"OPTM_ITEMS: {olen} characters (below 4096)")
# help pages (P2B: three, CD1: four, P3B: five, the Controls page second; V1.0: four, no CD-ROM page;
# the WHS array names all of them)
hnames = re.findall(r"constant (HELP_\d+) : string :=", cfg)
check(hnames == ["HELP_1", "HELP_2", "HELP_3", "HELP_4"] and const("WHS_MAX_PAGES", cfg) == 4
      and re.search(r"page_count\s*=> 4,", cfg) is not None
      and re.search(r"WHS_DATA : string := SCR_WELCOME & HELP_1 & HELP_2 & HELP_3 & HELP_4;", cfg) is not None
      and re.search(r"page_start\s*=> \(HELP_1_START,\s*HELP_2_START,\s*HELP_3_START,\s*HELP_4_START\)", cfg)
      and re.search(r"page_length\s*=> \(HELP_1'length, HELP_2'length, HELP_3'length, HELP_4'length\)", cfg),
      f"help pages {hnames}, WHS_MAX_PAGES 4, page_count 4, WHS_DATA and the WHS record in this order")
# V1.0: HuCards only: no "CD" in the menu or on a help page
check(not any(re.search(r"\bCD", t) for t in items), "V1.0: no 'CD' in a menu line")
h2 = re.search(r"constant HELP_2 : string :=(.*?);\n", cfg, re.S)
h2 = "".join(re.findall(r'"((?:[^"\\]|\\n)*)"', h2.group(1))).replace("\\n", " ") if h2 else ""
check(all(w in h2 for w in ("Controls", "Sticks", "Keys", "Test the sticks", "F1", "Default sticks", "Default keys")),
      "P3B: HELP_2 is the Controls page (Sticks, Keys, Test the sticks, F1, Default sticks, Default keys)")
for k, name in enumerate(hnames):
    m = re.search(r"constant %s : string :=(.*?);\n" % name, cfg, re.S)
    txt = "".join(re.findall(r'"((?:[^"\\]|\\n)*)"', m.group(1))).replace("\\n", "\n")
    txt = txt.replace("PC Engine for MEGA65 ", "PC Engine for MEGA65 " + ver, 1) if "CORE_VERSION" in m.group(1) else txt
    check(f"({k + 1} of {len(hnames)})" in txt, f"{name}: page counter ({k + 1} of {len(hnames)})")
    check(re.search(r"\bCD", txt) is None, f"{name}: no 'CD' (V1.0: HuCards only)")
    lines = txt.split("\n")
    check(len(lines) <= 26 and max(len(l) for l in lines) <= 30 and "<" not in txt and ">" not in txt,
          f"{name}: {len(lines)} lines (max 26), {max(len(l) for l in lines)} columns (max 30), no < >")
print("RESULT: PASS" if not ERR else f"RESULT: FAIL ({len(ERR)})")
sys.exit(1 if ERR else 0)
