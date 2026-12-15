#!/bin/bash
# The sticks and keys (P3B, padkit) at the level of mega65.vhd (xsim): tb_m65pad.vhd, mega65.vhd
# with main.vhd and a stub of pce_core, the QNICE device bus, the menu bits, the keyboard scan, the
# lines and the pots of both ports (see the header of the bench).
# Usage: CORE/sim/run_m65pad.sh [all|compile|run|bench|mutants|texts]
#   all (default): compile, then the run; run: the run only; bench: the bench compiled again into
#   the library of the work folder, then the run (after a change of the bench only); mutants: each
#   mutant below in its own work folder (a copy of the compiled library, the mutated file and the
#   files above it compiled again) and run, one after another (never two xsim in one folder); each
#   must end with END FAIL. WORK=<dir> (default CORE/sim/work_m65pad), MUTANTS="<names>" (a
#   subset), PAR=<n> with mutants: n lists of mutants side by side. texts: only check that the
#   text of each mutant occurs once (after a change of the sources).
#   V1.0: BOARD=R3 builds the bench with G_R3 (mega65.vhd for MEGA65_R3: the HuCard in BRAM); give
#   it its own WORK folder (e.g. WORK=CORE/sim/work_m65pad_r3). The V1.0 mutants of the board are
#   in V1_MUTANTS (MUTANTS="\$V1_MUTANTS" picks them; some are caught only with BOARD=R3).
# The file list is the one of mega65.vhd and what is below it (as run_keys.sh: explicit); the
# Vivado project has the same files (CORE-R6.xpr). video_filters.vhd opens its ROM file by a
# path relative to the folder of the run: the bench compiles a copy with the absolute path.
# The output of a run is <work folder>/run.log.
# Run it under nice with a memory limit, e.g. (ulimit -v 8000000; nice CORE/sim/run_m65pad.sh)
#
# done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
set -e
SIM=$(cd "$(dirname "$0")" && pwd)
CORE=$(dirname "$SIM")
M2M=$CORE/../M2M
WORK=${WORK:-$SIM/work_m65pad}
MODE=${1:-all}
V1_MUTANTS="r3_on_sdram hcmax_fixed hcmax_not_in_mux rom_sdram_not_passed cd_on hcmax_r3_value"
MUTANTS=${MUTANTS:-"no_gate no_test_gate pots_swapped port2_pin9_of_port1 lists_swapped key_list_short no_mux type_of_port1 keys_reach_pce keys_word_gated test_on_not_to_main keys_word_shifted flip_ignored flip_in_framework follow_ignores_six follow_ii_wrong fol_code_off_by_one sticks_vi_ungated keys_vi_ungated six_word_stuck keys_on_pad2 turbotap_lost pad2_from_port1 b3_list_short joy_on_swapped"}
source ${VIVADO_SETTINGS:-/opt/amd/2025.2/Vivado/settings64.sh} > /dev/null
XE="nice xelab --relax --mt off -debug off -timescale 1ns/1ps -L unisim -L unisims_ver -L xpm"
XG=""                                               # V1.0: the board of the bench
if [ "${BOARD:-R6}" = R3 ]; then XG="-generic_top G_R3=true"; fi

