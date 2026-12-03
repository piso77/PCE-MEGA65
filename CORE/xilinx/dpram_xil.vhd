--------------------------------------------------------------
-- Xilinx replacement for TurboGrafx16_MiSTer rtl/dpram.vhd, entity dpram
-- (altsyncram BIDIR_DUAL_PORT). Same entity name, generics and ports.
--
-- Only the VHDL callers use this entity (pce_top, huc6270, huc6260, psg, cd) plus
-- the study top, which connects every port. dpram_difclk and spram are only
-- instantiated from (System)Verilog in the core, they are SV modules in
-- dpram_xil.sv: Vivado ignores VHDL port defaults when a VHDL entity is
-- instantiated from Verilog (MSX P0 trap).
--
-- Behaviour kept from the altsyncram setup:
--   * one clock, unregistered output (data one clock after the address)
--   * read-during-write on the same port returns the new data (write first)
--   * enable_x is a clock enable of the port
--   * cs_x = '0' blocks the write and forces q_x to disable_value
--   * mem_init_file: Quartus .mif, "ADDR : DATA;" with any white space, hex radix
--     (all .mif files of this core), opened in C_MIF_DIR (pce_mif_pkg).
--------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

package pce_mif_pkg is
   -- the .mif files of the core, seen from the Vivado run directory (CORE/CORE-R6.runs/synth_1)
   -- and from the xsim work directory (CORE/sim/work): both are two levels below CORE
   constant C_MIF_DIR : string := "../../TurboGrafx16_MiSTer/rtl/";
   function name_given(fname : string) return boolean;
   function hexval(c : character) return integer;
end package;

package body pce_mif_pkg is
   function name_given(fname : string) return boolean is
   begin
      for i in fname'range loop
         if fname(i) /= ' ' then
            return true;
         end if;
      end loop;
      return false;
   end function;

   function hexval(c : character) return integer is
   begin
      case c is
         when '0' to '9' => return character'pos(c) - character'pos('0');
         when 'a' to 'f' => return character'pos(c) - character'pos('a') + 10;
         when 'A' to 'F' => return character'pos(c) - character'pos('A') + 10;
         when others     => return -1;
      end case;
   end function;
end package body;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.pce_mif_pkg.all;

entity dpram is
   generic (
      addr_width    : integer := 8;
      data_width    : integer := 8;
      mem_init_file : string := " ";
      disable_value : std_logic := '1'
   );
   port (
      clock     : in  std_logic;
      address_a : in  std_logic_vector(addr_width-1 downto 0);
      data_a    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
      enable_a  : in  std_logic := '1';
      wren_a    : in  std_logic := '0';
      q_a       : out std_logic_vector(data_width-1 downto 0);
      cs_a      : in  std_logic := '1';

      address_b : in  std_logic_vector(addr_width-1 downto 0) := (others => '0');
      data_b    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
      enable_b  : in  std_logic := '1';
      wren_b    : in  std_logic := '0';
      q_b       : out std_logic_vector(data_width-1 downto 0);
      cs_b      : in  std_logic := '1'
   );
end entity;

architecture xilinx of dpram is
   type ram_t is array (0 to 2**addr_width - 1) of std_logic_vector(data_width - 1 downto 0);

   -- Quartus .mif: header until the word BEGIN, then "addr : data [data ...];" lines
   -- until END. Spaces / tabs anywhere, "--" comments. Zeros without a file.
   impure function init_ram return ram_t is
      file     f      : text;
      variable status : file_open_status;
      variable l      : line;
      variable mem    : ram_t := (others => (others => '0'));
      variable c      : character;
      variable ok     : boolean;
      variable inbody : boolean := false;
      variable done   : boolean := false;
      variable acc    : integer;
      variable nd     : integer;
      variable addr   : integer;
      variable gotadr : boolean;
      variable prev   : character;
      variable buf    : string(1 to 256);
      variable len    : integer;
   begin
      if not name_given(mem_init_file) then
         return mem;
      end if;
      file_open(status, f, C_MIF_DIR & mem_init_file, read_mode);
      assert status = open_ok report "dpram: cannot open " & C_MIF_DIR & mem_init_file severity failure;
      while not endfile(f) and not done loop
         readline(f, l);
         len := 0;
         loop
            read(l, c, ok);
            exit when not ok or len = buf'high;
            len := len + 1;
            buf(len) := c;
         end loop;
         if not inbody then
            for i in 1 to len - 4 loop
               if buf(i to i + 4) = "BEGIN" then
                  inbody := true;
               end if;
            end loop;
         else
            acc := 0; nd := 0; gotadr := false; addr := 0; prev := ' ';
            for i in 1 to len + 1 loop
               if i <= len then c := buf(i); else c := ';'; end if;
               exit when c = '-' and prev = '-';
               if c = 'E' and i + 2 <= len and nd = 0 and not gotadr then
                  if buf(i to i + 2) = "END" then
                     done := true;
                     exit;
                  end if;
               end if;
               if hexval(c) >= 0 then
                  acc := acc * 16 + hexval(c);
                  nd  := nd + 1;
               elsif c = ':' then
                  if nd > 0 then addr := acc; gotadr := true; end if;
                  acc := 0; nd := 0;
               elsif c = ' ' or c = HT or c = ';' then
                  if nd > 0 and gotadr then
                     if addr < 2**addr_width then
                        mem(addr) := std_logic_vector(to_unsigned(acc, data_width));
                     end if;
                     addr := addr + 1;
                     acc := 0; nd := 0;
                  end if;
                  exit when c = ';';
               end if;
               prev := c;
            end loop;
         end if;
      end loop;
      file_close(f);
      return mem;
   end function;

   shared variable ram : ram_t := init_ram;
   signal q0 : std_logic_vector(data_width - 1 downto 0);
   signal q1 : std_logic_vector(data_width - 1 downto 0);
begin
   process(clock)
   begin
      if rising_edge(clock) then
         if enable_a = '1' then
            if wren_a = '1' and cs_a = '1' then
               ram(to_integer(unsigned(address_a))) := data_a;
               q0 <= data_a;
            else
               q0 <= ram(to_integer(unsigned(address_a)));
            end if;
         end if;
      end if;
   end process;

   process(clock)
   begin
      if rising_edge(clock) then
         if enable_b = '1' then
            if wren_b = '1' and cs_b = '1' then
               ram(to_integer(unsigned(address_b))) := data_b;
               q1 <= data_b;
            else
               q1 <= ram(to_integer(unsigned(address_b)));
            end if;
         end if;
      end if;
   end process;

   q_a <= q0 when cs_a = '1' else (others => disable_value);
   q_b <= q1 when cs_b = '1' else (others => disable_value);
end xilinx;
