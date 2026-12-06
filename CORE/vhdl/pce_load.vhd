----------------------------------------------------------------------------------
-- PC Engine for MEGA65
--
-- HuCard loader: three QNICE devices (PC Engine / TurboGrafx-16, SuperGrafx and, CD1 S3,
-- the System Card of a CD, see C_DEV_PCE_* in globals.vhd) that take a file from the Shell
-- and stream it into the core like the MiSTer framework does (hps_io ioctl: download,
-- index, file extension, one byte after the other with wait). The System Card is a HuCard
-- for the core (index 0, "PCE"); its own device keeps the line HuCard of the menu apart.
--
-- QNICE side (CRT/ROM loader protocol of the Shell, M2M/rom/crts-and-roms.asm):
--   * the file in 4K windows from window 0 on (M2M$RAMROM_4KWIN), one byte per address
--   * window 0xFFFF: the control and status registers (CSR) as in M2M/vhdl/qnice_csr.vhd,
--     one set per device: STATUS (0x000), FS_LO/HI (0x001/2), PARSEST (0x010), PARSEE1 (0x011)
--   * STATUS "loading" starts a download (and unloads the HuCard of the other device:
--     their STATUS goes back to idle, which the Shell shows), "OK" ends it and the core starts
--     the HuCard (PARSEST becomes "ready" once the core took the end), "idle" or "error"
--     eject the cartridge (PARSEST "idle" once done)
--
-- Clock domain crossing: every byte and every command goes through one xpm_cdc_handshake,
-- so the core sees them in order: start, bytes, end. One transfer at a time: a write that
-- needs the handshake while it is busy holds the QNICE (qnice_wait_o) until it is free.
--
-- Duplicates: the QNICE repeats the write of a held bus cycle in every clock while it
-- waits (qnice_wait_o is sampled at the end of the cycle, after the device took the
-- write on the falling edge). So a byte is only sent if its address differs from the
-- byte sent last, and a command only if STATUS changes.
--
-- done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
   use ieee.std_logic_1164.all;
   use ieee.numeric_std.all;

library xpm;
   use xpm.vcomponents.all;

entity pce_load is
   port (
      -- QNICE clock domain (devices act on the falling edge)
      qnice_clk_i     : in  std_logic;
      qnice_rst_i     : in  std_logic;
      qnice_dev_i     : in  natural range 0 to 2;               -- 0 PC Engine (.pce), 1 SuperGrafx (.sgx),
                                                                -- 2 the System Card (CD1 S3)
      qnice_addr_i    : in  std_logic_vector(27 downto 0);
      qnice_data_i    : in  std_logic_vector(15 downto 0);
      qnice_ce_i      : in  std_logic;
      qnice_we_i      : in  std_logic;
      qnice_data_o    : out std_logic_vector(15 downto 0);
      qnice_wait_o    : out std_logic;

      -- Core clock domain: like the ioctl of hps_io
      main_clk_i      : in  std_logic;
      main_rst_i      : in  std_logic;
      main_download_o : out std_logic;
      main_index_o    : out std_logic_vector(7 downto 0);
      main_file_ext_o : out std_logic_vector(31 downto 0);
      main_wr_o       : out std_logic;
      main_addr_o     : out std_logic_vector(24 downto 0);
      main_dout_o     : out std_logic_vector(7 downto 0);
      main_wait_i     : in  std_logic;
      main_eject_o    : out std_logic
   );
end entity pce_load;

