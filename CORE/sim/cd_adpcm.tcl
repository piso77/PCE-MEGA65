# cd_adpcm.tcl: the ADPCM bench of tb_cd_sys.sv (PC Engine CD1 S3), run by run_cd_sys.sh with
# +adpcm=1 (the snapshot compiled with DEBUG=wave): the signals of the ADPCM of the CD unit into
# the VCD file $ADPCM_VCD for adpcm_check.py. The MSM5205 decodes a nibble when DEC_EXEC is 1
# (DEC_DATA), its SOUT is new one clock later; AD_S is the ADPCM output of the CD unit.
# done by Paolo Pisati in 2026 and licensed under GPL v3
set cdu /tb_cd_sys/dut/i_pce_core/pce_top/generate_cd/CDU
open_vcd $::env(ADPCM_VCD)
log_vcd [list $cdu/ADPCM_PLAY $cdu/ADPCM_FREQ $cdu/AD_S $cdu/MSM5205/DEC_EXEC $cdu/MSM5205/DEC_DATA $cdu/MSM5205/SOUT]
run all
close_vcd
quit