# the mutants: the file (vhdl/...), the exact text (it must occur once), its replacement
mutate() {      # $1: mutant, $2: folder; prints the files to compile again, in order
    python3 -I - "$CORE/vhdl" "$1" "$2" <<'PY'
import os, sys
vhdl, name, out = sys.argv[1:4]
M = {
    # A, B: the pads reach the PC Engine before the Shell has written register 7 (no gate at all)
    "no_gate": ("mega65.vhd",
                "main_pad1_on  <= main_pad1 when main_pad_joy1_on = '1' and main_pad_test_on = '0' else (others => '0');",
                "main_pad1_on  <= main_pad1;"),
    # D: the stick test screen does not hold port 2 back
    "no_test_gate": ("mega65.vhd",
                     "main_pad2_on  <= main_pad2 when main_pad_joy2_on = '1' and main_pad_test_on = '0' else (others => '0');",
                     "main_pad2_on  <= main_pad2 when main_pad_joy2_on = '1' else (others => '0');"),
    # C: pin 9 and pin 5 of port 1 swapped
    "pots_swapped": ("mega65.vhd",
                     "pot9_i      => main_pot1_x_i,\n         pot5_i      => main_pot1_y_i,",
                     "pot9_i      => main_pot1_y_i,\n         pot5_i      => main_pot1_x_i,"),
    # C: pin 9 of port 2 read from port 1
    "port2_pin9_of_port1": ("mega65.vhd", "pot9_i      => main_pot2_x_i,", "pot9_i      => main_pot1_x_i,"),
    # G: the Fire list and the B2 list swapped
    "lists_swapped": ("mega65.vhd",
                      "radio_hold(main_osm_control_i, C_MENU_MAP_FIRE_I,    9, main_btn_list(0));\n"
                      "         main_btn_list(1) <= radio_hold(main_osm_control_i, C_MENU_MAP_B2_I,      9, main_btn_list(1));",
                      "radio_hold(main_osm_control_i, C_MENU_MAP_B2_I,    9, main_btn_list(0));\n"
                      "         main_btn_list(1) <= radio_hold(main_osm_control_i, C_MENU_MAP_FIRE_I,      9, main_btn_list(1));"),
    # A: the Run key list one line short (Return, its last line, never seen)
    "key_list_short": ("mega65.vhd", "C_MENU_KEY_RUN_Z,    13,", "C_MENU_KEY_RUN_Z,    12,"),
    # A: the register missing from the read multiplexer of the devices
    "no_mux": ("mega65.vhd", "                       qnice_pad_data             when qnice_sel_pad = '1' else\n", ""),
    # F: the decoder of port 2 gets the type of port 1
    "type_of_port1": ("mega65.vhd", "type_i      => std_logic_vector(to_unsigned(main_pad2_type, 3)),",
                      "type_i      => std_logic_vector(to_unsigned(main_pad1_type, 3)),"),
    # D: the keys reach the PC Engine while the test screen is open
    "keys_reach_pce": ("main.vhd", "if pad_test_on_i = '1' then                             -- and only for it",
                       "if false then                                           -- and only for it"),
    # D: register 8 gets the keys after the gate (nothing while the screen is open)
    "keys_word_gated": ("main.vhd",
                        "pad_keys_o <= kbtn & kdir;                              -- for the test screen\n"
                        "         if pad_test_on_i = '1' then                             -- and only for it\n"
                        "            kbtn := (others => '0');\n"
                        "            kdir := (others => '0');\n"
                        "         end if;",
                        "if pad_test_on_i = '1' then\n"
                        "            kbtn := (others => '0');\n"
                        "            kdir := (others => '0');\n"
                        "         end if;\n"
                        "         pad_keys_o <= kbtn & kdir;"),
    # D: mega65.vhd does not tell main.vhd that the screen is open
    "test_on_not_to_main": ("mega65.vhd", "pad_test_on_i          => main_pad_test_on,", "pad_test_on_i          => '0',"),
    # D: the keys word one bit off on its way to the register
    "keys_word_shifted": ("mega65.vhd", "main_keys_i    => x\"0\" & main_pad_keys,",
                          "main_keys_i    => \"000\" & main_pad_keys & '0',"),
    # K: "Flip joystick ports" ignored
    "flip_ignored": ("mega65.vhd",
                     "main_pad1_pce <= main_pad2_on when main_osm_control_i(C_MENU_FLIP_JOYS) = '1' else main_pad1_on;\n"
                     "   main_pad2_pce <= main_pad1_on when main_osm_control_i(C_MENU_FLIP_JOYS) = '1' else main_pad2_on;",
                     "main_pad1_pce <= main_pad1_on;\n   main_pad2_pce <= main_pad2_on;"),
    # A, K: the framework flips as in P3 (the lines and pots before the decoders)
    "flip_in_framework": ("mega65.vhd", "qnice_flip_joyports_o   <= '0';",
                          "qnice_flip_joyports_o   <= qnice_osm_control_i(C_MENU_FLIP_JOYS);"),
    # S: the follow line of I ignores the protocol (X in both modes)
    "follow_ignores_six": ("main.vhd",
                           "               if six_active = '1' then\n                  kbtn(b) := key_list(C_K_C);",
                           "               if false then\n                  kbtn(b) := key_list(C_K_C);"),
    # S: the follow line of II with the keys of I (C on, X off)
    "follow_ii_wrong": ("main.vhd",
                        "                  kbtn(b) := key_list(C_K_X);\n               else\n                  kbtn(b) := key_list(C_K_Z);",
                        "                  kbtn(b) := key_list(C_K_C);\n               else\n                  kbtn(b) := key_list(C_K_X);"),
    # G: the lists of I and II without the follow line (the line number taken as the key)
    "fol_code_off_by_one": ("mega65.vhd", "std_logic_vector(to_unsigned(main_key_list(i) - 1, 4));",
                            "std_logic_vector(to_unsigned(main_key_list(i), 4));"),
    # G: a stick button mapped to VI reaches the PC Engine with the protocol off
    "sticks_vi_ungated": ("main.vhd",
                          "joy_0 <= ((kbtn(5 downto 2) or sbt1(5 downto 2)) and (11 downto 8 => six_active)) &",
                          "joy_0 <= ((kbtn(5 downto 2) and (5 downto 2 => six_active)) or sbt1(5 downto 2)) &"),
    # G: the key of III-VI reaches the PC Engine with the protocol off
    "keys_vi_ungated": ("main.vhd",
                        "         kbtn(5 downto 2) := kbtn(5 downto 2) and (5 downto 2 => six_active);   -- III-VI\n", ""),
    # S: the 6-button word of the Shell stuck at 0
    "six_word_stuck": ("mega65.vhd", "x\"000\" & \"000\" & qnice_six_active when", "x\"0000\" when"),
    # B: the keys reach pad 2 as well
    "keys_on_pad2": ("main.vhd", "         joy_1 <= (sbt2(5 downto 2) and (11 downto 8 => six_active)) &\n"
                                 "                  sbt2(7) & sbt2(6) & sbt2(1) & sbt2(0) &",
                     "         joy_1 <= (sbt2(5 downto 2) and (11 downto 8 => six_active)) &\n"
                     "                  sbt2(7) & sbt2(6) & sbt2(1) & (sbt2(0) or kbtn(0)) &"),
    # K: Turbo Tap does not reach the core
    "turbotap_lost": ("mega65.vhd", "turbotap_i             => main_osm_control_i(C_MENU_TURBOTAP),",
                      "turbotap_i             => '0',"),
    # B: the decoder of port 2 reads the lines of port 1
    "pad2_from_port1": ("mega65.vhd", "fire_n_i    => main_joy_2_fire_n_i,", "fire_n_i    => main_joy_1_fire_n_i,"),
    # H: the B3 list two lines short (Run, line 7, and Nothing, line 8, never seen: Run only as
    # the start value)
    "b3_list_short": ("mega65.vhd", "C_MENU_MAP_B3_I,      9,", "C_MENU_MAP_B3_I,      7,"),
    # E: the joystick bits of the framework swapped (port 1 by bit 5, port 2 by bit 4)
    "joy_on_swapped": ("mega65.vhd", "main_joy1_on_o => main_pad_joy1_on,\n         main_joy2_on_o => main_pad_joy2_on,",
                       "main_joy1_on_o => main_pad_joy2_on,\n         main_joy2_on_o => main_pad_joy1_on,"),
    # V (V1.0, BOARD=R3): R3 takes the SDRAM path (ROM_SDRAM 1, the limit of 2.5 MB)
    "r3_on_sdram": ("mega65.vhd", "      if board = \"MEGA65_R3\" then\n         return 0;",
                    "      if board = \"MEGA65_R3\" then\n         return 1;"),
    # V (BOARD=R3): the limit of R6 on every board
    "hcmax_fixed": ("mega65.vhd", "hucard_max_hi(C_ROM_SDRAM)  when qnice_dev_id_i = C_DEV_PCE_HCMAX else",
                    "x\"0028\"                     when qnice_dev_id_i = C_DEV_PCE_HCMAX else"),
    # V: the limit missing from the read multiplexer of the devices (0xEEEE)
    "hcmax_not_in_mux": ("mega65.vhd", "                       hucard_max_hi(C_ROM_SDRAM)  when qnice_dev_id_i = C_DEV_PCE_HCMAX else   -- V1.0\n", ""),
    # V (BOARD=R3): main.vhd does not pass the board to pce_core (the SDRAM path on R3)
    "rom_sdram_not_passed": ("main.vhd", "ROM_SDRAM      => G_ROM_SDRAM", "ROM_SDRAM      => 1"),
    # V: the CD-ROM built in (C_PCE_CD ignored)
    "cd_on": ("mega65.vhd", "constant C_CD           : boolean := C_PCE_CD and C_ROM_SDRAM = 1;",
              "constant C_CD           : boolean := C_ROM_SDRAM = 1;"),
    # V (BOARD=R3): the 512 KB of R3 one word off (1 MB)
    "hcmax_r3_value": ("mega65.vhd", "      if sdram = 0 then\n         return x\"0008\";",
                       "      if sdram = 0 then\n         return x\"0010\";"),
}
if name not in M:
    sys.exit(f"unknown mutant {name}")
f, a, b = M[name]
src = open(os.path.join(vhdl, f)).read()
if src.count(a) != 1:
    sys.exit(f"mutant {name}: the text occurs {src.count(a)} times in {f}")
os.makedirs(out, exist_ok=True)
open(os.path.join(out, f), "w").write(src.replace(a, b))
# main.vhd: mega65.vhd above it is compiled again too
print(os.path.join(out, f), *([os.path.join(vhdl, "mega65.vhd")] if f == "main.vhd" else []))
PY
}

