----------------------------------------------------------------------------------
-- PC Engine for MEGA65, CD1: cd_link, the device between the CD drive of the Shell
-- (CORE/m2m-rom/pce_cd.asm) and the CD unit of the core (rtl/cd of the fork, in pce_top)
--
-- It replaces hps_ext and the ioctl indexes 2-4 of MiSTer: the CD unit gives commands and events,
-- the drive of the Shell answers with a status, a data request or data. Device C_DEV_PCE_CDLINK
-- (globals.vhd); the registers are in every window, the buffer in window 0, the tables of the
-- drive in window 1; offsets in a window (the Shell: 0x7000 + offset):
--
--   000 EVENTS  read   bits 3-0: sticky events of the CD unit, set by an edge of
--                        bit 0 CD_COMM_SEND  a command (its bytes: COMM below)
--                        bit 1 CD_DOUT_SEND  data from the CPU (the data-out of MODESELECT6)
--                        bit 2 CD_DATA_END   can read next: the CPU took all bytes of a data-in
--                                            phase (the SCSI FIFO ran empty after its last ACK)
--                        bit 3 CD_RESET      the CPU starts a reset of the SCSI bus
--                      bit 8 BUSY: a status, data request or data is not out yet
--   001 ACK     write  the events whose bits are 1 are cleared (an event of the same clock stays)
--   002 MS      read   milliseconds, 16 bits, wrapping around; stops while the core is paused
--   003 CTRL    r/w    bit 0: CD mode: the CD unit is on after the end of the next HuCard
--                      download (the System Card); 0: off after it (a HuCard)
--   004 STATUS  r/w    status | message << 8: CD_STAT, CD_MSG and a CD_STAT_GET pulse
--   005 DREQ    write  a data request: a CD_DOUT_REQ pulse
--   006 DATA    write  the first n bytes of the buffer into the SCSI FIFO (CD_DATA_WR, a byte every
--                      3 clk_sys): bits 11-0 n (more than 2048: 2048), bit 15 DM (CD_DM: 1 data);
--                      bits 14-12: 0 (CD2: the target FIFO)
--   010-01D COMM read  the 14 bytes of the last command (bits 7-0): 0-11 CD_COMM, 12: 0, 13: bit 7
--                      the fast seek option (fast_seek_i), as cd_in[111:96] of upstream
--   800-FFF BUF  r/w   window 0: the buffer, 2048 bytes, one per word (bits 7-0)
--   020-FFF TAB  r/w   window 1: 4064 words of block RAM for the Shell: the TOC, the extent
--                      maps and the .cue line of pce_cd.asm (Paolo, 2026-12-06: out of QNICE RAM,
--                      so the file browser has its heap back); not seen by the core
--   any other offset of window 0, any of windows 2 and up: reads 0, writes are ignored
--
-- Window 0xFFFF (CD1 S3) is the CSR of the CRT/ROM loader protocol for the line CD-ROM of the
-- menu (C_CRTROMS_MAN): 000 STATUS r/w (bits 3-0), which the Shell sets (CD_CSROK: a disc, OK;
-- CD_CSRIDLE: none) and the menu polls (CRTROM_MLST_GET); every other offset reads 0. The
-- registers above are not in this window. STATUS is cleared by the QNICE reset.
--
-- STATUS, DREQ and DATA are taken only while BUSY is clear (the Shell waits for it, CD_WAITIDLE);
-- a write while BUSY is set is ignored. The core side never waits: it is not reset with the core
-- (a status or data for a CD unit in reset goes nowhere), so BUSY clears within about 150 us.
--
-- Clock domains: the registers, the events and the millisecond counter on the falling edge of the
-- QNICE clock (the M2M convention for device registers); the requests and the data stream on
-- clk_sys. Crossings: toggles through two flip-flops (the events clk_sys -> QNICE, a request
-- QNICE -> clk_sys and its acknowledge back, CTRL bit 0 and the pause as levels); the command bytes
-- and the request (kind, value) are taken by the other side only when the toggle that follows them
-- has passed its synchronizer, so they are stable by then (CORE.xdc: set_max_delay -datapath_only on
-- these paths).
--
-- port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
   use ieee.std_logic_1164.all;
   use ieee.numeric_std.all;

