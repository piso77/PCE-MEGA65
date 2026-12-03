#!/bin/bash
# The source files of the SMS core (CORE/SMS_MiSTer + the MEGA65 parts), one per line, as
# "<kind> <path>" with kind sv, v, vhdl (VHDL-2008) or vhdl93. Used by the xsim benches and
# kept in step with the Vivado project by hand (CORE-R6.xpr). Packages come before their users
# (xvhdl compiles in the order given): VM2413/vm2413.vhd, jt89/jt89.vhd (jt89_pkg).
#
# Not used from upstream: SMS.sv (replaced by rtl/sms_core.sv), sdram.sv (cartridge in BRAM),
# spram/dpram/sprom.vhd (xilinx/sms_ram_xil.vhd), savestates*.sv, savestate_ui.sv,
# compressor.sv, lightgun.sv, sega_controller.sv (not instantiated by sms_core.sv).
CORE=$(cd "$(dirname "$0")/.." && pwd)
UP=$CORE/SMS_MiSTer/rtl
for f in cheatcodes.sv keyboard.sv opll_snapshot.sv MC8123.v parts.v SEGASYS1_PRGDEC.v; do
    echo "sv $UP/$f"
done
echo "sv $CORE/rtl/sms_core.sv"
for f in jt89.v jt89_noise.v jt89_vol.v jt89_mixer.v jt89_tone.v; do echo "v $UP/jt89/$f"; done
for f in T80/T80_Reg.vhd T80/T80_MCode.vhd T80/T80_ALU.vhd T80/T80.vhd T80/T80s.vhd T80/T80pa.vhd \
         jt89/jt89.vhd video.vhd vdp_sprite_shifter.vhd vdp_sprites.vhd vdp_background.vhd vdp_main.vhd \
         vdp_cram.vhd vdp.vhd mapper_detect.vhd mapper_ctrl.vhd memory_decode.vhd memory_bus.vhd \
         evolution_rom_address.vhd evolution_mapper.vhd eeprom_93c46.vhd cart_eeprom.vhd io.vhd \
         AudioMix.vhd system.vhd; do
    echo "vhdl $UP/$f"
done
echo "vhdl93 $CORE/xilinx/sms_ram_xil.vhd"
for f in vm2413 attacktable controller envelopegenerator envelopememory feedbackmemory lineartable \
         operator outputgenerator outputmemory phasegenerator phasememory registermemory sinetable \
         slotcounter temporalmixer voicememory voicerom opll; do
    echo "vhdl93 $UP/VM2413/$f.vhd"
done
