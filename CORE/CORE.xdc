## PC Engine for MEGA65
##
## based on VIC 20 for MEGA65 (VIC20MEGA65), MEGA65 port done by MJoergen in 2024
## port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3

## clk.vhd: 945 MHz VCO, /11 = 85.909 MHz (clk_ram: the SDRAM controller since P2),
## /22 = 42.954545 MHz (PC Engine clk_sys = M2M main and video clock)
create_generated_clock -name sdram_clk [get_pins CORE/clk_inst/i_clk_main/CLKOUT0]
create_generated_clock -name main_clk  [get_pins CORE/clk_inst/i_clk_main/CLKOUT1]

## P2: the R6 SDRAM with the HuCard ROM: sdram.xdc (only in CORE-R6.xpr; V1.0: the R3 board has
## no SDRAM, its HuCard is in 512 KB of BRAM, CORE/vhdl/mega65.vhd rom_sdram). On R3 sdram_clk has
## no loads.

# P3: mb128.sv (upstream, unchanged) clears bk_written on clk_sys whenever bk_address is in
# 0800h-0BFFh, and pce_bram_sd.vhd drives bk_address on the QNICE clock (the bk port of the MB128
# RAM). bk_address stays parked at 0800h except while a file is copied; sampling it without a
# synchronizer only moves the moment bk_written clears (a write of the MB128 sets it and wins), so
# no write is lost. Build main-a7aaa292 without this: WNS -6.943 ns on this path alone.
set_max_delay 8 -datapath_only -from [get_clocks qnice_clk] -to [get_pins -hierarchical -filter {NAME =~ *i_mb128/bk_written_reg/D}]

## CD1: the constraints of cd_link are in cd.xdc, which only a build with the CD-ROM lists in its
## project (V1.0: none; C_PCE_CD of vhdl/globals.vhd).
