----------------------------------------------------------------------------------
-- PC Engine for MEGA65: the sticks and keys (P3B, padkit) at the level of mega65.vhd (xsim)
--
-- mega65.vhd as it is: the two stick decoders and the register of the stick test screen
-- (padkit, vhdl/padkit), the Sticks and Keys lists, the gate of the pads, "Flip joystick ports",
-- the 6-button word of the Shell (C_DEV_PCE_PADMODE), main.vhd with its keys and maps, and a
-- stub in place of pce_core (below, as in tb_keys.sv): it gives main.vhd the six_active of the
-- real core (On, or Auto with a 2.5 MB HuCard; the bench sets the card size in tb_m65pad_pkg) and
-- keeps everything else quiet. What reaches the PC Engine is joy_0 (pad 1) and joy_1 (pad 2) of
-- main.vhd (0 right, 1 left, 2 down, 3 up, 4 I, 5 II, 6 Select, 7 Run, 8 III, 9 IV, 10 V, 11 VI),
-- read through external names. The QNICE device bus is driven as the Shell drives it, the menu
-- bits (main_osm_control_i) as the Shell sets them, the keyboard as m2m_keyb.vhd scans it (one
-- key number per core clock, 0 to 79), the pots as the framework gives them (255 minus the count:
-- an open pin is 0, a pin pulled up to a count of 20 is 235).
--
-- The menu lines (C_MENU_* of mega65.vhd; pce_menu_check.py keeps them in step with config.vhd)
-- are numbers in this file: a wrong number in mega65.vhd shows up as a failed check.
--
-- Each check prints "tb_m65pad: <check>: ok" or "tb_m65pad: ERROR: <check>"; the last line is
-- "tb_m65pad: END PASS" or "tb_m65pad: END FAIL (<n> errors)".
--   A  The menu bits of the defaults (OPTM_G_STDSEL: 6-button pad Auto, a HuCard below 2.5 MB),
--      register 7 still 0 (the Shell has not written it yet): every key of P3 reaches pad 1 as in
--      P3 (X I, Z II, C A S D nothing, Space Select, Return Run, the cursor keys), the sticks do
--      not; the registers: 0, 7 and 8 read 0, 3 and 6 the type "2 btn C64" (1); the 6-button
--      word 0; the framework flips nothing.
--   B  The first HANDLE_IO of the Shell (register 7 = the CSR, here 0xFFFF: it keeps bits 4
--      and 5): Fire (I) and the four directions of each port, port 1 on pad 1, port 2 on pad 2.
--   C  After 6 ms at rest (the guard of the decoder): pin 9 of port 1 pulled up gives B2 = II;
--      register 1 shows B2 and "pulled up" for pin 9, register 2 the counts (pin 5 255, pin 9 20).
--      Pin 5 of port 1 pulled up: nothing more ("2 btn C64" reads no pin 5). Then pin 9 of port
--      2 instead: II on pad 2.
--   D  The stick test screen (register 0 = 1): nothing of the sticks and no key reaches the PC
--      Engine; register 8 shows the keys (the keys word of main.vhd: the cursor keys in bits 0-3,
--      the keys of I, II, III, IV, V, VI, Select and Run in bits 4-11, also read through an
--      external name); closed again: II of port 2 again, X = I again, register 8 still shows X
--      (it is never gated).
--   E  The framework turns port 2 off (register 7 = 0x0010): port 2 reaches nothing, port 1
--      does; both off (0x0000): nothing.
--   F  Port 1 as "3 btn C64": register 3 reads 2; after 6 ms at rest pin 5 pulled up gives B3 =
--      Run.
--   S  The 6-button pad: Off, On, Auto with a 2.5 MB HuCard and Auto with a smaller one: every key
--      of P3 gives the button of P3 (Off X I, Z II; On C I, X II, Z III, A IV, S V, D VI); the
--      6-button word follows; register 8 shows the key of the "follow" lines in effect (Off: X is
--      I, Z is II; On: C is I, X is II); the protocol switched while keys are held: the new
--      buttons at once (3 core clocks) and nothing stays pressed.
--   G  The lists changed: Fire = VI, B2 = Nothing, B3 = I, Select = II, Start = Select; the keys I
--      = Space, II = Q, III = C, IV = W, V = 1, VI = 2, Select = V, Run = A: each new key gives its
--      button (III-VI only with the 6-button protocol on), the old keys nothing; Fire of both
--      ports VI with the protocol on, nothing with it off; port 1 as "5 btn C64": up + down =
--      Select = II, left + right = Start = Select.
--   H  A list without a set bit (the Shell between two values) keeps its value; the lists back
--      to the defaults: the keys and the sticks of A and B again, B3 = Run (3 btn C64), Select =
--      Select and Start = Run (5 btn C64).
--   K  "Flip joystick ports": port 1 on pad 2, port 2 on pad 1, each with its own stick type
--      (pin 9 of port 1 still B2 with "2 btn C64" of port 1, register 1 still port 1); the
--      framework still flips nothing; the keys stay on pad 1; Turbo Tap reaches the core.
--   I  The QNICE reset clears register 0 and 7: the sticks reach nothing until the Shell
--      writes register 7 again.
--   V  V1.0, the board (generic G_R3: the bench builds mega65.vhd for MEGA65_R3, else
--      MEGA65_R6): the HuCard memory that the Shell reads (C_DEV_PCE_HCMAX, read only: 0x0028 =
--      2.5 MB on R6, 0x0008 = 512 KB on R3, at any address of any window; a write changes
--      nothing), the generics that reach pce_core (ROM_SDRAM 1 on R6, 0 on R3; CD 0: V1.0 has no
--      CD-ROM), and an unknown device still reads 0xEEEE.
-- Mutants: CORE/sim/run_m65pad.sh mutants (each must end with END FAIL; BOARD=R3: the bench
-- with G_R3).
--
-- done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
   use ieee.std_logic_1164.all;

package tb_m65pad_pkg is
   signal sf2           : std_logic := '0';   -- the HuCard of the bench has 2.5 MB (Auto: the 6-button protocol)
   signal core_turbotap : std_logic;          -- the Turbo Tap line that the stub gets
   signal core_cd       : integer := -1;      -- V1.0: the generics that the stub gets
   signal core_rom_sdram : integer := -1;
end package tb_m65pad_pkg;

-- ---------------------------------------------------------------- the stub of pce_core
library ieee;
   use ieee.std_logic_1164.all;

library work;
   use work.tb_m65pad_pkg.all;

