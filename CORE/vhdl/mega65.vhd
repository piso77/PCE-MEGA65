----------------------------------------------------------------------------------
-- PC Engine for MEGA65
--
-- MEGA65 main file that contains the whole machine
--
-- based on VIC20MEGA65 by MJoergen and sy2002 in 2023
-- based on the MiSTer TurboGrafx16 core (MiSTer-devel/TurboGrafx16_MiSTer)
-- port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
   use ieee.std_logic_1164.all;
   use ieee.numeric_std.all;

library work;
   use work.globals.all;
   use work.types_pkg.all;
   use work.video_modes_pkg.all;
   use work.pad_pkg.all;

library xpm;
   use xpm.vcomponents.all;

library unisim;
   use unisim.vcomponents.all;

entity mega65_core is
   generic (
      G_BOARD : string -- Which platform are we running on.
   );
   port (
      --------------------------------------------------------------------------------------------------------
      -- QNICE Clock Domain
      --------------------------------------------------------------------------------------------------------

      -- Get QNICE clock from the framework: for the vdrives as well as for RAMs and ROMs
      qnice_clk_i             : in    std_logic;
      qnice_rst_i             : in    std_logic;

      -- Video and audio mode control
      qnice_dvi_o             : out   std_logic;             -- 0=HDMI (with sound), 1=DVI (no sound)
      qnice_video_mode_o      : out   video_mode_type;       -- Defined in video_modes_pkg.vhd
      qnice_osm_cfg_scaling_o : out   std_logic_vector(8 downto 0);
      qnice_scandoubler_o     : out   std_logic;             -- 0 = no scandoubler, 1 = scandoubler
      qnice_audio_mute_o      : out   std_logic;
      qnice_audio_filter_o    : out   std_logic;
      qnice_zoom_crop_o       : out   std_logic;
      qnice_ascal_mode_o      : out   std_logic_vector(1 downto 0);
      qnice_ascal_polyphase_o : out   std_logic;
      qnice_ascal_triplebuf_o : out   std_logic;
      qnice_retro15khz_o      : out   std_logic;             -- 0 = normal frequency, 1 = retro 15 kHz frequency
      qnice_csync_o           : out   std_logic;             -- 0 = normal HS/VS, 1 = Composite Sync

      -- Flip joystick ports
      qnice_flip_joyports_o   : out   std_logic;

      -- On-Screen-Menu selections
      qnice_osm_control_i     : in    std_logic_vector(511 downto 0);

      -- QNICE general purpose register
      qnice_gp_reg_i          : in    std_logic_vector(255 downto 0);

      -- Core-specific devices
      qnice_dev_id_i          : in    std_logic_vector(15 downto 0);
      qnice_dev_addr_i        : in    std_logic_vector(27 downto 0);
      qnice_dev_data_i        : in    std_logic_vector(15 downto 0);
      qnice_dev_data_o        : out   std_logic_vector(15 downto 0);
      qnice_dev_ce_i          : in    std_logic;
      qnice_dev_we_i          : in    std_logic;
      qnice_dev_wait_o        : out   std_logic;

      --------------------------------------------------------------------------------------------------------
      -- HyperRAM Clock Domain
      --------------------------------------------------------------------------------------------------------

      hr_clk_i                : in    std_logic;
      hr_rst_i                : in    std_logic;
      hr_core_write_o         : out   std_logic;
      hr_core_read_o          : out   std_logic;
      hr_core_address_o       : out   std_logic_vector(31 downto 0);
      hr_core_writedata_o     : out   std_logic_vector(15 downto 0);
      hr_core_byteenable_o    : out   std_logic_vector( 1 downto 0);
      hr_core_burstcount_o    : out   std_logic_vector( 7 downto 0);
      hr_core_readdata_i      : in    std_logic_vector(15 downto 0);
      hr_core_readdatavalid_i : in    std_logic;
      hr_core_waitrequest_i   : in    std_logic;
      hr_high_i               : in    std_logic;             -- Core is too fast
      hr_low_i                : in    std_logic;             -- Core is too slow

      --------------------------------------------------------------------------------------------------------
      -- Video Clock Domain
      --------------------------------------------------------------------------------------------------------

      video_clk_o             : out   std_logic;
      video_rst_o             : out   std_logic;
      video_ce_o              : out   std_logic;
      video_ce_ovl_o          : out   std_logic;
      video_red_o             : out   std_logic_vector(7 downto 0);
      video_green_o           : out   std_logic_vector(7 downto 0);
      video_blue_o            : out   std_logic_vector(7 downto 0);
      video_vs_o              : out   std_logic;
      video_hs_o              : out   std_logic;
      video_hblank_o          : out   std_logic;
      video_vblank_o          : out   std_logic;

      --------------------------------------------------------------------------------------------------------
      -- Core Clock Domain
      --------------------------------------------------------------------------------------------------------

      clk_i                   : in    std_logic;             -- 100 MHz clock

      -- Share clock and reset with the framework
      main_clk_o              : out   std_logic;             -- CORE's clock
      main_rst_o              : out   std_logic;             -- CORE's reset, synchronized

      -- M2M's reset manager provides 2 signals:
      --    m2m:   Reset the whole machine: Core and Framework
      --    core:  Only reset the core
      main_reset_m2m_i        : in    std_logic;
      main_reset_core_i       : in    std_logic;

      main_pause_core_i       : in    std_logic;

      -- On-Screen-Menu selections
      main_osm_control_i      : in    std_logic_vector(511 downto 0);

      -- QNICE general purpose register converted to main clock domain
      main_qnice_gp_reg_i     : in    std_logic_vector(255 downto 0);

      -- Audio output (Signed PCM)
      main_audio_left_o       : out   signed(15 downto 0);
      main_audio_right_o      : out   signed(15 downto 0);

      -- M2M Keyboard interface (incl. power led and drive led)
      main_kb_key_num_i       : in    integer range 0 to 79; -- cycles through all MEGA65 keys
      main_kb_key_pressed_n_i : in    std_logic;             -- low active: debounced feedback: is kb_key_num_i pressed right now?
      main_power_led_o        : out   std_logic;
      main_power_led_col_o    : out   std_logic_vector(23 downto 0);
      main_drive_led_o        : out   std_logic;
      main_drive_led_col_o    : out   std_logic_vector(23 downto 0);

      -- Joysticks and paddles input
      main_joy_1_up_n_i       : in    std_logic;
      main_joy_1_down_n_i     : in    std_logic;
      main_joy_1_left_n_i     : in    std_logic;
      main_joy_1_right_n_i    : in    std_logic;
      main_joy_1_fire_n_i     : in    std_logic;
      main_joy_1_up_n_o       : out   std_logic;
      main_joy_1_down_n_o     : out   std_logic;
      main_joy_1_left_n_o     : out   std_logic;
      main_joy_1_right_n_o    : out   std_logic;
      main_joy_1_fire_n_o     : out   std_logic;
      main_joy_2_up_n_i       : in    std_logic;
      main_joy_2_down_n_i     : in    std_logic;
      main_joy_2_left_n_i     : in    std_logic;
      main_joy_2_right_n_i    : in    std_logic;
      main_joy_2_fire_n_i     : in    std_logic;
      main_joy_2_up_n_o       : out   std_logic;
      main_joy_2_down_n_o     : out   std_logic;
      main_joy_2_left_n_o     : out   std_logic;
      main_joy_2_right_n_o    : out   std_logic;
      main_joy_2_fire_n_o     : out   std_logic;

      main_pot1_x_i           : in    std_logic_vector(7 downto 0);
      main_pot1_y_i           : in    std_logic_vector(7 downto 0);
      main_pot2_x_i           : in    std_logic_vector(7 downto 0);
      main_pot2_y_i           : in    std_logic_vector(7 downto 0);
      main_rtc_i              : in    std_logic_vector(64 downto 0);

      -- CBM-488/IEC serial port
      iec_reset_n_o           : out   std_logic;
      iec_atn_n_o             : out   std_logic;
      iec_clk_en_o            : out   std_logic;
      iec_clk_n_i             : in    std_logic;
      iec_clk_n_o             : out   std_logic;
      iec_data_en_o           : out   std_logic;
      iec_data_n_i            : in    std_logic;
      iec_data_n_o            : out   std_logic;
      iec_srq_en_o            : out   std_logic;
      iec_srq_n_i             : in    std_logic;
      iec_srq_n_o             : out   std_logic;

      -- C64 Expansion Port (aka Cartridge Port)
      cart_en_o               : out   std_logic;             -- Enable port, active high
      cart_phi2_o             : out   std_logic;
      cart_dotclock_o         : out   std_logic;
      cart_dma_i              : in    std_logic;
      cart_reset_oe_o         : out   std_logic;
      cart_reset_i            : in    std_logic;
      cart_reset_o            : out   std_logic;
      cart_game_oe_o          : out   std_logic;
      cart_game_i             : in    std_logic;
      cart_game_o             : out   std_logic;
      cart_exrom_oe_o         : out   std_logic;
      cart_exrom_i            : in    std_logic;
      cart_exrom_o            : out   std_logic;
      cart_nmi_oe_o           : out   std_logic;
      cart_nmi_i              : in    std_logic;
      cart_nmi_o              : out   std_logic;
      cart_irq_oe_o           : out   std_logic;
      cart_irq_i              : in    std_logic;
      cart_irq_o              : out   std_logic;
      cart_roml_oe_o          : out   std_logic;
      cart_roml_i             : in    std_logic;
      cart_roml_o             : out   std_logic;
      cart_romh_oe_o          : out   std_logic;
      cart_romh_i             : in    std_logic;
      cart_romh_o             : out   std_logic;
      cart_ctrl_oe_o          : out   std_logic;             -- 0 : tristate (i.e. input), 1 : output
      cart_ba_i               : in    std_logic;
      cart_rw_i               : in    std_logic;
      cart_io1_i              : in    std_logic;
      cart_io2_i              : in    std_logic;
      cart_ba_o               : out   std_logic;
      cart_rw_o               : out   std_logic;
      cart_io1_o              : out   std_logic;
      cart_io2_o              : out   std_logic;
      cart_addr_oe_o          : out   std_logic;             -- 0 : tristate (i.e. input), 1 : output
      cart_a_i                : in    unsigned(15 downto 0);
      cart_a_o                : out   unsigned(15 downto 0);
      cart_data_oe_o          : out   std_logic;             -- 0 : tristate (i.e. input), 1 : output
      cart_d_i                : in    unsigned( 7 downto 0);
      cart_d_o                : out   unsigned( 7 downto 0);

      -- P2: the R6 SDRAM (IS42S16320F, 32M x 16; routed here by M2M/vhdl/top_mega65-r6.vhd):
      -- the HuCard ROM
      sdram_clk_o             : out   std_logic;
      sdram_cke_o             : out   std_logic;
      sdram_ras_n_o           : out   std_logic;
      sdram_cas_n_o           : out   std_logic;
      sdram_we_n_o            : out   std_logic;
      sdram_cs_n_o            : out   std_logic;
      sdram_ba_o              : out   std_logic_vector(1 downto 0);
      sdram_a_o               : out   std_logic_vector(12 downto 0);
      sdram_dqml_o            : out   std_logic;
      sdram_dqmh_o            : out   std_logic;
      sdram_dq_io             : inout std_logic_vector(15 downto 0)
   );
