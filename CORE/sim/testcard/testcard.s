; testcard.s: test HuCard of the xsim bench (PC Engine for MEGA65, P1, P2, P2B, P3)
;
; Bank 0 (8 KB, E000-FFFF after reset); make_card.py adds the banks 1-63 (512 KB in all).
; Assembled with -D BIGCARD=1 (P2): the 2.5 MB HuCard of Street Fighter II (make_card.py adds the
; banks 1-319): the ROM BANKS row checks 7 bytes of each bank 1-63, row 17 the banks 64-319
; through the SF2 mapper (see test_sf2), and the result goes into a record in the backup RAM
; (write_rec) that the bench reads.
;
; P2B: the backup RAM (bank F7 through MPR3: 6000-67FF) and the pads. The card uses only the
; last 64 bytes of the backup RAM (67C0-67FF), where a game saves last (the directory of the
; backup RAM grows from 6010 upwards): on the MEGA65 mount a backup RAM file of its own for it.
;
;   67C0-67CF  pattern test (row 19): written with two patterns, read back, the old bytes put back
;   67D0-67DF  the record of the SF2 card (BIGCARD, write_rec)
;   67E0-67EF  the input log, read by the bench: "M65PAD", the inputs seen so far: pad 1 (as the
;              PAD row), III-VI of a 6-button pad 1 (bits 0-3), pad 2 through a Turbo Tap (as the
;              PAD row: bit 0 up, 1 right, 2 down, 3 left, 4 I), then zeros and A5h; a byte is
;              written only when it changed
;   67F0-67FF  the boot count (row 20): "M65BRM", the count (16 bit), count lo xor hi xor A5h, 5Ah:
;              one more at every start of the card, 1 when the record is not there
;
; The main loop reads the pad port twice per frame like a game that knows the 6-button pad and the
; Turbo Tap: CLR, then pads 1-5 (SEL 1: directions, SEL 0: buttons, SEL 1 again: the next pad of
; a Turbo Tap). A 6-button pad answers every other scan with its second half: all four directions
; low (how a game finds it) and III, IV, V, VI instead of I, II, Select, Run. Without a Turbo Tap
; all five reads are pad 1; with one, the second read is pad 2: it counts for the TURBO TAP row
; only while pad 1 is idle in the same scan, so pad 1 alone can never turn the row green.
; The tests run once after reset; each one shows a status block on its row (green pass, red
; fail, yellow waiting), the bench (tb_core.sv) checks the pixels:
;
;   row  5  CPU            BCD and binary ADC/SBC, flags, SXY/SAX/SAY, CLA/CLX/CLY, SMB/RMB,
;                          BBR/BBS, TSB/TRB, TST, SET (T flag ADC), BSR
;   row  6  BLOCK MOVES    TII, TDD, TIN, TIA, TAI
;   row  7  CPU SPEED      loop counts of one frame at 7.16 MHz (CSH) and 1.79 MHz (CSL):
;                          ratio 3..5
;   row  8  WORK RAM       2400-3FFF pattern
;   row  9  ROM BANKS      banks 1-63 through MPR2: 4 bytes each (make_card.py)
;   row 10  VRAM DMA       VRAM to VRAM DMA of 256 words, end interrupt, read back
;   row 11  VBL + RASTER   VBL and RCR interrupts: 3..5 RCR interrupts in 4 frames
;   row 12  TIMER IRQ      380..560 timer interrupts in 4 frames (6991 Hz)
;   row 13  VCE PALETTE    4 colors written and read back
;   row 14  SUPERGRAFX     second VDC (0010-0013) with its own VRAM: green, else no block
;   row 15  PAD            yellow until all 8 inputs were seen, then green
;   row 16  PSG            channel 0 plays a 440 Hz square wave from the start (no block)
;   row 17  SF2 BANKS      BIGCARD only: banks 64-319, 7 bytes each, through MPR2 and the SF2
;                          bank register (a write to 1FF0-1FF3 of a ROM bank: page 0-3)
;   row 18  verdict        "ALL TESTS PASS" (rows 5-13 and 19, BIGCARD 17 too, green) or
;                          "TEST FAILED"
;   row 19  BACKUP RAM     the pattern test at 67C0 (P2B)
;   row 20  BOOT COUNT     the count in hex; green: the record was there (the backup RAM came
;                          back from its file or a reset), yellow: new (P2B)
;   row 21  6-BUTTON       yellow until III, IV, V and VI of pad 1 were seen, then green (P2B)
;   row 23  MB128          P3: the record in the MB128 written and read back: green, red; no
;                          block without an MB128 (the menu line MB128 off)
;   row 24  MB128 COUNT    P3: the count of the record in the MB128 in hex; green: the record
;                          was there (it came back from mb128.sav), yellow: new
;   row 22  TURBO TAP      yellow until up, right, down, left and I of pad 2 were seen, then
;                          green (P2B)
;
; Also on the screen: a white marker block at BG (8,16) (the bench finds the picture by it) and a
; magenta 16x16 sprite at (224,176).
;
; Assembler: ca65 --cpu huc6280 (cc65), linker config testcard.cfg.
; PC Engine for MEGA65, done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3

.setcpu "huc6280"

; I/O, MPR0 = FF (the a: prefix keeps the addresses below 100h absolute, not zero page)
VDC_AR          = $0000         ; register select (write), status (read)
VDC_DL          = $0002
VDC_DH          = $0003
VDC2_AR         = $0010         ; SuperGrafx: the second VDC
VDC2_DL         = $0012
VDC2_DH         = $0013
VCE_CR          = $0400
VCE_CTA         = $0402         ; color address, 9 bits (0403: bit 8)
VCE_CTW         = $0404         ; color data, 9 bits (0405: bit 8, steps the address)
PSG             = $0800
TIMER           = $0C00         ; reload; 0C01: start (bit 0)
JOY             = $1000
IRQ_DIS         = $1402         ; bit 0 IRQ2, bit 1 IRQ1 (VDC), bit 2 timer: 1 = off
IRQ_ACK         = $1403         ; a write acknowledges the timer interrupt

ROW_CPU         = 5
ROW_BLOCK       = 6
ROW_SPEED       = 7
ROW_RAM         = 8
ROW_ROM         = 9
ROW_DMA         = 10
ROW_VBL         = 11
ROW_TIMER       = 12
ROW_VCE         = 13
ROW_SGX         = 14
ROW_PAD         = 15
ROW_PSG         = 16
ROW_SF2         = 17
ROW_VERDICT     = 18
ROW_BRAM        = 19
ROW_BOOT        = 20
ROW_SIX         = 21
ROW_TAP         = 22
ROW_MB          = 23              ; P3
ROW_MBCNT       = 24
STATUS_COL      = 24

