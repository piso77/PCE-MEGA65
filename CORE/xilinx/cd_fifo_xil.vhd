--------------------------------------------------------------------------------------------------
-- PC Engine for MEGA65, CD1: Xilinx replacements for the Altera FIFO megafunctions of the CD unit
-- (TurboGrafx16_MiSTer rtl/cd), from the CD study (port-studies/pcengine-cd/synth/src/fifo_xil.vhd)
--
--   CDDA_FIFO   scfifo 4096 x 32, show-ahead, sclr
--   CDSUBC_FIFO scfifo 490 (9-bit counter) x 8, show-ahead, sclr
--   SCSI_FIFO   dcfifo_mixed_widths 4096 x 8 / 8, show-ahead, aclr; the core runs both clocks
--               from CLK (SCSI.vhd), so this is a single-clock FIFO (wrclk used, rdclk ignored)
--
-- Same entity names and ports. All built on xil_fifo_sa (inferred block RAM, first-word-fall-
-- through). Behavioural equivalent, not cycle exact: empty drops two clocks after the first write
-- into an empty FIFO (scfifo: 1-3 clocks). Writes when full and reads when empty are ignored
-- (overflow/underflow checking ON).
--
-- port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
--------------------------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity xil_fifo_sa is
   generic (
      AW    : integer := 12;     -- address bits
      DW    : integer := 8;      -- data bits
      WORDS : integer := 4096    -- capacity (<= 2**AW)
   );
   port (
      clk   : in  std_logic;
      clr   : in  std_logic;     -- synchronous clear
      aclr  : in  std_logic := '0';
      data  : in  std_logic_vector(DW - 1 downto 0);
      wrreq : in  std_logic;
      rdreq : in  std_logic;
      q     : out std_logic_vector(DW - 1 downto 0);
      empty : out std_logic;
      full  : out std_logic
   );
end entity;

architecture rtl of xil_fifo_sa is
   type ram_t is array (0 to 2**AW - 1) of std_logic_vector(DW - 1 downto 0);
   signal mem    : ram_t;
   signal wr_ptr : unsigned(AW - 1 downto 0) := (others => '0');
   signal rd_ptr : unsigned(AW - 1 downto 0) := (others => '0');
   signal count  : integer range 0 to WORDS := 0;
   signal empty_q: std_logic := '1';
   signal full_i : std_logic;
   signal wr_en, rd_en : std_logic;
   signal rd_next: unsigned(AW - 1 downto 0);
   signal wr_next: unsigned(AW - 1 downto 0);
begin
   full_i  <= '1' when count = WORDS else '0';
   wr_en   <= wrreq and not full_i;
   rd_en   <= rdreq and not empty_q;
   rd_next <= rd_ptr + 1 when rd_en = '1' and to_integer(rd_ptr) /= WORDS - 1 else
              (others => '0') when rd_en = '1' else rd_ptr;
   wr_next <= wr_ptr + 1 when to_integer(wr_ptr) /= WORDS - 1 else (others => '0');

   -- block RAM: write port, read port addressed by the next read pointer
   process(clk)
   begin
      if rising_edge(clk) then
         if wr_en = '1' then
            mem(to_integer(wr_ptr)) <= data;
         end if;
         q <= mem(to_integer(rd_next));
      end if;
   end process;

   process(clk, aclr)
      variable cnt : integer range 0 to WORDS;
   begin
      if aclr = '1' then
         wr_ptr  <= (others => '0');
         rd_ptr  <= (others => '0');
         count   <= 0;
         empty_q <= '1';
      elsif rising_edge(clk) then
         if clr = '1' then
            wr_ptr  <= (others => '0');
            rd_ptr  <= (others => '0');
            count   <= 0;
            empty_q <= '1';
         else
            cnt := count;
            if wr_en = '1' then
               wr_ptr <= wr_next;
               cnt := cnt + 1;
            end if;
            if rd_en = '1' then
               cnt := cnt - 1;
            end if;
            rd_ptr <= rd_next;
            count  <= cnt;
            -- data written this clock at the address read this clock is not in q yet
            if cnt = 0 or (wr_en = '1' and wr_ptr = rd_next) then
               empty_q <= '1';
            else
               empty_q <= '0';
            end if;
         end if;
      end if;
   end process;

   empty <= empty_q;
   full  <= full_i;
end rtl;

library ieee;
use ieee.std_logic_1164.all;

entity CDDA_FIFO is
   port (
      clock : in  std_logic;
      data  : in  std_logic_vector(31 downto 0);
      rdreq : in  std_logic;
      sclr  : in  std_logic;
      wrreq : in  std_logic;
      empty : out std_logic;
      full  : out std_logic;
      q     : out std_logic_vector(31 downto 0)
   );
end CDDA_FIFO;

architecture xilinx of CDDA_FIFO is
begin
   f : entity work.xil_fifo_sa
      generic map (AW => 12, DW => 32, WORDS => 4096)
      port map (clk => clock, clr => sclr, aclr => '0', data => data, wrreq => wrreq,
                rdreq => rdreq, q => q, empty => empty, full => full);
end xilinx;

library ieee;
use ieee.std_logic_1164.all;

entity CDSUBC_FIFO is
   port (
      clock : in  std_logic;
      data  : in  std_logic_vector(7 downto 0);
      rdreq : in  std_logic;
      sclr  : in  std_logic;
      wrreq : in  std_logic;
      empty : out std_logic;
      full  : out std_logic;
      q     : out std_logic_vector(7 downto 0)
   );
end CDSUBC_FIFO;

architecture xilinx of CDSUBC_FIFO is
begin
   f : entity work.xil_fifo_sa
      generic map (AW => 9, DW => 8, WORDS => 490)
      port map (clk => clock, clr => sclr, aclr => '0', data => data, wrreq => wrreq,
                rdreq => rdreq, q => q, empty => empty, full => full);
end xilinx;

library ieee;
use ieee.std_logic_1164.all;

entity SCSI_FIFO is
   port (
      aclr    : in  std_logic := '0';
      data    : in  std_logic_vector(7 downto 0);
      rdclk   : in  std_logic;
      rdreq   : in  std_logic;
      wrclk   : in  std_logic;
      wrreq   : in  std_logic;
      q       : out std_logic_vector(7 downto 0);
      rdempty : out std_logic;
      wrfull  : out std_logic
   );
end SCSI_FIFO;

architecture xilinx of SCSI_FIFO is
begin
   f : entity work.xil_fifo_sa
      generic map (AW => 12, DW => 8, WORDS => 4096)
      port map (clk => wrclk, clr => '0', aclr => aclr, data => data, wrreq => wrreq,
                rdreq => rdreq, q => q, empty => rdempty, full => wrfull);
end xilinx;