end entity mega65_core;


architecture synthesis of mega65_core is

   ---------------------------------------------------------------------------------------------
   -- Clocks and active high reset signals for each clock domain
   ---------------------------------------------------------------------------------------------

   signal   sys_clk  : std_logic;
   signal   sys_rst  : std_logic;

   -- P2: the SDRAM controller clock (2 x sys_clk, rising edges aligned) and its reset, the chip
   -- clock (to the pin through i_sdram_clk) and the read data clock (clk.vhd)
   signal   sdram_clk      : std_logic;
   signal   sdram_rst      : std_logic;
   signal   sdram_chip_clk : std_logic;
   signal   sdram_dq_clk   : std_logic;

   -- V1.0: where the HuCard goes. The R3 board (R3 and R3A) has no SDRAM: 512 KB of BRAM
   -- (ROM_SDRAM 0 of pce_core.sv, the path of P1; its top leaves the sdram_* ports open and
   -- CORE-R3.xpr has no SDRAM constraints); every other board: the SDRAM, up to 2.5 MB. The Shell
   -- reads the limit from the core (C_DEV_PCE_HCMAX below).
   function rom_sdram(board : string) return natural is
   begin
      if board = "MEGA65_R3" then
         return 0;
      end if;
      return 1;
   end function rom_sdram;

   -- the high word of the size of the largest HuCard, without the header of a copier: 2.5 MB
   -- (Street Fighter II) in the SDRAM, 512 KB in the BRAM; the Shell takes exactly this size, or
   -- 512 bytes more (the header), or less
   function hucard_max_hi(sdram : natural) return std_logic_vector is
   begin
      if sdram = 0 then
         return x"0008";
      end if;
      return x"0028";
   end function hucard_max_hi;

   constant C_ROM_SDRAM    : natural := rom_sdram(G_BOARD);

   -- V1.0: the CD-ROM (CD1: the CD unit, cd_link, the System Card device) only with C_PCE_CD of
   -- globals.vhd (V1.0: false, HuCards only) and the SDRAM (the CD RAM)
   constant C_CD           : boolean := C_PCE_CD and C_ROM_SDRAM = 1;

   ---------------------------------------------------------------------------------------------
   -- qnice_clk
   ---------------------------------------------------------------------------------------------

   -- OSM selections within qnice_osm_control_i and main_osm_control_i: the flat line numbers of
   -- OPTM_ITEMS in config.vhd (CORE/m2m-rom/tests/pce_menu_check.py checks them against config.vhd).
   -- P2B: line 4 " Backup RAM:%s" (a drive mount line: no bit used here), " 6-button pad" and
   -- " Turbo Tap" are new. P3: " 6-button pad: %s" is a submenu (Off / Auto / On). P3B: the
   -- submenu " Controls" in its place, with the submenus " Sticks" (the stick types, the lists of
   -- the stick buttons, 6-button pad, Turbo Tap, Flip joystick ports) and " Keys" (the key of
   -- each button of pad 1). V1.0: without P3's lines " CD-ROM:%s" and " CD fast seek" every line
   -- after " SuperGrafx:%s" is one lower than in P3B: " Backup RAM:%s" line 4, " Controls" line
   -- 20, " Sticks" line 23, " Keys" line 135
   constant C_MENU_OVERSCAN                  : natural := 7;
   constant C_MENU_BORDER_BLACK              : natural := 8;
   constant C_MENU_SPRITES                   : natural := 9;
   constant C_MENU_RAW_RGB                   : natural := 10;
   constant C_MENU_BOOST_NO                  : natural := 14;
   constant C_MENU_BOOST_2X                  : natural := 15;
   constant C_MENU_BOOST_4X                  : natural := 16;
   constant C_MENU_ROM_SWAP                  : natural := 19;
   constant C_MENU_PAD1_1BTN                 : natural := 29;   -- P3B: 6 stick types of port 1 (STICK_* of pad_pkg.vhd)
   constant C_MENU_PAD2_1BTN                 : natural := 40;   -- and of port 2
   constant C_MENU_MAP_FIRE_I                : natural := 52;   -- 9 lines: I, II, III, IV, V, VI, Select, Run, Nothing
   constant C_MENU_MAP_B2_I                  : natural := 66;
   constant C_MENU_MAP_B3_I                  : natural := 80;
   constant C_MENU_MAP_SELECT_I              : natural := 94;
   constant C_MENU_MAP_START_I               : natural := 108;
   constant C_MENU_SIX_OFF                   : natural := 123;  -- P3: the submenu "6-button pad" (P3B: in Sticks)
   constant C_MENU_SIX_AUTO                  : natural := 124;
   constant C_MENU_SIX_ON                    : natural := 125;
   constant C_MENU_TURBOTAP                  : natural := 128;
   constant C_MENU_FLIP_JOYS                 : natural := 129;  -- P3B: flipped here, after the stick decoders
   constant C_MENU_PAD_TEST                  : natural := 131;  -- P3B: "Test the sticks": the Shell only (m2m-rom.asm)
   constant C_MENU_DEF_STICKS                : natural := 132;  -- P3B: "Default sticks": the Shell only
   constant C_MENU_KEY_I_FOL                 : natural := 141;  -- P3B: 14 lines: the key of the 6-button protocol, then
   constant C_MENU_KEY_II_FOL                : natural := 160;  -- the 13 keys Z X C V A S D Q W 1 2 Space Return
   constant C_MENU_KEY_III_Z                 : natural := 179;  -- 13 lines: the 13 keys
   constant C_MENU_KEY_IV_Z                  : natural := 197;
   constant C_MENU_KEY_V_Z                   : natural := 215;
   constant C_MENU_KEY_VI_Z                  : natural := 233;
   constant C_MENU_KEY_SELECT_Z              : natural := 251;
   constant C_MENU_KEY_RUN_Z                 : natural := 269;
   constant C_MENU_DEF_KEYS                  : natural := 285;  -- P3B: "Default keys": the Shell only
   constant C_MENU_MB128                     : natural := 290;  -- P3
   constant C_MENU_PAUSE                     : natural := 291;
   constant C_MENU_VOLUME_100                : natural := 295;
   constant C_MENU_STEREO_MIX_FULL           : natural := 310;
   constant C_MENU_STEREO_MIX_WIDE           : natural := 311;
   constant C_MENU_STEREO_MIX_NARROW         : natural := 312;
   constant C_MENU_STEREO_MIX_MONO           : natural := 313;
   constant C_MENU_HDMI_16_9_50              : natural := 321;
   constant C_MENU_HDMI_16_9_60              : natural := 322;
   constant C_MENU_HDMI_4_3_50               : natural := 323;
   constant C_MENU_HDMI_5_4_50               : natural := 324;
   constant C_MENU_HDMI_640_60               : natural := 325;
   constant C_MENU_HDMI_720_5994             : natural := 326;
   constant C_MENU_HDMI_800_60               : natural := 327;
   constant C_MENU_HDMI_FF                   : natural := 329;
   constant C_MENU_HDMI_DVI                  : natural := 330;
   constant C_MENU_HDMI_FLT_NO_FILTER        : natural := 334;
   constant C_MENU_HDMI_FLT_SHARP            : natural := 335;
   constant C_MENU_HDMI_FLT_BICUBIC          : natural := 336;
   constant C_MENU_HDMI_FLT_SMOOTH           : natural := 337;
   constant C_MENU_HDMI_FLT_LANCZOS          : natural := 338;
   constant C_MENU_HDMI_FLT_SCANLINES        : natural := 339;
   constant C_MENU_HDMI_FLT_CRT_SVIDEO       : natural := 340;
   constant C_MENU_HDMI_FLT_CRT_COMPOSITE    : natural := 341;
   constant C_MENU_VGA_STD                   : natural := 349;
   constant C_MENU_VGA_15KHZHSVS             : natural := 353;
   constant C_MENU_VGA_15KHZCS               : natural := 354;
   subtype  C_MENU_VOLUME is natural range 305 downto 295;  -- " 100%" (C_MENU_VOLUME_100) downto " 0%", 10% steps
   subtype  c_menu_osm_scaling is natural range 368 downto 360;  -- menu lines " 50%" downto " 100%"

   -- Volume, Stereo Mix (applied in main.vhd), Master Audio Boost: held like the menu
   signal   main_volume      : natural range 0 to 20 := 20;           -- 0 = 0% (mute) .. 20 = 100%, 5% each
   signal   main_stereo_mix  : std_logic_vector(1 downto 0) := "00";  -- 00 = Full Stereo .. 11 = Mono
   signal   main_boost       : std_logic_vector(1 downto 0) := "00";  -- 00 = No, 01 = 2x, 10 = 4x

   -- HuCard loader (pce_load.vhd) and HDMI filter coefficients
   signal   qnice_vfilters_data : std_logic_vector(15 downto 0);
   signal   qnice_load_sel      : std_logic;
   signal   qnice_load_dev      : natural range 0 to 2;
   signal   qnice_load_data     : std_logic_vector(15 downto 0);
   signal   qnice_load_wait     : std_logic;
   signal   main_download       : std_logic;
   signal   main_index          : std_logic_vector(7 downto 0);
   signal   main_file_ext       : std_logic_vector(31 downto 0);
   signal   main_wr             : std_logic;
   signal   main_addr           : std_logic_vector(24 downto 0);
   signal   main_dout           : std_logic_vector(7 downto 0);
   signal   main_wait           : std_logic;
   signal   main_eject          : std_logic;

   -- P2B: the backup RAM file: vdrives.vhd (in main.vhd: pce_bram_sd.vhd) and its mount buffer
   signal   qnice_bram_sel      : std_logic;
   signal   qnice_bram_data     : std_logic_vector(15 downto 0);
   signal   qnice_cdl_sel       : std_logic;                       -- CD1: cd_link
   signal   qnice_cdl_data      : std_logic_vector(15 downto 0);
   signal   qnice_mount_we      : std_logic;
   signal   qnice_mount_data    : std_logic_vector(7 downto 0);
   -- P3: the mount buffer of the MB128 file (drive 1)
   signal   qnice_mb_mount_we   : std_logic;
   signal   qnice_mb_mount_data : std_logic_vector(7 downto 0);

   -- P3B: the sticks (padkit, vhdl/padkit): a decoder per port, the lists of the Sticks and Keys
   -- submenus, the register of the stick test screen (C_DEV_PCE_PAD)
   type     t_btn_list is array (0 to 4) of natural range 0 to 8;
   type     t_key_list is array (0 to 7) of natural range 0 to 13;
   signal   main_pad1_type      : natural range 0 to 5 := 1;     -- STICK_* (1 = 2 btn C64, the default)
   signal   main_pad2_type      : natural range 0 to 5 := 1;
   signal   main_btn_list       : t_btn_list := (0, 1, 7, 6, 7);  -- Fire, B2, B3, Select, Start: I, II, Run,
                                                                  -- Select, Run (0-5 I-VI, 6 Select, 7 Run, 8 nothing)
   signal   main_key_list       : t_key_list := (0, 0, 0, 4, 5, 6, 11, 12);  -- the selected line of the Keys
                                                                  -- lists of I, II, III, IV, V, VI, Select, Run
   signal   main_btn_map        : std_logic_vector(19 downto 0);
   signal   main_key_map        : std_logic_vector(31 downto 0);
   signal   main_pad1           : std_logic_vector(PAD_BITS - 1 downto 0);
   signal   main_pad2           : std_logic_vector(PAD_BITS - 1 downto 0);
   signal   main_pad1_on        : std_logic_vector(PAD_BITS - 1 downto 0);   -- the gate of the port
   signal   main_pad2_on        : std_logic_vector(PAD_BITS - 1 downto 0);
   signal   main_pad1_pce       : std_logic_vector(PAD_BITS - 1 downto 0);   -- pad 1 and 2 of the PC Engine
   signal   main_pad2_pce       : std_logic_vector(PAD_BITS - 1 downto 0);
   signal   main_pad1_raw9      : std_logic_vector(7 downto 0);
   signal   main_pad1_raw5      : std_logic_vector(7 downto 0);
   signal   main_pad2_raw9      : std_logic_vector(7 downto 0);
   signal   main_pad2_raw5      : std_logic_vector(7 downto 0);
   signal   main_pad1_class9    : std_logic_vector(1 downto 0);
   signal   main_pad1_class5    : std_logic_vector(1 downto 0);
   signal   main_pad2_class9    : std_logic_vector(1 downto 0);
   signal   main_pad2_class5    : std_logic_vector(1 downto 0);
   signal   main_pad1_ignored9  : std_logic;
   signal   main_pad1_ignored5  : std_logic;
   signal   main_pad2_ignored9  : std_logic;
   signal   main_pad2_ignored5  : std_logic;
   signal   main_pad_test_on    : std_logic;
   signal   main_pad_keys       : std_logic_vector(11 downto 0);  -- the keys word of main.vhd
   signal   main_pad_joy1_on    : std_logic;
   signal   main_pad_joy2_on    : std_logic;
   signal   main_six_active     : std_logic;                      -- pce_core: the 6-button protocol is on
   signal   qnice_six_active    : std_logic;
   signal   qnice_sel_pad       : std_logic;
   signal   qnice_pad_data      : std_logic_vector(15 downto 0);