BR_PAT          = $67C0         ; the backup RAM through MPR3 (bank F7): see the top
BR_REC          = $67D0
BR_PAD          = $67E0
BR_BOOT         = $67F0

R_WAIT          = 0             ; status block colors (set_status)
R_PASS          = 1
R_FAIL          = 2
R_NONE          = 3

.segment "ZEROPAGE"
ptr:            .res 2
tmp:            .res 2
cnt:            .res 2
v0:             .res 2
v1:             .res 2
lim:            .res 2
vbl_cnt:        .res 2
rcr_cnt:        .res 2
tim_cnt:        .res 2
dma_done:       .res 1
vdc_st:         .res 1
fails:          .res 1
seen:           .res 1
pad_done:       .res 1
row:            .res 1
.ifdef BIGCARD
chk_n:          .res 2              ; banks checked
bad_n:          .res 1              ; bad banks (at most 255)
bad_first:      .res 2              ; the first bad bank (FFFF: none)
page:           .res 1              ; SF2 page 0-3
.endif
pads:           .res 10             ; one scan: pads 1-5, SEL 1 and SEL 0 nibble each (active low)
six_seen:       .res 1              ; III-VI of pad 1 seen (bits 0-3)
tap_seen:       .res 1              ; pad 2 through a Turbo Tap: inputs seen (as seen)
six_done:       .res 1
tap_done:       .res 1
bsave:          .res 16             ; the old bytes of the pattern test
mb_tmp:         .res 1              ; P3: the MB128
mb_req:         .res 1
mb_st:          .res 1

.segment "BSS"
hexbuf:         .res 5              ; four hex digits and 0 (print reads it through ptr)
; P3: the record of the MB128 in RAM, not in the zero page: the card reads them with lda abs,y and
; copies with tii, which take absolute addresses (zero page symbols are 00xx: the I/O page, the VDC)
mb_rec:         .res 10             ; the record
mb_chk:         .res 10             ; the record read back

.segment "CODE"

; ------------------------------------------------------------------------------- reset
reset:          sei
                csh
                cld
                ldx     #$FF
                txs
                lda     #$FF
                tam     #$01                    ; MPR0: I/O
                lda     #$F8
                tam     #$02                    ; MPR1: RAM (zero page 2000, stack 2100)
                lda     #$07
                sta     IRQ_DIS                 ; all interrupts off
                stz     TIMER+1                 ; timer off
                stz     $2000                   ; RAM 2000-3FFF cleared
                tii     $2000, $2001, $1FFF

                stz     VCE_CR                  ; 5.37 MHz dot clock
                ldx     #0                      ; palette
@pal:           lda     pal_tab+1,x
                sta     VCE_CTA+1
                lda     pal_tab,x
                sta     VCE_CTA
                lda     pal_tab+2,x
                sta     VCE_CTW
                lda     pal_tab+3,x
                sta     VCE_CTW+1
                inx
                inx
                inx
                inx
                cpx     #pal_tab_end-pal_tab
                bne     @pal

                ldx     #0                      ; VDC registers
@vdc:           lda     vdc_tab,x
                bmi     @vdc_done
                sta     a:VDC_AR
                lda     vdc_tab+1,x
                sta     a:VDC_DL
                lda     vdc_tab+2,x
                sta     a:VDC_DH
                inx
                inx
                inx
                bra     @vdc
@vdc_done:

                ldx     #$00                    ; BAT (0000-03FF): spaces
                ldy     #$00
                jsr     vram_wr
                ldy     #4
                clx
@bat:           st1     #$00
                st2     #$01
                inx
                bne     @bat
                dey
                bne     @bat

                ldx     #$00                    ; DMA target (6000-60FF) and SAT (7F00-7FFF): 0
                ldy     #$60
                jsr     vram_clr256
                ldx     #$00
                ldy     #$7F
                jsr     vram_clr256

                ldx     #$00                    ; font: tiles 100-13F (VRAM 1000), color 1
                ldy     #$10
                jsr     vram_wr
                lda     #<font
                sta     ptr
                lda     #>font
                sta     ptr+1
                ldx     #64
@chr:           cly
@chr_row:       lda     (ptr),y
                sta     a:VDC_DL
                st2     #$00
                iny
                cpy     #8
                bne     @chr_row
                ldy     #8
@chr_hi:        st1     #$00
                st2     #$00
                dey
                bne     @chr_hi
                clc
                lda     ptr
                adc     #8
                sta     ptr
                bcc     @chr_next
                inc     ptr+1
@chr_next:      dex
                bne     @chr

                ldy     #8                      ; tile 140 (VRAM 1400): solid, color 1
@solid:         st1     #$FF
                st2     #$00
                dey
                bne     @solid
                ldy     #8
@solid2:        st1     #$00
                st2     #$00
                dey
                bne     @solid2

                ldx     #$00                    ; sprite pattern (VRAM 5000): 16x16, color 1
                ldy     #$50
                jsr     vram_wr
                ldy     #16
@spr:           st1     #$FF
                st2     #$FF
                dey
                bne     @spr
                ldy     #48
@spr2:          st1     #$00
                st2     #$00
                dey
                bne     @spr2

                ldx     #$00                    ; SAT entry 0: (224,176), pattern 5000, in front
                ldy     #$7F
                jsr     vram_wr
                st1     #<(176+64)
                st2     #>(176+64)
                st1     #<(224+32)
                st2     #>(224+32)
                st1     #<($5000 >> 5)
                st2     #>($5000 >> 5)
                st1     #$80
                st2     #$00

                ; texts and status blocks
                lda     #2                      ; marker at BG (8,16)
                ldx     #1
                jsr     bat_addr
                st1     #$40
                st2     #$41
                ldx     #0
@txt:           lda     txt_tab,x
                bmi     @txt_done
                sta     row
                lda     txt_tab+1,x
                sta     ptr
                lda     txt_tab+2,x
                sta     ptr+1
                phx
                lda     row
                ldx     #3
                jsr     print
                plx
                inx
                inx
                inx
                bra     @txt
@txt_done:
                lda     #ROW_CPU                ; every test waits
@wait_blk:      pha
                ldx     #R_WAIT
                jsr     set_status
                pla
                inc     a
                cmp     #ROW_VCE+1
                bne     @wait_blk
                lda     #ROW_PAD
                ldx     #R_WAIT
                jsr     set_status
                lda     #ROW_BRAM
                ldx     #R_WAIT
                jsr     set_status
                lda     #ROW_SIX
                ldx     #R_WAIT
                jsr     set_status
                lda     #ROW_TAP
                ldx     #R_WAIT
                jsr     set_status
.ifdef BIGCARD
                lda     #ROW_SF2
                ldx     #R_WAIT
                jsr     set_status
                stz     chk_n
                stz     chk_n+1
                stz     bad_n
                lda     #$FF
                sta     bad_first
                sta     bad_first+1