filelist() {    # files.txt in the current folder: mega65.vhd and below, then the bench
    sed "s#\"\.\./\.\./CORE/vhdl/video_filters\.rom\"#\"$CORE/vhdl/video_filters.rom\"#" \
        "$CORE/vhdl/video_filters.vhd" > video_filters_sim.vhd
    grep -q "\"$CORE/vhdl/video_filters.rom\"" video_filters_sim.vhd || { echo "video_filters patch failed"; exit 1; }
    [ -f "$CORE/vhdl/video_filters.rom" ] || { echo "no $CORE/vhdl/video_filters.rom: run CORE/m2m-rom/make_rom.sh"; exit 1; }
    cat > files.txt <<EOF
$M2M/QNICE/vhdl/tools.vhd
$M2M/vhdl/controllers/HDMI/types_pkg.vhd
$M2M/vhdl/av_pipeline/video_modes_pkg.vhd
$M2M/vhdl/QNICE/qnice_globals.vhd
$CORE/vhdl/globals.vhd
$M2M/vhdl/cdc_stable.vhd
$M2M/vhdl/tdp_ram.vhd
$M2M/vhdl/2port2clk_ram.vhd
$CORE/vhdl/padkit/pad_pkg.vhd
$CORE/vhdl/padkit/pad_decoder.vhd
$CORE/vhdl/padkit/pad_register.vhd
$M2M/vhdl/vdrives.vhd
$CORE/vhdl/pce_bram_sd.vhd
$CORE/vhdl/pce_cd_link.vhd
$CORE/vhdl/pce_load.vhd
$PWD/video_filters_sim.vhd
$CORE/vhdl/clk.vhd
$CORE/vhdl/main.vhd
$CORE/vhdl/mega65.vhd
EOF
}

