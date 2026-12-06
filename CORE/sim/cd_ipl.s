; cd_ipl.s: the test program of tb_cd_sys.sv (PC Engine CD1 S2, S3) on the synthetic disc of
; make_cd_disc.py. The System Card loads it from the IPL record of the disc (16 sectors to $4000,
; MPR2-6 = banks $80-$84) and jumps to $4000; it marks that it runs, reads 4 sectors with the
; cd_read routine of the System Card and marks the result:
;   $BFF0/$BFF1 (CD RAM 7FF0h): A5 5A   the program runs
;   $BFF2: C3 = cd_read returned 0 (the bench compares the sectors in the CD RAM), EE = error
;          (the code in $BFF3)
; With the mode 1 of make_cd_disc.py (its settings at $4100: mode, the first ADPCM record (3
; bytes, big endian), the number of records, the rate) it then plays ADPCM from the disc with
; the routines of the System Card: ad_reset, ad_trans (the records into the ADPCM RAM from 0),
; ad_play (from 0, records x 2048 bytes, the rate, one play that stops at the end), and waits
; until ad_stat says the play has ended:
;   $BFF4: A1 = ad_trans returned 0, A2 = ad_play started, AD = the play has ended;
;          E1 / E2 = ad_trans / ad_play failed (the code in $BFF5)
; done by Paolo Pisati in 2026 and licensed under GPL v3

        .setcpu "huc6280"

_al     = $20F8                 ; the pseudo registers of the System Card
_ah     = $20F9
_bl     = $20FA
_bh     = $20FB
_cl     = $20FC
_ch     = $20FD
_dl     = $20FE
_dh     = $20FF
cd_read = $E009
ad_reset = $E030
ad_trans = $E033
ad_play = $E03C
ad_stat = $E045
cfg     = $4100                 ; the settings of make_cd_disc.py

        .segment "CODE"
start:  lda #$A5
        sta $BFF0
        lda #$5A
        sta $BFF1
        stz _cl                 ; record 40 (from the start of the data track)
        stz _ch
        lda #40
        sta _dl
        lda #3                  ; to the bank in _bl, through MPR3 ($6000)
        sta _dh
        lda #$86
        sta _bl
        lda #4                  ; 4 sectors (8 KB: bank $86)
        sta _al
        jsr cd_read
        cmp #0
        bne fail
        lda #$C3
        sta $BFF2
        lda cfg                 ; mode 1: the ADPCM test
        cmp #1
        bne loop
        jsr ad_reset
        lda cfg+1               ; the records into the ADPCM RAM from address 0
        sta _cl
        lda cfg+2
        sta _ch
        lda cfg+3
        sta _dl
        lda cfg+4
        sta _al
        stz _bl
        stz _bh
        stz _dh                 ; _dh = 0: the address is in _bx
        jsr ad_trans
        cmp #0
        bne tfail
        lda #$A1
        sta $BFF4
        stz _bl                 ; play from 0
        stz _bh
        stz _al                 ; records x 2048 bytes
        lda cfg+4
        asl a
        asl a
        asl a
        sta _ah
        lda cfg+5               ; the rate
        sta _dh
        stz _dl                 ; these parameters, one play (it stops at the end)
        jsr ad_play
        cmp #0
        bne pfail
        lda #$A2
        sta $BFF4
wait:   jsr ad_stat
        cmp #0
        bne wait
        lda #$AD
        sta $BFF4
loop:   bra loop
fail:   sta $BFF3
        lda #$EE
        sta $BFF2
        bra loop
tfail:  sta $BFF5
        lda #$E1
        sta $BFF4
        bra loop
pfail:  sta $BFF5
        lda #$E2
        sta $BFF4
        bra loop