entity pce_core is
   generic (
      CD             : integer := 0;          -- V1.0: the generics of rtl/pce_core.sv
      ROM_SDRAM      : integer := 1
   );
   port (
      clk_sys        : in  std_logic;
      clk_ram        : in  std_logic;
      clk_ram_dq     : in  std_logic;
      sdram_init     : in  std_logic;
      reset          : in  std_logic;
      pause          : in  std_logic;
      overscan       : in  std_logic;
      border_black   : in  std_logic;
      sprites_extra  : in  std_logic;
      raw_rgb        : in  std_logic;
      audio_boost    : in  std_logic_vector(1 downto 0);
      rom_swap       : in  std_logic;
      joy_0          : in  std_logic_vector(11 downto 0);
      joy_1          : in  std_logic_vector(11 downto 0);
      six_on         : in  std_logic;
      six_auto       : in  std_logic;
      six_active     : out std_logic;
      turbotap       : in  std_logic;
      bram_addr      : out std_logic_vector(10 downto 0);
      bram_data      : out std_logic_vector(7 downto 0);
      bram_wr        : out std_logic;
      bram_q         : in  std_logic_vector(7 downto 0);
      mb128_ena      : in  std_logic;
      mb128_clk      : in  std_logic;
      mb128_addr     : in  std_logic_vector(15 downto 0);
      mb128_din      : in  std_logic_vector(15 downto 0);
      mb128_we       : in  std_logic;
      mb128_dout     : out std_logic_vector(15 downto 0);
      mb128_written  : out std_logic;
      cd_mode        : in  std_logic;
      cd_en          : out std_logic;
      cd_comm        : out std_logic_vector(95 downto 0);
      cd_comm_send   : out std_logic;
      cd_dout_send   : out std_logic;
      cd_data_end    : out std_logic;
      cd_reset       : out std_logic;
      cd_stat        : in  std_logic_vector(15 downto 0);
      cd_stat_get    : in  std_logic;
      cd_dout_req    : in  std_logic;
      cd_data        : in  std_logic_vector(7 downto 0);
      cd_data_wr     : in  std_logic;
      cd_dm          : in  std_logic;
      ioctl_download : in  std_logic;
      ioctl_index    : in  std_logic_vector(7 downto 0);
      ioctl_wr       : in  std_logic;
      ioctl_addr     : in  std_logic_vector(24 downto 0);
      ioctl_dout     : in  std_logic_vector(7 downto 0);
      ioctl_wait     : out std_logic;
      eject          : in  std_logic;
      ce_pix         : out std_logic;
      vid_r          : out std_logic_vector(7 downto 0);
      vid_g          : out std_logic_vector(7 downto 0);
      vid_b          : out std_logic_vector(7 downto 0);
      vid_hs         : out std_logic;
      vid_vs         : out std_logic;
      vid_hblank     : out std_logic;
      vid_vblank     : out std_logic;
      audio_l        : out std_logic_vector(15 downto 0);
      audio_r        : out std_logic_vector(15 downto 0);
      card_loaded    : out std_logic;
      SDRAM_A        : out std_logic_vector(12 downto 0);
      SDRAM_BA       : out std_logic_vector(1 downto 0);
      SDRAM_DQ       : inout std_logic_vector(15 downto 0);
      SDRAM_DQML     : out std_logic;
      SDRAM_DQMH     : out std_logic;
      SDRAM_nCS      : out std_logic;
      SDRAM_nWE      : out std_logic;
      SDRAM_nRAS     : out std_logic;
      SDRAM_nCAS     : out std_logic;
      SDRAM_CKE      : out std_logic
   );
end entity pce_core;

architecture stub of pce_core is
begin
   -- the rule of pce_core: On, or Auto with a 2.5 MB HuCard
   six_active    <= six_on or (six_auto and sf2);
   core_turbotap <= turbotap;
   core_cd       <= CD;                       -- V1.0
   core_rom_sdram <= ROM_SDRAM;
   bram_addr     <= (others => '0');
   bram_data     <= (others => '0');
   bram_wr       <= '0';
   mb128_dout    <= (others => '0');
   mb128_written <= '0';
   cd_en         <= '0';
   cd_comm       <= (others => '0');
   cd_comm_send  <= '0';
   cd_dout_send  <= '0';
   cd_data_end   <= '0';
   cd_reset      <= '0';
   ioctl_wait    <= '0';
   ce_pix        <= '0';
   vid_r         <= (others => '0');
   vid_g         <= (others => '0');
   vid_b         <= (others => '0');
   vid_hs        <= '0';
   vid_vs        <= '0';
   vid_hblank    <= '1';
   vid_vblank    <= '1';
   audio_l       <= (others => '0');
   audio_r       <= (others => '0');
   card_loaded   <= '0';
   SDRAM_A       <= (others => '0');
   SDRAM_BA      <= (others => '0');
   SDRAM_DQ      <= (others => 'Z');
   SDRAM_DQML    <= '1';
   SDRAM_DQMH    <= '1';
   SDRAM_nCS     <= '1';
   SDRAM_nWE     <= '1';
   SDRAM_nRAS    <= '1';
   SDRAM_nCAS    <= '1';
   SDRAM_CKE     <= '0';
end architecture stub;

-- ---------------------------------------------------------------- the bench
library ieee;
   use ieee.std_logic_1164.all;
   use ieee.numeric_std.all;
   use std.textio.all;

library work;
   use work.globals.all;
   use work.tb_m65pad_pkg.all;

entity tb_m65pad is
   generic (
      G_STOP : boolean := false;              -- end at the first error (the mutant runs)
      G_R3   : boolean := false               -- V1.0: mega65.vhd for MEGA65_R3 (else MEGA65_R6)
   );
end entity tb_m65pad;

