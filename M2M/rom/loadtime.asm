; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Load timing: how long a disk image or a CRT/ROM takes to load, measured on
; the hardware with the cycle counter of QNICE (50 MHz: 20 ns per tick), so
; that changes of the loading code can be compared with exact numbers.
;
; Only in builds that define LOAD_TIMING (see m2m-rom.asm); without it, none
; of this is assembled and the ROM is the same as without this file.
;
; HANDLE_MOUNTING marks the start before LOAD_IMAGE; LOAD_IMAGE marks the
; start and the end of the copy loop (LI_COPY, loadcopy.asm) and the size of
; the file; after a successful load, HANDLE_MOUNTING calls LT_SHOW, which
; shows in the window of the file browser
;   total: from the start of LOAD_IMAGE to its end (open the file, check its
;          header, copy it, parse a CRT)
;   copy:  the copy loop only
;   bytes: the size of the file
; and waits for Return. Without the window (the "next disk" shortcut loads
; without it), LT_SHOW shows and waits for nothing.
;
; Everything is measured with the lower 32 bits of the counter, which wrap
; after 85.9 seconds: longer loads show wrong numbers.
;
; PC Engine (from C64MEGA65 a4d9d53c): a CD (the line CD-ROM) is mounted by
; PREP_LOAD_IMAGE itself (M2M-UPSTREAM handled-load): the core marks the copy
; of its System Card (LT_C0, LT_C1, LT_SIZE), so "total" is the whole mount
; (the .cue, the FAT chains of its files and the System Card) and "copy" and
; "bytes" are those of the System Card. LT_WAIT replaces HM_NET_WAIT of the
; C64 netshare branch (not in this framework).
;
; done in 2026 and licensed under GPL v3
; ****************************************************************************

; ----------------------------------------------------------------------------
; LT_NOW: the counter (bits 31..0) in R9:R8, R10 is destroyed
; The counter runs while it is read: if its middle word changed while the low
; word was read, the low word may belong to the old or the new middle word,
; so the read is repeated.
; ----------------------------------------------------------------------------

LT_NOW          MOVE    IO$CYC_MID, R10
                MOVE    @R10, R9                ; R9: bits 31..16
                MOVE    IO$CYC_LO, R8
                MOVE    @R8, R8                 ; R8: bits 15..0
                CMP     @R10, R9                ; still the same bits 31..16?
                RBRA    LT_NOW, !Z              ; no: read again
                RET

; ----------------------------------------------------------------------------
; LT_MARK: store the counter at R8 (LT_T0, LT_C0 or LT_C1, 2 words each)
; All registers are kept.
; ----------------------------------------------------------------------------

LT_MARK         INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    R10, R2
                RSUB    LT_NOW, 1
                MOVE    R0, R10
                MOVE    R8, @R10++
                MOVE    R9, @R10
                MOVE    R0, R8
                MOVE    R1, R9
                MOVE    R2, R10
                DECRB
                RET

; ----------------------------------------------------------------------------
; LT_SIZE: remember the size of the file R8 (file handle) in LT_BYTES
; All registers are kept.
; ----------------------------------------------------------------------------

LT_SIZE         INCRB
                MOVE    R8, R0
                ADD     FAT32$FDH_SIZE_LO, R0
                MOVE    LT_BYTES, R1
                MOVE    @R0, @R1++
                MOVE    R8, R0
                ADD     FAT32$FDH_SIZE_HI, R0
                MOVE    @R0, @R1
                DECRB
                RET

; ----------------------------------------------------------------------------
; LT_MS2STR: ticks to milliseconds as text: "nnnnn.nn ms" (the milliseconds
; right-aligned in 5 characters, rounded down to 10 microseconds)
; Input:  R9:R8: ticks of the cycle counter
;         R10: where to (12 words)
; All registers are kept.
; ----------------------------------------------------------------------------

LT_MS2STR       INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    R10, R2
                MOVE    R11, R3
                MOVE    R12, R4

                MOVE    500, R10                ; 500 ticks: 10 microseconds
                XOR     R11, R11
                SYSCALL(divu32, 1)              ; R9:R8: hundredths of a ms
                MOVE    100, R10
                XOR     R11, R11
                SYSCALL(divu32, 1)              ; R9:R8: ms, R10: hundredths
                MOVE    R10, R5                 ; R5: hundredths
                MOVE    LT_DEC, R10
                SYSCALL(h2dstr, 1)              ; 10 characters, right-aligned
                MOVE    LT_DEC, R6
                ADD     5, R6                   ; at most 85899 ms: 5 digits
                MOVE    R2, R7                  ; R7: where to
