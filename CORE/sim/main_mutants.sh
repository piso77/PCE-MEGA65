# main_mutants.sh: the mutants of vhdl/main.vhd (P2B; P3: six_button_i became six_active, three new;
# P3B: rewritten for the keys and maps of the Sticks and Keys menus), sourced by mutate_keys.sh
# (tb_keys.sv, seconds each) and mutate_full.sh (the FULLPATH bench of tb_core.sv, about half an
# hour each).
#
# name | the benches that must catch it (keys, full) | old text @@ new text (old found exactly
# once in main.vhd; several pairs joined by ## are applied one after another) | what is wrong
#
# The mutants of P3 with the same names make the same faults in the code of P3B (the keys come
# through the key list of each button, I and II with the line that follows the 6-button
# protocol); six_iii_on_c and keys_a_as_z now break C_KEYS, the keys of the lists. no_bram_hold
# is for the full path only (tb_keys.sv loads no backup RAM file), fire_lost_six for tb_keys.sv
# only (the full path presses the joystick fire of pad 1 only with the option off). The faults of
# the maps, the sticks and the test screen are the mutants of run_m65pad.sh (tb_m65pad.vhd).
MAIN_MUTANTS=(
"six_ignored|keys full|            elsif code = C_KEY_FOLLOW and b = 0 then             -- I: C with the protocol on, else X
               if six_active = '1' then@@            elsif code = C_KEY_FOLLOW and b = 0 then             -- I: C with the protocol on, else X
               if false then##            elsif code = C_KEY_FOLLOW and b = 1 then             -- II: X with the protocol on, else Z
               if six_active = '1' then@@            elsif code = C_KEY_FOLLOW and b = 1 then             -- II: X with the protocol on, else Z
               if false then|the keys of I and II ignore the option: X = I, Z = II in both modes"
"six_i_ii_swapped|keys full|                  kbtn(b) := key_list(C_K_C);
               else
                  kbtn(b) := key_list(C_K_X);
               end if;
            elsif code = C_KEY_FOLLOW and b = 1 then             -- II: X with the protocol on, else Z
               if six_active = '1' then
                  kbtn(b) := key_list(C_K_X);@@                  kbtn(b) := key_list(C_K_X);
               else
                  kbtn(b) := key_list(C_K_X);
               end if;
            elsif code = C_KEY_FOLLOW and b = 1 then             -- II: X with the protocol on, else Z
               if six_active = '1' then
                  kbtn(b) := key_list(C_K_C);|with the option on, I and II swapped: X = I, C = II"
"six_iii_on_c|keys full|t_keys := (C_KEY_Z, C_KEY_X, C_KEY_C,@@t_keys := (C_KEY_C, C_KEY_X, C_KEY_C,|the place of Z in C_KEYS holds C: III (and II with the option off) on C, Z nothing"
"six_latched|keys full|      variable sel  : natural range 0 to 15;@@      variable sel  : natural range 0 to 15;
      variable c_held : std_logic := '0';##                  kbtn(b) := key_list(C_K_C);
               else
                  kbtn(b) := key_list(C_K_X);@@                  kbtn(b) := key_list(C_K_C);
                  c_held := key_list(C_K_C);
               else
                  kbtn(b) := key_list(C_K_X) or c_held;|I of the key C in a register that follows C only while the option is on: C held while the option goes off leaves I pressed"
"fire_lost_six|keys|                  (kbtn(0) or sbt1(0)) &                         -- I@@                  (kbtn(0) or (sbt1(0) and not six_active)) &    -- I|the joystick fire of port 1 is lost with the option on (it must stay I in both modes)"
"keys_a_as_z|keys full|C_KEY_C, C_KEY_V, C_KEY_A, C_KEY_S@@C_KEY_C, C_KEY_V, C_KEY_Z, C_KEY_S|the place of A in C_KEYS holds Z: Z gives III and IV with the option on, A nothing"
"keys_follow_on|keys full|            elsif code = C_KEY_FOLLOW and b = 0 then             -- I: C with the protocol on, else X
               if six_active = '1' then@@            elsif code = C_KEY_FOLLOW and b = 0 then             -- I: C with the protocol on, else X
               if six_on_i = '1' then##            elsif code = C_KEY_FOLLOW and b = 1 then             -- II: X with the protocol on, else Z
               if six_active = '1' then@@            elsif code = C_KEY_FOLLOW and b = 1 then             -- II: X with the protocol on, else Z
               if six_on_i = '1' then##(5 downto 2 => six_active);   -- III-VI@@(5 downto 2 => six_on_i);   -- III-VI|P3: the keys follow the menu line On instead of the protocol of the core: with Auto and a 2.5 MB HuCard the keys stay those of a 2-button pad"
"auto_not_passed|keys|         six_auto       => six_auto_i,@@         six_auto       => '0',|P3: Auto never reaches pce_core (the 6-button protocol only with On)"
"on_auto_swapped|keys|         six_on         => six_on_i,
         six_auto       => six_auto_i,@@         six_on         => six_auto_i,
         six_auto       => six_on_i,|P3: On and Auto swapped on the way to pce_core"
"no_bram_hold|full|   core_reset <= rst_main_i or reset_soft_i or reset_hard_i or bram_hold;@@   core_reset <= rst_main_i or reset_soft_i or reset_hard_i;|the PC Engine runs on while a backup RAM file loads"
"pad2_up_down_swapped|keys full|pad_2_i(PAD_UP) & pad_2_i(PAD_DOWN) &@@pad_2_i(PAD_DOWN) & pad_2_i(PAD_UP) &|joystick port 2: up and down swapped"
"iii_vi_on_menu|keys|         joy_0 <= ((kbtn(5 downto 2) or sbt1(5 downto 2)) and (11 downto 8 => six_active)) &@@         joy_0 <= ((kbtn(5 downto 2) or sbt1(5 downto 2)) and (11 downto 8 => six_on_i)) &|P3B: III-VI of pad 1 gated by the menu line On, not by the protocol (Auto with a 2.5 MB HuCard: no III-VI)"
)

# make_main_mutant <old@@new[##old@@new...]> <in> <out>: the mutant of <in> (each old text
# exactly once, in turn) into <out>
make_main_mutant() {
    SUBST=$1 python3 -I -c '
import os, sys
s = open(sys.argv[1]).read()
for pair in os.environ["SUBST"].split("##"):
    o, n = pair.split("@@")
    if s.count(o) != 1: sys.exit(f"pattern found {s.count(o)} times: {o[:60]!r}")
    s = s.replace(o, n)
open(sys.argv[2], "w").write(s)' "$2" "$3"
}
