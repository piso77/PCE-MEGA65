----------------------------------------------------------------------------------
-- PC Engine for MEGA65
--
-- Wrapper for the MiSTer TurboGrafx16 core that runs exclusively in the core's clock domain
--
-- pce_core.sv holds the core itself (the machine, the HuCard download and the HuCard ROM). This
-- file adds what the MiSTer framework gives the core on the MiSTer:
--   * pad 1: the MEGA65 joystick port 1 and keys, pad 2: joystick port 2 (keyboard mapping below;
--     P3B: the sticks come in as virtual pads of padkit, mapped with the lists of the menu)
--   * the backup RAM with its file on the SD card (pce_bram_sd.vhd, a virtual drive of the
--     framework; its QNICE side comes in through the qnice_bram_* ports) and the drive LED
--   * the HuCard download (ioctl) comes from pce_load.vhd (outside: it spans the QNICE and the
--     core clock domain)
--   * CD1: cd_link (pce_cd_link.vhd), the device between the CD unit of the core and the CD drive
--     of the Shell (its QNICE side comes in through the qnice_cdl_* ports); V1.0: only with G_CD
--   * video and audio in the form the M2M framework expects
--
-- based on M2M by MJoergen and sy2002
-- based on the MiSTer TurboGrafx16 core (MiSTer-devel/TurboGrafx16_MiSTer)
-- port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
   use ieee.std_logic_1164.all;
   use ieee.numeric_std.all;

library work;
   use work.globals.all;
   use work.pad_pkg.all;

