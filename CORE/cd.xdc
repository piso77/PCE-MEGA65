## PC Engine for MEGA65: the constraints of the CD-ROM (CD1), for a build with C_PCE_CD of
## vhdl/globals.vhd (V1.0 has none: this file is in neither project; a build with the CD lists
## it in CORE-R6.xpr only: the R3 board has no SDRAM for the CD RAM, so no CD).
## Moved from CORE.xdc in V1.0. V1.0 puts i_pce_cd_link into the generate gen_cd of main.vhd, so
## the cells are found by name below any instance path (not yet checked in a build).
##
## port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3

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
set_max_delay 8 -datapath_only -from [get_clocks qnice_clk] -to [get_pins -hierarchical -filter {NAME =~ */i_pce_cd_link/s_req_s1_reg/D || NAME =~ */i_pce_cd_link/s_ctrl_s1_reg/D || NAME =~ */i_pce_cd_link/s_kind_reg[*]/D || NAME =~ */i_pce_cd_link/s_val_reg[*]/D}]
set_max_delay 8 -datapath_only -from [get_clocks main_clk] -to [get_pins -hierarchical -filter {NAME =~ */i_pce_cd_link/q_ev_s1_reg[*]/D || NAME =~ */i_pce_cd_link/q_ack_s1_reg/D || NAME =~ */i_pce_cd_link/q_pause_s1_reg/D || NAME =~ */i_pce_cd_link/comm_q_reg[*]/D}]
