#!/usr/bin/env python3
"""
Static check of the PC Engine menu and help screens (../../vhdl/config.vhd) and of the
menu line numbers that ../../vhdl/mega65.vhd uses (C_MENU_* and the subtypes).

  * OPTM_ITEMS and OPTM_GROUPS have OPTM_SIZE entries, one OPTM_G_START
  * every radio group has exactly one OPTM_G_STDSEL; every line fits OPTM_DX
  * the main menu and every submenu fit OPTM_DY (the OSM: 32 x 28 characters)
  * three OPTM_G_LOAD_ROM lines in the order of C_CRTROMS_MAN (globals.vhd): HuCard, SuperGrafx
    and (CD1) the CD-ROM line, whose CSR is the one of cd_link (window 0xFFFF of C_DEV_PCE_CDLINK)
  * P2B: one OPTM_G_MOUNT_DRV line (the backup RAM file) for C_VDNUM = 1 (globals.vhd), and
    it fits OPTM_DX with OPTM_S_MOUNT and OPTM_S_SAVING; P3: two lines (also the MB128 file,
    drive 1) for C_VDNUM = 2
  * each C_MENU_* constant points at the line with the expected text and group
  * the help pages fit the OSM: at most 26 lines of 30 characters, no < or >
    (the font draws them as arrows); CD1: four pages HELP_1 .. HELP_4, the CD-ROM page third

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
check(loads == ["HuCard:%s", "SuperGrafx:%s", "CD-ROM:%s"], f"CRT/ROM lines in order: {loads}")
man = re.search(r"C_CRTROMS_MAN\s*:\s*crtrom_buf_array\s*:=\s*\((.*?)\);", glb, re.S)
check(man is not None and re.findall(r"C_DEV_PCE_\w+", man.group(1)) == ["C_DEV_PCE_HUCARD", "C_DEV_PCE_SGX",
                                                                       "C_DEV_PCE_CDLINK"]
      and const("C_CRTROMS_MAN_NUM", glb) == 3,
      "C_CRTROMS_MAN: HuCard, SuperGrafx, CD-ROM (cd_link) (the order of the menu lines), C_CRTROMS_MAN_NUM 3")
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
       "SIX_OFF": "Off", "SIX_AUTO": "Auto", "SIX_ON": "On", "TURBOTAP": "Turbo Tap", "MB128": "MB128", "CD_FAST": "CD fast seek", "FLIP_JOYS": "Flip joystick ports", "PAUSE": "Pause when menu open",
       "VOLUME_100": "100%", "STEREO_MIX_FULL": "Full Stereo", "STEREO_MIX_WIDE": "Wide Stereo",
       "STEREO_MIX_NARROW": "Narrow Stereo", "STEREO_MIX_MONO": "Mono", "HDMI_16_9_50": "16:9 720p 50 Hz",
       "HDMI_16_9_60": "16:9 720p 60 Hz", "HDMI_4_3_50": "4:3  576p 50 Hz", "HDMI_5_4_50": "5:4  576p 50 Hz",
       "HDMI_640_60": "4:3  480p 60 Hz", "HDMI_720_5994": "3:2  480p 59.94 Hz", "HDMI_800_60": "4:3  600p 60 Hz",
       "HDMI_FF": "HDMI: Flicker-free", "HDMI_DVI": "HDMI: DVI (no sound)", "HDMI_FLT_NO_FILTER": "No Filter",
       "HDMI_FLT_SHARP": "Sharp Bilinear", "HDMI_FLT_BICUBIC": "Bicubic", "HDMI_FLT_SMOOTH": "Smooth",
       "HDMI_FLT_LANCZOS": "Lanczos", "HDMI_FLT_SCANLINES": "Scanlines", "HDMI_FLT_CRT_SVIDEO": "CRT (S-Video)",
       "HDMI_FLT_CRT_COMPOSITE": "CRT (Composite)", "VGA_STD": "Standard", "VGA_15KHZHSVS": "15 kHz with HS/VS",
       "VGA_15KHZCS": "15 kHz with CSYNC"}
found = dict((n, int(v)) for n, v in re.findall(r"constant C_MENU_(\w+)\s*:\s*natural := (\d+);", top))
check(set(found) == set(EXP), "mega65.vhd: the expected C_MENU_* constants")
for n, t in sorted(EXP.items()):
    i = found.get(n, -1)
    check(0 <= i < size and items[i].strip() == t, f"C_MENU_{n} = {i}: '{t}'")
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
# the OPTM_ITEMS string is read through a 4K window: below 4096 characters
olen = sum(len(t) + 2 for t in items)
check(olen < 4096, f"OPTM_ITEMS: {olen} characters (below 4096)")
# help pages (P2B: three, CD1: four; the WHS array names all of them)
ver = re.search(r'constant CORE_VERSION : string := "([^"]*)";', cfg).group(1)
hnames = re.findall(r"constant (HELP_\d+) : string :=", cfg)
check(hnames == ["HELP_1", "HELP_2", "HELP_3", "HELP_4"] and const("WHS_MAX_PAGES", cfg) == 4
      and re.search(r"page_count\s*=> 4,", cfg) is not None
      and re.search(r"WHS_DATA : string := SCR_WELCOME & HELP_1 & HELP_2 & HELP_3 & HELP_4;", cfg) is not None,
      f"help pages {hnames}, WHS_MAX_PAGES 4, page_count 4, WHS_DATA in this order")
for k, name in enumerate(hnames):
    m = re.search(r"constant %s : string :=(.*?);\n" % name, cfg, re.S)
    txt = "".join(re.findall(r'"((?:[^"\\]|\\n)*)"', m.group(1))).replace("\\n", "\n")
    txt = txt.replace("PC Engine for MEGA65 ", "PC Engine for MEGA65 " + ver, 1) if "CORE_VERSION" in m.group(1) else txt
    check(f"({k + 1} of {len(hnames)})" in txt, f"{name}: page counter ({k + 1} of {len(hnames)})")
    lines = txt.split("\n")
    check(len(lines) <= 26 and max(len(l) for l in lines) <= 30 and "<" not in txt and ">" not in txt,
          f"{name}: {len(lines)} lines (max 26), {max(len(l) for l in lines)} columns (max 30), no < >")
print("RESULT: PASS" if not ERR else f"RESULT: FAIL ({len(ERR)})")
sys.exit(1 if ERR else 0)