.endif

                jsr     psg_init

                lda     #$05                    ; CR: BG, sprites, VBL and RCR interrupts
                ldx     #$CC
                ldy     #$00
                jsr     vdc_reg
                lda     #$01                    ; IRQ1 (VDC) and timer on
                sta     IRQ_DIS
                cli

; ------------------------------------------------------------------------------- tests
                stz     fails
                lda     #$F7                    ; MPR3: the backup RAM (6000-67FF)
                tam     #$08
                jsr     boot_count              ; first: the record of this start
                jsr     init_log
                jsr     test_bram
                ldy     #ROW_BRAM
                jsr     report
                jsr     test_cpu
                ldy     #ROW_CPU
                jsr     report
                jsr     test_block
                ldy     #ROW_BLOCK
                jsr     report
                jsr     test_speed
                ldy     #ROW_SPEED
                jsr     report
                jsr     test_ram
                ldy     #ROW_RAM
                jsr     report
.ifdef BIGCARD
                jsr     test_rom_big
.else
                jsr     test_rom
.endif
                ldy     #ROW_ROM
                jsr     report
                jsr     test_dma
                ldy     #ROW_DMA
                jsr     report
                jsr     test_irq                ; rows 11 and 12 (reports both)
                jsr     test_vce
                ldy     #ROW_VCE
                jsr     report
.ifdef BIGCARD
                jsr     test_sf2
                ldy     #ROW_SF2
                jsr     report
.endif
                jsr     test_sgx
                tax
                lda     #ROW_SGX
                jsr     set_status

                lda     fails
                bne     @failed
                lda     #<s_pass
                sta     ptr
                lda     #>s_pass
                sta     ptr+1
                ldx     #R_PASS
                bra     @verdict
@failed:        lda     #<s_fail
                sta     ptr
                lda     #>s_fail
                sta     ptr+1
                ldx     #R_FAIL
@verdict:       phx
                lda     #ROW_VERDICT
                ldx     #3
                jsr     print
                plx
                lda     #ROW_VERDICT
                jsr     set_status
                jsr     test_mb128              ; P3: rows 23 and 24
.ifdef BIGCARD
                jsr     write_rec
.endif

; ------------------------------------------------------------------------------- main loop: pads
main:           jsr     scan
                jsr     decode
                jsr     scan
                jsr     decode
                lda     seen                    ; PAD: all 8 inputs of pad 1
                cmp     #$FF
                bne     @six
                lda     pad_done
                bne     @six
                inc     pad_done
                lda     #ROW_PAD
                ldx     #R_PASS
                jsr     set_status
@six:           lda     six_seen                ; 6-BUTTON: III-VI of pad 1
                cmp     #$0F
                bne     @tap
                lda     six_done
                bne     @tap
                inc     six_done
                lda     #ROW_SIX
                ldx     #R_PASS
                jsr     set_status
@tap:           lda     tap_seen                ; TURBO TAP: the 4 directions and I of pad 2
                and     #$1F
                cmp     #$1F
                bne     @log
                lda     tap_done
                bne     @log
                inc     tap_done
                lda     #ROW_TAP
                ldx     #R_PASS
                jsr     set_status
@log:           jsr     write_log
@next:          lda     vbl_cnt
@w:             cmp     vbl_cnt
                beq     @w
                bra     main

; ------------------------------------------------------------------------------- helpers

; A: result (R_PASS / R_FAIL), Y: row
report:         tax
                cpx     #R_FAIL
                bne     @ok
                inc     fails
@ok:            tya
                ; fall through

; A: row, X: R_WAIT / R_PASS / R_FAIL / R_NONE: the two blocks at STATUS_COL
set_status:     phx
                ldx     #STATUS_COL
                jsr     bat_addr
                plx
                lda     st_lo,x
                ldy     st_hi,x
                sta     a:VDC_DL
                sty     a:VDC_DH
                sta     a:VDC_DL
                sty     a:VDC_DH
                rts

; A: row, X: column: VRAM write address of the BAT entry
bat_addr:       stx     tmp
                pha
                lsr     a
                lsr     a
                lsr     a
                tay
                pla
                asl     a
                asl     a
                asl     a
                asl     a
                asl     a
                ora     tmp
                tax
                ; fall through

; X: address low, Y: address high: VRAM write address (MAWR), VWR selected
vram_wr:        st0     #$00
                stx     a:VDC_DL
                sty     a:VDC_DH
                st0     #$02
                rts

; X: address low, Y: address high: VRAM read address (MARR), VRR selected
vram_rd:        st0     #$01
                stx     a:VDC_DL
                sty     a:VDC_DH
                st0     #$02
                rts

; X, Y: address: 256 words of 0
vram_clr256:    jsr     vram_wr
                clx
@l:             st1     #$00
                st2     #$00
                inx
                bne     @l
                rts

; A: register, X: low, Y: high
vdc_reg:        sta     a:VDC_AR
                stx     a:VDC_DL
                sty     a:VDC_DH
                rts

; A: row, X: column, ptr: zero terminated text (ASCII 32-95)
print:          jsr     bat_addr
                cly
@l:             lda     (ptr),y
                beq     @done
                sec
                sbc     #32
                sta     a:VDC_DL
                st2     #$01                    ; tile 100 + char, palette 0
                iny
                bra     @l
@done:          rts

; one scan of the pad port -> pads: pads 1-5, the SEL 1 nibble (up, right, down, left) and the
; SEL 0 nibble (I, II, Select, Run) each, active low. CLR 1 sets a Turbo Tap back to pad 1 and
; switches a 6-button pad to its other half; SEL 0 -> 1 steps a Turbo Tap to the next pad.
scan:           lda     #$01                    ; SEL 1, CLR 0
                sta     JOY
                lda     #$03                    ; CLR 1
                sta     JOY
                lda     #$01
                sta     JOY
                clx
@pad:           pha
                pla
                nop
                nop
                lda     JOY                     ; SEL 1: directions
                and     #$0F
                sta     pads,x
                stz     JOY                     ; SEL 0: buttons
                pha
                pla
                nop
                nop
                lda     JOY
                and     #$0F
                sta     pads+1,x
                lda     #$01                    ; SEL 1: the next pad of a Turbo Tap
                sta     JOY
                inx
                inx
                cpx     #10
                bne     @pad
                rts

; a scan -> seen (pad 1), six_seen (III-VI: the second half of a 6-button pad 1), tap_seen (pad 2
; alone)
decode:         lda     pads                    ; pad 1, SEL 1: all four low = the second half
                bne     @first
                lda     pads+1                  ; III, IV, V, VI
                eor     #$0F
                ora     six_seen
                sta     six_seen
                rts