begin

   clk_inst : entity work.clk
      port map (
         sys_clk_i        => clk_i,
         sys_clk_o        => sys_clk,
         sys_rst_o        => sys_rst,
         sdram_clk_o      => sdram_clk,
         sdram_rst_o      => sdram_rst,
         sdram_chip_clk_o => sdram_chip_clk,
         sdram_dq_clk_o   => sdram_dq_clk
      ); -- clk_inst

   -- The SDRAM chip clock leaves through an ODDR in the IOB, as a copy of sdram_chip_clk
   -- (200.455 degrees after sdram_clk), as in MSX-MEGA65. CORE/CORE.xdc defines the clock on the
   -- pin (sdram_clk_pin) and the timing of the other SDRAM pins against it.
   i_sdram_clk : ODDR
      generic map (
         DDR_CLK_EDGE => "SAME_EDGE",
         INIT         => '0',
         SRTYPE       => "SYNC"
      )
      port map (
         Q  => sdram_clk_o,
         C  => sdram_chip_clk,
         CE => '1',
         D1 => '1',
         D2 => '0',
         R  => '0',
         S  => '0'
      ); -- i_sdram_clk

   main_clk_o           <= sys_clk;
   main_rst_o           <= sys_rst;
   video_clk_o          <= sys_clk;
   video_rst_o          <= sys_rst;

   -- The PC Engine core does not use the expansion port, the IEC bus nor the HyperRAM (P1)
   cart_ctrl_oe_o       <= '0';
   cart_addr_oe_o       <= '0';
   cart_data_oe_o       <= '0';
   cart_en_o            <= '1';
   cart_reset_oe_o      <= '0';
   cart_game_oe_o       <= '0';
   cart_exrom_oe_o      <= '0';
   cart_nmi_oe_o        <= '0';
   cart_irq_oe_o        <= '0';
   cart_roml_oe_o       <= '0';
   cart_romh_oe_o       <= '0';
   cart_phi2_o          <= '0';
   cart_reset_o         <= '1';
   cart_dotclock_o      <= '0';
   cart_game_o          <= '1';
   cart_exrom_o         <= '1';
   cart_nmi_o           <= '1';
   cart_irq_o           <= '1';
   cart_roml_o          <= '0';
   cart_romh_o          <= '0';
   cart_ba_o            <= '0';
   cart_rw_o            <= '0';
   cart_io1_o           <= '0';
   cart_io2_o           <= '0';
   cart_a_o             <= (others => '0');
   cart_d_o             <= (others => '0');

   main_power_led_o     <= '1';
   main_power_led_col_o <= x"0000FF" when main_reset_m2m_i else
                           x"FF0000" when main_reset_core_i else
                           x"00FF00";
   -- the drive LED (main.vhd): green while a backup RAM file loads, yellow until it is saved

   iec_reset_n_o        <= '1';
   iec_atn_n_o          <= '1';
   iec_clk_en_o         <= '0';
   iec_clk_n_o          <= '1';
   iec_data_en_o        <= '0';
   iec_data_n_o         <= '1';
   iec_srq_en_o         <= '0';
   iec_srq_n_o          <= '1';

   hr_core_write_o      <= '0';
   hr_core_read_o       <= '0';
   hr_core_address_o    <= (others => '0');
   hr_core_writedata_o  <= (others => '0');
   hr_core_byteenable_o <= (others => '0');
   hr_core_burstcount_o <= (others => '0');

   main_inst : entity work.main
      generic map (
         G_CD                   => boolean'pos(C_CD),           -- V1.0: 0, no CD-ROM
         G_ROM_SDRAM            => C_ROM_SDRAM                  -- V1.0: R3 0 (BRAM), else 1
      )
      port map (
         clk_main_i             => sys_clk,
         rst_main_i             => sys_rst,
         clk_sdram_i            => sdram_clk,
         clk_sdram_dq_i         => sdram_dq_clk,
         rst_sdram_i            => sdram_rst,
         reset_soft_i           => main_reset_core_i,
         reset_hard_i           => main_reset_m2m_i,
         -- the menu pauses the core only if "Pause when menu open" is on
         pause_i                => main_pause_core_i and main_osm_control_i(C_MENU_PAUSE),
         video_retro15khz_i     => main_osm_control_i(C_MENU_VGA_15KHZHSVS) or main_osm_control_i(C_MENU_VGA_15KHZCS),
         overscan_i             => main_osm_control_i(C_MENU_OVERSCAN),
         border_black_i         => main_osm_control_i(C_MENU_BORDER_BLACK),
         sprites_extra_i        => main_osm_control_i(C_MENU_SPRITES),
         raw_rgb_i              => main_osm_control_i(C_MENU_RAW_RGB),
         audio_boost_i          => main_boost,
         rom_swap_i             => main_osm_control_i(C_MENU_ROM_SWAP),
         six_on_i               => main_osm_control_i(C_MENU_SIX_ON),
         six_auto_i             => main_osm_control_i(C_MENU_SIX_AUTO),
         turbotap_i             => main_osm_control_i(C_MENU_TURBOTAP),
         mb128_i                => main_osm_control_i(C_MENU_MB128),
         kb_key_num_i           => main_kb_key_num_i,
         kb_key_pressed_n_i     => main_kb_key_pressed_n_i,
         -- P3B: the sticks as virtual pads and the Sticks and Keys lists (see "Sticks" below)
         pad_1_i                => main_pad1_pce,
         pad_2_i                => main_pad2_pce,
         pad_btn_map_i          => main_btn_map,
         pad_key_map_i          => main_key_map,
         pad_test_on_i          => main_pad_test_on,
         pad_keys_o             => main_pad_keys,
         six_active_o           => main_six_active,
         joy_1_up_n_o           => main_joy_1_up_n_o,
         joy_1_down_n_o         => main_joy_1_down_n_o,
         joy_1_left_n_o         => main_joy_1_left_n_o,
         joy_1_right_n_o        => main_joy_1_right_n_o,
         joy_1_fire_n_o         => main_joy_1_fire_n_o,
         joy_2_up_n_o           => main_joy_2_up_n_o,
         joy_2_down_n_o         => main_joy_2_down_n_o,
         joy_2_left_n_o         => main_joy_2_left_n_o,
         joy_2_right_n_o        => main_joy_2_right_n_o,
         joy_2_fire_n_o         => main_joy_2_fire_n_o,
         video_ce_o             => video_ce_o,
         video_ce_ovl_o         => video_ce_ovl_o,
         video_red_o            => video_red_o,
         video_green_o          => video_green_o,
         video_blue_o           => video_blue_o,
         video_vs_o             => video_vs_o,
         video_hs_o             => video_hs_o,
         video_hblank_o         => video_hblank_o,
         video_vblank_o         => video_vblank_o,
         audio_left_o           => main_audio_left_o,
         audio_right_o          => main_audio_right_o,
         audio_volume_i         => main_volume,
         audio_stereo_mix_i     => main_stereo_mix,
         ioctl_download_i       => main_download,
         ioctl_index_i          => main_index,
         ioctl_wr_i             => main_wr,
         ioctl_addr_i           => main_addr,
         ioctl_dout_i           => main_dout,
         ioctl_wait_o           => main_wait,
         eject_i                => main_eject,
         -- P2B: the backup RAM file (C_DEV_PCE_VDRIVES)
         clk_qnice_i            => qnice_clk_i,
         rst_qnice_i            => qnice_rst_i,
         qnice_bram_addr_i      => qnice_dev_addr_i,
         qnice_bram_data_i      => qnice_dev_data_i,
         qnice_bram_data_o      => qnice_bram_data,
         qnice_bram_ce_i        => qnice_dev_ce_i and qnice_bram_sel,
         qnice_bram_we_i        => qnice_dev_we_i and qnice_bram_sel,
         -- CD1: cd_link (C_DEV_PCE_CDLINK; V1.0: not built, qnice_cdl_sel stays 0)
         qnice_cdl_addr_i       => qnice_dev_addr_i,
         qnice_cdl_data_i       => qnice_dev_data_i,
         qnice_cdl_data_o       => qnice_cdl_data,
         qnice_cdl_ce_i         => qnice_dev_ce_i and qnice_cdl_sel,
         qnice_cdl_we_i         => qnice_dev_we_i and qnice_cdl_sel,
         cd_fast_seek_i         => '0',                      -- CD1: the menu line "CD fast seek" (V1.1:
                                                             -- main_osm_control_i(C_MENU_CD_FAST))
         drive_led_o            => main_drive_led_o,
         drive_led_col_o        => main_drive_led_col_o,
         -- P2: the SDRAM pins (the chip clock is i_sdram_clk above)
         sdram_cke_o            => sdram_cke_o,
         sdram_cs_n_o           => sdram_cs_n_o,
         sdram_ras_n_o          => sdram_ras_n_o,
         sdram_cas_n_o          => sdram_cas_n_o,
         sdram_we_n_o           => sdram_we_n_o,
         sdram_ba_o             => sdram_ba_o,
         sdram_a_o              => sdram_a_o,
         sdram_dqml_o           => sdram_dqml_o,
         sdram_dqmh_o           => sdram_dqmh_o,
         sdram_dq_io            => sdram_dq_io
      ); -- main_inst

   -- HuCard loader: one CRT/ROM device per menu line (C_DEV_PCE_* in globals.vhd)
   pce_load_inst : entity work.pce_load
      port map (
         qnice_clk_i     => qnice_clk_i,
         qnice_rst_i     => qnice_rst_i,
         qnice_dev_i     => qnice_load_dev,
         qnice_addr_i    => qnice_dev_addr_i,
         qnice_data_i    => qnice_dev_data_i,
         qnice_ce_i      => qnice_dev_ce_i and qnice_load_sel,
         qnice_we_i      => qnice_dev_we_i,
         qnice_data_o    => qnice_load_data,
         qnice_wait_o    => qnice_load_wait,
         main_clk_i      => sys_clk,
         main_rst_i      => sys_rst,
         main_download_o => main_download,
         main_index_o    => main_index,
         main_file_ext_o => main_file_ext,
         main_wr_o       => main_wr,
         main_addr_o     => main_addr,
         main_dout_o     => main_dout,
         main_wait_i     => main_wait,
         main_eject_o    => main_eject
      ); -- pce_load_inst

   ---------------------------------------------------------------------------------------------
   -- Sticks (P3B, padkit in vhdl/padkit; README of padkit; as the Lynx core): one decoder per
   -- joystick port makes a virtual pad (d-pad, Fire, B2, B3, Select, Start) of the debounced
   -- lines and of the paddle pins 9 and 5 (buttons 2 and 3), for the stick type of the port in
   -- the Sticks submenu. main.vhd maps the pads (both ports the same lists) and the keys to the
   -- buttons of the PC Engine pads with the lists of the Sticks and Keys submenus. The framework
   -- gates the lines of a port with the joystick bit of its CSR (off while the menu is open) but
   -- never the paddle pins: the Shell copies the CSR into the register of the test screen in
   -- every HANDLE_IO (PT_CORE_IO), and a pad reaches the PC Engine only while the bit of its port
   -- is on and the stick test screen is closed. "Flip joystick ports" swaps the two pads after
   -- the decoders (the framework flips nothing: qnice_flip_joyports_o is 0), so that the stick
   -- type of a port stays with the stick in that port, and the test screen shows the ports as
   -- they are.
   ---------------------------------------------------------------------------------------------

   pad1_inst : entity work.pad_decoder
      generic map (
         G_CLK_HZ    => CORE_CLK_SPEED
      )
      port map (
         clk_i       => sys_clk,
         reset_i     => sys_rst,
         up_n_i      => main_joy_1_up_n_i,
         down_n_i    => main_joy_1_down_n_i,
         left_n_i    => main_joy_1_left_n_i,
         right_n_i   => main_joy_1_right_n_i,
         fire_n_i    => main_joy_1_fire_n_i,
         pot9_i      => main_pot1_x_i,
         pot5_i      => main_pot1_y_i,
         type_i      => std_logic_vector(to_unsigned(main_pad1_type, 3)),
         pad_o       => main_pad1,
         raw9_o      => main_pad1_raw9,
         raw5_o      => main_pad1_raw5,
         class9_o    => main_pad1_class9,
         class5_o    => main_pad1_class5,
         ignored9_o  => main_pad1_ignored9,
         ignored5_o  => main_pad1_ignored5
      ); -- pad1_inst

   pad2_inst : entity work.pad_decoder
      generic map (
         G_CLK_HZ    => CORE_CLK_SPEED
      )
      port map (
         clk_i       => sys_clk,
         reset_i     => sys_rst,
         up_n_i      => main_joy_2_up_n_i,
         down_n_i    => main_joy_2_down_n_i,
         left_n_i    => main_joy_2_left_n_i,
         right_n_i   => main_joy_2_right_n_i,
         fire_n_i    => main_joy_2_fire_n_i,
         pot9_i      => main_pot2_x_i,
         pot5_i      => main_pot2_y_i,
         type_i      => std_logic_vector(to_unsigned(main_pad2_type, 3)),
         pad_o       => main_pad2,
         raw9_o      => main_pad2_raw9,
         raw5_o      => main_pad2_raw5,
         class9_o    => main_pad2_class9,
         class5_o    => main_pad2_class5,
         ignored9_o  => main_pad2_ignored9,
         ignored5_o  => main_pad2_ignored5
      ); -- pad2_inst

   -- The lists of the Sticks and Keys submenus (radio_hold: held while the Shell moves a selection)
   pad_lists_proc : process (sys_clk)
   begin
      if rising_edge(sys_clk) then
         main_pad1_type   <= radio_hold(main_osm_control_i, C_MENU_PAD1_1BTN,     6, main_pad1_type);
         main_pad2_type   <= radio_hold(main_osm_control_i, C_MENU_PAD2_1BTN,     6, main_pad2_type);
         main_btn_list(0) <= radio_hold(main_osm_control_i, C_MENU_MAP_FIRE_I,    9, main_btn_list(0));
         main_btn_list(1) <= radio_hold(main_osm_control_i, C_MENU_MAP_B2_I,      9, main_btn_list(1));
         main_btn_list(2) <= radio_hold(main_osm_control_i, C_MENU_MAP_B3_I,      9, main_btn_list(2));
         main_btn_list(3) <= radio_hold(main_osm_control_i, C_MENU_MAP_SELECT_I,  9, main_btn_list(3));
         main_btn_list(4) <= radio_hold(main_osm_control_i, C_MENU_MAP_START_I,   9, main_btn_list(4));
         main_key_list(0) <= radio_hold(main_osm_control_i, C_MENU_KEY_I_FOL,    14, main_key_list(0));
         main_key_list(1) <= radio_hold(main_osm_control_i, C_MENU_KEY_II_FOL,   14, main_key_list(1));
         main_key_list(2) <= radio_hold(main_osm_control_i, C_MENU_KEY_III_Z,    13, main_key_list(2));
         main_key_list(3) <= radio_hold(main_osm_control_i, C_MENU_KEY_IV_Z,     13, main_key_list(3));
         main_key_list(4) <= radio_hold(main_osm_control_i, C_MENU_KEY_V_Z,      13, main_key_list(4));
         main_key_list(5) <= radio_hold(main_osm_control_i, C_MENU_KEY_VI_Z,     13, main_key_list(5));
         main_key_list(6) <= radio_hold(main_osm_control_i, C_MENU_KEY_SELECT_Z, 13, main_key_list(6));
         main_key_list(7) <= radio_hold(main_osm_control_i, C_MENU_KEY_RUN_Z,    13, main_key_list(7));
      end if;
   end process pad_lists_proc;

   -- The maps for main.vhd, 4 bits per entry: the PC Engine button of Fire, B2, B3, Select, Start
   -- (0-5 I-VI, 6 Select, 7 Run, 8 nothing) and the key of I, II, III, IV, V, VI, Select, Run (0-12
   -- the keys of the lists, C_KEYS of main.vhd; 13: the key of the 6-button protocol, the first
   -- line of the lists of I and II)
   pad_btn_gen : for i in 0 to 4 generate
      main_btn_map(4 * i + 3 downto 4 * i) <= std_logic_vector(to_unsigned(main_btn_list(i), 4));
   end generate pad_btn_gen;

   pad_key_fol_gen : for i in 0 to 1 generate
      main_key_map(4 * i + 3 downto 4 * i) <= x"D" when main_key_list(i) = 0 else
                                              std_logic_vector(to_unsigned(main_key_list(i) - 1, 4));
   end generate pad_key_fol_gen;

   pad_key_gen : for i in 2 to 7 generate
      main_key_map(4 * i + 3 downto 4 * i) <= std_logic_vector(to_unsigned(main_key_list(i), 4));
   end generate pad_key_gen;

   -- To the PC Engine only while the framework has the port on and the stick test screen is
   -- closed; then "Flip joystick ports"
   main_pad1_on  <= main_pad1 when main_pad_joy1_on = '1' and main_pad_test_on = '0' else (others => '0');
   main_pad2_on  <= main_pad2 when main_pad_joy2_on = '1' and main_pad_test_on = '0' else (others => '0');
   main_pad1_pce <= main_pad2_on when main_osm_control_i(C_MENU_FLIP_JOYS) = '1' else main_pad1_on;
   main_pad2_pce <= main_pad1_on when main_osm_control_i(C_MENU_FLIP_JOYS) = '1' else main_pad2_on;

   -- The register of the stick test screen (QNICE device C_DEV_PCE_PAD, the Shell: stick_test.asm);
   -- register 8: the cursor keys in bits 3:0, the keys of I, II, III, IV, V, VI, Select and Run in
   -- bits 4-11 (the order of the Keys menu and of PT_KEYLISTS), bits 15:12 0
   pad_register_inst : entity work.pad_register
      port map (
         main_clk_i     => sys_clk,
         main_stat1_i   => pad_stat_word(main_pad1, main_pad1_class9, main_pad1_class5,
                                         main_pad1_ignored9, main_pad1_ignored5),
         main_raw1_i    => main_pad1_raw5 & main_pad1_raw9,
         main_type1_i   => std_logic_vector(to_unsigned(main_pad1_type, 3)),
         main_stat2_i   => pad_stat_word(main_pad2, main_pad2_class9, main_pad2_class5,
                                         main_pad2_ignored9, main_pad2_ignored5),
         main_raw2_i    => main_pad2_raw5 & main_pad2_raw9,
         main_type2_i   => std_logic_vector(to_unsigned(main_pad2_type, 3)),
         main_keys_i    => x"0" & main_pad_keys,
         main_test_on_o => main_pad_test_on,
         main_joy1_on_o => main_pad_joy1_on,
         main_joy2_on_o => main_pad_joy2_on,
         qnice_clk_i    => qnice_clk_i,
         qnice_rst_i    => qnice_rst_i,
         qnice_sel_i    => qnice_sel_pad,
         qnice_addr_i   => qnice_dev_addr_i,
         qnice_data_i   => qnice_dev_data_i,
         qnice_ce_i     => qnice_dev_ce_i,
         qnice_we_i     => qnice_dev_we_i,
         qnice_data_o   => qnice_pad_data
      ); -- pad_register_inst

   -- The 6-button protocol of the core for the Shell (C_DEV_PCE_PADMODE): the stick test screen
   -- shows the key of a "follow" line of the Keys lists (I: C or X, II: X or Z)
   i_cdc_six : xpm_cdc_single
      generic map (
         DEST_SYNC_FF   => 2,
         SRC_INPUT_REG  => 1
      )
      port map (
         src_clk  => sys_clk,
         src_in   => main_six_active,
         dest_clk => qnice_clk_i,
         dest_out => qnice_six_active
      ); -- i_cdc_six

   -- Menu selections in the core clock domain (main_osm_control_i is already synchronized):
   -- radio groups are held like the Shell holds them, one bit is always set
   menu_decode_proc : process (sys_clk)
   begin
      if rising_edge(sys_clk) then
         for b in C_MENU_VOLUME'low to C_MENU_VOLUME'high loop
            if main_osm_control_i(b) = '1' then
               main_volume <= 2 * (C_MENU_VOLUME'high - b);  -- " 100%" -> 20 .. " 0%" -> 0
            end if;
         end loop;

         if main_osm_control_i(C_MENU_STEREO_MIX_WIDE) = '1' then
            main_stereo_mix <= "01";
         elsif main_osm_control_i(C_MENU_STEREO_MIX_NARROW) = '1' then
            main_stereo_mix <= "10";
         elsif main_osm_control_i(C_MENU_STEREO_MIX_MONO) = '1' then
            main_stereo_mix <= "11";
         elsif main_osm_control_i(C_MENU_STEREO_MIX_FULL) = '1' then
            main_stereo_mix <= "00";
         end if;

         if main_osm_control_i(C_MENU_BOOST_2X) = '1' then
            main_boost <= "01";
         elsif main_osm_control_i(C_MENU_BOOST_4X) = '1' then
            main_boost <= "10";
         elsif main_osm_control_i(C_MENU_BOOST_NO) = '1' then
            main_boost <= "00";
         end if;
      end if;
   end process menu_decode_proc;

   assert C_MENU_VOLUME_100 = C_MENU_VOLUME'low and C_MENU_VOLUME'high - C_MENU_VOLUME'low = 10
      report "C_MENU_VOLUME must be the 11 lines 100% .. 0%, C_MENU_VOLUME_100 first"
      severity failure;

   ---------------------------------------------------------------------------------------------
   -- Audio and video settings (QNICE clock domain)
   ---------------------------------------------------------------------------------------------

   qnice_video_mode_o      <= C_VIDEO_SVGA_800_60   when qnice_osm_control_i(C_MENU_HDMI_800_60)    = '1' else
                              C_VIDEO_HDMI_720_5994 when qnice_osm_control_i(C_MENU_HDMI_720_5994)  = '1' else
                              C_VIDEO_HDMI_640_60   when qnice_osm_control_i(C_MENU_HDMI_640_60)    = '1' else
                              C_VIDEO_HDMI_5_4_50   when qnice_osm_control_i(C_MENU_HDMI_5_4_50)    = '1' else
                              C_VIDEO_HDMI_4_3_50   when qnice_osm_control_i(C_MENU_HDMI_4_3_50)    = '1' else
                              C_VIDEO_HDMI_16_9_50  when qnice_osm_control_i(C_MENU_HDMI_16_9_50)   = '1' else
                              C_VIDEO_HDMI_16_9_60;

   qnice_dvi_o             <= qnice_osm_control_i(C_MENU_HDMI_DVI); -- 0=HDMI (with sound), 1=DVI (no sound)
   qnice_scandoubler_o     <= (not qnice_osm_control_i(C_MENU_VGA_15KHZHSVS)) and
                              (not qnice_osm_control_i(C_MENU_VGA_15KHZCS));
   qnice_audio_mute_o      <= '0';                                       -- audio is not muted
   qnice_audio_filter_o    <= '0';                                       -- raw audio (no "Audio improvements" line)
   qnice_zoom_crop_o       <= '0';                                       -- no zoom/crop (the crop has C64 constants)
   qnice_retro15khz_o      <= qnice_osm_control_i(C_MENU_VGA_15KHZHSVS) or qnice_osm_control_i(C_MENU_VGA_15KHZCS);
   qnice_csync_o           <= qnice_osm_control_i(C_MENU_VGA_15KHZCS);   -- Composite sync (CSYNC)
   qnice_osm_cfg_scaling_o <= qnice_osm_control_i(c_menu_osm_scaling);
   qnice_ascal_mode_o      <= "00";
   qnice_ascal_polyphase_o <= '0';     -- ASCAL_USAGE = 1: the Shell sets the mode (LOAD_HDMI_FILTER)
   qnice_ascal_triplebuf_o <= '0';
   qnice_flip_joyports_o   <= '0';     -- P3B: "Flip joystick ports" swaps the pads after the decoders (Sticks)

   ---------------------------------------------------------------------------------------------
   -- Core specific devices (QNICE clock domain)
   ---------------------------------------------------------------------------------------------

   -- V1.0: the System Card device and cd_link only with the CD-ROM (C_CD); without it their ids
   -- read x"EEEE" like any other unknown device
   qnice_load_sel <= '1' when qnice_dev_id_i = C_DEV_PCE_HUCARD or qnice_dev_id_i = C_DEV_PCE_SGX or
                              (C_CD and qnice_dev_id_i = C_DEV_PCE_SYSCARD) else '0';
   qnice_load_dev <= 1 when qnice_dev_id_i = C_DEV_PCE_SGX     else
                     2 when C_CD and qnice_dev_id_i = C_DEV_PCE_SYSCARD else 0;   -- CD1 S3: the System Card

   qnice_bram_sel <= '1' when qnice_dev_id_i = C_DEV_PCE_VDRIVES else '0';
   qnice_cdl_sel  <= '1' when C_CD and qnice_dev_id_i = C_DEV_PCE_CDLINK else '0';
   qnice_mount_we <= qnice_dev_we_i when qnice_dev_id_i = C_DEV_PCE_MOUNT else '0';
   qnice_mb_mount_we <= qnice_dev_we_i when qnice_dev_id_i = C_DEV_PCE_MB128 else '0';
   qnice_sel_pad  <= '1' when qnice_dev_id_i = C_DEV_PCE_PAD else '0';        -- P3B (padkit)

   qnice_dev_data_o <= qnice_load_data            when qnice_load_sel = '1' else
                       qnice_bram_data            when qnice_bram_sel = '1' else
                       qnice_cdl_data             when qnice_cdl_sel = '1' else
                       x"00" & qnice_mount_data   when qnice_dev_id_i = C_DEV_PCE_MOUNT else
                       x"00" & qnice_mb_mount_data when qnice_dev_id_i = C_DEV_PCE_MB128 else
                       qnice_vfilters_data        when qnice_dev_id_i = C_DEV_VFILTERS else
                       qnice_pad_data             when qnice_sel_pad = '1' else
                       x"000" & "000" & qnice_six_active when qnice_dev_id_i = C_DEV_PCE_PADMODE else
                       hucard_max_hi(C_ROM_SDRAM)  when qnice_dev_id_i = C_DEV_PCE_HCMAX else   -- V1.0
                       x"EEEE";

   -- P2B: the mount buffer of the backup RAM file (C_VD_BUFFER in globals.vhd): the Shell loads
   -- the file into it, copies it into the backup RAM (sd_rd) and back (sd_wr), and writes it back
   -- into the file (FLUSH_CACHE in M2M/rom/shell.asm). QNICE only, like the disk buffers of the
   -- C64 and C16 cores.
   i_bram_mount_buf : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH   => 11,             -- 2 KB: the size of the backup RAM
         DATA_WIDTH   => 8,
         FALLING_A    => true
      )
      port map (
         clock_a   => qnice_clk_i,
         address_a => qnice_dev_addr_i(10 downto 0),
         data_a    => qnice_dev_data_i(7 downto 0),
         wren_a    => qnice_mount_we,
         q_a       => qnice_mount_data
      ); -- i_bram_mount_buf

   -- P3: the mount buffer of the MB128 file (drive 1), the same for 128 KB (32 RAMB36; the 1541
   -- disk buffer of the C64 core has 193 KB on the same falling edge)
   i_mb128_mount_buf : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH   => 17,             -- 128 KB: the size of the MB128
         DATA_WIDTH   => 8,
         FALLING_A    => true
      )
      port map (
         clock_a   => qnice_clk_i,
         address_a => qnice_dev_addr_i(16 downto 0),
         data_a    => qnice_dev_data_i(7 downto 0),
         wren_a    => qnice_mb_mount_we,
         q_a       => qnice_mb_mount_data
      ); -- i_mb128_mount_buf

   i_video_filters : entity work.video_filters
      port map (
         qnice_clk_i       => qnice_clk_i,
         qnice_addr_i      => qnice_dev_addr_i(9 downto 0),
         qnice_data_o      => qnice_vfilters_data
      ); -- i_video_filters

   qnice_dev_wait_o <= qnice_load_wait when qnice_load_sel = '1' else '0';

end architecture synthesis;