bench_tb() {    # the bench last: it needs mega65.vhd (its packages and the stub come first)
    nice xvhdl --2008 --relax "$SIM/tb_m65pad.vhd" >> xvhdl.log 2>&1 < /dev/null || { grep ERROR xvhdl.log | head; return 1; }
}

elab() {         # $1: extra xelab options (the mutants: -generic_top G_STOP=true)
    # shellcheck disable=SC2086
    $XE tb_m65pad glbl ${1:-} $XG -s tb_m65pad > xelab.log 2>&1 < /dev/null || { grep -E "ERROR" xelab.log | head -20; return 1; }
    echo "xelab warnings: $(grep -c "^WARNING" xelab.log || true)"
}

compile() {     # $1: work folder
    mkdir -p "$1"; cd "$1"
    rm -rf xsim.dir
    filelist
    : > xvhdl.log
    # shellcheck disable=SC2046
    nice xvhdl --2008 --relax $(cat files.txt) >> xvhdl.log 2>&1 < /dev/null || { grep ERROR xvhdl.log | head -20; return 1; }
    bench_tb
    nice xvlog "$XILINX_VIVADO/data/verilog/src/glbl.v" > xvlog.log 2>&1 < /dev/null || { grep ERROR xvlog.log | head; return 1; }
    echo "compiled: $(wc -l < files.txt) VHDL files and the bench"
    elab
}