@first:         ldy     pads+1
                jsr     pad_bits
                tax
                ora     seen
                sta     seen
                txa
                bne     @done                   ; pad 2 counts only while pad 1 is idle
                lda     pads+2
                ldy     pads+3
                jsr     pad_bits
                ora     tap_seen
                sta     tap_seen
@done:          rts

; A: SEL 1 nibble, Y: SEL 0 nibble (active low) -> A: bit 0 up, 1 right, 2 down, 3 left, 4 I,
; 5 II, 6 Select, 7 Run (1 = pressed)
pad_bits:       eor     #$0F
                sta     tmp
                tya
                eor     #$0F
                asl     a
                asl     a
                asl     a
                asl     a
                ora     tmp
                rts

; the backup RAM (MPR3 = F7): 16 bytes at 67C0 written with a pattern and its complement and read
; back, then the old bytes put back -> A: R_PASS / R_FAIL
test_bram:      ldx     #15
@save:          lda     BR_PAT,x
                sta     bsave,x
                lda     bram_pat,x
                sta     BR_PAT,x
                dex
                bpl     @save
                ldx     #15
@chk1:          lda     BR_PAT,x
                cmp     bram_pat,x
                bne     @fail
                eor     #$FF
                sta     BR_PAT,x
                dex
                bpl     @chk1
                ldx     #15
@chk2:          lda     BR_PAT,x
                eor     #$FF
                cmp     bram_pat,x
                bne     @fail
                dex
                bpl     @chk2
                jsr     @restore
                lda     #R_PASS
                rts
@fail:          jsr     @restore
                lda     #R_FAIL
                rts
@restore:       ldx     #15
@r:             lda     bsave,x
                sta     BR_PAT,x
                dex
                bpl     @r
                rts

; the boot record at 67F0: one more start (1 if the record is not there), shown on row ROW_BOOT
boot_count:     ldx     #5
@m:             lda     BR_BOOT,x
                cmp     boot_magic,x
                bne     @new
                dex
                bpl     @m
                lda     BR_BOOT+6
                eor     BR_BOOT+7
                eor     #$A5
                cmp     BR_BOOT+8
                bne     @new
                lda     BR_BOOT+9
                cmp     #$5A
                bne     @new
                clc
                lda     BR_BOOT+6
                adc     #1
                sta     v0
                lda     BR_BOOT+7
                adc     #0
                sta     v0+1
                ldx     #R_PASS
                bra     @write
@new:           lda     #1
                sta     v0
                stz     v0+1
                ldx     #R_WAIT
@write:         phx
                tii     boot_magic, BR_BOOT, 6
                lda     v0
                sta     BR_BOOT+6
                lda     v0+1
                sta     BR_BOOT+7
                eor     v0
                eor     #$A5
                sta     BR_BOOT+8
                lda     #$5A
                sta     BR_BOOT+9
                clx                             ; the count in hex after the text
                lda     v0+1
                jsr     hex2
                lda     v0
                jsr     hex2
                stz     hexbuf+4
                lda     #<hexbuf
                sta     ptr
                lda     #>hexbuf
                sta     ptr+1
                lda     #ROW_BOOT
                ldx     #15
                jsr     print
                plx
                lda     #ROW_BOOT
                jmp     set_status

; ------------------------------------------------------------------------------- MB128 (P3)
; The MB128 (Memory Base 128) on the pad port: CLR clocks it, SEL is its data, and while it is
; active it answers in the low nibble of the port. The card keeps a record in the last 128 bytes
; of the MB128 (unit 1023), where a game saves last: "M65MB1", the count (16 bit), count lo xor
; hi xor A5h, 5Ah. At every start: read the record (row 24: one more, green if it was there,
; yellow if new), write it, read it back (row 23: green if it reads back as written, red if not).
; Without an answer to the ident (the menu line MB128 off) both rows show no block. Not part of
; the verdict, so that the benches without an MB128 stay as they were.
MB_UNIT         = 1023          ; the last 128 bytes
MB_RECLEN       = 10

; A bit 0: the bit to send (SEL), then CLR rises; returns the low nibble of the port in A
mb_bit:         and     #$01
                sta     JOY                     ; SEL, CLR low
                ora     #$02
                sta     JOY                     ; CLR high: the MB128 takes SEL
                nop
                nop
                lda     JOY
                and     #$0F
                rts

; A: a byte to send, LSB first (X used)
mb_byte:        sta     mb_tmp
                ldx     #8
@l:             lda     mb_tmp
                jsr     mb_bit
                lsr     mb_tmp
                dex
                bne     @l
                rts

; a byte read, LSB first, in A (X used)
mb_getb:        ldx     #8
@l:             cla
                jsr     mb_bit
                lsr     a
                ror     mb_tmp
                dex
                bne     @l
                lda     mb_tmp
                rts

; A clocks with SEL 0: the end of a command (X used)
mb_clocks:      tax
@l:             cla
                jsr     mb_bit
                dex
                bne     @l
                rts

; A: the command (0 write, 1 read) for MB_RECLEN bytes at unit MB_UNIT: A8h, the ident (the MB128
; answers with SEL in bit 2), the command, 10 bits of the address (units of 128 bytes), 20 bits
; of the length in bits, every field LSB first. Carry set: the MB128 answered
mb_cmd:         sta     mb_req
                lda     #$A8
                jsr     mb_byte
                cla
                jsr     mb_bit
                lda     #1
                jsr     mb_bit
                cmp     #$04
                bne     @none
                lda     mb_req
                jsr     mb_bit
                lda     #<MB_UNIT
                jsr     mb_byte
                lda     #>MB_UNIT
                jsr     mb_bit
                lda     #>MB_UNIT
                lsr     a
                jsr     mb_bit
                lda     #<(MB_RECLEN * 8)
                jsr     mb_byte
                lda     #>(MB_RECLEN * 8)
                jsr     mb_byte
                lda     #4                      ; bits 16-19 of the length: 0
                jsr     mb_clocks
                sec
                rts
@none:          clc
                rts

test_mb128:     lda     #1                      ; read the record
                jsr     mb_cmd
                bcs     @found
                lda     #ROW_MB
                ldx     #R_NONE
                jsr     set_status
                lda     #ROW_MBCNT
                ldx     #R_NONE
                jmp     set_status
@found:         cly
@rd:            jsr     mb_getb
                sta     mb_rec,y
                iny
                cpy     #MB_RECLEN
                bne     @rd
                lda     #3
                jsr     mb_clocks
                ldx     #5
@m:             lda     mb_rec,x
                cmp     mb_magic,x
                bne     @new
                dex
                bpl     @m
                lda     mb_rec+6
                eor     mb_rec+7
                eor     #$A5
                cmp     mb_rec+8
                bne     @new
                lda     mb_rec+9
                cmp     #$5A
                bne     @new
                clc
                lda     mb_rec+6
                adc     #1
                sta     v0
                lda     mb_rec+7
                adc     #0
                sta     v0+1
                lda     #R_PASS
                bra     @write