architecture synthesis of pce_load is

   -- CSR (window 0xFFFF), the values of M2M/vhdl/qnice_csr.vhd
   constant C_CSR_WINDOW   : std_logic_vector(15 downto 0) := x"FFFF";
   constant C_CSR_STATUS   : std_logic_vector(11 downto 0) := x"000";
   constant C_CSR_FS_LO    : std_logic_vector(11 downto 0) := x"001";
   constant C_CSR_FS_HI    : std_logic_vector(11 downto 0) := x"002";
   constant C_CSR_PARSEST  : std_logic_vector(11 downto 0) := x"010";

   constant C_REQ_IDLE     : std_logic_vector(3 downto 0) := "0000";
   constant C_REQ_LDNG     : std_logic_vector(3 downto 0) := "0001";
   constant C_REQ_OK       : std_logic_vector(3 downto 0) := "0011";
   constant C_RESP_IDLE    : std_logic_vector(3 downto 0) := "0000";
   constant C_RESP_PARSING : std_logic_vector(3 downto 0) := "0001";
   constant C_RESP_READY   : std_logic_vector(3 downto 0) := "0010";

   -- Commands through the handshake: kind (2) & device (2) & address (25) & data (8)
   constant C_CMD_DATA     : std_logic_vector(1 downto 0) := "00";
   constant C_CMD_START    : std_logic_vector(1 downto 0) := "01";
   constant C_CMD_END      : std_logic_vector(1 downto 0) := "10";
   constant C_CMD_EJECT    : std_logic_vector(1 downto 0) := "11";
   constant C_CMD_WIDTH    : natural := 2 + 2 + 25 + 8;

   type status_t is array (0 to 2) of std_logic_vector(3 downto 0);
   type length_t is array (0 to 2) of std_logic_vector(22 downto 0);

   -- QNICE domain
   signal req_status       : status_t := (others => C_REQ_IDLE);
   signal resp_status      : status_t := (others => C_RESP_IDLE);
   signal req_length       : length_t := (others => (others => '0'));
   signal last_addr        : std_logic_vector(27 downto 0) := (others => '0');
   signal last_valid       : std_logic := '0';
   signal hs_send          : std_logic := '0';
   signal hs_rcv           : std_logic;
   signal hs_in            : std_logic_vector(C_CMD_WIDTH - 1 downto 0) := (others => '0');
   signal busy             : std_logic;
   signal is_csr           : std_logic;
   signal need_cmd         : std_logic;
   signal new_kind         : std_logic_vector(1 downto 0);

   -- core domain
   type main_state_t is (M_IDLE, M_START, M_WR1, M_WR2, M_END, M_ACK);
   signal main_state       : main_state_t := M_IDLE;
   signal dest_req         : std_logic;
   signal dest_ack         : std_logic := '0';
   signal dest_out         : std_logic_vector(C_CMD_WIDTH - 1 downto 0);
   signal main_count       : natural range 0 to 31 := 0;
   signal main_active      : std_logic_vector(1 downto 0) := "00";
   signal main_download    : std_logic := '0';

