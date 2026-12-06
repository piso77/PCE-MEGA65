; ****************************************************************************
; MiSTer2MEGA65 (M2M) QNICE ROM
;
; Testbed for the load timing (../loadtime.asm), driven by loadtime_test.py.
; The routines of the Shell that LT_SHOW calls are stubs that print what
; happens; the cycle counter of the emulator counts instructions.
;
;   M <ticks hi> <ticks lo> <text> | <kept>      LT_MS2STR
;   N <reads> <backward steps> <kept>            LT_NOW, read over and over
;   K <kept> <stored>                            LT_MARK
;   S <bytes hi> <bytes lo> <kept>               LT_SIZE
;   X <osm> then the output of LT_SHOW, then "X end <kept>"
;
; done in 2026 and licensed under GPL v3
; ****************************************************************************

#include "../../QNICE/dist_kit/sysdef.asm"
#include "../../QNICE/dist_kit/monitor.def"

M2M$CSR         .EQU    0xB000                  ; RAM instead of the register
M2M$CSR_OSM     .EQU    0x0004
M2M$KEYBOARD    .EQU    0xB001                  ; PCE: RAM instead of the register
M2M$KEY_RETURN  .EQU    0x0004                  ; (low-active, as the real one)

                .ORG    0x8000

                MOVE    IO$CYC_STATE, R0        ; counter: reset and run
                MOVE    3, @R0

                ; LT_MS2STR for every value of TB_TICKS
                MOVE    TB_TICKS, R4
_T_MS           MOVE    @R4++, R8               ; R8: low
                MOVE    @R4++, R9               ; R9: high
                CMP     0xFFFF, R8
                RBRA    _T_MS1, !Z
                CMP     0xFFFF, R9
                RBRA    _T_MS_END, Z            ; 0xFFFF 0xFFFF: the end
_T_MS1          MOVE    R8, R0
                MOVE    R9, R1
                MOVE    STR_M, R8
                SYSCALL(puts, 1)
                MOVE    R1, R8
                RSUB    PHEX_SP, 1
                MOVE    R0, R8
                RSUB    PHEX_SP, 1
                MOVE    R0, R8
                MOVE    R1, R9
                MOVE    TB_OUT, R10
                MOVE    0x1111, R11
                MOVE    0x2222, R12
                RSUB    LT_MS2STR, 1
                MOVE    R8, R2                  ; kept: R8..R12 as before
                XOR     R3, R3
                CMP     R0, R2
                RBRA    _T_MS2, !Z
                CMP     R1, R9
                RBRA    _T_MS2, !Z
                CMP     TB_OUT, R10
                RBRA    _T_MS2, !Z
                CMP     0x1111, R11
                RBRA    _T_MS2, !Z
                CMP     0x2222, R12
                RBRA    _T_MS2, !Z
                MOVE    1, R3
_T_MS2          MOVE    TB_OUT, R8
                SYSCALL(puts, 1)
                MOVE    STR_BAR, R8
                SYSCALL(puts, 1)
                MOVE    R3, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RBRA    _T_MS, 1

                ; LT_NOW over and over: never backwards (a torn read goes
                ; back by 65536 when the low word wraps between the reads)
_T_MS_END       MOVE    0x0004, R4              ; R5:R4: reads (0x40000)
                XOR     R5, R5
                XOR     R6, R6                  ; R6: backward steps
                XOR     R7, R7
                RSUB    LT_NOW, 1
                MOVE    R8, R0                  ; R1:R0: the last value
                MOVE    R9, R1
_T_NOW          MOVE    0x5555, R11
                MOVE    0x6666, R12
                RSUB    LT_NOW, 1
                CMP     0x5555, R11             ; R11 and R12 kept?
                RBRA    _T_NOW_BAD, !Z
                CMP     0x6666, R12
                RBRA    _T_NOW_BAD, !Z
                RBRA    _T_NOW_K, 1
_T_NOW_BAD      MOVE    1, R7
_T_NOW_K        MOVE    R8, R2                  ; new minus last: negative?
                MOVE    R9, R3
                SUB     R0, R2
                SUBC    R1, R3
                AND     0x8000, R3
                RBRA    _T_NOW_FW, Z
                ADD     1, R6
_T_NOW_FW       MOVE    R8, R0
                MOVE    R9, R1
                SUB     1, R5
                RBRA    _T_NOW, !Z
                SUB     1, R4
                RBRA    _T_NOW, !Z
                MOVE    STR_N, R8
                SYSCALL(puts, 1)
                MOVE    0x0004, R8
                RSUB    PHEX_SP, 1
                MOVE    R6, R8
                RSUB    PHEX_SP, 1
                MOVE    R7, R8
                XOR     1, R8                   ; 1: kept
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)

                ; LT_MARK: keeps R8..R12 and stores the counter
                MOVE    LT_C0, R0
                MOVE    0xDEAD, @R0++
                MOVE    0xDEAD, @R0
                MOVE    LT_C0, R8
                MOVE    0xAAAA, R9
                MOVE    0xBBBB, R10
                MOVE    0xCCCC, R11
                MOVE    0xDDDD, R12
                RSUB    LT_MARK, 1
                XOR     R3, R3
                CMP     LT_C0, R8
                RBRA    _T_MK1, !Z
                CMP     0xAAAA, R9
                RBRA    _T_MK1, !Z
                CMP     0xBBBB, R10
                RBRA    _T_MK1, !Z
                CMP     0xCCCC, R11
                RBRA    _T_MK1, !Z
                CMP     0xDDDD, R12
                RBRA    _T_MK1, !Z
                MOVE    1, R3