architecture sim of tb_m65pad is

   -- the menu lines of mega65.vhd (C_MENU_*): the first line of each list (V1.0: the menu of
   -- 373 lines, P3B without the lines CD-ROM and CD fast seek; the submenu Controls with the
   -- submenus Sticks and Keys)
   constant M_PAD1     : natural := 29;    -- 1 button, 2 btn C64, 3 btn C64, 5 btn C64, 2 btn Amiga, 3 btn Amiga
   constant M_PAD2     : natural := 40;
   constant M_FIRE     : natural := 52;    -- I, II, III, IV, V, VI, Select, Run, Nothing
   constant M_B2       : natural := 66;
   constant M_B3       : natural := 80;
   constant M_SELECT   : natural := 94;
   constant M_START    : natural := 108;
   constant M_SIX      : natural := 123;   -- Off, Auto, On
   constant M_TURBOTAP : natural := 128;
   constant M_FLIP     : natural := 129;
   constant M_KEY_I    : natural := 141;   -- the key of the 6-button protocol, then Z X C V A S D Q W 1 2 Space Return
   constant M_KEY_II   : natural := 160;
   constant M_KEY_III  : natural := 179;   -- Z X C V A S D Q W 1 2 Space Return
   constant M_KEY_IV   : natural := 197;
   constant M_KEY_V    : natural := 215;
   constant M_KEY_VI   : natural := 233;
   constant M_KEY_SEL  : natural := 251;
   constant M_KEY_RUN  : natural := 269;

   -- MEGA65 key numbers
   constant K_RETURN : natural := 1;
   constant K_RIGHT  : natural := 2;
   constant K_DOWN   : natural := 7;
   constant K_W      : natural := 9;
   constant K_A      : natural := 10;
   constant K_Z      : natural := 12;
   constant K_S      : natural := 13;
   constant K_D      : natural := 18;
   constant K_C      : natural := 20;
   constant K_X      : natural := 23;
   constant K_V      : natural := 31;
   constant K_1      : natural := 56;
   constant K_2      : natural := 59;
   constant K_SPACE  : natural := 60;
   constant K_Q      : natural := 62;
   constant K_TAB    : natural := 65;
   constant K_UP     : natural := 73;
   constant K_LEFT   : natural := 74;

   -- a pad of pce_core
   subtype  t_pad    is std_logic_vector(11 downto 0);
   constant P_NONE   : t_pad := x"000";
   constant P_RIGHT  : t_pad := x"001";
   constant P_LEFT   : t_pad := x"002";
   constant P_DOWN   : t_pad := x"004";
   constant P_UP     : t_pad := x"008";
   constant P_I      : t_pad := x"010";
   constant P_II     : t_pad := x"020";
   constant P_SEL    : t_pad := x"040";
   constant P_RUN    : t_pad := x"080";
   constant P_III    : t_pad := x"100";
   constant P_IV     : t_pad := x"200";
   constant P_V      : t_pad := x"400";
   constant P_VI     : t_pad := x"800";

   -- V1.0: the board of the bench (the strings of the M2M top files)
   function board_name(r3 : boolean) return string is
   begin
      if r3 then
         return "MEGA65_R3";
      end if;
      return "MEGA65_R6";
   end function board_name;

   constant POT_OPEN   : std_logic_vector(7 downto 0) := x"00";     -- the count 255
   constant POT_PULLED : std_logic_vector(7 downto 0) := x"EB";     -- the count 20

   signal clk_100       : std_logic := '0';
   signal qnice_clk     : std_logic := '0';
   signal hr_clk        : std_logic := '0';
   signal qnice_rst     : std_logic := '1';
   signal main_clk      : std_logic;
   signal main_rst      : std_logic;

   signal dev_id        : std_logic_vector(15 downto 0) := (others => '0');
   signal dev_addr      : std_logic_vector(27 downto 0) := (others => '0');
   signal dev_wdata     : std_logic_vector(15 downto 0) := (others => '0');
   signal dev_rdata     : std_logic_vector(15 downto 0);
   signal dev_ce        : std_logic := '0';
   signal dev_we        : std_logic := '0';
   signal dev_wait      : std_logic;
   signal flip_out      : std_logic;

   signal osm           : std_logic_vector(511 downto 0) := (others => '0');
   signal keys          : std_logic_vector(0 to 79) := (others => '0');   -- pressed
   signal kb_num        : integer range 0 to 79 := 0;
   signal kb_pressed_n  : std_logic := '1';

   -- the debounced lines of the framework, active low: up, down, left, right, fire
   signal j1            : std_logic_vector(4 downto 0) := (others => '1');
   signal j2            : std_logic_vector(4 downto 0) := (others => '1');
   signal pot1_x        : std_logic_vector(7 downto 0) := POT_OPEN;     -- pin 9
   signal pot1_y        : std_logic_vector(7 downto 0) := POT_OPEN;     -- pin 5
   signal pot2_x        : std_logic_vector(7 downto 0) := POT_OPEN;
   signal pot2_y        : std_logic_vector(7 downto 0) := POT_OPEN;

   signal sdram_dq      : std_logic_vector(15 downto 0);