compile_mutant() {  # $1: mutant, $2: its folder; the base library of $WORK, the mutated files and the bench
    local m=$1 w=$2 src
    rm -rf "$w"; mkdir -p "$w"; cd "$w"
    cp -r "$WORK/xsim.dir" .
    src=$(mutate "$m" "$w/src")
    : > xvhdl.log
    # shellcheck disable=SC2086
    for f in $src; do
        nice xvhdl --2008 --relax "$f" >> xvhdl.log 2>&1 < /dev/null || { grep ERROR xvhdl.log | head; return 1; }
    done
    bench_tb
    echo "mutant $m: $src compiled again with the bench"
    elab "-generic_top G_STOP=true"
}

run() {         # $1: folder; prints the END line and the wall time
    local t
    cd "$1"
    rm -f xsim.log run.log
    t=$(date +%s)
    nice xsim tb_m65pad -R > run.log 2>&1 < /dev/null || true
    echo "$(grep -a -h -m1 "tb_m65pad: END" run.log || echo "no END line") ($(( $(date +%s) - t )) s, $(grep -a -c ': ok$' run.log) checks ok)"
}

case $MODE in
all)     ( compile "$WORK" ) && run "$WORK" ;;
compile) ( compile "$WORK" ) ;;
run)     run "$WORK" ;;
bench)   # after a change of the bench only: compile it into the library of $WORK, then the run
         ( cd "$WORK" && bench_tb && elab ) && run "$WORK" ;;
mutants)
    mutant_list() {
        for m in "$@"; do
            W=$WORK/mut_$m
            ( compile_mutant "$m" "$W" ) > "$WORK/mut_$m.compile.log" 2>&1 || { echo "mutant $m: compile failed, see $WORK/mut_$m.compile.log"; continue; }
            r=$(run "$W")
            if echo "$r" | grep -q "END FAIL"; then
                echo "mutant $m: caught: $r; first error: $(grep -a -h -m1 "ERROR" "$W/run.log")"
            else
                echo "mutant $m: NOT caught: $r"
            fi
        done
    }
    if [ "${PAR:-1}" -le 1 ]; then
        # shellcheck disable=SC2086
        mutant_list $MUTANTS
    else
        lists=(); i=0
        for m in $MUTANTS; do lists[i % PAR]+="$m "; i=$((i + 1)); done
        for l in "${lists[@]}"; do
            # shellcheck disable=SC2086
            ( mutant_list $l ) &
        done
        wait
    fi ;;
texts)
    for m in $MUTANTS; do
        mutate "$m" "$WORK/mut_texts/$m" > /dev/null && echo "mutant $m: its text occurs once"
    done ;;
*) echo "usage: $0 [all|compile|run|bench|mutants|texts]"; exit 1 ;;
esac
