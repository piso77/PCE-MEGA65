; cd_ipl.s: the test program of tb_cd_sys.sv (PC Engine CD1 S2) on the synthetic disc of
; make_cd_disc.py. The System Card loads it from the IPL record of the disc (16 sectors to $4000,
; MPR2-6 = banks $80-$84) and jumps to $4000; it marks that it runs, reads 4 sectors with the
; cd_read routine of the System Card and marks the result:
;   $BFF0/$BFF1 (CD RAM 7FF0h): A5 5A   the program runs
;   $BFF2: C3 = cd_read returned 0 (the bench compares the sectors in the CD RAM), EE = error
;          (the code in $BFF3)
; done by Paolo Pisati in 2026 and licensed under GPL v3

        .setcpu "huc6280"

_al     = $20F8                 ; the pseudo registers of the System Card
_bl     = $20FA
_cl     = $20FC
_ch     = $20FD
_dl     = $20FE
_dh     = $20FF
cd_read = $E009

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
loop:   bra loop
fail:   sta $BFF3
        lda #$EE
        sta $BFF2
        bra loop
