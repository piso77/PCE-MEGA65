-------------------------------------------------------------------------------------------------------------
-- PC Engine for MEGA65
--
-- Clock Generator using the Xilinx specific MMCME2_ADV:
--
--
--  Output     Output      Phase    Duty Cycle   Pk-to-Pk     Phase
--   Clock     Freq (MHz)  (degrees)    (%)     Jitter (ps)  Error (ps)
--
-- sdram_clk_o__85.90909______0.000______50.0__ (SDRAM controller, P2) _
-- sys_clk_o__42.95455______0.000______50.0__________________________
-- sdram_chip_clk_o_85.90909__200.455______50.0__ (SDRAM chip clock, P2) _
-- sdram_dq_clk_o__85.90909__270.000______50.0__ (SDRAM read data, P2) ___
--
-- P2: the SDRAM clocks as in MSX-MEGA65 (CORE/vhdl/clk.vhd of its build main-db6e2032, whose
-- SDRAM test measured the window on the board), without the run time phase shift of its SDRAM test
--
--
-- Input Clock   Freq (MHz)    Input Jitter (UI)
--
-- __primary_________100.000____________0.010
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
-------------------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

library unisim;
use unisim.vcomponents.all;

library xpm;
use xpm.vcomponents.all;

entity clk is
   port (
      sys_clk_i       : in  std_logic;   -- expects 100 MHz

      sys_clk_o       : out std_logic;   -- main's 42.954545 MHz clock (PCE clk_sys = 12 x NTSC colour carrier)
      sys_rst_o       : out std_logic;   -- main's reset, synchronized
      sdram_clk_o     : out std_logic;   -- 85.90909 MHz = 2 x sys_clk_o (PCE clk_ram: the SDRAM controller)
      sdram_rst_o     : out std_logic;   -- sdram's reset, synchronized

      -- P2: the clock of the SDRAM chip (pin SDRAM_CLK through an ODDR in mega65.vhd):
      -- sdram_clk_o at 200.455 degrees, the middle of the window that the SDRAM test of
      -- MSX-MEGA65 measured on the board (12 steps of 45/11 degrees = 5 ns of margin on each side).
      -- The output keeps the fine phase shift mode of MSX-MEGA65 (USE_FINE_PS, PSCLK =
      -- sdram_clk_o), with no shift: the same MMCM path as the measured one.
      sdram_chip_clk_o : out std_logic;
      -- P2: the clock of the SDRAM read data pad registers (sdram.v, DQ_CLK): sdram_clk_o at
      -- 270 degrees, 2.91 ns before the sdram_clk_o edge that takes the data
      sdram_dq_clk_o  : out std_logic
   );
end entity clk;

architecture rtl of clk is

signal clkfb1             : std_logic;
signal clkfb1_mmcm        : std_logic;
signal clkfb2             : std_logic;
signal clkfb2_mmcm        : std_logic;
signal clkfb3             : std_logic;
signal clkfb3_mmcm        : std_logic;
signal main_clk_mmcm      : std_logic;
signal sdram_clk_mmcm     : std_logic;
signal sdram_clk          : std_logic;
signal chip_clk_mmcm      : std_logic;
signal dq_clk_mmcm        : std_logic;

signal main_locked        : std_logic;

