----------------------------------------------------------------------------------
-- PC Engine for MEGA65
--
-- Backup RAM (2 KB at page F7) with its file on the SD card (P2B)
--
-- One file for all HuCards, as the backup RAM of a Tennokoe Bank, a Turbo Booster-Plus or the
-- CD-ROM system: every game keeps its own entries in the directory of the backup RAM. The Shell
-- mounts the file as the virtual drive 0 of the M2M framework (vdrives.vhd, the "SD" protocol of
-- MiSTer that the MiSTer core uses for its .sav files): 2048 bytes, LBA 0, 4 blocks of 512 bytes,
-- one request for the whole file.
--
--   * Load: the Shell strobes img_mounted for a file of 2048 bytes: sd_rd, the Shell copies its
--     mount buffer into the backup RAM (sd_buff_wr while sd_ack). The PC Engine is held in reset
--     from the strobe to the end of the copy and then starts again (as upstream with bk_loading),
--     so that a game finds the new file from its start. Changes of the CPU that were not yet
--     saved belong to the file before and are dropped. A strobe with another size (0: Space on
--     the menu line) ends the saving into a file; the backup RAM keeps its data.
--   * Save: every write of the CPU into the backup RAM starts the quiet time again (2^G_QUIET_BITS
--     QNICE clocks, 0.34 s at 50 MHz); after it: sd_wr, the Shell copies the backup RAM into its
--     mount buffer (sd_buff_din) and writes the buffer back into the file by itself after its
--     anti-thrashing delay (VD_ANTI_THRASHING_DELAY in config.vhd: 2 s without another sd_wr).
--     A write of the CPU during the copy starts the next save.
--   * Drive LED: green while a file loads; yellow from the first write of the CPU until the file
--     on the SD card is up to date (quiet time, copy, write-back of the Shell: cache_dirty).
--
-- Without a file (no SD card, no bram.sav, or Space on the menu line) the backup RAM works as in
-- P2, only nothing is saved. It starts formatted: the header of an empty backup RAM ("HUBM", end
-- 8800h, next free byte 8010h: what "Format Backup RAM" of the MiSTer core writes) and zeros, so
-- that a game can save into it at once.
--
-- Clock domains: port A of the RAM (the CPU), the write toggle of the CPU and the outputs to the
-- core run on clk_sys; everything else on the QNICE clock, also the core side of vdrives.vhd
-- (clk_core_i): its "SD" signals (sd_rd/sd_wr/sd_ack/sd_buff_*) are in the QNICE clock domain
-- anyway. Crossings: the write toggle (clk_sys -> QNICE; the CPU writes at most once per CPU
-- cycle, 6 clk_sys = 140 ns apart, 7 QNICE clocks), the reset hold and the LED (QNICE ->
-- clk_sys, levels), the RAM (one port per clock).
--
-- port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
   use ieee.std_logic_1164.all;
   use ieee.numeric_std.all;