begin

   ---------------------------------------------------------------------------
   -- QNICE side
   ---------------------------------------------------------------------------

   is_csr <= '1' when qnice_addr_i(27 downto 12) = C_CSR_WINDOW else '0';
   busy   <= hs_send or hs_rcv;

   -- Does this write need the handshake? (see "Duplicates" above)
   need_cmd_proc : process (all)
   begin
      need_cmd <= '0';
      new_kind <= C_CMD_DATA;
      if qnice_ce_i = '1' and qnice_we_i = '1' then
         if is_csr = '1' then
            if qnice_addr_i(11 downto 0) = C_CSR_STATUS and
               qnice_data_i(3 downto 0) /= req_status(qnice_dev_i) then
               need_cmd <= '1';
               if qnice_data_i(3 downto 0) = C_REQ_LDNG then
                  new_kind <= C_CMD_START;
               elsif qnice_data_i(3 downto 0) = C_REQ_OK then
                  new_kind <= C_CMD_END;
               else
                  new_kind <= C_CMD_EJECT;
               end if;
            end if;
         elsif last_valid = '0' or qnice_addr_i /= last_addr then
            need_cmd <= '1';
         end if;
      end if;
   end process need_cmd_proc;

   qnice_wait_o <= need_cmd and busy;

   qnice_write_proc : process (qnice_clk_i)
      variable dev_v : std_logic_vector(1 downto 0);
   begin
      if falling_edge(qnice_clk_i) then
         -- the core took the command
         if hs_send = '1' and hs_rcv = '1' then
            hs_send <= '0';
            if hs_in(36 downto 35) = C_CMD_END then
               resp_status(to_integer(unsigned(hs_in(34 downto 33)))) <= C_RESP_READY;
            elsif hs_in(36 downto 35) = C_CMD_EJECT then
               resp_status(to_integer(unsigned(hs_in(34 downto 33)))) <= C_RESP_IDLE;
            end if;
         end if;

         -- a write that needs no command (file size, an unchanged STATUS, the same data byte
         -- again) is taken at once, also while the handshake is busy: qnice_wait_o is only
         -- asserted for writes that need a command
         if qnice_ce_i = '1' and qnice_we_i = '1' and (busy = '0' or need_cmd = '0') then
            dev_v := std_logic_vector(to_unsigned(qnice_dev_i, 2));
            if is_csr = '1' then
               case qnice_addr_i(11 downto 0) is
                  when C_CSR_STATUS =>
                     req_status(qnice_dev_i) <= qnice_data_i(3 downto 0);
                     if need_cmd = '1' then
                        hs_in   <= new_kind & dev_v & '0' & x"000000" & x"00";
                        hs_send <= '1';
                        if new_kind = C_CMD_START then
                           -- a new cartridge replaces the one of every device
                           for i in 0 to 2 loop
                              if i /= qnice_dev_i then
                                 req_status(i)  <= C_REQ_IDLE;
                                 resp_status(i) <= C_RESP_IDLE;
                              end if;
                           end loop;
                           resp_status(qnice_dev_i) <= C_RESP_PARSING;
                           last_valid <= '0';
                        end if;
                     end if;
                  when C_CSR_FS_LO =>
                     req_length(qnice_dev_i)(15 downto 0)  <= qnice_data_i;
                  when C_CSR_FS_HI =>
                     req_length(qnice_dev_i)(22 downto 16) <= qnice_data_i(6 downto 0);
                  when others =>
                     null;
               end case;
            elsif need_cmd = '1' then
               -- byte offset in the file: window * 4096 + offset
               hs_in      <= C_CMD_DATA & dev_v & qnice_addr_i(24 downto 0) & qnice_data_i(7 downto 0);
               hs_send    <= '1';
               last_addr  <= qnice_addr_i;
               last_valid <= '1';
            end if;
         end if;

         if qnice_rst_i = '1' then
            req_status  <= (others => C_REQ_IDLE);
            resp_status <= (others => C_RESP_IDLE);
            req_length  <= (others => (others => '0'));
            last_valid  <= '0';
         end if;
      end if;
   end process qnice_write_proc;

   qnice_read_proc : process (all)
   begin
      qnice_data_o <= x"0000";
      if qnice_ce_i = '1' and qnice_we_i = '0' and is_csr = '1' then
         case qnice_addr_i(11 downto 0) is
            when C_CSR_STATUS  => qnice_data_o <= x"000" & req_status(qnice_dev_i);
            when C_CSR_FS_LO   => qnice_data_o <= req_length(qnice_dev_i)(15 downto 0);
            when C_CSR_FS_HI   => qnice_data_o <= "000000000" & req_length(qnice_dev_i)(22 downto 16);
            when C_CSR_PARSEST => qnice_data_o <= x"000" & resp_status(qnice_dev_i);
            when others        => null;   -- PARSEE1, error address and string: 0 (no errors)
         end case;
      end if;
   end process qnice_read_proc;

   i_handshake : xpm_cdc_handshake
      generic map (
         DEST_EXT_HSK   => 1,
         DEST_SYNC_FF   => 2,
         INIT_SYNC_FF   => 0,
         SIM_ASSERT_CHK => 0,
         SRC_SYNC_FF    => 2,
         WIDTH          => C_CMD_WIDTH
      )
      port map (
         src_clk  => qnice_clk_i,
         src_in   => hs_in,
         src_send => hs_send,
         src_rcv  => hs_rcv,
         dest_clk => main_clk_i,
         dest_req => dest_req,
         dest_ack => dest_ack,
         dest_out => dest_out
      );

   ---------------------------------------------------------------------------
   -- Core side
   ---------------------------------------------------------------------------

   main_download_o <= main_download;

   main_proc : process (main_clk_i)
      variable kind_v : std_logic_vector(1 downto 0);
      variable dev_v  : std_logic_vector(1 downto 0);
   begin
      if rising_edge(main_clk_i) then
         main_wr_o    <= '0';
         main_eject_o <= '0';
         kind_v       := dest_out(36 downto 35);
         dev_v        := dest_out(34 downto 33);

         if dest_ack = '1' and dest_req = '0' then
            dest_ack <= '0';
         end if;

         case main_state is
            when M_IDLE =>
               if dest_req = '1' and dest_ack = '0' then
                  case kind_v is
                     when C_CMD_START =>
                        main_active   <= dev_v;
                        main_download <= '1';
                        main_count    <= 31;          -- the core sees the start before the first byte
                        if dev_v = "01" then
                           main_index_o    <= x"01";          -- MiSTer: FS1 (SuperGrafx)
                           main_file_ext_o <= x"53475800";    -- "SGX"
                        else                                  -- 0, and 2: the System Card
                           main_index_o    <= x"00";          -- MiSTer: FS0 (TurboGrafx)
                           main_file_ext_o <= x"50434500";    -- "PCE"
                        end if;
                        main_state <= M_START;
                     when C_CMD_DATA =>
                        if main_download = '1' and dev_v = main_active then
                           main_addr_o <= dest_out(32 downto 8);
                           main_dout_o <= dest_out(7 downto 0);
                           main_wr_o   <= '1';
                           main_state  <= M_WR1;
                        else
                           main_state  <= M_ACK;
                        end if;
                     when C_CMD_END =>
                        if dev_v = main_active then
                           main_download <= '0';
                        end if;
                        main_count <= 31;
                        main_state <= M_END;
                     when others =>                   -- C_CMD_EJECT
                        if dev_v = main_active then
                           main_download <= '0';
                           main_eject_o  <= '1';
                        end if;
                        main_state <= M_ACK;
                  end case;
               end if;

            when M_START | M_END =>
               if main_count = 0 then
                  main_state <= M_ACK;
               else
                  main_count <= main_count - 1;
               end if;

            when M_WR1 =>                             -- main_wait_i rises in this clock
               main_state <= M_WR2;

            when M_WR2 =>
               if main_wait_i = '0' then
                  main_state <= M_ACK;
               end if;

            when M_ACK =>
               dest_ack   <= '1';
               main_state <= M_IDLE;
         end case;

         if main_rst_i = '1' then
            main_state    <= M_IDLE;
            main_download <= '0';
            dest_ack      <= '0';
         end if;
      end if;
   end process main_proc;

end architecture synthesis;