entity main is
   generic (
      -- P2B: the quiet time of the backup RAM after a write of the CPU before it is saved:
      -- 2^G_BRAM_QUIET_BITS QNICE clocks (pce_bram_sd.vhd; the xsim bench takes less)
      G_BRAM_QUIET_BITS      : natural := 24;
      -- V1.0: 1 = the CD-ROM (CD1: the CD unit of pce_core.sv and cd_link), 0 = HuCards only (V1.0,
      -- C_PCE_CD of globals.vhd: no CD unit, no cd_link; the qnice_cdl_* ports and cd_fast_seek_i
      -- are then unused and qnice_cdl_data_o is 0); the CD benches set 1
      G_CD                   : natural := boolean'pos(C_PCE_CD);
      -- V1.0: 1 = the HuCard ROM in the SDRAM (R6, every board with one), 0 = in 512 KB of block RAM
      -- (R3: no SDRAM; the path of P1, the sdram_* ports idle); mega65.vhd sets it from the board
      G_ROM_SDRAM            : natural := 1
   );
   port (
      clk_main_i             : in    std_logic;    -- 42.954545 MHz
      rst_main_i             : in    std_logic;    -- MMCM not locked, synchronized to clk_main_i
      clk_sdram_i            : in    std_logic;    -- 85.90909 MHz = 2 x clk_main_i (P2: the SDRAM controller)
      clk_sdram_dq_i         : in    std_logic;    -- clk_sdram_i 270 degrees later: SDRAM read data
      rst_sdram_i            : in    std_logic;    -- MMCM not locked, synchronized to clk_sdram_i

      -- A pulse of reset_soft_i needs to be 32 clock cycles long at a minimum
      reset_soft_i           : in    std_logic;
      reset_hard_i           : in    std_logic;

      -- Pull high to pause the core
      pause_i                : in    std_logic;

      ---------------------------
      -- Configuration options
      ---------------------------

      video_retro15khz_i     : in    std_logic;
      overscan_i             : in    std_logic;    -- Overscan visible: 242 lines instead of 231
      border_black_i         : in    std_logic;    -- Border color black instead of the VCE color 0
      sprites_extra_i        : in    std_logic;    -- Sprites per line: extra (no limit of 16)
      raw_rgb_i              : in    std_logic;    -- Colors: raw RGB instead of the original palette
      audio_boost_i          : in    std_logic_vector(1 downto 0);   -- Master Audio Boost: 0 no, 1 2x, 2 4x
      rom_swap_i             : in    std_logic;    -- ROM Data Swap (bit-reversed dumps)
      six_on_i               : in    std_logic;    -- "6-button pad: On": pad 1 is an Avenue Pad 6
      six_auto_i             : in    std_logic;    -- P3: "6-button pad: Auto": only with a 2.5 MB HuCard
      turbotap_i             : in    std_logic;    -- Turbo Tap: pad 2 is joystick port 2
      mb128_i                : in    std_logic;    -- P3: "MB128": the Memory Base 128 on the pad port

      ---------------------------
      -- PC Engine I/O ports
      ---------------------------

      -- M2M Keyboard interface
      kb_key_num_i           : in    integer range 0 to 79; -- cycles through all MEGA65 keys
      kb_key_pressed_n_i     : in    std_logic;             -- low active: debounced feedback: is kb_key_num_i pressed right now?

      -- P3B: the sticks (padkit): the virtual pads of PC Engine pad 1 and pad 2 (pad_decoder.vhd in
      -- mega65.vhd, gated and flipped there), active high, the bits PAD_* of pad_pkg.vhd
      pad_1_i                : in    std_logic_vector(PAD_BITS - 1 downto 0);
      pad_2_i                : in    std_logic_vector(PAD_BITS - 1 downto 0);
      -- the Sticks and Keys submenus, 4 bits per entry: the button of Fire, B2, B3, Select, Start
      -- (0-5 I-VI, 6 Select, 7 Run, 8 nothing) and the key of I, II, III, IV, V, VI, Select, Run
      -- (0-12: C_KEYS below; 13, only for I and II: the key of the 6-button protocol)
      pad_btn_map_i          : in    std_logic_vector(19 downto 0);
      pad_key_map_i          : in    std_logic_vector(31 downto 0);
      -- the stick test screen is open (pad_register.vhd): no key reaches the PC Engine
      pad_test_on_i          : in    std_logic;
      -- the keys for the test screen: bits 3:0 the cursor keys (PAD_UP .. PAD_RIGHT), bits 11:4 the
      -- key of I, II, III, IV, V, VI, Select, Run (III-VI only with the 6-button protocol)
      pad_keys_o             : out   std_logic_vector(11 downto 0);
      six_active_o           : out   std_logic;    -- pce_core: the 6-button protocol is on

      -- MEGA65 joysticks: the outputs (the inputs reach mega65.vhd's stick decoders)
      joy_1_up_n_o           : out   std_logic;
      joy_1_down_n_o         : out   std_logic;
      joy_1_left_n_o         : out   std_logic;
      joy_1_right_n_o        : out   std_logic;
      joy_1_fire_n_o         : out   std_logic;
      joy_2_up_n_o           : out   std_logic;
      joy_2_down_n_o         : out   std_logic;
      joy_2_left_n_o         : out   std_logic;
      joy_2_right_n_o        : out   std_logic;
      joy_2_fire_n_o         : out   std_logic;

      -- Video output
      video_ce_o             : out   std_logic;
      video_ce_ovl_o         : out   std_logic;
      video_red_o            : out   std_logic_vector(7 downto 0);
      video_green_o          : out   std_logic_vector(7 downto 0);
      video_blue_o           : out   std_logic_vector(7 downto 0);
      video_vs_o             : out   std_logic;
      video_hs_o             : out   std_logic;
      video_hblank_o         : out   std_logic;
      video_vblank_o         : out   std_logic;

      -- Audio output (Signed PCM)
      audio_left_o           : out   signed(15 downto 0);
      audio_right_o          : out   signed(15 downto 0);
      audio_volume_i         : in    natural range 0 to 20;         -- OSM "Volume": 0 = 0% (mute) .. 20 = 100%
      audio_stereo_mix_i     : in    std_logic_vector(1 downto 0);  -- OSM "Stereo Mix": 00 = Full Stereo .. 11 = Mono

      -- HuCard download from pce_load.vhd (like the ioctl of hps_io, 8 bit)
      ioctl_download_i       : in    std_logic;
      ioctl_index_i          : in    std_logic_vector(7 downto 0);
      ioctl_wr_i             : in    std_logic;
      ioctl_addr_i           : in    std_logic_vector(24 downto 0);
      ioctl_dout_i           : in    std_logic_vector(7 downto 0);
      ioctl_wait_o           : out   std_logic;
      eject_i                : in    std_logic;

      -- P2B: the backup RAM and its file (pce_bram_sd.vhd): QNICE clock domain
      clk_qnice_i            : in    std_logic;
      rst_qnice_i            : in    std_logic;
      qnice_bram_addr_i      : in    std_logic_vector(27 downto 0);
      qnice_bram_data_i      : in    std_logic_vector(15 downto 0);
      qnice_bram_data_o      : out   std_logic_vector(15 downto 0);
      qnice_bram_ce_i        : in    std_logic;
      qnice_bram_we_i        : in    std_logic;    -- only while the device is selected

      -- CD1: cd_link (pce_cd_link.vhd, C_DEV_PCE_CDLINK): QNICE clock domain
      qnice_cdl_addr_i       : in    std_logic_vector(27 downto 0);
      qnice_cdl_data_i       : in    std_logic_vector(15 downto 0);
      qnice_cdl_data_o       : out   std_logic_vector(15 downto 0);
      qnice_cdl_ce_i         : in    std_logic;
      qnice_cdl_we_i         : in    std_logic;    -- only while the device is selected
      cd_fast_seek_i         : in    std_logic;    -- the "CD Seek: Fast" option (byte 13 bit 7 of a command)

      -- drive LED (core clock domain): green while a backup RAM file loads, yellow until it is saved
      drive_led_o            : out   std_logic;
      drive_led_col_o        : out   std_logic_vector(23 downto 0);

      -- P2: the SDRAM (R6: IS42S16320F, 32M x 16) with the HuCard ROM; the chip clock comes from
      -- the wrapper (mega65.vhd)
      sdram_cke_o            : out   std_logic;
      sdram_cs_n_o           : out   std_logic;
      sdram_ras_n_o          : out   std_logic;
      sdram_cas_n_o          : out   std_logic;
      sdram_we_n_o           : out   std_logic;
      sdram_ba_o             : out   std_logic_vector(1 downto 0);
      sdram_a_o              : out   std_logic_vector(12 downto 0);
      sdram_dqml_o           : out   std_logic;
      sdram_dqmh_o           : out   std_logic;
      sdram_dq_io            : inout std_logic_vector(15 downto 0)
   );
end entity main;

architecture synthesis of main is

   -- M2M key numbers (M2M/vhdl/keyboard.vhd)
   constant C_KEY_RETURN     : natural := 1;
   constant C_KEY_HORZ_CRSR  : natural := 2;    -- cursor right (left: with shift)
   constant C_KEY_VERT_CRSR  : natural := 7;    -- cursor down (up: with shift)
   constant C_KEY_W          : natural := 9;
   constant C_KEY_A          : natural := 10;
   constant C_KEY_Z          : natural := 12;
   constant C_KEY_S          : natural := 13;
   constant C_KEY_D          : natural := 18;
   constant C_KEY_C          : natural := 20;
   constant C_KEY_X          : natural := 23;
   constant C_KEY_V          : natural := 31;
   constant C_KEY_1          : natural := 56;
   constant C_KEY_2          : natural := 59;
   constant C_KEY_SPACE      : natural := 60;
   constant C_KEY_Q          : natural := 62;
   constant C_KEY_UP_CRSR    : natural := 73;   -- the cursor up key of the MEGA65 (also gives vert_crsr)
   constant C_KEY_LEFT_CRSR  : natural := 74;   -- the cursor left key of the MEGA65 (also gives horz_crsr)

   -- P3B: the keys of the lists of the Keys submenu, in their order (as the Lynx core); the key
   -- code 13 (C_KEY_FOLLOW, the lists of I and II): the key of the 6-button protocol
   type     t_keys is array (0 to 12) of natural range 0 to 79;
   constant C_KEYS           : t_keys := (C_KEY_Z, C_KEY_X, C_KEY_C, C_KEY_V, C_KEY_A, C_KEY_S, C_KEY_D,
                                          C_KEY_Q, C_KEY_W, C_KEY_1, C_KEY_2, C_KEY_SPACE, C_KEY_RETURN);
   constant C_K_Z            : natural := 0;    -- the keys of the 6-button protocol in C_KEYS
   constant C_K_X            : natural := 1;
   constant C_K_C            : natural := 2;
   constant C_KEY_FOLLOW     : natural := 13;

   signal   key_up, key_down, key_left, key_right : std_logic := '0';
   signal   key_vert, key_horz                    : std_logic := '0';
   signal   key_list                              : std_logic_vector(0 to 12) := (others => '0');  -- C_KEYS
   signal   six_active                            : std_logic;          -- P3: the 6-button protocol is on
   signal   joy_0, joy_1                          : std_logic_vector(11 downto 0) := (others => '0');
   signal   core_reset                            : std_logic;

   -- backup RAM (pce_top BRM_*) and its file
   signal   bram_addr                             : std_logic_vector(10 downto 0);
   signal   bram_data                             : std_logic_vector(7 downto 0);
   signal   bram_wr                               : std_logic;
   signal   bram_q                                : std_logic_vector(7 downto 0);
   signal   bram_hold                             : std_logic;
   signal   bram_led                              : std_logic;
   signal   bram_led_yellow                       : std_logic;
   signal   mb128_addr                            : std_logic_vector(15 downto 0);   -- P3: the MB128 file
   signal   mb128_din                             : std_logic_vector(15 downto 0);
   signal   mb128_we                              : std_logic;
   signal   mb128_dout                            : std_logic_vector(15 downto 0);
   signal   mb128_written                         : std_logic;

   -- CD1: the CD unit and cd_link
   signal   cd_mode                               : std_logic;
   signal   cd_comm                               : std_logic_vector(95 downto 0);
   signal   cd_comm_send, cd_dout_send            : std_logic;
   signal   cd_data_end, cd_reset                 : std_logic;
   signal   cd_stat                               : std_logic_vector(15 downto 0);
   signal   cd_stat_get, cd_dout_req              : std_logic;
   signal   cd_data                               : std_logic_vector(7 downto 0);
   signal   cd_data_wr, cd_dm                     : std_logic;

   -- core video and audio
   signal   vid_r, vid_g, vid_b       : std_logic_vector(7 downto 0);
   signal   vid_hs, vid_vs            : std_logic;
   signal   vid_hblank, vid_vblank    : std_logic;
   signal   vid_ce_pix                : std_logic;
   signal   audio_l, audio_r          : std_logic_vector(15 downto 0);
   signal   mix_l, mix_r              : signed(15 downto 0);     -- after the Stereo Mix crossfeed

   -- Master-volume LUT (from C16-MEGA65 V2.1 / C64MEGA65): perceptual, loudness-linear attenuation for
   -- the OSM "Volume" submenu: the amplitude gain follows (percent/100)^1.661, unsigned Q15 (0x8000 =
   -- 1.0). Index 0 = 0% (mute) .. 20 = 100% (bit-transparent).
   type     vol_lut_t is array (0 to 20) of unsigned(15 downto 0);
   constant C_VOL_LUT : vol_lut_t := (
      x"0000", x"00E2", x"02CB", x"057B", x"08D6", x"0CCD", x"1154", x"1662",
      x"1BF1", x"21FB", x"287A", x"2F6C", x"36CB", x"3E96", x"46C8", x"4F60",
      x"585C", x"61B8", x"6B73", x"758C", x"8000");

   -- OSM overlay clock enable
   signal   ovl_phase                 : natural range 0 to 3 := 0;
   signal   ovl_hblank_d              : std_logic := '1';

   component pce_core is
      generic (
         CD             : integer := 0;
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
   end component pce_core;

begin

   -- Joystick port outputs are open-drain controls on R6: never leave them undriven
   joy_1_up_n_o    <= '1';
   joy_1_down_n_o  <= '1';
   joy_1_left_n_o  <= '1';
   joy_1_right_n_o <= '1';
   joy_1_fire_n_o  <= '1';
   joy_2_up_n_o    <= '1';
   joy_2_down_n_o  <= '1';
   joy_2_left_n_o  <= '1';
   joy_2_right_n_o <= '1';
   joy_2_fire_n_o  <= '1';

   --------------------------------------------------------------------------------------------------
   -- Keyboard and joystick port 1: pad 1; joystick port 2: pad 2
   --
   -- The defaults of the Keys submenu (P3B; the keys of P3):
   --   cursor keys        D-pad (fixed)
   --   Space              Select            Return     Run
   --   6-button protocol off: a 2-button pad, II I from the left
   --     Z  X             buttons II, I     C A S D do nothing
   --   6-button protocol on: the Avenue Pad 6, bottom row III II I, top row IV V VI
   --     Z  X  C          buttons III, II, I
   --     A  S  D          buttons IV, V, VI
   --   The protocol is on with "6-button pad: On", and with "Auto" (the default, P3) only while a
   --   HuCard of 2.5 MB is loaded (pce_core: six_active; Street Fighter II' Champion Edition).
   -- P3B: each button of pad 1 has a list in the Keys submenu (one of the 13 keys of C_KEYS); the
   -- first line of the lists of I and II is the key of the 6-button protocol as above (I: X, or C
   -- with the protocol on; II: Z, or X), the default. III-VI reach the PC Engine only while the
   -- protocol is on (from the keys and the sticks), as before; the core reads them only then.
   --
   -- The sticks (P3B, padkit): pad_1_i and pad_2_i are the virtual pads of the two joystick ports
   -- (mega65.vhd: the stick decoders, the gate, "Flip joystick ports"); each stick button (Fire, B2,
   -- B3, Select, Start) gives the button of its list in the Sticks submenu, the same lists for both
   -- ports. The defaults: Fire I, B2 II, B3 Run, Select Select, Start Run; the d-pad is the d-pad.
   -- Pad 2 is read only through the Turbo Tap ("Turbo Tap" in the menu), as on the real console with
   -- its single pad port. The keys stay on pad 1.
   --
   -- With the protocol on, a game that knows only the 2-button pad can misbehave: every CLR
   -- switches the pad between its two halves, and the second half reads 0000 on SEL 1 (all four
   -- directions pressed, how a 6-button game finds the pad), so such a game sees up, down, left and
   -- right held in every other frame, as with a real Avenue Pad 6 switched to 6 buttons (upstream
   -- warns about it; the Dragon's Curse menu of the P2B hardware test). Hence "Auto" (P3). The keys
   -- are kept as keys (key_list) and turned into buttons after that (pad_proc): a key held while
   -- the protocol goes on or off gives its new button at the next clock and leaves nothing pressed
   -- (pce_core also clears the second half of the 6-button pad when the protocol goes off). The
   -- cursor up and left keys of the MEGA65 also press the vertical and horizontal cursor key (with
   -- shift, as on the C64), so down and right only count without them.
   --
   -- P3B: while the stick test screen is open (pad_test_on_i) no key reaches the PC Engine, and
   -- pad_keys_o gives the keys to the register of the screen (padkit pad_register.vhd, word 8);
   -- mega65.vhd holds the sticks back. The framework gives the core no key at all while the
   -- keyboard bit of its CSR is off (m2m_keyb.vhd), so the Shell turns that bit on for the screen.
   --------------------------------------------------------------------------------------------------

   keyboard_proc : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         for k in C_KEYS'range loop
            if kb_key_num_i = C_KEYS(k) then
               key_list(k) <= not kb_key_pressed_n_i;
            end if;
         end loop;
         case kb_key_num_i is
            when C_KEY_HORZ_CRSR => key_horz   <= not kb_key_pressed_n_i;
            when C_KEY_VERT_CRSR => key_vert   <= not kb_key_pressed_n_i;
            when C_KEY_UP_CRSR   => key_up     <= not kb_key_pressed_n_i;
            when C_KEY_LEFT_CRSR => key_left   <= not kb_key_pressed_n_i;
            when others          => null;
         end case;
      end if;
   end process keyboard_proc;

   key_down  <= key_vert and not key_up;
   key_right <= key_horz and not key_left;

   -- pce_core (MiSTer order): 0 right, 1 left, 2 down, 3 up, 4 I, 5 II, 6 Select, 7 Run, 8 III,
   -- 9 IV, 10 V, 11 VI (active high)
   pad_proc : process (clk_main_i)
      variable kbtn : std_logic_vector(7 downto 0);    -- the keys of I, II, III, IV, V, VI, Select, Run
      variable kdir : std_logic_vector(3 downto 0);    -- the cursor keys, PAD_UP .. PAD_RIGHT
      variable sbt1 : std_logic_vector(7 downto 0);    -- the stick buttons of pad 1 and 2, as kbtn
      variable sbt2 : std_logic_vector(7 downto 0);
      variable code : natural range 0 to 15;
      variable sel  : natural range 0 to 15;
   begin
      if rising_edge(clk_main_i) then
         kdir := (others => '0');
         kdir(PAD_UP)    := key_up;
         kdir(PAD_DOWN)  := key_down;
         kdir(PAD_LEFT)  := key_left;
         kdir(PAD_RIGHT) := key_right;
         for b in 0 to 7 loop                                    -- the key of each button
            code := to_integer(unsigned(pad_key_map_i(4 * b + 3 downto 4 * b)));
            kbtn(b) := '0';
            if code <= 12 then
               kbtn(b) := key_list(code);
            elsif code = C_KEY_FOLLOW and b = 0 then             -- I: C with the protocol on, else X
               if six_active = '1' then
                  kbtn(b) := key_list(C_K_C);
               else
                  kbtn(b) := key_list(C_K_X);
               end if;
            elsif code = C_KEY_FOLLOW and b = 1 then             -- II: X with the protocol on, else Z
               if six_active = '1' then
                  kbtn(b) := key_list(C_K_X);
               else
                  kbtn(b) := key_list(C_K_Z);
               end if;
            end if;
         end loop;
         kbtn(5 downto 2) := kbtn(5 downto 2) and (5 downto 2 => six_active);   -- III-VI
         pad_keys_o <= kbtn & kdir;                              -- for the test screen
         if pad_test_on_i = '1' then                             -- and only for it
            kbtn := (others => '0');
            kdir := (others => '0');
         end if;

         sbt1 := (others => '0');                                -- the stick buttons
         sbt2 := (others => '0');
         for i in 0 to 4 loop
            sel := to_integer(unsigned(pad_btn_map_i(4 * i + 3 downto 4 * i)));
            if sel <= 7 then
               if pad_1_i(PAD_FIRE + i) = '1' then
                  sbt1(sel) := '1';
               end if;
               if pad_2_i(PAD_FIRE + i) = '1' then
                  sbt2(sel) := '1';
               end if;
            end if;
         end loop;

         joy_0 <= ((kbtn(5 downto 2) or sbt1(5 downto 2)) and (11 downto 8 => six_active)) &
                  (kbtn(7) or sbt1(7)) &                         -- Run
                  (kbtn(6) or sbt1(6)) &                         -- Select
                  (kbtn(1) or sbt1(1)) &                         -- II
                  (kbtn(0) or sbt1(0)) &                         -- I
                  (kdir(PAD_UP)    or pad_1_i(PAD_UP)) &
                  (kdir(PAD_DOWN)  or pad_1_i(PAD_DOWN)) &
                  (kdir(PAD_LEFT)  or pad_1_i(PAD_LEFT)) &
                  (kdir(PAD_RIGHT) or pad_1_i(PAD_RIGHT));

         joy_1 <= (sbt2(5 downto 2) and (11 downto 8 => six_active)) &
                  sbt2(7) & sbt2(6) & sbt2(1) & sbt2(0) &
                  pad_2_i(PAD_UP) & pad_2_i(PAD_DOWN) & pad_2_i(PAD_LEFT) & pad_2_i(PAD_RIGHT);
      end if;
   end process pad_proc;

   six_active_o <= six_active;

   -- P2B: the PC Engine also waits in reset while a backup RAM file loads
   core_reset <= rst_main_i or reset_soft_i or reset_hard_i or bram_hold;

   i_pce_core : pce_core
      generic map (
         CD             => G_CD,
         ROM_SDRAM      => G_ROM_SDRAM
      )
      port map (
         clk_sys        => clk_main_i,
         clk_ram        => clk_sdram_i,
         clk_ram_dq     => clk_sdram_dq_i,
         sdram_init     => rst_sdram_i,
         reset          => core_reset,
         pause          => pause_i,
         overscan       => overscan_i,
         border_black   => border_black_i,
         sprites_extra  => sprites_extra_i,
         raw_rgb        => raw_rgb_i,
         audio_boost    => audio_boost_i,
         rom_swap       => rom_swap_i,
         joy_0          => joy_0,
         joy_1          => joy_1,
         six_on         => six_on_i,
         six_auto       => six_auto_i,
         six_active     => six_active,
         turbotap       => turbotap_i,
         bram_addr      => bram_addr,
         bram_data      => bram_data,
         bram_wr        => bram_wr,
         bram_q         => bram_q,
         mb128_ena      => mb128_i,
         mb128_clk      => clk_qnice_i,
         mb128_addr     => mb128_addr,
         mb128_din      => mb128_din,
         mb128_we       => mb128_we,
         mb128_dout     => mb128_dout,
         mb128_written  => mb128_written,
         cd_mode        => cd_mode,
         cd_en          => open,
         cd_comm        => cd_comm,
         cd_comm_send   => cd_comm_send,
         cd_dout_send   => cd_dout_send,
         cd_data_end    => cd_data_end,
         cd_reset       => cd_reset,
         cd_stat        => cd_stat,
         cd_stat_get    => cd_stat_get,
         cd_dout_req    => cd_dout_req,
         cd_data        => cd_data,
         cd_data_wr     => cd_data_wr,
         cd_dm          => cd_dm,
         ioctl_download => ioctl_download_i,
         ioctl_index    => ioctl_index_i,
         ioctl_wr       => ioctl_wr_i,
         ioctl_addr     => ioctl_addr_i,
         ioctl_dout     => ioctl_dout_i,
         ioctl_wait     => ioctl_wait_o,
         eject          => eject_i,
         ce_pix         => vid_ce_pix,
         vid_r          => vid_r,
         vid_g          => vid_g,
         vid_b          => vid_b,
         vid_hs         => vid_hs,
         vid_vs         => vid_vs,
         vid_hblank     => vid_hblank,
         vid_vblank     => vid_vblank,
         audio_l        => audio_l,
         audio_r        => audio_r,
         card_loaded    => open,
         SDRAM_A        => sdram_a_o,
         SDRAM_BA       => sdram_ba_o,
         SDRAM_DQ       => sdram_dq_io,
         SDRAM_DQML     => sdram_dqml_o,
         SDRAM_DQMH     => sdram_dqmh_o,
         SDRAM_nCS      => sdram_cs_n_o,
         SDRAM_nWE      => sdram_we_n_o,
         SDRAM_nRAS     => sdram_ras_n_o,
         SDRAM_nCAS     => sdram_cas_n_o,
         SDRAM_CKE      => sdram_cke_o
      ); -- i_pce_core

   --------------------------------------------------------------------------------------------------
   -- Backup RAM with its file on the SD card (P2B) and the MB128 with its file (P3)
   --------------------------------------------------------------------------------------------------

   i_pce_bram_sd : entity work.pce_bram_sd
      generic map (
         G_QUIET_BITS   => G_BRAM_QUIET_BITS
      )
      port map (
         clk_sys_i      => clk_main_i,
         bram_addr_i    => bram_addr,
         bram_data_i    => bram_data,
         bram_wr_i      => bram_wr,
         bram_q_o       => bram_q,
         hold_o         => bram_hold,
         led_o          => bram_led,
         led_yellow_o   => bram_led_yellow,
         clk_qnice_i    => clk_qnice_i,
         rst_qnice_i    => rst_qnice_i,
         qnice_addr_i   => qnice_bram_addr_i,
         qnice_data_i   => qnice_bram_data_i,
         qnice_data_o   => qnice_bram_data_o,
         qnice_ce_i     => qnice_bram_ce_i,
         qnice_we_i     => qnice_bram_we_i,
         mb_written_i   => mb128_written,
         mb_addr_o      => mb128_addr,
         mb_din_o       => mb128_din,
         mb_we_o        => mb128_we,
         mb_dout_i      => mb128_dout
      ); -- i_pce_bram_sd

   drive_led_o     <= bram_led;

   --------------------------------------------------------------------------------------------------
   -- CD1: cd_link, the CD unit <-> the CD drive of the Shell (pce_cd_link.vhd); its milliseconds
   -- stop while the core is paused (the drive stops with the CD unit)
   --------------------------------------------------------------------------------------------------

   -- V1.0: only with the CD-ROM (G_CD); without it the CD unit sees an idle link (as cd_link before
   -- the first command: no CD mode, no status, no data) and the Shell reads 0
   gen_cd : if G_CD /= 0 generate
   i_pce_cd_link : entity work.pce_cd_link
      port map (
         clk_qnice_i    => clk_qnice_i,
         rst_qnice_i    => rst_qnice_i,
         qnice_addr_i   => qnice_cdl_addr_i,
         qnice_data_i   => qnice_cdl_data_i,
         qnice_data_o   => qnice_cdl_data_o,
         qnice_ce_i     => qnice_cdl_ce_i,
         qnice_we_i     => qnice_cdl_we_i,
         clk_sys_i      => clk_main_i,
         rst_sys_i      => rst_main_i,
         pause_i        => pause_i,
         fast_seek_i    => cd_fast_seek_i,
         cd_mode_o      => cd_mode,
         cd_comm_i      => cd_comm,
         cd_comm_send_i => cd_comm_send,
         cd_dout_send_i => cd_dout_send,
         cd_data_end_i  => cd_data_end,
         cd_reset_i     => cd_reset,
         cd_stat_o      => cd_stat,
         cd_stat_get_o  => cd_stat_get,
         cd_dout_req_o  => cd_dout_req,
         cd_data_o      => cd_data,
         cd_data_wr_o   => cd_data_wr,
         cd_dm_o        => cd_dm
      ); -- i_pce_cd_link
   end generate gen_cd;

   gen_nocd : if G_CD = 0 generate
      cd_mode          <= '0';
      cd_stat          <= (others => '0');
      cd_stat_get      <= '0';
      cd_dout_req      <= '0';
      cd_data          <= (others => '0');
      cd_data_wr       <= '0';
      cd_dm            <= '0';
      qnice_cdl_data_o <= (others => '0');
   end generate gen_nocd;
   drive_led_col_o <= x"FFFF00" when bram_led_yellow = '1' else x"00FF00";

   --------------------------------------------------------------------------------------------------
   -- Video output for the M2M framework
   --
   -- The VCE gives a one clk_main pulse per pixel (clk_main / 8, / 6 or / 4: 256, 336 or 512 pixel
   -- modes) and active high syncs. Everything is registered once; VS changes only together with
   -- the start of HS.
   --
   -- OSM overlay clock enable: the overlay counts columns at a fixed rate while the picture is
   -- active, which sets the OSM's horizontal coordinate space. The VCE shows 2160 clocks per line in
   -- every dot clock mode, so a count every 4th clock gives 540 columns (VGA_DX = 512 used):
   --   * scandoubled (VGA): a line takes 1365 clocks: a count every 2nd clock (phase 1 of a counter
   --     modulo 2, restarted at the end of each hblank of the core; 1365 is odd, so in the second
   --     half of a line the phase is one clock later: the overlay moves by a quarter of a pixel)
   --   * 15 kHz (no scandoubler): a count every 4th clock
   --------------------------------------------------------------------------------------------------

   video_proc : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         video_ce_o     <= vid_ce_pix;
         video_red_o    <= vid_r;
         video_green_o  <= vid_g;
         video_blue_o   <= vid_b;
         video_hblank_o <= vid_hblank;
         video_vblank_o <= vid_vblank;
         if video_hs_o = '0' and vid_hs = '1' then
            video_vs_o <= vid_vs;
         end if;
         video_hs_o     <= vid_hs;

         ovl_hblank_d <= vid_hblank;
         if ovl_hblank_d = '1' and vid_hblank = '0' then
            ovl_phase <= 0;
         elsif ovl_phase = 3 then
            ovl_phase <= 0;
         else
            ovl_phase <= ovl_phase + 1;
         end if;
      end if;
   end process video_proc;

   video_ce_ovl_o <= '1' when video_retro15khz_i = '0' and (ovl_phase = 1 or ovl_phase = 3) else
                     '1' when video_retro15khz_i = '1' and ovl_phase = 1 else
                     '0';

   --------------------------------------------------------------------------------------------------
   -- Audio: PSG through the low-pass filter and the mixer of TurboGrafx16.sv: 16-bit signed stereo
   --------------------------------------------------------------------------------------------------

   -- Stereo Mix (from C16-MEGA65 V2.1 / C64MEGA65): crossfeed between the two channels; every blend is a
   -- weighted average (weights sum to one), clamp16 is a guard only. Registered on the main clock.
   audio_stereo_mix_proc : process (clk_main_i)
      variable l, r   : signed(16 downto 0);
      variable lm, rm : signed(16 downto 0);

      function clamp16(v : signed(16 downto 0)) return signed is
      begin
         if v(16) /= v(15) then
            if v(16) = '0' then
               return to_signed(32767, 16);
            else
               return to_signed(-32768, 16);
            end if;
         end if;
         return v(15 downto 0);
      end function clamp16;
   begin
      if rising_edge(clk_main_i) then
         l := resize(signed(audio_l), 17);
         r := resize(signed(audio_r), 17);
         case audio_stereo_mix_i is
            when "01" =>                                            -- Wide Stereo
               lm := l - shift_right(l, 3) + shift_right(r, 3);
               rm := r - shift_right(r, 3) + shift_right(l, 3);
            when "10" =>                                            -- Narrow Stereo
               lm := l - shift_right(l, 2) + shift_right(r, 2);
               rm := r - shift_right(r, 2) + shift_right(l, 2);
            when "11" =>                                            -- Mono
               lm := shift_right(l, 1) + shift_right(r, 1);
               rm := lm;
            when others =>                                          -- Full Stereo
               lm := l;
               rm := r;
         end case;
         mix_l <= clamp16(lm);
         mix_r <= clamp16(rm);
      end if;
   end process audio_stereo_mix_proc;

   -- Volume (from C16-MEGA65 V2.1 / C64MEGA65): registered, so that the two 16x17 products map to
   -- pipelined DSP48 slices; at 100% (0x8000) bit-transparent, the gain is <= 1.0 and cannot clip.
   audio_volume_proc : process (clk_main_i)
      variable gain   : signed(16 downto 0);
      variable prod_l : signed(32 downto 0);
      variable prod_r : signed(32 downto 0);
   begin
      if rising_edge(clk_main_i) then
         gain          := signed('0' & std_logic_vector(C_VOL_LUT(audio_volume_i)));
         prod_l        := mix_l * gain;
         prod_r        := mix_r * gain;
         audio_left_o  <= prod_l(30 downto 15);
         audio_right_o <= prod_r(30 downto 15);
      end if;
   end process audio_volume_proc;

end architecture synthesis;