-- The RAM: true dual port, one clock per port, 2048 x 8, starts formatted. Written as the template
-- of M2M/vhdl/tdp_ram.vhd, which Vivado maps to a block RAM (one RAMB18): a clock enable per port,
-- and no initial value on the address registers. The first version of this module (one process,
-- two clocks, no enables) became 16,384 flip-flops (Synth 8-4767, "No valid clock found for write
-- to RAM"); with the enables but address registers that start at 0 Vivado stops ("Unsupported RAM
-- template", Synth 8-2914: the read port would start with the non-zero word 0). The initial value
-- of the RAM is the header of an empty backup RAM, so no init file is needed.
entity pce_bram_sd_ram is
   port (
      clock_a   : in  std_logic;
      clen_a    : in  std_logic;
      address_a : in  std_logic_vector(10 downto 0);
      data_a    : in  std_logic_vector(7 downto 0);
      wren_a    : in  std_logic;
      q_a       : out std_logic_vector(7 downto 0);

      clock_b   : in  std_logic;
      clen_b    : in  std_logic;
      address_b : in  std_logic_vector(10 downto 0);
      data_b    : in  std_logic_vector(7 downto 0);
      wren_b    : in  std_logic;
      q_b       : out std_logic_vector(7 downto 0)
   );
end entity pce_bram_sd_ram;

architecture synthesis of pce_bram_sd_ram is

   type t_ram is array (0 to 2047) of std_logic_vector(7 downto 0);

   -- an empty, formatted backup RAM
   function init_ram return t_ram is
      variable r : t_ram := (others => (others => '0'));
   begin
      r(0) := x"48";  r(1) := x"55";  r(2) := x"42";  r(3) := x"4D";   -- "HUBM"
      r(4) := x"00";  r(5) := x"88";                                   -- end of the backup RAM: 8800h
      r(6) := x"10";  r(7) := x"80";                                   -- next free byte: 8010h
      return r;
   end function init_ram;

   signal ram           : t_ram := init_ram;
   signal address_a_reg : std_logic_vector(10 downto 0);   -- no initial value (see above)
   signal address_b_reg : std_logic_vector(10 downto 0);

begin

   ram_proc : process (clock_a, clock_b)
   begin
      if rising_edge(clock_a) then
         if clen_a = '1' then
            if wren_a = '1' then
               ram(to_integer(unsigned(address_a))) <= data_a;
            end if;
            address_a_reg <= address_a;
         end if;
      end if;

      if rising_edge(clock_b) then
         if clen_b = '1' then
            if wren_b = '1' then
               ram(to_integer(unsigned(address_b))) <= data_b;
            end if;
            address_b_reg <= address_b;
         end if;
      end if;
   end process ram_proc;

   q_a <= ram(to_integer(unsigned(address_a_reg)));
   q_b <= ram(to_integer(unsigned(address_b_reg)));

end architecture synthesis;

library ieee;
   use ieee.std_logic_1164.all;
   use ieee.numeric_std.all;

library work;
   use work.vdrives_pkg.all;

library xpm;
   use xpm.vcomponents.all;

entity pce_bram_sd is
   generic (
      G_QUIET_BITS     : natural := 24      -- quiet time after a write of the CPU: 2^G_QUIET_BITS QNICE clocks
   );
   port (
      -- core clock domain
      clk_sys_i        : in  std_logic;
      bram_addr_i      : in  std_logic_vector(10 downto 0);   -- pce_top BRM_A
      bram_data_i      : in  std_logic_vector(7 downto 0);    -- pce_top BRM_DI
      bram_wr_i        : in  std_logic;                       -- pce_top BRM_WE: one clk_sys per write
      bram_q_o         : out std_logic_vector(7 downto 0);    -- pce_top BRM_DO
      hold_o           : out std_logic;                       -- hold the PC Engine in reset: a file loads
      led_o            : out std_logic;                       -- drive LED on
      led_yellow_o     : out std_logic;                       -- drive LED yellow (saving), else green (loading)

      -- QNICE clock domain
      clk_qnice_i      : in  std_logic;
      rst_qnice_i      : in  std_logic;
      qnice_addr_i     : in  std_logic_vector(27 downto 0);
      qnice_data_i     : in  std_logic_vector(15 downto 0);
      qnice_data_o     : out std_logic_vector(15 downto 0);
      qnice_ce_i       : in  std_logic;
      qnice_we_i       : in  std_logic                        -- only while the device is selected
   );
end entity pce_bram_sd;

architecture synthesis of pce_bram_sd is

   constant C_SIZE      : natural := 2048;     -- bytes of the backup RAM and of its file (pce_bram_sd_ram)

   -- clk_sys
   signal   sys_wr_tgl   : std_logic := '0';   -- toggles with every write of the CPU

   -- QNICE clock domain
   type     t_state is (S_IDLE, S_LOAD, S_SAVE);
   signal   state        : t_state := S_IDLE;
   signal   mounted      : std_logic := '0';   -- a file of 2048 bytes is mounted
   signal   pending      : std_logic := '0';   -- the CPU wrote since the last save
   signal   quiet        : unsigned(G_QUIET_BITS - 1 downto 0) := (others => '0');
   signal   wr_tgl       : std_logic;          -- sys_wr_tgl in the QNICE clock domain
   signal   wr_tgl_d     : std_logic := '0';
   signal   ack_d        : std_logic := '0';
   signal   mnt_d        : std_logic := '0';
   signal   hold         : std_logic := '0';
   signal   sd_rd        : std_logic := '0';
   signal   sd_wr        : std_logic := '0';
   signal   led          : std_logic;
   signal   led_yellow   : std_logic;

   -- vdrives.vhd
   signal   img_mounted  : std_logic_vector(0 downto 0);
   signal   img_size     : std_logic_vector(31 downto 0);
   signal   cache_dirty  : std_logic_vector(0 downto 0);
   signal   vd_lba       : vd_vec_array(0 downto 0)(31 downto 0);
   signal   vd_blk_cnt   : vd_vec_array(0 downto 0)(5 downto 0);
   signal   vd_rd        : vd_std_array(0 downto 0);
   signal   vd_wr        : vd_std_array(0 downto 0);
   signal   vd_ack       : vd_std_array(0 downto 0);
   signal   buff_addr    : std_logic_vector(AW downto 0);
   signal   buff_dout    : std_logic_vector(DW downto 0);
   signal   buff_din     : vd_vec_array(0 downto 0)(DW downto 0);
   signal   buff_wr      : std_logic;
   signal   buff_we      : std_logic;
   signal   ram_q_b      : std_logic_vector(7 downto 0);

begin

   --------------------------------------------------------------------------------------------------
   -- The backup RAM: port A for the CPU (clk_sys), port B for the Shell (QNICE clock)
   --------------------------------------------------------------------------------------------------

   i_ram : entity work.pce_bram_sd_ram
      port map (
         clock_a   => clk_sys_i,
         clen_a    => '1',
         address_a => bram_addr_i,
         data_a    => bram_data_i,
         wren_a    => bram_wr_i,
         q_a       => bram_q_o,
         clock_b   => clk_qnice_i,
         clen_b    => '1',
         address_b => buff_addr(10 downto 0),
         data_b    => buff_dout,
         wren_b    => buff_we,
         q_b       => ram_q_b
      ); -- i_ram

   -- the Shell writes only while it serves a load that this module asked for
   buff_we  <= buff_wr and vd_ack(0) when state = S_LOAD else '0';

   sys_wr_proc : process (clk_sys_i)
   begin
      if rising_edge(clk_sys_i) then
         if bram_wr_i = '1' then
            sys_wr_tgl <= not sys_wr_tgl;
         end if;
      end if;
   end process sys_wr_proc;

   i_cdc_wr : xpm_cdc_single
      generic map (
         DEST_SYNC_FF   => 2,
         SRC_INPUT_REG  => 0      -- sys_wr_tgl is a register
      )
      port map (
         src_clk  => clk_sys_i,
         src_in   => sys_wr_tgl,
         dest_clk => clk_qnice_i,
         dest_out => wr_tgl
      );

   --------------------------------------------------------------------------------------------------
   -- Load and save (QNICE clock domain)
   --------------------------------------------------------------------------------------------------

   bk_proc : process (clk_qnice_i)
   begin
      if rising_edge(clk_qnice_i) then
         ack_d    <= vd_ack(0);
         mnt_d    <= img_mounted(0);
         wr_tgl_d <= wr_tgl;

         -- a write of the CPU: a save is due after the quiet time
         if wr_tgl /= wr_tgl_d then
            pending <= '1';
            quiet   <= (others => '1');
         elsif quiet /= 0 then
            quiet   <= quiet - 1;
         end if;

         case state is
            when S_IDLE =>
               if mounted = '1' and pending = '1' and quiet = 0 and wr_tgl = wr_tgl_d then
                  sd_wr   <= '1';
                  pending <= '0';      -- a write of the CPU from now on makes the next save
                  state   <= S_SAVE;
               end if;

            when S_LOAD | S_SAVE =>
               -- the Shell takes the request with sd_ack and is done when sd_ack goes low
               if vd_ack(0) = '1' and ack_d = '0' then
                  sd_rd <= '0';
                  sd_wr <= '0';
               end if;
               if vd_ack(0) = '0' and ack_d = '1' then
                  hold  <= '0';
                  state <= S_IDLE;
               end if;
         end case;

         -- a new file wins over everything: the strobe of img_mounted
         if img_mounted(0) = '1' and mnt_d = '0' then
            sd_wr   <= '0';
            pending <= '0';
            if unsigned(img_size) = C_SIZE then
               mounted <= '1';
               sd_rd   <= '1';
               hold    <= '1';
               state   <= S_LOAD;
            else
               mounted <= '0';
               sd_rd   <= '0';
               hold    <= '0';
               state   <= S_IDLE;
            end if;
         end if;

         if rst_qnice_i = '1' then
            state   <= S_IDLE;
            mounted <= '0';
            pending <= '0';
            quiet   <= (others => '0');
            sd_rd   <= '0';
            sd_wr   <= '0';
            hold    <= '0';
         end if;
      end if;
   end process bk_proc;

   vd_lba(0)     <= (others => '0');
   vd_blk_cnt(0) <= std_logic_vector(to_unsigned(C_SIZE / 512 - 1, 6));   -- 4 blocks of 512 bytes
   vd_rd(0)      <= sd_rd;
   vd_wr(0)      <= sd_wr;
   buff_din(0)   <= ram_q_b;

   i_vdrives : entity work.vdrives
      generic map (
         VDNUM => 1,
         BLKSZ => 2                     -- 512-byte blocks
      )
      port map (
         clk_qnice_i      => clk_qnice_i,
         clk_core_i       => clk_qnice_i,   -- the core side of the drive is this module (QNICE clock)
         reset_core_i     => rst_qnice_i,   -- not the reset of the PC Engine: the file stays mounted
         img_mounted_o    => img_mounted,
         img_readonly_o   => open,
         img_size_o       => img_size,
         img_type_o       => open,
         drive_mounted_o  => open,
         cache_dirty_o    => cache_dirty,
         cache_flushing_o => open,
         sd_lba_i         => vd_lba,
         sd_blk_cnt_i     => vd_blk_cnt,
         sd_rd_i          => vd_rd,
         sd_wr_i          => vd_wr,
         sd_ack_o         => vd_ack,
         sd_buff_addr_o   => buff_addr,
         sd_buff_dout_o   => buff_dout,
         sd_buff_din_i    => buff_din,
         sd_buff_wr_o     => buff_wr,
         qnice_addr_i     => qnice_addr_i,
         qnice_data_i     => qnice_data_i,
         qnice_data_o     => qnice_data_o,
         qnice_ce_i       => qnice_ce_i,
         qnice_we_i       => qnice_we_i
      ); -- i_vdrives

   --------------------------------------------------------------------------------------------------
   -- To the core: the reset hold and the drive LED (levels)
   --------------------------------------------------------------------------------------------------

   led_yellow <= '0' when state = S_LOAD else
                 '1' when state = S_SAVE or (mounted = '1' and pending = '1') or cache_dirty(0) = '1' else
                 '0';
   led        <= hold or led_yellow;

   i_cdc_out : xpm_cdc_array_single
      generic map (
         WIDTH          => 3,
         DEST_SYNC_FF   => 2,
         SRC_INPUT_REG  => 1
      )
      port map (
         src_clk     => clk_qnice_i,
         src_in(0)   => hold,
         src_in(1)   => led,
         src_in(2)   => led_yellow,
         dest_clk    => clk_sys_i,
         dest_out(0) => hold_o,
         dest_out(1) => led_o,
         dest_out(2) => led_yellow_o
      );

end architecture synthesis;