_LTMS_COPY      MOVE    @R6++, @R7++            ; with the zero terminator
                RBRA    _LTMS_COPY, !Z
                SUB     1, R7                   ; R7: on the zero terminator
                MOVE    '.', @R7++
                MOVE    R5, R8                  ; the hundredths: two digits
                XOR     R9, R9
                MOVE    10, R10
                XOR     R11, R11
                SYSCALL(divu32, 1)              ; R8: tens, R10: ones
                ADD     '0', R8
                MOVE    R8, @R7++
                ADD     '0', R10
                MOVE    R10, @R7++
                MOVE    ' ', @R7++
                MOVE    'm', @R7++
                MOVE    's', @R7++
                MOVE    0, @R7

                MOVE    R0, R8
                MOVE    R1, R9
                MOVE    R2, R10
                MOVE    R3, R11
                MOVE    R4, R12
                DECRB
                RET

; ----------------------------------------------------------------------------
; LT_SHOW: the result of the load that just ended; waits for Return
; Only if the window is shown (M2M$CSR_OSM). All registers are kept.
; ----------------------------------------------------------------------------

LT_SHOW         INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                MOVE    R10, R2
                MOVE    R11, R3
                MOVE    R12, R4
                RSUB    LT_NOW, 1
                MOVE    R8, R5                  ; R6:R5: the end
                MOVE    R9, R6

                MOVE    M2M$CSR, R8             ; no window: nothing to show
                MOVE    @R8, R8
                AND     M2M$CSR_OSM, R8
                RBRA    _LTS_RET, Z

                MOVE    LT_DEVSEL, R8           ; keep the selected device
                RSUB    SAVE_DEVSEL, 1
                RSUB    SCR$CLRINNER, 1
                MOVE    LT_STR_HEAD, R8
                RSUB    SCR$PRINTSTR, 1

                MOVE    LT_T0, R7               ; total: the end minus LT_T0
                MOVE    R5, R8
                MOVE    R6, R9
                SUB     @R7++, R8
                SUBC    @R7, R9
                MOVE    LT_STR_TOTAL, R10
                RSUB    _LT_PRMS, 1

                MOVE    LT_C1, R7               ; copy: LT_C1 minus LT_C0
                MOVE    @R7++, R8
                MOVE    @R7, R9
                MOVE    LT_C0, R7
                SUB     @R7++, R8
                SUBC    @R7, R9
                MOVE    LT_STR_COPY, R10
                RSUB    _LT_PRMS, 1

                MOVE    LT_STR_BYTES, R8        ; bytes: the size of the file
                RSUB    SCR$PRINTSTR, 1
                MOVE    LT_BYTES, R7
                MOVE    @R7++, R8
                MOVE    @R7, R9
                MOVE    LT_DEC, R10
                SYSCALL(h2dstr, 1)              ; R11: without the spaces
                MOVE    R11, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    LT_STR_RET, R8
                RSUB    SCR$PRINTSTR, 1

                RSUB    LT_WAIT, 1              ; Return, then the window is
                MOVE    LT_DEVSEL, R8           ; ..cleared
                RSUB    RESTORE_DEVSEL, 1

_LTS_RET        MOVE    R0, R8
                MOVE    R1, R9
                MOVE    R2, R10
                MOVE    R3, R11
                MOVE    R4, R12
                DECRB
                RET

; LT_WAIT: wait for Return (pressed and released), then clear the window;
; HANDLE_IO runs meanwhile (as HM_NET_WAIT of C64MEGA65). All registers are
; kept.
LT_WAIT         INCRB
                RSUB    WAIT333MS, 1
                MOVE    HM_KEYREAD, R0          ; Return is read here (see
                MOVE    1, @R0                  ; shell_vars.asm)
                MOVE    M2M$KEYBOARD, R0
_LTW_PRESS      RSUB    HANDLE_IO, 1            ; IO handling (e.g. vdrives)
                MOVE    @R0, R1
                AND     M2M$KEY_RETURN, R1
                RBRA    _LTW_PRESS, !Z          ; wait for Return; low-active
_LTW_REL        RSUB    HANDLE_IO, 1
                MOVE    @R0, R1
                AND     M2M$KEY_RETURN, R1
                RBRA    _LTW_REL, Z             ; and for its release
                RSUB    SCR$CLRINNER, 1
                DECRB
                RET

; print the label R10, then the ticks R9:R8 as milliseconds and a new line
_LT_PRMS        MOVE    R8, R11
                MOVE    R10, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    R11, R8
                MOVE    LT_TXT, R10
                RSUB    LT_MS2STR, 1
                MOVE    R10, R8
                RSUB    SCR$PRINTSTR, 1
                MOVE    LT_STR_NL, R8
                RSUB    SCR$PRINTSTR, 1
                RET

LT_STR_HEAD     .ASCII_W "Load time\n\n"
LT_STR_TOTAL    .ASCII_W "  total  "
LT_STR_COPY     .ASCII_W "  copy   "
LT_STR_BYTES    .ASCII_W "  bytes  "
LT_STR_NL       .ASCII_W "\n"
LT_STR_RET      .ASCII_W "\n\nReturn: continue"
