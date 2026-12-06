#!/bin/bash
# The source files of the PC Engine core (CORE/TurboGrafx16_MiSTer + the MEGA65 parts), one per
# line, as "<kind> <path>" with kind sv, v, vhdl (VHDL-2008) or vhdl93. Used by the xsim benches
# and kept in step with the Vivado project by hand (CORE-R6.xpr, xilinx/update_xpr.sh). Packages
# and entities come before their users (xvhdl resolves "entity work.x" when it analyses a file).
#
# Not used from upstream: TurboGrafx16.sv (replaced by rtl/pce_core.sv), sys/iir_filter.v (the
# framework has the same module, M2M/vhdl/controllers/MiSTer/iir_filter.v, with its declarations
# in order), rtl/dpram.vhd (xilinx/dpram_xil.vhd), the Altera FIFOs of cd/ (xilinx/cd_fifo_xil.vhd),
# cheatcodes.sv (CHEATS = 0: a component that is not elaborated), ddram.sv, cache_2way.sv, mb128.sv, xe1ap.v,
# hps_ext.v, pll*. rtl/sdram.v is the MEGA65 version of the fork (P2: the HuCard ROM).
CORE=$(cd "$(dirname "$0")/.." && pwd)
UP=$CORE/TurboGrafx16_MiSTer/rtl
echo "sv $UP/color_mix.sv"
echo "sv $CORE/../M2M/vhdl/controllers/MiSTer/iir_filter.v"
echo "v $UP/sdram.v"
echo "sv $CORE/rtl/pce_core.sv"
echo "sv $UP/mb128.sv"
echo "sv $CORE/xilinx/dpram_difclk_xil.sv"
echo "vhdl93 $CORE/xilinx/dpram_xil.vhd"
for f in HUC6280_PKG.vhd HUC6280_MC.vhd AddSubBCD.vhd HUC6280_ALU.vhd HUC6280_AG.vhd HUC6280_CPU.vhd \
         psg.vhd HUC6280.vhd; do
    echo "vhdl93 $UP/HUC6280/$f"
done
# CD1: the CD unit (CD_UNIT = 1) with the Xilinx FIFOs, and the Arcade Card (instantiated, off)
echo "sv $UP/arcade.sv"
echo "vhdl93 $UP/CEGen.vhd"
echo "vhdl93 $CORE/xilinx/cd_fifo_xil.vhd"
for f in MSM5205.vhd SCSI.vhd cd.vhd; do
    echo "vhdl93 $UP/cd/$f"
done
for f in huc6202.vhd huc6260.vhd huc6270.vhd pce_top.vhd; do
    echo "vhdl93 $UP/$f"
done
