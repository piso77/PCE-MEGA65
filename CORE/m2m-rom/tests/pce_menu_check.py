#!/usr/bin/env python3
"""
Static check of the PC Engine menu and help screens (../../vhdl/config.vhd) and of the
menu line numbers that ../../vhdl/mega65.vhd uses (C_MENU_* and the subtypes).

  * OPTM_ITEMS and OPTM_GROUPS have OPTM_SIZE entries, one OPTM_G_START
  * every radio group has exactly one OPTM_G_STDSEL; every line fits OPTM_DX
  * the main menu and every submenu fit OPTM_DY (the OSM: 32 x 28 characters)
  * two OPTM_G_LOAD_ROM lines in the order of C_CRTROMS_MAN (globals.vhd)
  * each C_MENU_* constant points at the line with the expected text and group
  * the help pages fit the OSM: at most 26 lines of 30 characters, no < or >
    (the font draws them as arrows)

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
    if own and "OPTM_G_SINGLESEL" not in parts and "OPTM_G_LOAD_ROM" not in parts and "OPTM_G_HELP" not in parts:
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
check(man is not None and re.findall(r"C_DEV_PCE_\w+", man.group(1)) == ["C_DEV_PCE_HUCARD", "C_DEV_PCE_SGX"],
      "C_CRTROMS_MAN: HuCard, SuperGrafx (the order of the menu lines)")
# C_MENU_* -> expected text
EXP = {"OVERSCAN": "Overscan visible", "BORDER_BLACK": "Border: Black", "SPRITES": "Sprites: No limit",
       "RAW_RGB": "Colors: Raw RGB", "BOOST_NO": "No", "BOOST_2X": "2x", "BOOST_4X": "4x", "ROM_SWAP": "ROM Data Swap", "FLIP_JOYS": "Flip joystick ports", "PAUSE": "Pause when menu open",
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
# the OPTM_ITEMS string is read through a 4K window: below 4096 characters
olen = sum(len(t) + 2 for t in items)
check(olen < 4096, f"OPTM_ITEMS: {olen} characters (below 4096)")
# help pages
for name in ["HELP_1", "HELP_2"]:
    m = re.search(r"constant %s : string :=(.*?);\n" % name, cfg, re.S)
    txt = "".join(re.findall(r'"((?:[^"\\]|\\n)*)"', m.group(1))).replace("\\n", "\n").replace("\" & CORE_VERSION & \"", "P1")
    txt = txt.replace("PC Engine for MEGA65 ", "PC Engine for MEGA65 P1", 1) if "CORE_VERSION" in m.group(1) else txt
    lines = txt.split("\n")
    check(len(lines) <= 26 and max(len(l) for l in lines) <= 30 and "<" not in txt and ">" not in txt,
          f"{name}: {len(lines)} lines (max 26), {max(len(l) for l in lines)} columns (max 30), no < >")
print("RESULT: PASS" if not ERR else f"RESULT: FAIL ({len(ERR)})")
sys.exit(1 if ERR else 0)
