#!/usr/bin/env python3
"""check_units.py [xpr]: design units with the same name in the Vivado project.

Vivado puts all HDL files into one library: a second entity, package or module of the
same name (VHDL names ignore case) silently replaces the first one, and whatever
instantiated the first becomes a black box (opt_design: DRC INBB-3). The QNICE CPU of
the framework has an entity alu, the HuC6280 had one too. Exit 1 if a name is used twice.
"""
import collections, os, re, sys

xpr = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..', 'CORE-R6.xpr')
base = os.path.dirname(os.path.abspath(xpr))
units = collections.defaultdict(list)
for f in re.findall(r'<File Path="([^"]+)"', open(xpr).read()):
    p = f.replace('$PPRDIR', base)
    ext = p.rsplit('.', 1)[-1].lower()
    if not os.path.isfile(p) or ext not in ('vhd', 'vhdl', 'v', 'sv'):
        continue
    s = open(p, errors='replace').read()
    if ext in ('vhd', 'vhdl'):
        s = re.sub(r'--[^\n]*', '', s)
        pat = r'^\s*(?:entity|package)\s+(\w+)\s+is\b'
    else:
        s = re.sub(r'/\*.*?\*/', '', re.sub(r'//[^\n]*', '', s), flags=re.S)
        pat = r'^\s*(?:module|package|interface)\s+(?:automatic\s+|static\s+)?(\w+)'
    for m in re.finditer(pat, s, re.I | re.M):
        units[m.group(1).lower()].append(os.path.relpath(p, base))
dups = {n: fs for n, fs in units.items() if len(fs) > 1}
for n, fs in sorted(dups.items()):
    print('check_units: %s defined in %s' % (n, ', '.join(fs)))
print('check_units: %d design units, %d names used twice' % (sum(map(len, units.values())), len(dups)))
sys.exit(1 if dups else 0)