_T_MK1          XOR     R2, R2                  ; stored: not the old value
                MOVE    LT_C0, R0
                CMP     0xDEAD, @R0
                RBRA    _T_MK2, Z
                MOVE    1, R2
_T_MK2          MOVE    STR_K, R8
                SYSCALL(puts, 1)
                MOVE    R3, R8
                RSUB    PHEX_SP, 1
                MOVE    R2, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)

                ; LT_SIZE: the size of a file handle
                MOVE    TB_FH, R0
                ADD     FAT32$FDH_SIZE_LO, R0
                MOVE    0xAB00, @R0
                MOVE    TB_FH, R0
                ADD     FAT32$FDH_SIZE_HI, R0
                MOVE    0x0002, @R0
                MOVE    TB_FH, R8
                MOVE    0x7777, R9
                RSUB    LT_SIZE, 1
                XOR     R3, R3
                CMP     TB_FH, R8
                RBRA    _T_SZ1, !Z
                CMP     0x7777, R9
                RBRA    _T_SZ1, !Z
                MOVE    1, R3
_T_SZ1          MOVE    STR_S, R8
                SYSCALL(puts, 1)
                MOVE    LT_BYTES, R0
                MOVE    @R0++, R1
                MOVE    @R0, R8
                RSUB    PHEX_SP, 1
                MOVE    R1, R8
                RSUB    PHEX_SP, 1
                MOVE    R3, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)

                ; LT_SHOW without and with the window
                XOR     R4, R4                  ; R4: the CSR
                RSUB    SHOW, 1
                MOVE    M2M$CSR_OSM, R4
                OR      0x0100, R4              ; other bits do not matter
                RSUB    SHOW, 1

                MOVE    STR_END, R8
                SYSCALL(puts, 1)
                HALT

; LT_SHOW with the CSR R4: start 0, copy 15622500 ticks, 174848 bytes
SHOW            MOVE    M2M$CSR, R0
                MOVE    R4, @R0
                MOVE    STR_X, R8
                SYSCALL(puts, 1)
                MOVE    R4, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                MOVE    LT_T0, R0               ; the start: now
                RSUB    LT_NOW, 1
                MOVE    R8, @R0++
                MOVE    R9, @R0
                MOVE    LT_C0, R0
                MOVE    0x1000, @R0++           ; 0x00011000
                MOVE    0x0001, @R0
                MOVE    LT_C1, R0               ; + 15622500 = 0x00EE6164
                MOVE    0x7164, @R0++           ; = 0x00EF7164
                MOVE    0x00EF, @R0
                MOVE    LT_BYTES, R0
                MOVE    0xAB00, @R0++           ; 174848
                MOVE    0x0002, @R0
                MOVE    TB_IOCNT, R0            ; PCE: Return not pressed yet
                MOVE    0, @R0
                MOVE    M2M$KEYBOARD, R0
                MOVE    0xFFFF, @R0
                MOVE    HM_KEYREAD, R0
                MOVE    0, @R0
                MOVE    0x8888, R8
                MOVE    0x9999, R9
                MOVE    0xAAAA, R10
                MOVE    0xBBBB, R11
                MOVE    0xCCCC, R12
                RSUB    LT_SHOW, 1
                XOR     R3, R3
                CMP     0x8888, R8
                RBRA    _SH1, !Z
                CMP     0x9999, R9
                RBRA    _SH1, !Z
                CMP     0xAAAA, R10
                RBRA    _SH1, !Z
                CMP     0xBBBB, R11
                RBRA    _SH1, !Z
                CMP     0xCCCC, R12
                RBRA    _SH1, !Z
                MOVE    1, R3
_SH1            MOVE    STR_XEND, R8
                SYSCALL(puts, 1)
                MOVE    R3, R8
                SYSCALL(puthex, 1)
                MOVE    STR_SP, R8              ; PCE: HM_KEYREAD and the calls
                SYSCALL(puts, 1)                ; of HANDLE_IO
                MOVE    HM_KEYREAD, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                MOVE    STR_SP, R8
                SYSCALL(puts, 1)
                MOVE    TB_IOCNT, R8
                MOVE    @R8, R8
                SYSCALL(puthex, 1)
                SYSCALL(crlf, 1)
                RET