@new:           lda     #1
                sta     v0
                stz     v0+1
                lda     #R_WAIT
@write:         sta     mb_st
                tii     mb_magic, mb_rec, 6
                lda     v0
                sta     mb_rec+6
                lda     v0+1
                sta     mb_rec+7
                eor     v0
                eor     #$A5
                sta     mb_rec+8
                lda     #$5A
                sta     mb_rec+9
                cla                             ; write it
                jsr     mb_cmd
                bcc     @bad
                cly
@wr:            lda     mb_rec,y
                jsr     mb_byte
                iny
                cpy     #MB_RECLEN
                bne     @wr
                lda     #5
                jsr     mb_clocks
                lda     #1                      ; read it back
                jsr     mb_cmd
                bcc     @bad
                cly
@rb:            jsr     mb_getb
                sta     mb_chk,y
                iny
                cpy     #MB_RECLEN
                bne     @rb
                lda     #3
                jsr     mb_clocks
                ldy     #MB_RECLEN - 1
@cmp:           lda     mb_chk,y
                cmp     mb_rec,y
                bne     @bad
                dey
                bpl     @cmp
                ldx     #R_PASS
                bra     @show
@bad:           ldx     #R_FAIL
@show:          lda     #ROW_MB
                jsr     set_status
                clx                             ; the count in hex after the text (as BOOT COUNT)
                lda     v0+1
                jsr     hex2
                lda     v0
                jsr     hex2
                stz     hexbuf+4
                lda     #<hexbuf
                sta     ptr
                lda     #>hexbuf
                sta     ptr+1
                lda     #ROW_MBCNT
                ldx     #15
                jsr     print
                lda     #ROW_MBCNT
                ldx     mb_st
                jmp     set_status

; A: byte -> two hex digits at hexbuf,x (X + 2)
hex2:           pha
                lsr     a
                lsr     a
                lsr     a
                lsr     a
                jsr     @dig
                pla
                and     #$0F
@dig:           cmp     #10
                bcc     @d
                adc     #6                      ; carry set: + 7
@d:             adc     #'0'
                sta     hexbuf,x
                inx
                rts

; the input log at 67E0: "M65PAD", nothing seen yet, A5h at the end
init_log:       tii     log_magic, BR_PAD, 6
                stz     BR_PAD+6
                tii     BR_PAD+6, BR_PAD+7, 8
                lda     #$A5
                sta     BR_PAD+15
                rts

; the inputs seen so far into the log: only a byte that changed is written
write_log:      lda     seen
                cmp     BR_PAD+6
                beq     @a
                sta     BR_PAD+6
@a:             lda     six_seen
                cmp     BR_PAD+7
                beq     @b
                sta     BR_PAD+7
@b:             lda     tap_seen
                cmp     BR_PAD+8
                beq     @c
                sta     BR_PAD+8
@c:             rts

; PSG channel 0: 440 Hz square wave (3579545 / 32 / 254), full volume, both sides
psg_init:       stz     PSG                     ; channel 0
                lda     #$FF
                sta     PSG+1                   ; main balance
                lda     #$40                    ; DDA on, then off: waveform index reset
                sta     PSG+4
                stz     PSG+4                   ; channel off: the waveform can be written
                cly
@w:             lda     #$1F
                cpy     #16
                bcc     @s
                lda     #$00
@s:             sta     PSG+6
                iny
                cpy     #32
                bne     @w
                lda     #<254
                sta     PSG+2
                lda     #>254
                sta     PSG+3
                lda     #$FF
                sta     PSG+5                   ; channel balance
                lda     #$9F
                sta     PSG+4                   ; on, volume 31
                rts

; wait for the next VBL interrupt
wait_vbl:       lda     vbl_cnt
@w:             cmp     vbl_cnt
                beq     @w
                rts

; ------------------------------------------------------------------------------- the tests
; each returns A = R_PASS or R_FAIL

test_cpu:       sed                             ; BCD
                clc
                lda     #$19
                adc     #$28
                cld
                cmp     #$47
                bne     @fail
                sed
                sec
                lda     #$42
                sbc     #$15
                cld
                cmp     #$27
                bne     @fail
                clc                             ; binary, overflow
                lda     #$7F
                adc     #$01
                bvc     @fail
                bcs     @fail
                cmp     #$80
                bne     @fail
                sec
                lda     #$10
                sbc     #$20
                bcs     @fail                   ; borrow
                cmp     #$F0
                bne     @fail
                ldx     #$12                    ; swaps
                ldy     #$34
                sxy
                cpx     #$34
                bne     @fail
                cpy     #$12
                bne     @fail
                lda     #$56
                sax
                cmp     #$34
                bne     @fail
                cpx     #$56
                bne     @fail
                say
                cmp     #$12
                bne     @fail
                cpy     #$34
                bne     @fail
                cla
                clx
                cly
                bne     @fail                   ; CLY leaves the flags alone: Z from CPY
                cmp     #0
                bne     @fail
                cpx     #0
                bne     @fail
                jmp     cpu_bits
@fail:          lda     #R_FAIL
                rts

cpu_bits:       lda     #$0F                    ; zero page bits
                sta     tmp
                smb7    tmp
                rmb0    tmp
                bbr7    tmp, @fail
                bbs0    tmp, @fail
                lda     #$30
                tsb     tmp
                lda     #$0E
                trb     tmp
                lda     tmp
                cmp     #$B0
                bne     @fail
                tst     #$4F, tmp               ; 4F and B0 = 0: Z; N, V from B0
                bne     @fail
                bpl     @fail
                bvs     @fail
                ldx     #tmp                    ; T flag: ADC into zero page (X)
                lda     #$05
                sta     tmp
                lda     #$AA
                clc
                set
                adc     #$03
                cmp     #$AA
                bne     @fail
                lda     tmp
                cmp     #$08
                bne     @fail
                stz     tmp                     ; BSR
                bsr     @sub
                lda     tmp
                cmp     #$5A
                bne     @fail
                lda     #R_PASS
                rts
@sub:           lda     #$5A
                sta     tmp
                rts
@fail:          lda     #R_FAIL
                rts

test_block:     tii     blk_src, $2300, 16
                ldx     #15
@a:             lda     $2300,x
                cmp     blk_src,x
                bne     @fail
                dex
                bpl     @a
                tdd     blk_src+15, $2310+15, 16
                ldx     #15