begin

   -------------------------------------------------------------------------------------
   -- Generate the PC Engine clock: VCO 100 MHz * 47.25 / 5 = 945 MHz
   -------------------------------------------------------------------------------------

   i_clk_main : MMCME2_ADV
      generic map (
         BANDWIDTH            => "OPTIMIZED",
         CLKOUT4_CASCADE      => FALSE,
         COMPENSATION         => "ZHOLD",
         STARTUP_WAIT         => FALSE,
         CLKIN1_PERIOD        => 10.000,    -- INPUT @ 100 MHz
         DIVCLK_DIVIDE        => 5,
         CLKFBOUT_MULT_F      => 47.250,
         CLKFBOUT_PHASE       => 0.000,
         CLKFBOUT_USE_FINE_PS => FALSE,
         CLKOUT0_DIVIDE_F     => 11.000,    -- 85.90909 MHz (945 MHz VCO / 11)
         CLKOUT0_PHASE        => 0.000,
         CLKOUT0_DUTY_CYCLE   => 0.500,
         CLKOUT0_USE_FINE_PS  => FALSE,
         CLKOUT1_DIVIDE       => 22,        -- 42.954545 MHz (945 MHz VCO / 22)
         CLKOUT1_PHASE        => 0.000,
         CLKOUT1_DUTY_CYCLE   => 0.500,
         CLKOUT1_USE_FINE_PS  => FALSE,
         CLKOUT2_DIVIDE       => 11,        -- 85.90909 MHz, the SDRAM chip clock (P2)
         CLKOUT2_PHASE        => 200.455,   -- 49 static steps of 45/11 degrees
         CLKOUT2_DUTY_CYCLE   => 0.500,
         CLKOUT2_USE_FINE_PS  => TRUE,
         CLKOUT3_DIVIDE       => 11,        -- 85.90909 MHz, the SDRAM read data clock (P2)
         CLKOUT3_PHASE        => 270.000,   -- 66 static steps of 45/11 degrees
         CLKOUT3_DUTY_CYCLE   => 0.500,
         CLKOUT3_USE_FINE_PS  => FALSE
      )
      port map (
         -- Output clocks
         CLKFBOUT            => clkfb3_mmcm,
         CLKOUT0             => sdram_clk_mmcm,
         CLKOUT1             => main_clk_mmcm,
         CLKOUT2             => chip_clk_mmcm,
         CLKOUT3             => dq_clk_mmcm,
         -- Input clock control
         CLKFBIN             => clkfb3,
         CLKIN1              => sys_clk_i,
         CLKIN2              => '0',
         -- Tied to always select the primary input clock
         CLKINSEL            => '1',
         -- Ports for dynamic reconfiguration
         DADDR               => (others => '0'),
         DCLK                => '0',
         DEN                 => '0',
         DI                  => (others => '0'),
         DO                  => open,
         DRDY                => open,
         DWE                 => '0',
         -- Ports for dynamic phase shift
         PSCLK               => sdram_clk,
         PSEN                => '0',
         PSINCDEC            => '0',
         PSDONE              => open,
         -- Other control and status signals
         LOCKED              => main_locked,
         CLKINSTOPPED        => open,
         CLKFBSTOPPED        => open,
         PWRDWN              => '0',
         RST                 => '0'
      ); -- i_clk_main

   -------------------------------------------------------------------------------------
   -- Output buffering
   -------------------------------------------------------------------------------------

   clkfb3_bufg : BUFG
      port map (
         I => clkfb3_mmcm,
         O => clkfb3
      );

   sdram_clk_bufg : BUFG
      port map (
         I => sdram_clk_mmcm,
         O => sdram_clk
      );
   sdram_clk_o <= sdram_clk;

   chip_clk_bufg : BUFG
      port map (
         I => chip_clk_mmcm,
         O => sdram_chip_clk_o
      );

   dq_clk_bufg : BUFG
      port map (
         I => dq_clk_mmcm,
         O => sdram_dq_clk_o
      );

   main_clk_bufg : BUFG
      port map (
         I => main_clk_mmcm,
         O => sys_clk_o
      );

   -------------------------------------
   -- Reset generation
   -------------------------------------

   i_xpm_cdc_async_rst_main : xpm_cdc_async_rst
      generic map (
         RST_ACTIVE_HIGH => 1,
         DEST_SYNC_FF    => 6
      )
      port map (
         src_arst  => not main_locked,   -- 1-bit input: Source reset signal.
         dest_clk  => sys_clk_o,        -- 1-bit input: Destination clock.
         dest_arst => sys_rst_o         -- 1-bit output: src_rst synchronized to the destination clock domain.
                                         -- This output is registered.
      );

   i_xpm_cdc_async_rst_sdram : xpm_cdc_async_rst
      generic map (
         RST_ACTIVE_HIGH => 1,
         DEST_SYNC_FF    => 6
      )
      port map (
         src_arst  => not main_locked,   -- 1-bit input: Source reset signal.
         dest_clk  => sdram_clk,         -- 1-bit input: Destination clock.
         dest_arst => sdram_rst_o        -- 1-bit output: src_rst synchronized to the destination clock domain.
                                         -- This output is registered.
      );

end architecture rtl;

