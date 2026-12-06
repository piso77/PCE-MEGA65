## PC Engine for MEGA65
##
## based on VIC 20 for MEGA65 (VIC20MEGA65), MEGA65 port done by MJoergen in 2024
## port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3

## clk.vhd: 945 MHz VCO, /11 = 85.909 MHz (clk_ram: the SDRAM controller since P2),
## /22 = 42.954545 MHz (PC Engine clk_sys = M2M main and video clock)
create_generated_clock -name sdram_clk [get_pins CORE/clk_inst/i_clk_main/CLKOUT0]
create_generated_clock -name main_clk  [get_pins CORE/clk_inst/i_clk_main/CLKOUT1]

## P2: the R6 SDRAM (IS42S16320F-6, CL2 at 85.909 MHz, rtl/sdram.v of the fork) with the HuCard
## ROM. The IO structure, the clocks and the pin constraints are those of MSX-MEGA65 P2 (build
## main-db6e2032), where the SDRAM test of the Help menu measured the window of the board.
## The chip clock: CLKOUT2 = sdram_clk at 200.455 degrees (6.48 ns later) through the ODDR
## i_sdram_clk to the pin: the middle of the window that the SDRAM test of MSX-MEGA65 measured
## on hardware. The fine phase shift stays at 0 (no tester in this core).
## The read data clock: CLKOUT3 = sdram_clk at 270 degrees, the pad registers of the read data.
create_generated_clock -name sdram_chip_clk [get_pins CORE/clk_inst/i_clk_main/CLKOUT2]
create_generated_clock -name sdram_dq_clk   [get_pins CORE/clk_inst/i_clk_main/CLKOUT3]
create_generated_clock -name sdram_clk_pin -source [get_pins CORE/i_sdram_clk/C] -multiply_by 1 [get_ports sdram_clk_o]

## Command, address, DQM and write data: launched by sdram_clk from the I/O cell registers, taken
## by the chip at the next chip clock edge (6.48 ns later). tIS 1.5 ns, tIH 0.8 ns, board skew.
set sdram_out [get_ports {sdram_cke_o sdram_cs_n_o sdram_ras_n_o sdram_cas_n_o sdram_we_n_o sdram_ba_o[*] sdram_a_o[*] sdram_dqml_o sdram_dqmh_o sdram_dq_io[*]}]
set_output_delay -clock sdram_clk_pin -max [expr 1.5 + 0.5] $sdram_out
set_output_delay -clock sdram_clk_pin -min [expr -0.8 + 0.1] $sdram_out
set_property IOB TRUE $sdram_out

## Read data: tAC 6.0 ns, tOH 2.5 ns after a chip clock edge, plus clock and data traces. With CL2
## the pad register (sdram.v dq_pad, DQ_CLK = 1) takes the data of a chip clock edge at the
## second sdram_dq_clk edge after it, 2.91 ns before the clk_ram edge 3 clk_ram after the READ,
## where data_reg takes it from the pad register. With the chip clock at 200 degrees, clk_ram
## itself would sample 1.5 ns after the end of the data (tOH), so the pads sample on the earlier
## clock. No -hold: the data does not stay for two cycles, so the hold check stays at the first
## edge (a "-hold 1" hid a -2.57 ns hold violation in MegaX).
set_input_delay -clock sdram_clk_pin -max [expr 6.0 + 0.5 + 0.5] [get_ports {sdram_dq_io[*]}]
set_input_delay -clock sdram_clk_pin -min [expr 2.5 + 0.1 + 0.1] [get_ports {sdram_dq_io[*]}]
set_property IOB TRUE [get_ports {sdram_dq_io[*]}]
set_multicycle_path 2 -setup -end -from [get_clocks sdram_clk_pin] -to [get_clocks sdram_dq_clk]

## The CPU request (rd and the ROM address of the mapper, clk_sys logic) is taken by sdram.v into
## its rq_* registers at q = 0 of a CPU slot: the clk_ram edge 2 clk_ram after the clk_sys edge
## that launched it (clkref edge seen at the next clk_ram edge, q = 0 at the one after), which is
## always a clk_sys edge. The download word and address (also clk_sys) are stable for many clocks
## when an own slot takes them. All other clk_sys <-> clk_ram paths (clkref, we_req, rd_rdy,
## dout, we_ack) are single cycle of clk_ram and keep the default analysis.
set sdram_rq [get_cells -hierarchical -filter {IS_SEQUENTIAL && NAME =~ CORE/main_inst/i_pce_core/rom_sdram/rq_*}]
set_multicycle_path -setup -end 2 -from [get_clocks main_clk] -to $sdram_rq
set_multicycle_path -hold  -end 1 -from [get_clocks main_clk] -to $sdram_rq

# P3: mb128.sv (upstream, unchanged) clears bk_written on clk_sys whenever bk_address is in
# 0800h-0BFFh, and pce_bram_sd.vhd drives bk_address on the QNICE clock (the bk port of the MB128
# RAM). bk_address stays parked at 0800h except while a file is copied; sampling it without a
# synchronizer only moves the moment bk_written clears (a write of the MB128 sets it and wins), so
# no write is lost. Build main-a7aaa292 without this: WNS -6.943 ns on this path alone.
set_max_delay 8 -datapath_only -from [get_clocks qnice_clk] -to [get_pins -hierarchical -filter {NAME =~ *i_mb128/bk_written_reg/D}]

## CD1: cd_link (vhdl/pce_cd_link.vhd, instance i_pce_cd_link of main.vhd) between the QNICE clock
## (its registers, on the falling edge) and clk_sys (the CD unit). The framework does not declare
## the two clocks asynchronous, so without these lines Vivado times the crossings as synchronous
## paths (like the MB128 path above). The shapes, bounded as the M2M generic CDC does (common.xdc:
## 8 ns, -datapath_only):
##  * toggles and levels into two flip-flops (ASYNC_REG): req_t, ctrl -> s_req_s1, s_ctrl_s1;
##    s_ev_t, s_ack_t and the pause -> q_ev_s1, q_ack_s1, q_pause_s1
##  * the data of a request (req_kind, req_val -> s_kind, s_val) and of a command (s_comm ->
##    comm_q): the other side takes it two clocks after its toggle passed the synchronizer (40 ns
##    and more after the launch), so 8 ns keeps it stable at the capture
## The 2 KB buffer is a block RAM with one port in each clock: no timed path through the array.
set_max_delay 8 -datapath_only -from [get_clocks qnice_clk] -to [get_pins -hierarchical -filter {NAME =~ CORE/main_inst/i_pce_cd_link/s_req_s1_reg/D || NAME =~ CORE/main_inst/i_pce_cd_link/s_ctrl_s1_reg/D || NAME =~ CORE/main_inst/i_pce_cd_link/s_kind_reg[*]/D || NAME =~ CORE/main_inst/i_pce_cd_link/s_val_reg[*]/D}]
set_max_delay 8 -datapath_only -from [get_clocks main_clk] -to [get_pins -hierarchical -filter {NAME =~ CORE/main_inst/i_pce_cd_link/q_ev_s1_reg[*]/D || NAME =~ CORE/main_inst/i_pce_cd_link/q_ack_s1_reg/D || NAME =~ CORE/main_inst/i_pce_cd_link/q_pause_s1_reg/D || NAME =~ CORE/main_inst/i_pce_cd_link/comm_q_reg[*]/D}]