@b:             lda     $2310,x
                cmp     blk_src,x
                bne     @fail
                dex
                bpl     @b
                tin     blk_src, $2320, 4       ; one destination: the last byte stays
                lda     $2320
                cmp     blk_src+3
                bne     @fail
                tia     blk_src, $2330, 4       ; destination alternates
                lda     $2330
                cmp     blk_src+2
                bne     @fail
                lda     $2331
                cmp     blk_src+3
                bne     @fail
                tai     blk_src, $2340, 4       ; source alternates
                lda     $2340
                cmp     blk_src
                bne     @fail
                lda     $2341
                cmp     blk_src+1
                bne     @fail
                lda     $2342
                cmp     blk_src
                bne     @fail
                lda     $2343
                cmp     blk_src+1
                bne     @fail
                lda     #R_PASS
                rts
@fail:          lda     #R_FAIL
                rts

test_speed:     csh
                jsr     measure
                lda     cnt
                sta     v0
                lda     cnt+1
                sta     v0+1                    ; v0: 7.16 MHz
                csl
                jsr     measure
                csh
                lda     cnt
                sta     v1
                lda     cnt+1
                sta     v1+1                    ; v1: 1.79 MHz
                lda     v1                      ; lim = 3 x v1
                asl     a
                sta     lim
                lda     v1+1
                rol     a
                sta     lim+1
                clc
                lda     lim
                adc     v1
                sta     lim
                lda     lim+1
                adc     v1+1
                sta     lim+1
                lda     v0                      ; v0 >= 3 x v1
                cmp     lim
                lda     v0+1
                sbc     lim+1
                bcc     @fail
                lda     v1                      ; lim = 5 x v1
                asl     a
                sta     tmp
                lda     v1+1
                rol     a
                sta     tmp+1
                clc
                lda     lim
                adc     tmp
                sta     lim
                lda     lim+1
                adc     tmp+1
                sta     lim+1
                lda     lim                     ; v0 <= 5 x v1
                cmp     v0
                lda     lim+1
                sbc     v0+1
                bcc     @fail
                lda     #R_PASS
                rts
@fail:          lda     #R_FAIL
                rts

; loop passes from one VBL interrupt to the next -> cnt
measure:        jsr     wait_vbl
                lda     vbl_cnt                 ; the count that ends the loop is the next one
                stz     cnt
                stz     cnt+1
@l:             inc     cnt
                bne     @k
                inc     cnt+1
@k:             cmp     vbl_cnt
                beq     @l
                rts

test_ram:       lda     #$24
                sta     ptr+1
                stz     ptr
@w:             cly
@wl:            tya
                eor     ptr+1
                eor     #$5A
                sta     (ptr),y
                iny
                bne     @wl
                inc     ptr+1
                lda     ptr+1
                cmp     #$40
                bne     @w
                lda     #$24
                sta     ptr+1
@r:             cly
@rl:            tya
                eor     ptr+1
                eor     #$5A
                cmp     (ptr),y
                bne     @fail
                iny
                bne     @rl
                inc     ptr+1
                lda     ptr+1
                cmp     #$40
                bne     @r
                lda     #R_PASS
                rts
@fail:          lda     #R_FAIL
                rts

test_rom:       lda     #1
                sta     tmp
@l:             lda     tmp
                tam     #$04                    ; MPR2: 4000-5FFF
                lda     $4000
                cmp     tmp
                bne     @fail
                lda     tmp
                eor     #$FF
                cmp     $4001
                bne     @fail
                lda     tmp
                eor     #$5A
                cmp     $4800
                bne     @fail
                lda     tmp
                eor     #$A5
                cmp     $5FFF
                bne     @fail
                inc     tmp
                lda     tmp
                cmp     #64
                bne     @l
                lda     #R_PASS
                rts
@fail:          lda     #R_FAIL
                rts

.ifdef BIGCARD
; banks 1-63 through MPR2, 7 bytes each (check_bank)
test_rom_big:   lda     #1
                sta     v0
                stz     v0+1
@l:             lda     v0
                jsr     check_bank
                jsr     count_bank
                inc     v0
                lda     v0
                cmp     #64
                bne     @l
                lda     bad_n
                bne     @fail
                lda     #R_PASS
                rts
@fail:          lda     #R_FAIL
                rts

; banks 64-319 through the SF2 mapper: a write to 1FF0 + p of a ROM bank (here FFF0 + p, bank 0
; at E000) maps the 512 KB page p (file offset 80000h + p * 80000h) at the banks 40-7F, so
; bank b of page p is file bank b + 64 * p. Back to page 0 at the end.
test_sf2:       lda     bad_n
                pha
                stz     page
@pg:            ldx     page
                sta     $FFF0,x                 ; the SF2 bank register: page X
                lda     #$40
                sta     tmp
@b:             lda     page                    ; v0 = tmp + 64 * page
                asl     a
                asl     a
                asl     a
                asl     a
                asl     a
                asl     a
                clc
                adc     tmp
                sta     v0
                cla
                adc     #0
                sta     v0+1
                lda     tmp
                jsr     check_bank
                jsr     count_bank
                inc     tmp
                lda     tmp
                cmp     #$80
                bne     @b
                inc     page
                lda     page
                cmp     #4
                bne     @pg
                sta     $FFF0                   ; page 0 again
                pla
                cmp     bad_n                   ; a new bad bank in 64-319?
                bne     @fail
                lda     #R_PASS
                rts
@fail:          lda     #R_FAIL
                rts

; A: the bank for MPR2 (4000-5FFF), v0: the file bank n it must hold: n lo at 0000, n lo xor FF
; at 0001, n hi at 0002, n hi xor C3 at 0003, n lo xor 5A at 0800, n lo xor n hi xor 3C at 1000,
; n lo xor A5 at 1FFF (make_card.py). Carry set: a byte is wrong.
check_bank:     tam     #$04
                lda     v0
                cmp     $4000
                bne     @bad
                eor     #$FF
                cmp     $4001
                bne     @bad
                lda     v0+1
                cmp     $4002
                bne     @bad
                eor     #$C3
                cmp     $4003
                bne     @bad
                lda     v0
                eor     #$5A
                cmp     $4800
                bne     @bad
                lda     v0
                eor     v0+1
                eor     #$3C
                cmp     $5000
                bne     @bad
                lda     v0
                eor     #$A5
                cmp     $5FFF
                bne     @bad
                clc
                rts
@bad:           sec
                rts

; carry: the bank v0 is bad: counts it (chk_n, bad_n up to 255, bad_first)
count_bank:     inc     chk_n                   ; inc keeps the carry
                bne     @c
                inc     chk_n+1
@c:             bcc     @ok
                lda     bad_n
                cmp     #$FF
                beq     @first
                inc     bad_n
@first:         lda     bad_first+1
                cmp     #$FF
                bne     @ok
                lda     v0
                sta     bad_first
                lda     v0+1
                sta     bad_first+1
@ok:            rts