begin

   clk_100   <= not clk_100 after 5 ns;
   qnice_clk <= not qnice_clk after 10 ns;
   hr_clk    <= not hr_clk after 5 ns;
   sdram_dq  <= (others => 'H');

   -- the keyboard as m2m_keyb.vhd scans it: one key per core clock
   kb_proc : process (main_clk)
   begin
      if rising_edge(main_clk) then
         if kb_num = 79 then
            kb_num <= 0;
         else
            kb_num <= kb_num + 1;
         end if;
      end if;
   end process kb_proc;
   kb_pressed_n <= not keys(kb_num);

   dut : entity work.mega65_core
      generic map (
         G_BOARD => board_name(G_R3)                    -- V1.0: R6, or R3 with G_R3
      )
      port map (
         qnice_clk_i             => qnice_clk,
         qnice_rst_i             => qnice_rst,
         qnice_flip_joyports_o   => flip_out,
         qnice_osm_control_i     => osm,
         qnice_gp_reg_i          => (others => '0'),
         qnice_dev_id_i          => dev_id,
         qnice_dev_addr_i        => dev_addr,
         qnice_dev_data_i        => dev_wdata,
         qnice_dev_data_o        => dev_rdata,
         qnice_dev_ce_i          => dev_ce,
         qnice_dev_we_i          => dev_we,
         qnice_dev_wait_o        => dev_wait,
         hr_clk_i                => hr_clk,
         hr_rst_i                => qnice_rst,
         hr_core_readdata_i      => (others => '0'),
         hr_core_readdatavalid_i => '0',
         hr_core_waitrequest_i   => '0',
         hr_high_i               => '0',
         hr_low_i                => '0',
         clk_i                   => clk_100,
         main_clk_o              => main_clk,
         main_rst_o              => main_rst,
         main_reset_m2m_i        => '0',
         main_reset_core_i       => '0',
         main_pause_core_i       => '0',
         main_osm_control_i      => osm,
         main_qnice_gp_reg_i     => (others => '0'),
         main_kb_key_num_i       => kb_num,
         main_kb_key_pressed_n_i => kb_pressed_n,
         main_joy_1_up_n_i       => j1(4),
         main_joy_1_down_n_i     => j1(3),
         main_joy_1_left_n_i     => j1(2),
         main_joy_1_right_n_i    => j1(1),
         main_joy_1_fire_n_i     => j1(0),
         main_joy_2_up_n_i       => j2(4),
         main_joy_2_down_n_i     => j2(3),
         main_joy_2_left_n_i     => j2(2),
         main_joy_2_right_n_i    => j2(1),
         main_joy_2_fire_n_i     => j2(0),
         main_pot1_x_i           => pot1_x,
         main_pot1_y_i           => pot1_y,
         main_pot2_x_i           => pot2_x,
         main_pot2_y_i           => pot2_y,
         main_rtc_i              => (others => '0'),
         iec_clk_n_i             => '1',
         iec_data_n_i            => '1',
         iec_srq_n_i             => '1',
         cart_dma_i              => '1',
         cart_reset_i            => '1',
         cart_game_i             => '1',
         cart_exrom_i            => '1',
         cart_nmi_i              => '1',
         cart_irq_i              => '1',
         cart_roml_i             => '0',
         cart_romh_i             => '0',
         cart_ba_i               => '1',
         cart_rw_i               => '1',
         cart_io1_i              => '1',
         cart_io2_i              => '1',
         cart_a_i                => (others => '0'),
         cart_d_i                => (others => '0'),
         sdram_dq_io             => sdram_dq
      ); -- dut

   stim_proc : process
      alias pce_joy0 is << signal .tb_m65pad.dut.main_inst.joy_0 : std_logic_vector(11 downto 0) >>;
      alias pce_joy1 is << signal .tb_m65pad.dut.main_inst.joy_1 : std_logic_vector(11 downto 0) >>;
      alias keys_word is << signal .tb_m65pad.dut.main_pad_keys : std_logic_vector(11 downto 0) >>;

      -- the lines of the sticks, as names
      constant L_UP    : natural := 4;
      constant L_DOWN  : natural := 3;
      constant L_LEFT  : natural := 2;
      constant L_RIGHT : natural := 1;
      constant L_FIRE  : natural := 0;

      variable errors  : natural := 0;
      variable r_v     : std_logic_vector(15 downto 0);    -- V1.0: section V

      procedure say(s : string) is
         variable l : line;
      begin
         write(l, integer'image(now / 1 us) & " us: " & s);
         writeline(output, l);
      end procedure say;

      procedure check(what : string; good : boolean) is
      begin
         if good then
            say("tb_m65pad: " & what & ": ok");
         else
            say("tb_m65pad: ERROR: " & what);
            errors := errors + 1;
            if G_STOP then
               say("tb_m65pad: END FAIL (" & integer'image(errors) & " errors, stopped at the first)");
               std.env.finish;
            end if;
         end if;
      end procedure check;

      -- one access of the Shell to a device (window 0)
      procedure q_access(dev : std_logic_vector(15 downto 0); a : natural; we : std_logic;
                         wd : std_logic_vector(15 downto 0); rd : out std_logic_vector(15 downto 0)) is
      begin
         for i in 1 to 22 loop
            wait until rising_edge(qnice_clk);
         end loop;
         if dev_id /= dev then
            dev_id <= dev;
            wait until rising_edge(qnice_clk);
            wait until rising_edge(qnice_clk);
         end if;
         dev_addr  <= std_logic_vector(to_unsigned(a, 28));
         dev_wdata <= wd;
         dev_we    <= we;
         dev_ce    <= '1';
         wait until rising_edge(qnice_clk);              -- the devices act on the falling edge
         while dev_wait = '1' loop
            wait until rising_edge(qnice_clk);
         end loop;
         rd     := dev_rdata;
         dev_ce <= '0';
         dev_we <= '0';
      end procedure q_access;

      procedure q_write(a : natural; wd : std_logic_vector(15 downto 0)) is
         variable dummy : std_logic_vector(15 downto 0);
      begin
         q_access(C_DEV_PCE_PAD, a, '1', wd, dummy);
         wait for 1 us;                                  -- the control bits into the core clock
      end procedure q_write;

      procedure q_check(a : natural; want : std_logic_vector(15 downto 0); what : string) is
         variable r : std_logic_vector(15 downto 0);
      begin
         wait for 1 us;                                  -- the words into the QNICE clock
         q_access(C_DEV_PCE_PAD, a, '0', x"0000", r);
         check(what & ": register " & integer'image(a) & " = " & to_hstring(r) &
               " (expected " & to_hstring(want) & ")", r = want);
      end procedure q_check;

      -- the word of the register under a mask
      procedure q_mask(a : natural; mask : std_logic_vector(15 downto 0);
                       want : std_logic_vector(15 downto 0); what : string) is
         variable r : std_logic_vector(15 downto 0);
      begin
         wait for 1 us;
         q_access(C_DEV_PCE_PAD, a, '0', x"0000", r);
         check(what & ": register " & integer'image(a) & " = " & to_hstring(r) & ", under the mask " &
               to_hstring(mask) & " expected " & to_hstring(want), (r and mask) = want);
      end procedure q_mask;

      -- V1.0: the HuCard memory of the core (C_DEV_PCE_HCMAX) at an address of a window
      procedure hucard_max(a : natural; win : natural; what : string) is
         variable r    : std_logic_vector(15 downto 0);
         variable want : std_logic_vector(15 downto 0);
      begin
         want := x"0008" when G_R3 else x"0028";
         wait for 1 us;
         q_access(C_DEV_PCE_HCMAX, win * 4096 + a, '0', x"0000", r);
         check(what & ": the HuCard memory (window " & integer'image(win) & ", address " & integer'image(a) &
               ") = " & to_hstring(r) & " (expected " & to_hstring(want) & ")", r = want);
      end procedure hucard_max;

      -- the 6-button word of the Shell (C_DEV_PCE_PADMODE)
      procedure six_word(want : std_logic_vector(15 downto 0); what : string) is
         variable r : std_logic_vector(15 downto 0);
      begin
         wait for 1 us;
         q_access(C_DEV_PCE_PADMODE, 0, '0', x"0000", r);
         check(what & ": the 6-button word = " & to_hstring(r) & " (expected " & to_hstring(want) & ")",
               r = want);
      end procedure six_word;

      -- both pads of the PC Engine
      procedure pads_are(want0 : t_pad; want1 : t_pad; what : string) is
      begin
         wait for 5 us;                                  -- two scans of the keyboard and more
         check(what & ": pad 1 " & to_hstring(pce_joy0) & " (expected " & to_hstring(want0) &
               "), pad 2 " & to_hstring(pce_joy1) & " (expected " & to_hstring(want1) & ")",
               pce_joy0 = want0 and pce_joy1 = want1);
      end procedure pads_are;

      procedure joy_is(want : t_pad; what : string) is
      begin
         pads_are(want, P_NONE, what);
      end procedure joy_is;

      procedure key(k : natural; want : t_pad; what : string) is
      begin
         keys(k) <= '1';
         joy_is(want, what);
         keys(k) <= '0';
         joy_is(P_NONE, what & ", released");
      end procedure key;

      -- two keys at once, released at once
      procedure key2(k1 : natural; k2 : natural; want : t_pad; what : string) is
      begin
         keys(k1) <= '1';
         keys(k2) <= '1';
         joy_is(want, what);
         keys(k1) <= '0';
         keys(k2) <= '0';
         joy_is(P_NONE, what & ", released");
      end procedure key2;

      -- a key with the test screen open: nothing for the PC Engine, register 8 and the keys word
      -- show it
      procedure key8(k : natural; want : std_logic_vector(11 downto 0); what : string;
                     k2 : integer := -1) is
      begin
         keys(k) <= '1';
         if k2 >= 0 then
            keys(k2) <= '1';
         end if;
         joy_is(P_NONE, what & ": not to the PC Engine");
         check(what & ": the keys word " & to_hstring(keys_word) & " (expected " & to_hstring(want) & ")",
               keys_word = want);
         q_check(8, x"0" & want, what);
         keys(k) <= '0';
         if k2 >= 0 then
            keys(k2) <= '0';
         end if;
         joy_is(P_NONE, what & ", released");
         q_check(8, x"0000", what & ", released");
      end procedure key8;

      -- the keys word while a key is held (the screen open or not)
      procedure reg8(k : natural; want : std_logic_vector(11 downto 0); what : string) is
      begin
         keys(k) <= '1';
         wait for 5 us;                                  -- two scans of the keyboard and more
         check(what & ": the keys word " & to_hstring(keys_word) & " (expected " & to_hstring(want) & ")",
               keys_word = want);
         q_check(8, x"0" & want, what);
         keys(k) <= '0';
         wait for 5 us;
      end procedure reg8;

      procedure line1(l : natural; want0 : t_pad; want1 : t_pad; what : string) is
      begin
         j1(l) <= '0';
         pads_are(want0, want1, what);
         j1(l) <= '1';
         pads_are(P_NONE, P_NONE, what & ", released");
      end procedure line1;

      procedure line2(l : natural; want0 : t_pad; want1 : t_pad; what : string) is
      begin
         j2(l) <= '0';
         pads_are(want0, want1, what);
         j2(l) <= '1';
         pads_are(P_NONE, P_NONE, what & ", released");
      end procedure line2;

      -- a radio list of the menu: its first line, its size, the selected line
      procedure sel(first : natural; count : natural; s : natural) is
      begin
         for i in 0 to count - 1 loop
            osm(first + i) <= '1' when i = s else '0';
         end loop;
         wait for 1 us;
      end procedure sel;

      -- the 6-button pad: 0 Off, 1 Auto, 2 On
      procedure six(s : natural) is
      begin
         sel(M_SIX, 3, s);
      end procedure six;

      procedure defaults is
      begin
         sel(M_PAD1, 6, 1);
         sel(M_PAD2, 6, 1);
         sel(M_FIRE, 9, 0);
         sel(M_B2, 9, 1);
         sel(M_B3, 9, 7);
         sel(M_SELECT, 9, 6);
         sel(M_START, 9, 7);
         sel(M_KEY_I, 14, 0);
         sel(M_KEY_II, 14, 0);
         sel(M_KEY_III, 13, 0);
         sel(M_KEY_IV, 13, 4);
         sel(M_KEY_V, 13, 5);
         sel(M_KEY_VI, 13, 6);
         sel(M_KEY_SEL, 13, 11);
         sel(M_KEY_RUN, 13, 12);
      end procedure defaults;

      -- the keys of P3, one mode: off (2 buttons) or on (6 buttons)
      procedure keys_p3(six_on : boolean; what : string) is
      begin
         if six_on then
            key(K_X, P_II, what & ": X = II");
            key(K_Z, P_III, what & ": Z = III");
            key(K_C, P_I, what & ": C = I");
            key(K_A, P_IV, what & ": A = IV");
            key(K_S, P_V, what & ": S = V");
            key(K_D, P_VI, what & ": D = VI");
         else
            key(K_X, P_I, what & ": X = I");
            key(K_Z, P_II, what & ": Z = II");
            key(K_C, P_NONE, what & ": C = nothing");
            key(K_A, P_NONE, what & ": A = nothing");
            key(K_S, P_NONE, what & ": S = nothing");
            key(K_D, P_NONE, what & ": D = nothing");
         end if;
         key(K_SPACE, P_SEL, what & ": Space = Select");
         key(K_RETURN, P_RUN, what & ": Return = Run");
         key(K_RIGHT, P_RIGHT, what & ": cursor right");
         key2(K_LEFT, K_RIGHT, P_LEFT, what & ": cursor left (with the horizontal cursor key)");
         key(K_DOWN, P_DOWN, what & ": cursor down");
         key2(K_UP, K_DOWN, P_UP, what & ": cursor up (with the vertical cursor key)");
         key(K_TAB, P_NONE, what & ": Tab = nothing");
         key(K_V, P_NONE, what & ": V = nothing");
      end procedure keys_p3;

      -- the protocol switched while keys are held: the new buttons at once
      procedure switch_held(s : natural; want : t_pad; what : string) is
      begin
         six(s);                                         -- sel waits 1 us: the new buttons by then
         check(what & ": at once: pad 1 " & to_hstring(pce_joy0) & " (expected " & to_hstring(want) & ")",
               pce_joy0 = want);
         joy_is(want, what);
      end procedure switch_held;

   begin
      -- the Shell at the start: the defaults of the menu (OPTM_G_STDSEL), then the QNICE reset
      -- ends (the register is cleared by it)
      defaults;
      six(1);                                            -- Auto
      osm(M_TURBOTAP) <= '0';
      osm(M_FLIP) <= '0';
      wait for 2 us;
      qnice_rst <= '0';
      wait until main_rst = '0' for 1 ms;
      check("the core clock runs (main_rst low)", main_rst = '0');
      wait for 5 us;

      say("tb_m65pad: A: the defaults, register 7 still 0");
      keys_p3(false, "A");
      line1(L_FIRE, P_NONE, P_NONE, "A: Fire of port 1 before the Shell writes register 7");
      line2(L_UP, P_NONE, P_NONE, "A: up of port 2 before the Shell writes register 7");
      q_check(0, x"0000", "A: the test screen is closed");
      q_check(7, x"0000", "A: no port on");
      q_check(8, x"0000", "A: no key");
      q_check(3, x"0001", "A: port 1 is 2 btn C64");
      q_check(6, x"0001", "A: port 2 is 2 btn C64");
      six_word(x"0000", "A: Auto, a smaller HuCard");
      check("A: the framework flips nothing", flip_out = '0');

      say("tb_m65pad: B: the Shell writes the CSR into register 7");
      q_write(7, x"FFFF");
      q_check(7, x"0030", "B: register 7 keeps bits 4 and 5");
      line1(L_FIRE, P_I, P_NONE, "B: Fire of port 1 = I of pad 1");
      line1(L_UP, P_UP, P_NONE, "B: up of port 1");
      line1(L_DOWN, P_DOWN, P_NONE, "B: down of port 1");
      line1(L_LEFT, P_LEFT, P_NONE, "B: left of port 1");
      line1(L_RIGHT, P_RIGHT, P_NONE, "B: right of port 1");
      line2(L_FIRE, P_NONE, P_I, "B: Fire of port 2 = I of pad 2");
      line2(L_UP, P_NONE, P_UP, "B: up of port 2");
      line2(L_DOWN, P_NONE, P_DOWN, "B: down of port 2");
      line2(L_LEFT, P_NONE, P_LEFT, "B: left of port 2");
      line2(L_RIGHT, P_NONE, P_RIGHT, "B: right of port 2");
      keys(K_X) <= '1';
      j1(L_FIRE) <= '0';
      pads_are(P_I, P_NONE, "B: X and Fire of port 1: I");
      j1(L_FIRE) <= '1';
      keys(K_X) <= '0';
      j1(L_FIRE) <= '0';
      q_mask(1, x"01FF", x"0010", "B: Fire of port 1 in its state word");
      q_mask(4, x"01FF", x"0000", "B: nothing in the state word of port 2");
      j1(L_FIRE) <= '1';

      say("tb_m65pad: C: the paddle pins (6 ms at rest first: the guard)");
      wait for 6 ms;
      q_mask(1, x"7E00", x"1400", "C: port 1 at rest: pin 9 and pin 5 open, not ignored");
      pot1_x <= POT_PULLED;
      wait for 6 ms;
      joy_is(P_II, "C: pin 9 of port 1 pulled up = B2 = II");
      q_mask(1, x"7FFF", x"1220", "C: port 1: B2, pin 9 pulled up, pin 5 open");
      q_check(2, x"FF14", "C: port 1: the counts, pin 5 255, pin 9 20");
      q_mask(4, x"01FF", x"0000", "C: nothing in the state word of port 2");
      pot1_y <= POT_PULLED;
      wait for 6 ms;
      joy_is(P_II, "C: pin 5 of port 1 pulled up as well: still II only (2 btn C64 reads no pin 5)");
      pot1_x <= POT_OPEN;
      pot1_y <= POT_OPEN;
      pot2_x <= POT_PULLED;
      wait for 6 ms;
      pads_are(P_NONE, P_II, "C: pin 9 of port 2 pulled up instead = II of pad 2");
      q_mask(4, x"01FF", x"0020", "C: port 2: B2");
      q_mask(1, x"01FF", x"0000", "C: port 1: nothing");

      say("tb_m65pad: D: the stick test screen");
      q_write(0, x"0001");
      q_check(0, x"0001", "D: the test screen is open");
      pads_are(P_NONE, P_NONE, "D: the B2 of port 2 does not reach the PC Engine");
      line1(L_FIRE, P_NONE, P_NONE, "D: Fire of port 1 does not reach the PC Engine");
      q_mask(4, x"01FF", x"0020", "D: the register still shows B2 of port 2");
      key8(K_X, x"010", "D: X, the key of I (6-button off)");
      key8(K_Z, x"020", "D: Z, the key of II (6-button off)");
      key8(K_C, x"000", "D: C (the key of I only with the 6-button protocol)");
      key8(K_SPACE, x"400", "D: Space, the key of Select");
      key8(K_RETURN, x"800", "D: Return, the key of Run");
      key8(K_DOWN, x"001", "D: cursor up", K_UP);
      key8(K_DOWN, x"002", "D: cursor down");
      key8(K_RIGHT, x"004", "D: cursor left", K_LEFT);
      key8(K_RIGHT, x"008", "D: cursor right");
      key8(K_TAB, x"000", "D: Tab (no PC Engine button)");
      keys(K_X) <= '1';
      keys(K_SPACE) <= '1';
      joy_is(P_NONE, "D: X and Space at once: not to the PC Engine");
      check("D: X and Space at once: the keys word " & to_hstring(keys_word), keys_word = x"410");
      keys(K_X) <= '0';
      keys(K_SPACE) <= '0';
      six(2);                                            -- On: the keys of the 6-button protocol
      key8(K_C, x"010", "D: 6-button On: C, the key of I");
      key8(K_X, x"020", "D: 6-button On: X, the key of II");
      key8(K_Z, x"040", "D: 6-button On: Z, the key of III");
      key8(K_A, x"080", "D: 6-button On: A, the key of IV");
      key8(K_S, x"100", "D: 6-button On: S, the key of V");
      key8(K_D, x"200", "D: 6-button On: D, the key of VI");
      six(1);
      q_write(0, x"0000");
      pads_are(P_NONE, P_II, "D: closed: II of pad 2 again");
      keys(K_X) <= '1';
      pads_are(P_I, P_II, "D: closed: X = I again (and B2 of port 2)");
      check("D: closed: the keys word still shows X", keys_word = x"010");
      q_check(8, x"0010", "D: closed: register 8 still shows X");
      keys(K_X) <= '0';
      pads_are(P_NONE, P_II, "D: closed: X released");

      say("tb_m65pad: E: the joystick bits of the framework");
      q_write(7, x"0010");
      pads_are(P_NONE, P_NONE, "E: port 2 off: its B2 does not reach the PC Engine");
      line1(L_FIRE, P_I, P_NONE, "E: port 1 on: Fire = I");
      q_write(7, x"0000");
      line1(L_FIRE, P_NONE, P_NONE, "E: both off: nothing");
      keys(K_X) <= '1';
      joy_is(P_I, "E: both off: the keys still reach pad 1");
      keys(K_X) <= '0';
      q_write(7, x"0030");
      pads_are(P_NONE, P_II, "E: both on again: II of pad 2");
      pot2_x <= POT_OPEN;

      say("tb_m65pad: F: 3 btn C64");
      sel(M_PAD1, 6, 2);
      sel(M_PAD2, 6, 2);
      q_check(3, x"0002", "F: port 1 is 3 btn C64");
      q_check(6, x"0002", "F: port 2 is 3 btn C64");
      wait for 6 ms;
      joy_is(P_NONE, "F: at rest");
      pot1_y <= POT_PULLED;
      wait for 6 ms;
      joy_is(P_RUN, "F: pin 5 of port 1 pulled up = B3 = Run");
      q_mask(1, x"01FF", x"0040", "F: port 1: B3");
      pot1_y <= POT_OPEN;
      wait for 6 ms;
      joy_is(P_NONE, "F: released");

      say("tb_m65pad: S: the 6-button pad, the keys of P3");
      six(0);
      keys_p3(false, "S: Off");
      six_word(x"0000", "S: Off");
      six(2);
      keys_p3(true, "S: On");
      six_word(x"0001", "S: On");
      six(1);
      sf2 <= '1';
      wait for 1 us;
      keys_p3(true, "S: Auto, a 2.5 MB HuCard");
      six_word(x"0001", "S: Auto, a 2.5 MB HuCard");
      reg8(K_C, x"010", "S: Auto, a 2.5 MB HuCard: register 8: C is the key of I");
      reg8(K_X, x"020", "S: Auto, a 2.5 MB HuCard: register 8: X is the key of II");
      sf2 <= '0';
      wait for 1 us;
      keys_p3(false, "S: Auto, a smaller HuCard");
      six_word(x"0000", "S: Auto, a smaller HuCard");
      reg8(K_X, x"010", "S: Auto, a smaller HuCard: register 8: X is the key of I");
      reg8(K_Z, x"020", "S: Auto, a smaller HuCard: register 8: Z is the key of II");
      six(0);
      keys(K_X) <= '1';
      joy_is(P_I, "S: X held, Off");
      switch_held(2, P_II, "S: X held, On");
      switch_held(0, P_I, "S: X held, Off");
      keys(K_X) <= '0';
      joy_is(P_NONE, "S: X released");
      switch_held(2, P_NONE, "S: then On");
      keys(K_Z) <= '1';
      keys(K_C) <= '1';
      joy_is(P_I or P_III, "S: Z and C held, On");
      switch_held(0, P_II, "S: Z and C held, Off");
      keys(K_Z) <= '0';
      keys(K_C) <= '0';
      joy_is(P_NONE, "S: released with the option off");
      switch_held(2, P_NONE, "S: then On");
      keys(K_A) <= '1';
      keys(K_S) <= '1';
      keys(K_D) <= '1';
      joy_is(P_IV or P_V or P_VI, "S: A S D held, On");
      switch_held(0, P_NONE, "S: A S D held, Off");
      switch_held(2, P_IV or P_V or P_VI, "S: A S D held, On again");
      keys(K_A) <= '0';
      keys(K_S) <= '0';
      keys(K_D) <= '0';
      joy_is(P_NONE, "S: A S D released");
      six(1);

      say("tb_m65pad: G: the lists changed");
      sel(M_FIRE, 9, 5);                                 -- VI
      sel(M_B2, 9, 8);                                   -- Nothing
      sel(M_B3, 9, 0);                                   -- I
      sel(M_SELECT, 9, 1);                               -- II
      sel(M_START, 9, 6);                                -- Select
      sel(M_KEY_I, 14, 12);                              -- Space
      sel(M_KEY_II, 14, 8);                              -- Q
      sel(M_KEY_III, 13, 2);                             -- C
      sel(M_KEY_IV, 13, 8);                              -- W
      sel(M_KEY_V, 13, 9);                               -- 1
      sel(M_KEY_VI, 13, 10);                             -- 2
      sel(M_KEY_SEL, 13, 3);                             -- V
      sel(M_KEY_RUN, 13, 4);                             -- A
      key(K_SPACE, P_I, "G: Space = I");
      key(K_Q, P_II, "G: Q = II");
      key(K_C, P_NONE, "G: C = III, nothing with the 6-button protocol off");
      key(K_W, P_NONE, "G: W = IV, nothing with the 6-button protocol off");
      key(K_V, P_SEL, "G: V = Select");
      key(K_A, P_RUN, "G: A = Run");
      key(K_X, P_NONE, "G: X = nothing");
      key(K_Z, P_NONE, "G: Z = nothing");
      key(K_RETURN, P_NONE, "G: Return = nothing");
      key(K_S, P_NONE, "G: S = nothing");
      key(K_D, P_NONE, "G: D = nothing");
      reg8(K_SPACE, x"010", "G: register 8: Space is the key of I");
      reg8(K_A, x"800", "G: register 8: A is the key of Run");
      reg8(K_X, x"000", "G: register 8: X is no key any more");
      line1(L_FIRE, P_NONE, P_NONE, "G: Fire of port 1 = VI: nothing with the 6-button protocol off");
      six(2);
      key(K_C, P_III, "G: 6-button On: C = III");
      key(K_W, P_IV, "G: 6-button On: W = IV");
      key(K_1, P_V, "G: 6-button On: 1 = V");
      key(K_2, P_VI, "G: 6-button On: 2 = VI");
      key(K_SPACE, P_I, "G: 6-button On: Space = I (no follow line)");
      key(K_X, P_NONE, "G: 6-button On: X = nothing");
      line1(L_FIRE, P_VI, P_NONE, "G: 6-button On: Fire of port 1 = VI");
      line2(L_FIRE, P_NONE, P_VI, "G: 6-button On: Fire of port 2 = VI");
      six(1);
      pot2_x <= POT_PULLED;
      pot2_y <= POT_PULLED;
      wait for 6 ms;
      pads_are(P_NONE, P_I, "G: pins 9 and 5 of port 2 pulled up: B2 = Nothing, B3 = I");
      pot2_x <= POT_OPEN;
      pot2_y <= POT_OPEN;
      wait for 6 ms;                                     -- a pin's button ends with its run too
      pads_are(P_NONE, P_NONE, "G: pins of port 2 open again");
      sel(M_PAD1, 6, 3);                                 -- 5 btn C64
      j1(L_UP) <= '0';
      j1(L_DOWN) <= '0';
      joy_is(P_II, "G: port 1 5 btn C64: up + down = Select = II");
      j1(L_UP) <= '1';
      j1(L_DOWN) <= '1';
      j1(L_LEFT) <= '0';
      j1(L_RIGHT) <= '0';
      joy_is(P_SEL, "G: port 1 5 btn C64: left + right = Start = Select");
      j1(L_LEFT) <= '1';
      j1(L_RIGHT) <= '1';
      joy_is(P_NONE, "G: released");
      j2(L_UP) <= '0';
      j2(L_DOWN) <= '0';
      pads_are(P_NONE, P_UP or P_DOWN, "G: port 2 still 3 btn C64: up + down = up and down");
      j2(L_UP) <= '1';
      j2(L_DOWN) <= '1';
      pads_are(P_NONE, P_NONE, "G: released");
      q_check(3, x"0003", "G: port 1 is 5 btn C64");
      q_check(6, x"0002", "G: port 2 is 3 btn C64");

      say("tb_m65pad: H: a list without a set bit, the defaults again");
      osm(M_FIRE + 5) <= '0';                            -- the Fire list: no bit set
      osm(M_KEY_I + 12) <= '0';                          -- the list of I: no bit set
      wait for 1 us;
      six(2);
      line1(L_FIRE, P_VI, P_NONE, "H: no bit in the Fire list: still VI");
      key(K_SPACE, P_I, "H: no bit in the list of I: still Space");
      six(1);
      defaults;
      keys_p3(false, "H: the defaults again");
      line1(L_FIRE, P_I, P_NONE, "H: Fire of port 1 = I again");
      line2(L_FIRE, P_NONE, P_I, "H: Fire of port 2 = I again");
      wait for 6 ms;
      pot1_y <= POT_PULLED;
      wait for 6 ms;
      joy_is(P_NONE, "H: pin 5 of port 1: 2 btn C64 again, nothing");
      pot1_y <= POT_OPEN;
      pot1_x <= POT_PULLED;
      wait for 6 ms;
      joy_is(P_II, "H: pin 9 of port 1: B2 = II again");
      pot1_x <= POT_OPEN;
      wait for 6 ms;
      joy_is(P_NONE, "H: released");
      sel(M_PAD1, 6, 2);                                 -- 3 btn C64
      wait for 6 ms;
      pot1_y <= POT_PULLED;
      wait for 6 ms;
      joy_is(P_RUN, "H: port 1 3 btn C64: pin 5 = B3 = Run again");
      pot1_y <= POT_OPEN;
      wait for 6 ms;
      joy_is(P_NONE, "H: released");
      sel(M_PAD1, 6, 3);                                 -- 5 btn C64
      j1(L_UP) <= '0';
      j1(L_DOWN) <= '0';
      joy_is(P_SEL, "H: port 1 5 btn C64: up + down = Select = Select again");
      j1(L_UP) <= '1';
      j1(L_DOWN) <= '1';
      j1(L_LEFT) <= '0';
      j1(L_RIGHT) <= '0';
      joy_is(P_RUN, "H: port 1 5 btn C64: left + right = Start = Run again");
      j1(L_LEFT) <= '1';
      j1(L_RIGHT) <= '1';
      joy_is(P_NONE, "H: released");
      sel(M_PAD1, 6, 1);
      wait for 6 ms;                                     -- the guard: the pins seen at rest again

      say("tb_m65pad: K: Flip joystick ports, Turbo Tap");
      check("K: Turbo Tap off reaches the core", core_turbotap = '0');
      osm(M_TURBOTAP) <= '1';
      wait for 1 us;
      check("K: Turbo Tap on reaches the core", core_turbotap = '1');
      osm(M_TURBOTAP) <= '0';
      osm(M_FLIP) <= '1';
      wait for 1 us;
      check("K: the framework still flips nothing", flip_out = '0');
      line1(L_FIRE, P_NONE, P_I, "K: flipped: Fire of port 1 = I of pad 2");
      line1(L_UP, P_NONE, P_UP, "K: flipped: up of port 1 = up of pad 2");
      line2(L_FIRE, P_I, P_NONE, "K: flipped: Fire of port 2 = I of pad 1");
      line2(L_RIGHT, P_RIGHT, P_NONE, "K: flipped: right of port 2 = right of pad 1");
      key(K_X, P_I, "K: flipped: the keys stay on pad 1");
      sel(M_PAD2, 6, 0);                                 -- port 2: 1 button
      pot1_x <= POT_PULLED;
      pot2_x <= POT_PULLED;
      wait for 6 ms;
      pads_are(P_NONE, P_II, "K: flipped: pin 9 of port 1 (2 btn C64) = II of pad 2, port 2 (1 button) nothing");
      q_mask(1, x"01FF", x"0020", "K: flipped: register 1 is still port 1");
      q_mask(4, x"01FF", x"0000", "K: flipped: register 4 is still port 2");
      pot1_x <= POT_OPEN;
      pot2_x <= POT_OPEN;
      wait for 6 ms;
      pads_are(P_NONE, P_NONE, "K: flipped: released");
      sel(M_PAD2, 6, 1);
      osm(M_FLIP) <= '0';
      wait for 1 us;
      line1(L_FIRE, P_I, P_NONE, "K: not flipped: Fire of port 1 = I of pad 1 again");

      say("tb_m65pad: I: the QNICE reset");
      qnice_rst <= '1';
      wait for 1 us;
      qnice_rst <= '0';
      wait for 2 us;
      q_check(7, x"0000", "I: register 7 cleared");
      line1(L_FIRE, P_NONE, P_NONE, "I: Fire of port 1 reaches nothing");
      key(K_X, P_I, "I: the keys still reach pad 1");
      q_write(7, x"0030");
      line1(L_FIRE, P_I, P_NONE, "I: register 7 written again: Fire = I");

      say("tb_m65pad: V: V1.0, the board " & board_name(G_R3));
      hucard_max(0, 0, "V");
      hucard_max(16#7FF#, 0, "V: another address");
      hucard_max(16#00A#, 3, "V: another window");
      q_access(C_DEV_PCE_HCMAX, 0, '1', x"1234", r_v);   -- read only: a write changes nothing
      hucard_max(0, 0, "V: after a write");
      check("V: pce_core gets ROM_SDRAM " & integer'image(core_rom_sdram) & " (expected " &
            integer'image(1 - boolean'pos(G_R3)) & ")", core_rom_sdram = 1 - boolean'pos(G_R3));
      check("V: pce_core gets CD " & integer'image(core_cd) & " (expected 0: V1.0 has no CD-ROM)", core_cd = 0);
      q_access(C_DEV_PCE_CDLINK, 0, '0', x"0000", r_v);
      check("V: cd_link (0x0105) without the CD-ROM reads " & to_hstring(r_v) & " (expected EEEE)", r_v = x"EEEE");
      q_access(C_DEV_PCE_SYSCARD, 0, '0', x"0000", r_v);
      check("V: the System Card (0x0106) without the CD-ROM reads " & to_hstring(r_v) & " (expected EEEE)", r_v = x"EEEE");
      q_access(x"010A", 0, '0', x"0000", r_v);
      check("V: an unknown device (0x010A) reads " & to_hstring(r_v) & " (expected EEEE)", r_v = x"EEEE");

      wait for 1 us;
      if errors = 0 then
         say("tb_m65pad: END PASS");
      else
         say("tb_m65pad: END FAIL (" & integer'image(errors) & " errors)");
      end if;
      std.env.finish;
   end process stim_proc;

end architecture sim;