entity pce_cd_link is
   generic (
      G_QNICE_HZ     : natural := 50_000_000      -- the QNICE clock: the millisecond counter
   );
   port (
      -- QNICE clock domain: the device
      clk_qnice_i    : in  std_logic;
      rst_qnice_i    : in  std_logic;
      qnice_addr_i   : in  std_logic_vector(27 downto 0);
      qnice_data_i   : in  std_logic_vector(15 downto 0);
      qnice_data_o   : out std_logic_vector(15 downto 0);
      qnice_ce_i     : in  std_logic;
      qnice_we_i     : in  std_logic;               -- only while the device is selected

      -- core clock domain (clk_sys)
      clk_sys_i      : in  std_logic;
      rst_sys_i      : in  std_logic;               -- MMCM not locked
      pause_i        : in  std_logic;               -- the core is paused: the milliseconds stop
      fast_seek_i    : in  std_logic;               -- byte 13 bit 7 of a command
      cd_mode_o      : out std_logic;               -- CTRL bit 0

      -- the CD unit (pce_top CD_*)
      cd_comm_i      : in  std_logic_vector(95 downto 0);
      cd_comm_send_i : in  std_logic;
      cd_dout_send_i : in  std_logic;
      cd_data_end_i  : in  std_logic;
      cd_reset_i     : in  std_logic;
      cd_stat_o      : out std_logic_vector(15 downto 0);
      cd_stat_get_o  : out std_logic;
      cd_dout_req_o  : out std_logic;
      cd_data_o      : out std_logic_vector(7 downto 0);
      cd_data_wr_o   : out std_logic;
      cd_dm_o        : out std_logic
   );
end entity pce_cd_link;

architecture synthesis of pce_cd_link is

   constant C_MS_CLOCKS : natural := G_QNICE_HZ / 1000;

   -- QNICE side
   signal q_a          : std_logic_vector(11 downto 0);
   signal q_wr         : std_logic;
   signal events       : std_logic_vector(3 downto 0) := (others => '0');
   signal ms           : unsigned(15 downto 0) := (others => '0');
   signal ms_sub       : natural range 0 to C_MS_CLOCKS - 1 := 0;
   signal ctrl         : std_logic := '0';
   signal status_q     : std_logic_vector(15 downto 0) := (others => '0');
   signal comm_q       : std_logic_vector(111 downto 0) := (others => '0');
   signal req_t        : std_logic := '0';                      -- toggles with every request
   signal req_kind     : std_logic_vector(1 downto 0) := "00";  -- 00 status, 01 data request, 10 data
   signal req_val      : std_logic_vector(15 downto 0) := (others => '0');
   signal busy         : std_logic;
   signal buf_q        : std_logic_vector(7 downto 0);

   -- the synchronizers (2 flip-flops) into the QNICE domain
   signal q_ev_s1, q_ev_s2, q_ev_d : std_logic_vector(3 downto 0) := (others => '0');
   signal q_ack_s1, q_ack_s2       : std_logic := '0';
   signal q_pause_s1, q_pause_s2   : std_logic := '0';
   attribute async_reg : string;
   attribute async_reg of q_ev_s1, q_ev_s2, q_ack_s1, q_ack_s2, q_pause_s1, q_pause_s2 : signal is "true";

   -- the buffer: written and read by QNICE, read by the stream on clk_sys
   type buf_t is array (0 to 2047) of std_logic_vector(7 downto 0);
   signal buf          : buf_t := (others => (others => '0'));

   -- window 1: the tables of the Shell (QNICE only)
   type tab_t is array (0 to 4095) of std_logic_vector(15 downto 0);
   signal tab          : tab_t := (others => (others => '0'));
   signal tab_q        : std_logic_vector(15 downto 0);
   signal q_win        : std_logic_vector(15 downto 0);
   signal q_reg, q_buf, q_tab : std_logic;
   signal q_csr        : std_logic;                             -- window 0xFFFF: the CSR
   signal csr_status   : std_logic_vector(3 downto 0) := (others => '0');

   -- core side
   signal s_src_d      : std_logic_vector(3 downto 0) := (others => '0');
   signal s_ev_t       : std_logic_vector(3 downto 0) := (others => '0');
   signal s_comm       : std_logic_vector(111 downto 0) := (others => '0');
   signal s_req_s1, s_req_s2       : std_logic := '0';
   signal s_ctrl_s1, s_ctrl_s2     : std_logic := '0';
   attribute async_reg of s_req_s1, s_req_s2, s_ctrl_s1, s_ctrl_s2 : signal is "true";
   signal s_seen       : std_logic := '0';                      -- the toggle of the request taken
   signal s_ack_t      : std_logic := '0';
   signal s_kind       : std_logic_vector(1 downto 0) := "00";
   signal s_val        : std_logic_vector(15 downto 0) := (others => '0');
   type s_state_t is (S_IDLE, S_TAKE, S_RD, S_WR, S_LOW, S_DONE);
   signal s_state      : s_state_t := S_IDLE;
   signal s_addr       : unsigned(10 downto 0) := (others => '0');
   signal s_last       : unsigned(10 downto 0) := (others => '0');
   signal s_buf_q      : std_logic_vector(7 downto 0) := (others => '0');
   signal s_stat       : std_logic_vector(15 downto 0) := (others => '0');
   signal s_stat_get   : std_logic := '0';
   signal s_dout_req   : std_logic := '0';
   signal s_data       : std_logic_vector(7 downto 0) := (others => '0');
   signal s_data_wr    : std_logic := '0';
   signal s_dm         : std_logic := '0';