; the result record in the backup RAM (bank F7 through MPR3, P2B: at 67D0, so that the header
; of the backup RAM at 6000 stays), read by the bench: "M65SF2", banks checked (2 bytes), bad
; banks, first bad bank (2 bytes, FFFF: none), the ROM BANKS and SF2 BANKS results (1 pass,
; 2 fail), failed tests, then A5h: complete
write_rec:      tma     #$08
                pha
                lda     #$F7
                tam     #$08
                tii     rec_magic, BR_REC, 6
                lda     chk_n
                sta     BR_REC+6
                lda     chk_n+1
                sta     BR_REC+7
                lda     bad_n
                sta     BR_REC+8
                lda     bad_first
                sta     BR_REC+9
                lda     bad_first+1
                sta     BR_REC+10
                lda     #ROW_ROM
                jsr     row_result
                sta     BR_REC+11
                lda     #ROW_SF2
                jsr     row_result
                sta     BR_REC+12
                lda     fails
                sta     BR_REC+13
                stz     BR_REC+14
                lda     #$A5
                sta     BR_REC+15
                pla
                tam     #$08
                rts

; A: row -> A: the result shown on its status block (read back from the BAT: 1 pass, 2 fail)
row_result:     ldx     #STATUS_COL
                jsr     bat_addr                ; X, Y: the address of the block (MAWR)
                jsr     vram_rd
                lda     a:VDC_DH                ; VRR high: palette (1 pass, 2 fail) in bits 7-4
                lsr     a
                lsr     a
                lsr     a
                lsr     a
                rts
.endif

test_dma:       stz     dma_done
                lda     #$0F                    ; DCR: SATB DMA every frame, VRAM DMA end interrupt
                ldx     #$12
                ldy     #$00
                jsr     vdc_reg
                lda     #$10                    ; SOUR 1000 (the font)
                ldx     #$00
                ldy     #$10
                jsr     vdc_reg
                lda     #$11                    ; DESR 6000
                ldx     #$00
                ldy     #$60
                jsr     vdc_reg
                lda     #$12                    ; LENR: 256 words, starts the DMA
                ldx     #$FF
                ldy     #$00
                jsr     vdc_reg
                lda     vbl_cnt                 ; at most 4 frames
                clc
                adc     #4
                sta     tmp
@w:             lda     dma_done
                bne     @done
                lda     vbl_cnt
                cmp     tmp
                bne     @w
                bra     @fail
@done:          ldx     #$00                    ; 6000-60FF into RAM 2400-25FF
                ldy     #$60
                jsr     vram_rd
                clx
@r1:            lda     a:VDC_DL
                sta     $2400,x
                lda     a:VDC_DH                ; the high byte steps the address
                sta     $2500,x
                inx
                bne     @r1
                ldx     #$00                    ; compare with 1000-10FF
                ldy     #$10
                jsr     vram_rd
                clx
@r2:            lda     a:VDC_DL
                cmp     $2400,x
                bne     @fail
                lda     a:VDC_DH
                cmp     $2500,x
                bne     @fail
                inx
                bne     @r2
                lda     #R_PASS
                bra     @end
@fail:          lda     #R_FAIL
@end:           pha
                lda     #$0F                    ; DCR: SATB DMA only
                ldx     #$10
                ldy     #$00
                jsr     vdc_reg
                pla
                rts

; rows 11 and 12: VBL + RCR interrupts, timer interrupts, counted over 4 frames
test_irq:       lda     #$06                    ; RCR: line 100 (64 + 100)
                ldx     #<(64+100)
                ldy     #>(64+100)
                jsr     vdc_reg
                stz     TIMER                   ; reload 0: 7.16 MHz / 1024
                lda     #$01
                sta     TIMER+1                 ; start
                jsr     wait_vbl
                sei
                stz     rcr_cnt
                stz     rcr_cnt+1
                stz     tim_cnt
                stz     tim_cnt+1
                lda     vbl_cnt
                clc
                adc     #4
                sta     tmp
                cli
@w:             lda     vbl_cnt
                cmp     tmp
                bne     @w
                sei
                lda     rcr_cnt
                sta     v0
                lda     rcr_cnt+1
                sta     v0+1
                lda     tim_cnt
                sta     v1
                lda     tim_cnt+1
                sta     v1+1
                cli
                stz     TIMER+1                 ; timer off
                lda     #R_FAIL                 ; RCR: 3..5
                ldx     v0+1
                bne     @r
                ldx     v0
                cpx     #3
                bcc     @r
                cpx     #6
                bcs     @r
                lda     #R_PASS
@r:             ldy     #ROW_VBL
                jsr     report
                lda     #R_FAIL                 ; timer: 380 (017C) .. 560 (0230)
                ldx     v1+1
                beq     @t                      ; < 256
                cpx     #$03
                bcs     @t                      ; >= 768
                cpx     #$01
                bne     @t_hi
                ldx     v1                      ; 01xx: >= 017C
                cpx     #$7C
                bcc     @t
                bra     @t_ok
@t_hi:          ldx     v1                      ; 02xx: <= 0230
                cpx     #$31
                bcs     @t
@t_ok:          lda     #R_PASS
@t:             ldy     #ROW_TIMER
                jmp     report

test_vce:       lda     #$F0                    ; colors 1F0-1F3 (sprite palette 15)
                sta     VCE_CTA
                lda     #$01
                sta     VCE_CTA+1
                clx
@w:             lda     vce_pat,x
                sta     VCE_CTW
                lda     vce_pat+1,x
                sta     VCE_CTW+1
                inx
                inx
                cpx     #8
                bne     @w
                lda     #$F0
                sta     VCE_CTA
                lda     #$01
                sta     VCE_CTA+1
                clx
@r:             lda     VCE_CTW
                cmp     vce_pat,x
                bne     @fail
                lda     VCE_CTW+1
                and     #$01
                cmp     vce_pat+1,x
                bne     @fail
                inx
                inx
                cpx     #8
                bne     @r
                lda     #R_PASS
                rts
@fail:          lda     #R_FAIL
                rts

; -> A: R_PASS (two VDCs with their own VRAM), R_FAIL (second VDC answers wrong), R_NONE
test_sgx:       stz     a:VDC2_AR               ; VDC2 MAWR 7000
                stz     a:VDC2_DL
                lda     #$70
                sta     a:VDC2_DH
                lda     #$02
                sta     a:VDC2_AR
                lda     #$5A
                sta     a:VDC2_DL
                lda     #$A5
                sta     a:VDC2_DH               ; VDC2 7000 = A55A
                ldx     #$00                    ; VDC1 7000 = 1234
                ldy     #$70
                jsr     vram_wr
                lda     #$34
                sta     a:VDC_DL
                lda     #$12
                sta     a:VDC_DH
                lda     #$01                    ; VDC2 MARR 7000
                sta     a:VDC2_AR
                stz     a:VDC2_DL
                lda     #$70
                sta     a:VDC2_DH
                lda     #$02
                sta     a:VDC2_AR
                lda     a:VDC2_DL
                cmp     #$5A
                bne     @none
                lda     a:VDC2_DH
                cmp     #$A5
                bne     @none
                ldx     #$00                    ; VDC1 7000 still 1234
                ldy     #$70
                jsr     vram_rd
                lda     a:VDC_DL
                cmp     #$34
                bne     @fail
                lda     a:VDC_DH
                cmp     #$12
                bne     @fail
                lda     #R_PASS
                rts