PHEX_SP         INCRB
                SYSCALL(puthex, 1)
                MOVE    STR_SP, R8
                SYSCALL(puts, 1)
                DECRB
                RET

; stubs of the Shell
SCR$PRINTSTR    INCRB                           ; puts, with \n as a new line
                MOVE    R8, R0
_PS_LOOP        MOVE    @R0++, R8
                RBRA    _PS_RET, Z
                CMP     0x005C, R8              ; backslash
                RBRA    _PS_CHAR, !Z
                CMP     'n', @R0
                RBRA    _PS_CHAR, !Z
                ADD     1, R0
                SYSCALL(crlf, 1)
                RBRA    _PS_LOOP, 1
_PS_CHAR        SYSCALL(putc, 1)
                RBRA    _PS_LOOP, 1
_PS_RET         DECRB
                RET
SCR$CLRINNER    MOVE    R8, @--SP
                MOVE    STR_CLR, R8
                SYSCALL(puts, 1)
                MOVE    @SP++, R8
                RET
; PCE: LT_WAIT (loadtime.asm) instead of HM_NET_WAIT: WAIT333MS, then
; HANDLE_IO until Return is pressed and released. The first two calls of
; HANDLE_IO hold Return down (M2M$KEYBOARD in RAM, low-active), the third
; releases it and prints <WAIT>; more calls print <IO+> (a loop that does not
; stop at the release).
WAIT333MS       RET
HANDLE_IO       INCRB
                MOVE    R8, R2
                MOVE    TB_IOCNT, R0
                ADD     1, @R0
                MOVE    M2M$KEYBOARD, R1
                CMP     3, @R0
                RBRA    _HIO_2, Z
                RBRA    _HIO_2, !N              ; (count > 3)
                MOVE    0xFFFB, @R1             ; calls 1 and 2: pressed
                RBRA    _HIO_R, 1
_HIO_2          MOVE    0xFFFF, @R1             ; then: released
                MOVE    STR_WAIT, R8
                CMP     3, @R0
                RBRA    _HIO_P, Z
                MOVE    STR_IOX, R8
_HIO_P          SYSCALL(puts, 1)
_HIO_R          MOVE    R2, R8
                DECRB
                RET
SAVE_DEVSEL     MOVE    R8, @--SP
                CMP     LT_DEVSEL, R8
                RBRA    _SD_OK, Z
                MOVE    STR_BADSEL, R8
                SYSCALL(puts, 1)
_SD_OK          MOVE    STR_SAVE, R8
                SYSCALL(puts, 1)
                MOVE    @SP++, R8
                RET
RESTORE_DEVSEL  MOVE    R8, @--SP
                CMP     LT_DEVSEL, R8
                RBRA    _RD_OK, Z
                MOVE    STR_BADSEL, R8
                SYSCALL(puts, 1)
_RD_OK          MOVE    STR_RESTORE, R8
                SYSCALL(puts, 1)
                MOVE    @SP++, R8
                RET

#include "loadtime_tb.asm"

; tick values for LT_MS2STR (low, high), 0xFFFF 0xFFFF ends the list
TB_TICKS        .DW     0x0000, 0x0000          ; 0
                .DW     0x01F3, 0x0000          ; 499
                .DW     0x01F4, 0x0000          ; 500
                .DW     0xC350, 0x0000          ; 50000: 1 ms
                .DW     0xFFFF, 0x0001          ; 131071
                .DW     0x6164, 0x00EE          ; 15622500: 312.45 ms
                .DW     0xC7E8, 0x094F          ; 156223464
                .DW     0xFFFE, 0xFFFF          ; 4294967294
                .DW     0xFFFF, 0xFFFF

STR_M           .ASCII_W "M "
STR_N           .ASCII_W "N "
STR_K           .ASCII_W "K "
STR_S           .ASCII_W "S "
STR_X           .ASCII_W "X "
STR_XEND        .ASCII_W "X end "
STR_BAR         .ASCII_W " | "
STR_SP          .ASCII_W " "
STR_CLR         .ASCII_W "<CLR>"
STR_WAIT        .ASCII_W "<WAIT>\n"
STR_IOX         .ASCII_W "<IO+>"
STR_SAVE        .ASCII_W "<SAVE>"
STR_RESTORE     .ASCII_W "<RESTORE>"
STR_BADSEL      .ASCII_W "<BADSEL>"
STR_END         .ASCII_W "END\n"

TB_OUT          .BLOCK  12
TB_FH           .BLOCK  FAT32$FDH_STRUCT_SIZE
LT_T0           .BLOCK 2
LT_C0           .BLOCK 2
LT_C1           .BLOCK 2
LT_BYTES        .BLOCK 2
LT_DEC          .BLOCK 11
LT_TXT          .BLOCK 12
LT_DEVSEL       .BLOCK 2
HM_KEYREAD      .BLOCK 1
TB_IOCNT        .BLOCK 1
