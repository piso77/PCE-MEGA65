#!/bin/bash
# update_xpr.sh: put the sources of the PC Engine core (CORE/sim/core_files.sh:
# TurboGrafx16_MiSTer, rtl/, xilinx/) into CORE-R6.xpr, replacing the ones that are there. The
# framework files of the list (M2M/...) are in the project already. Run it after a change of
# core_files.sh. Needs Vivado (source of the settings: $VIVADO_SETTINGS).
set -e
X=$(cd "$(dirname "$0")" && pwd)
CORE=$(dirname "$X")
VIVADO_SETTINGS=${VIVADO_SETTINGS:-/opt/amd/2025.2/Vivado/settings64.sh}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
"$CORE/sim/core_files.sh" | grep -v "/M2M/" > "$TMP/all.txt"
for k in sv v vhdl vhdl93; do awk -v k=$k '$1 == k {print $2}' "$TMP/all.txt" > "$TMP/$k.txt"; done
echo "$CORE/vhdl/pce_load.vhd" >> "$TMP/vhdl.txt"
# P2B: the backup RAM file (main.vhd): the framework's virtual drives and pce_bram_sd.vhd
echo "$CORE/../M2M/vhdl/vdrives.vhd" >> "$TMP/vhdl.txt"
echo "$CORE/vhdl/pce_bram_sd.vhd" >> "$TMP/vhdl.txt"
# CD1: cd_link (main.vhd)
echo "$CORE/vhdl/pce_cd_link.vhd" >> "$TMP/vhdl.txt"
source "$VIVADO_SETTINGS" > /dev/null
cd "$CORE"
vivado -mode batch -nojournal -nolog -notrace -source "$X/update_xpr.tcl" \
    -tclargs CORE-R6.xpr "$TMP/sv.txt" "$TMP/v.txt" "$TMP/vhdl.txt" "$TMP/vhdl93.txt"
# a second design unit of the same name replaces the first one in Vivado (black box)
python3 "$X/check_units.py" "$CORE/CORE-R6.xpr"