begin

   q_a   <= qnice_addr_i(11 downto 0);
   q_win <= qnice_addr_i(27 downto 12);
   q_wr  <= qnice_ce_i and qnice_we_i;
   q_csr <= '1' when q_win = x"FFFF" else '0';
   q_reg <= '1' when q_a(11 downto 5) = "0000000" and q_csr = '0' else '0';       -- every window but the CSR
   q_buf <= '1' when q_win = x"0000" and q_a(11) = '1' else '0';
   q_tab <= '1' when q_win = x"0001" and q_reg = '0' else '0';

   busy <= req_t xor q_ack_s2;

   --------------------------------------------------------------------------------------------------
   -- QNICE side (falling edge)
   --------------------------------------------------------------------------------------------------

   q_proc : process (clk_qnice_i)
      variable ev_set, ev_clr : std_logic_vector(3 downto 0);
   begin
      if falling_edge(clk_qnice_i) then
         q_ev_s1    <= s_ev_t;
         q_ev_s2    <= q_ev_s1;
         q_ev_d     <= q_ev_s2;
         q_ack_s1   <= s_ack_t;
         q_ack_s2   <= q_ack_s1;
         q_pause_s1 <= pause_i;
         q_pause_s2 <= q_pause_s1;

         -- the events: set by a toggle of the core side (set wins over ACK)
         ev_set := q_ev_s2 xor q_ev_d;
         ev_clr := (others => '0');
         if q_wr = '1' and q_reg = '1' and q_a(4 downto 0) = "00001" then
            ev_clr := qnice_data_i(3 downto 0);
         end if;
         events <= (events and not ev_clr) or ev_set;
         -- the bytes of a command: s_comm changed with the toggle, two clocks ago at least
         if ev_set(0) = '1' then
            comm_q <= s_comm;
         end if;

         -- the milliseconds, stopped while the core is paused
         if q_pause_s2 = '0' then
            if ms_sub = C_MS_CLOCKS - 1 then
               ms_sub <= 0;
               ms     <= ms + 1;
            else
               ms_sub <= ms_sub + 1;
            end if;
         end if;

         if q_wr = '1' and q_reg = '1' then
            case q_a(4 downto 0) is
               when "00011" =>
                  ctrl <= qnice_data_i(0);
               when "00100" | "00101" | "00110" =>
                  if busy = '0' then
                     req_kind <= q_a(1 downto 0);       -- 004: 00, 005: 01, 006: 10
                     req_val  <= qnice_data_i;
                     req_t    <= not req_t;
                     if q_a(1 downto 0) = "00" then
                        status_q <= qnice_data_i;
                     end if;
                  end if;
               when others =>
                  null;
            end case;
         end if;

         -- the CSR of the line CD-ROM (window 0xFFFF)
         if q_wr = '1' and q_csr = '1' and q_a = x"000" then
            csr_status <= qnice_data_i(3 downto 0);
         end if;

         -- the toggles are not reset: a request on its way is finished by the core side
         if rst_qnice_i = '1' then
            events     <= (others => '0');
            ctrl       <= '0';
            csr_status <= (others => '0');
         end if;
      end if;
   end process q_proc;

   -- the buffer, port A: QNICE (falling edge, read first)
   buf_a_proc : process (clk_qnice_i)
   begin
      if falling_edge(clk_qnice_i) then
         if q_wr = '1' and q_buf = '1' then
            buf(to_integer(unsigned(q_a(10 downto 0)))) <= qnice_data_i(7 downto 0);
         end if;
         buf_q <= buf(to_integer(unsigned(q_a(10 downto 0))));
      end if;
   end process buf_a_proc;

   -- the tables (falling edge, read first)
   tab_proc : process (clk_qnice_i)
   begin
      if falling_edge(clk_qnice_i) then
         if q_wr = '1' and q_tab = '1' then
            tab(to_integer(unsigned(q_a))) <= qnice_data_i;
         end if;
         tab_q <= tab(to_integer(unsigned(q_a)));
      end if;
   end process tab_proc;

   q_read_proc : process (all)
      variable idx : natural range 0 to 15;
   begin
      idx := to_integer(unsigned(q_a(3 downto 0)));
      qnice_data_o <= x"0000";
      if q_csr = '1' then
         if q_a = x"000" then
            qnice_data_o <= x"000" & csr_status;
         end if;
      elsif q_buf = '1' then
         qnice_data_o <= x"00" & buf_q;
      elsif q_tab = '1' then
         qnice_data_o <= tab_q;
      elsif q_reg = '1' and q_a(4) = '1' then
         if idx <= 13 then
            qnice_data_o <= x"00" & comm_q(8 * idx + 7 downto 8 * idx);
         end if;
      elsif q_reg = '1' then
         case q_a(3 downto 0) is
            when x"0" => qnice_data_o <= "0000000" & busy & "0000" & events;
            when x"2" => qnice_data_o <= std_logic_vector(ms);
            when x"3" => qnice_data_o <= "000000000000000" & ctrl;
            when x"4" => qnice_data_o <= status_q;
            when others => null;
         end case;
      end if;
   end process q_read_proc;

   --------------------------------------------------------------------------------------------------
   -- Core side (clk_sys)
   --------------------------------------------------------------------------------------------------

   s_proc : process (clk_sys_i)
      variable src : std_logic_vector(3 downto 0);
      variable n   : unsigned(11 downto 0);
   begin
      if rising_edge(clk_sys_i) then
         -- the events: every rising edge of a source toggles its bit
         src     := cd_reset_i & cd_data_end_i & cd_dout_send_i & cd_comm_send_i;
         s_src_d <= src;
         for i in 0 to 3 loop
            if src(i) = '1' and s_src_d(i) = '0' then
               s_ev_t(i) <= not s_ev_t(i);
            end if;
         end loop;
         if src(0) = '1' and s_src_d(0) = '0' then
            s_comm <= fast_seek_i & "0000000" & x"00" & cd_comm_i;   -- bytes 13, 12, 11-0
         end if;

         s_req_s1  <= req_t;
         s_req_s2  <= s_req_s1;
         s_ctrl_s1 <= ctrl;
         s_ctrl_s2 <= s_ctrl_s1;

         -- the requests of the Shell
         s_stat_get <= '0';
         s_dout_req <= '0';
         s_buf_q    <= buf(to_integer(s_addr));
         case s_state is
            when S_IDLE =>
               if s_req_s2 /= s_seen then
                  s_seen  <= s_req_s2;
                  s_kind  <= req_kind;   -- stable: written with the toggle (CORE.xdc)
                  s_val   <= req_val;
                  s_state <= S_TAKE;
               end if;

            when S_TAKE =>
               case s_kind is
                  when "00" =>
                     s_stat     <= s_val;
                     s_stat_get <= '1';
                     s_state    <= S_DONE;
                  when "01" =>
                     s_dout_req <= '1';
                     s_state    <= S_DONE;
                  when others =>
                     s_dm   <= s_val(15);
                     n      := unsigned(s_val(11 downto 0));
                     s_addr <= (others => '0');
                     if n = 0 then
                        s_state <= S_DONE;
                     else
                        if n > 2048 then
                           n := to_unsigned(2048, 12);
                        end if;
                        n      := n - 1;
                        s_last <= n(10 downto 0);
                        s_state <= S_RD;
                     end if;
               end case;

            when S_RD =>                   -- s_buf_q takes the byte of s_addr
               s_state <= S_WR;

            when S_WR =>                   -- the byte and CD_DATA_WR (SCSI.vhd takes its edge)
               s_data    <= s_buf_q;
               s_data_wr <= '1';
               s_state   <= S_LOW;

            when S_LOW =>
               s_data_wr <= '0';
               if s_addr = s_last then
                  s_state <= S_DONE;
               else
                  s_addr  <= s_addr + 1;
                  s_state <= S_RD;
               end if;

            when S_DONE =>
               s_ack_t <= s_seen;
               s_state <= S_IDLE;
         end case;

         -- a request on its way, or one that comes now, goes nowhere: done
         if rst_sys_i = '1' then
            s_seen    <= s_req_s2;
            s_ack_t   <= s_req_s2;
            s_data_wr <= '0';
            s_state   <= S_IDLE;
         end if;
      end if;
   end process s_proc;

   cd_mode_o     <= s_ctrl_s2;
   cd_stat_o     <= s_stat;
   cd_stat_get_o <= s_stat_get;
   cd_dout_req_o <= s_dout_req;
   cd_data_o     <= s_data;
   cd_data_wr_o  <= s_data_wr;
   cd_dm_o       <= s_dm;

end architecture synthesis;
