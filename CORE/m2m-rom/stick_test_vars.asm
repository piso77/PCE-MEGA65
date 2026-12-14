; ****************************************************************************
; padkit: the variables of the stick test screen (stick_test.asm); the core
; includes this file among its variables (RAM)
;
; Paolo Pisati, 2026, GPL v3
; ****************************************************************************

PT_DEVSEL       .BLOCK  2                       ; device and window before the screen
PT_CSRSAVE      .BLOCK  1                       ; the keyboard and joystick bits of the CSR before
PT_TYPES        .BLOCK  2                       ; the stick type of port 1 and 2
PT_LAST         .BLOCK  5                       ; drawn: state 1, counts 1, state 2, counts 2, keys
PT_KROW         .BLOCK  1                       ; the first row of the KEYS block shown, 0: none
PT_PAGE         .BLOCK  1                       ; 0: one page; two: 1 the sticks, 2 the keys
PT_FOOT         .BLOCK  1                       ; the row of the footer
PT_NAMES        .BLOCK  60                      ; Fire, B2, B3, Select, Start: 12 words each
