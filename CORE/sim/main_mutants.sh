# main_mutants.sh: the mutants of vhdl/main.vhd (P2B; P3: six_button_i became six_active, three new), sourced by mutate_keys.sh (tb_keys.sv,
# seconds each) and mutate_full.sh (the FULLPATH bench of tb_core.sv, about half an hour each).
#
# name | the benches that must catch it (keys, full) | old text @@ new text (old found exactly
# once in main.vhd) | what is wrong
#
# keys_a_as_z replaces keys_c_a_swapped of P2B (the keys are kept as keys since the review of
# 2026-12-04). no_bram_hold is for the full path only (tb_keys.sv loads no backup RAM file),
# fire_lost_six for tb_keys.sv only (the full path presses the joystick fire of pad 1 only with the
# option off).
MAIN_MUTANTS=(
"six_ignored|keys full|   btn_i   <= key_c when six_active = '1' else key_x;
   btn_ii  <= key_x when six_active = '1' else key_z;
   btn_iii <= key_z and six_active;@@   btn_i   <= key_x;
   btn_ii  <= key_z;
   btn_iii <= key_c and six_active;|the keys ignore the option: X = I, Z = II, C = III in both modes (the keys of P2B)"
"six_i_ii_swapped|keys full|   btn_i   <= key_c when six_active = '1' else key_x;
   btn_ii  <= key_x when six_active = '1' else key_z;@@   btn_i   <= key_x when six_active = '1' else key_x;
   btn_ii  <= key_c when six_active = '1' else key_z;|with the option on, I and II swapped: X = I, C = II"
"six_iii_on_c|keys full|   btn_iii <= key_z and six_active;@@   btn_iii <= key_c and six_active;|III left on C: with the option on C gives I and III, Z nothing"
"six_latched|keys full|   btn_i   <= key_c when six_active = '1' else key_x;@@   b_mutant : block
      signal btn_i6 : std_logic := '0';
   begin
      process (clk_main_i)
      begin
         if rising_edge(clk_main_i) and six_active = '1' then
            btn_i6 <= key_c;
         end if;
      end process;
      btn_i <= btn_i6 when six_active = '1' else key_x or btn_i6;
   end block b_mutant;|I of the key C in a register that follows C only while the option is on: C held while the option goes off leaves I pressed"
"fire_lost_six|keys|            (btn_i     or not joy_1_fire_n_i) &@@            (btn_i     or (not joy_1_fire_n_i and not six_active)) &|the joystick fire of port 1 is lost with the option on (it must stay I in both modes)"
"keys_a_as_z|keys full|            when C_KEY_A         => key_a      <= not kb_key_pressed_n_i;@@            when C_KEY_A         => key_z      <= not kb_key_pressed_n_i;|the key A acts as Z (III with the option on), IV has no key"
"keys_follow_on|keys full|   btn_i   <= key_c when six_active = '1' else key_x;
   btn_ii  <= key_x when six_active = '1' else key_z;
   btn_iii <= key_z and six_active;
   btn_iv  <= key_a and six_active;
   btn_v   <= key_s and six_active;
   btn_vi  <= key_d and six_active;@@   btn_i   <= key_c when six_on_i = '1' else key_x;
   btn_ii  <= key_x when six_on_i = '1' else key_z;
   btn_iii <= key_z and six_on_i;
   btn_iv  <= key_a and six_on_i;
   btn_v   <= key_s and six_on_i;
   btn_vi  <= key_d and six_on_i;|P3: the keys follow the menu line On instead of the protocol of the core: with Auto and a 2.5 MB HuCard the keys stay those of a 2-button pad"
"auto_not_passed|keys|         six_auto       => six_auto_i,@@         six_auto       => '0',|P3: Auto never reaches pce_core (the 6-button protocol only with On)"
"on_auto_swapped|keys|         six_on         => six_on_i,
         six_auto       => six_auto_i,@@         six_on         => six_auto_i,
         six_auto       => six_on_i,|P3: On and Auto swapped on the way to pce_core"
"no_bram_hold|full|   core_reset <= rst_main_i or reset_soft_i or reset_hard_i or bram_hold;@@   core_reset <= rst_main_i or reset_soft_i or reset_hard_i;|the PC Engine runs on while a backup RAM file loads"
"pad2_up_down_swapped|keys full|            (not joy_2_up_n_i) &
            (not joy_2_down_n_i) &@@            (not joy_2_down_n_i) &
            (not joy_2_up_n_i) &|joystick port 2: up and down swapped"
)

# make_main_mutant <old@@new> <in> <out>: the mutant of <in> (old text exactly once) into <out>
make_main_mutant() {
    local subst=$1
    OLD="${subst%%@@*}" NEW="${subst#*@@}" python3 -I -c '
import os, sys
s = open(sys.argv[1]).read()
o, n = os.environ["OLD"], os.environ["NEW"]
if s.count(o) != 1: sys.exit(f"pattern found {s.count(o)} times")
open(sys.argv[2], "w").write(s.replace(o, n))' "$2" "$3"
}