@fail:          lda     #R_FAIL
                rts
@none:          ldx     #$00                    ; plain PC Engine: VDC1 register select back
                ldy     #$00
                jsr     vram_wr
                lda     #R_NONE
                rts

; ------------------------------------------------------------------------------- interrupts
irq_vdc:        pha
                lda     a:VDC_AR                ; status; reading it acknowledges
                sta     vdc_st
                bbr5    vdc_st, @nv             ; VD: vertical blank
                inc     vbl_cnt
                bne     @nv
                inc     vbl_cnt+1
@nv:            bbr2    vdc_st, @nr             ; RR: raster compare
                inc     rcr_cnt
                bne     @nr
                inc     rcr_cnt+1
@nr:            bbr4    vdc_st, @nd             ; DV: VRAM DMA end
                inc     dma_done
@nd:            pla
                rti

irq_timer:      pha
                sta     IRQ_ACK
                inc     tim_cnt
                bne     @x
                inc     tim_cnt+1
@x:             pla
                rti

irq_none:       rti

; ------------------------------------------------------------------------------- data
.segment "RODATA"

; VCE color index (16 bit), color GGGRRRBBB (16 bit)
pal_tab:        .word   $000, $004              ; background: dark blue
                .word   $001, $1FF              ; BG palette 0 color 1: white (text)
                .word   $011, $1C0              ; palette 1: green (pass)
                .word   $021, $038              ; palette 2: red (fail)
                .word   $031, $1F8              ; palette 3: yellow (waiting)
                .word   $041, $1FF              ; palette 4: white (marker)
                .word   $100, $000              ; sprite palette 0 color 0: black (border)
                .word   $101, $03F              ; sprite palette 0 color 1: magenta
pal_tab_end:

; register, low, high; FF ends
vdc_tab:        .byte   $05, $00, $00           ; CR: off
                .byte   $06, $00, $00           ; RCR
                .byte   $07, $00, $00           ; BXR
                .byte   $08, $00, $00           ; BYR
                .byte   $09, $00, $00           ; MWR: 32 x 32 BAT
                .byte   $0A, $02, $02           ; HSR
                .byte   $0B, $1F, $04           ; HDR: 256 pixels
                .byte   $0C, $02, $0F           ; VPR
                .byte   $0D, $EF, $00           ; VDW: 240 lines
                .byte   $0E, $04, $00           ; VCR
                .byte   $0F, $10, $00           ; DCR: SATB DMA every frame
                .byte   $13, $00, $7F           ; SATB 7F00
                .byte   $FF

st_lo:          .byte   $40, $40, $40, $00      ; R_WAIT, R_PASS, R_FAIL, R_NONE
st_hi:          .byte   $31, $11, $21, $01      ; palette 3 / 1 / 2 solid tile, palette 0 space

blk_src:        .byte   $11, $22, $33, $44, $55, $66, $77, $88, $99, $AA, $BB, $CC, $DD, $EE, $F0, $0F
vce_pat:        .byte   $A5, $00, $5A, $01, $FF, $01, $00, $00

txt_tab:        .byte   3
                .word   s_title
                .byte   ROW_CPU
                .word   s_cpu
                .byte   ROW_BLOCK
                .word   s_block
                .byte   ROW_SPEED
                .word   s_speed
                .byte   ROW_RAM
                .word   s_ram
                .byte   ROW_ROM
                .word   s_rom
                .byte   ROW_DMA
                .word   s_dma
                .byte   ROW_VBL
                .word   s_vbl
                .byte   ROW_TIMER
                .word   s_timer
                .byte   ROW_VCE
                .word   s_vce
                .byte   ROW_SGX
                .word   s_sgx
                .byte   ROW_PAD
                .word   s_pad
                .byte   ROW_PSG
                .word   s_psg
                .byte   ROW_BRAM
                .word   s_bram
                .byte   ROW_BOOT
                .word   s_boot
                .byte   ROW_SIX
                .word   s_six
                .byte   ROW_TAP
                .word   s_tap
                .byte   ROW_MB
                .word   s_mb
                .byte   ROW_MBCNT
                .word   s_mbcnt
.ifdef BIGCARD
                .byte   ROW_SF2
                .word   s_sf2
.endif
                .byte   $FF

s_title:        .byte   "MEGA65 PCE TEST HUCARD", 0
s_cpu:          .byte   "CPU", 0
s_block:        .byte   "BLOCK MOVES", 0
s_speed:        .byte   "CPU SPEED", 0
s_ram:          .byte   "WORK RAM", 0
s_rom:          .byte   "ROM BANKS 1-63", 0
s_dma:          .byte   "VRAM DMA", 0
s_vbl:          .byte   "VBL + RASTER IRQ", 0
s_timer:        .byte   "TIMER IRQ", 0
s_vce:          .byte   "VCE PALETTE", 0
s_sgx:          .byte   "SUPERGRAFX", 0
s_pad:          .byte   "PAD", 0
s_psg:          .byte   "PSG 440 HZ", 0
s_bram:         .byte   "BACKUP RAM", 0
s_boot:         .byte   "BOOT COUNT", 0
s_six:          .byte   "6-BUTTON III-VI", 0
s_tap:          .byte   "TURBO TAP PAD 2", 0
s_mb:           .byte   "MB128", 0
s_mbcnt:        .byte   "MB128 COUNT", 0
mb_magic:       .byte   "M65MB1"
boot_magic:     .byte   "M65BRM"
log_magic:      .byte   "M65PAD"
bram_pat:       .byte   $A5, $5A, $00, $FF, $01, $02, $04, $08, $10, $20, $40, $80, $3C, $C3, $96, $69
.ifdef BIGCARD
s_sf2:          .byte   "SF2 BANKS 64-319", 0
rec_magic:      .byte   "M65SF2"
.endif
s_pass:         .byte   "ALL TESTS PASS", 0
s_fail:         .byte   "TEST FAILED", 0

font:
.include "font.inc"

.segment "VECTORS"
                .word   irq_none                ; FFF6 IRQ2 / BRK
                .word   irq_vdc                 ; FFF8 IRQ1 (VDC)
                .word   irq_timer               ; FFFA timer
                .word   irq_none                ; FFFC NMI
                .word   reset                   ; FFFE reset
