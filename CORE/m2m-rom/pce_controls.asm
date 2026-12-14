; ****************************************************************************
; PC Engine for MEGA65: the Controls submenu (P3B, padkit)
;
; The part of the core for the stick test screen of padkit (stick_test.asm, a
; copy of shell/stick_test.asm of padkit 735a04e; its README, the section
; "What the core supplies"), "Default sticks" and "Default keys" (PCE_DEFAULTS, as
; LYNX_DEFAULTS of the Lynx core) and the KEYS block of the screen for the
; 6-button protocol of the moment (PCE_PT_KEYS). m2m-rom.asm calls them from
; OSM_SEL_POST and HANDLE_CORE_IO.
;
; Every .EQU has a number, never a symbol: qasm assembles "X .EQU Y" as
; 0xFFFF without a warning (check_rom.sh fails the build on it). The device
; ids are those of ../vhdl/globals.vhd (tests/pce_controls_test.py compares).
;
; done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
; ****************************************************************************

PT_DEVICE       .EQU    0x0107                  ; C_DEV_PCE_PAD: the register of the screen
PCE_PADMODE_DEV .EQU    0x0108                  ; C_DEV_PCE_PADMODE: bit 0 the 6-button protocol

; "Default sticks": the two stick types, the five button lists of the sticks
; (PT_LISTS: Fire, B2, B3, Select, Start; I, II, III, IV, V, VI, Select, Run,
; Nothing) and the 6-button pad (Off, Auto, On), PCE_DEF_STICKS_N pairs of
; the first line of a list and its number of lines; PT_LISTS is read by the
; screen (five pairs) and must follow the stick types at once, the 6-button
; pad PT_LISTS
PCE_DEF_STICKS  .DW     PCE_OSM_PAD1_1BTN, 6
                .DW     PCE_OSM_PAD2_1BTN, 6
PT_LISTS        .DW     PCE_OSM_MAP_FIRE_I, 9
                .DW     PCE_OSM_MAP_B2_I, 9
                .DW     PCE_OSM_MAP_B3_I, 9
                .DW     PCE_OSM_MAP_SELECT_I, 9
                .DW     PCE_OSM_MAP_START_I, 9
                .DW     PCE_OSM_SIX_OFF, 3
PCE_DEF_STICKS_N .EQU   8

; The Keys lists of the eight buttons, in the order of bits 4-11 of register 8
; of PT_DEVICE (main.vhd: I, II, III, IV, V, VI, Select, Run): I and II have
; the line of the 6-button protocol first ("X (C in 6-btn)" and
; "Z (X in 6-btn)"), then the 13 keys of C_KEYS (main.vhd: Z X C V A S D Q W
; 1 2 Space Return), the others the 13 keys. "Default keys" (PCE_DEFAULTS) takes them
; from here; the screen takes the copy that PCE_PT_KEYS makes (PT_KEYLISTS).
PCE_KEYLISTS    .DW     PCE_OSM_KEY_I_FOL, 14
                .DW     PCE_OSM_KEY_II_FOL, 14
                .DW     PCE_OSM_KEY_III_Z, 13
                .DW     PCE_OSM_KEY_IV_Z, 13
                .DW     PCE_OSM_KEY_V_Z, 13
                .DW     PCE_OSM_KEY_VI_Z, 13
                .DW     PCE_OSM_KEY_SELECT_Z, 13
                .DW     PCE_OSM_KEY_RUN_Z, 13
PT_KEYCOUNT     .EQU    8
PT_KEYBTNS      .DW     PT_KB_I, PT_KB_II, PT_KB_III, PT_KB_IV, PT_KB_V, PT_KB_VI
                .DW     PT_KB_SELECT, PT_KB_RUN
PT_KB_I         .ASCII_W "I"
PT_KB_II        .ASCII_W "II"
PT_KB_III       .ASCII_W "III"
PT_KB_IV        .ASCII_W "IV"
PT_KB_V         .ASCII_W "V"
PT_KB_VI        .ASCII_W "VI"
PT_KB_SELECT    .ASCII_W "Select"
PT_KB_RUN       .ASCII_W "Run"

#include "stick_test.asm"

; ----------------------------------------------------------------------------
; PCE_DEFAULTS sets the radio lists of a table back to their default line, the
; line that config.vhd marks with OPTM_G_STDSEL (the window
; M2M$CFG_OPTM_STDSEL of the config device: one word per menu line, 1 on such
; a line). R8: the table (pairs: the first line of a list, its number of
; lines), R9: the number of pairs. A list that shows its default already stays
; as it is (OPTM_SET goes fatal when the selected line of a group is set
; again), a list without a default line too. M2M$FORCE_MENU sets the setting
; and the menu and clears the old line of the group; the core takes the change
; through its radio_hold (mega65.vhd), the settings file when the menu closes.
; The device selection is kept; R8 - R12 unchanged. (LYNX_DEFAULTS of the
; Lynx core, P4C.)
; ----------------------------------------------------------------------------
PCE_DEFAULTS    SYSCALL(enter, 1)
                MOVE    R8, R0                  ; R0: the next pair
                MOVE    R9, R1                  ; R1: the pairs left
                SUB     2, SP                   ; the device selection of the
                MOVE    SP, R8                  ; caller
                RSUB    SAVE_DEVSEL, 1

_PCE_DEF_LIST   MOVE    @R0++, R2               ; R2: a line of the list
                MOVE    @R0++, R3               ; R3: the lines left
_PCE_DEF_LINE   MOVE    M2M$RAMROM_DEV, R4      ; the default flag of line R2
                MOVE    M2M$CONFIG, @R4
                MOVE    M2M$RAMROM_4KWIN, R4
                MOVE    M2M$CFG_OPTM_STDSEL, @R4
                MOVE    M2M$RAMROM_DATA, R4
                ADD     R2, R4
                CMP     0, @R4
                RBRA    _PCE_DEF_SET, !Z        ; the default line
                ADD     1, R2
                SUB     1, R3
                RBRA    _PCE_DEF_LINE, !Z
                RBRA    _PCE_DEF_NEXT, 1        ; no default line: no change

_PCE_DEF_SET    MOVE    R2, R8                  ; selected already: no change
                RSUB    M2M$GET_SETTING, 1
                CMP     0, R9
                RBRA    _PCE_DEF_NEXT, !Z
                MOVE    R2, R8
                MOVE    1, R9
                RSUB    M2M$FORCE_MENU, 1

_PCE_DEF_NEXT   SUB     1, R1
                RBRA    _PCE_DEF_LIST, !Z

                MOVE    SP, R8
                RSUB    RESTORE_DEVSEL, 1
                ADD     2, SP
                SYSCALL(leave, 1)
                RET

; ----------------------------------------------------------------------------
; PCE_PT_KEYS fills PT_KEYLISTS (RAM), the Keys lists of the KEYS block of the
; stick test screen, from PCE_KEYLISTS; OSM_SEL_POST calls it before PT_RUN.
; The block shows the keys that the PC Engine takes at this moment, as
; main.vhd takes them (the 6-button protocol of the core: bit 0 of word 0 of
; PCE_PADMODE_DEV; On, or Auto with a HuCard of 2.5 MB):
;   I with its first line ("X (C in 6-btn)") selected: the line C (6-button)
;   or X of its list; II with "Z (X in 6-btn)": the line X or Z. That pair
;   becomes the line of the key, one line long: the screen shows the first
;   line of a list when no line of it is selected (_PT_SELECTED).
;   III, IV, V, VI without the 6-button protocol: no box (size 0), the PC
;   Engine has no such buttons then (main.vhd gates them).
; The device selection is kept; R8 - R12 unchanged.
; ----------------------------------------------------------------------------
PCE_PT_KEYS     SYSCALL(enter, 1)
                MOVE    PCE_KEYLISTS, R0        ; the lists as they are
                MOVE    PT_KEYLISTS, R1
                MOVE    PT_KEYCOUNT, R2
_PPK_COPY       MOVE    @R0++, @R1++
                MOVE    @R0++, @R1++
                SUB     1, R2
                RBRA    _PPK_COPY, !Z

                SUB     2, SP                   ; R3: the 6-button protocol
                MOVE    SP, R8
                RSUB    SAVE_DEVSEL, 1
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    PCE_PADMODE_DEV, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    0, @R0
                MOVE    M2M$RAMROM_DATA, R0
                MOVE    @R0, R3
                AND     0x0001, R3
                RSUB    RESTORE_DEVSEL, 1
                ADD     2, SP

                MOVE    PCE_OSM_KEY_I_FOL, R8   ; I: the line of the protocol?
                RSUB    M2M$GET_SETTING, 1
                CMP     0, R9
                RBRA    _PPK_II, Z
                ADD     2, R8                   ; the list: it, Z, X, C, ...: X,
                ADD     R3, R8                  ; with the protocol C
                MOVE    PT_KEYLISTS, R0
                MOVE    R8, @R0++
                MOVE    1, @R0

_PPK_II         MOVE    PCE_OSM_KEY_II_FOL, R8  ; II: the line of the protocol?
                RSUB    M2M$GET_SETTING, 1
                CMP     0, R9
                RBRA    _PPK_SIX, Z
                ADD     1, R8                   ; Z, with the protocol X
                ADD     R3, R8
                MOVE    PT_KEYLISTS, R0
                ADD     2, R0
                MOVE    R8, @R0++
                MOVE    1, @R0

_PPK_SIX        CMP     0, R3                   ; the protocol: III-VI as they are
                RBRA    _PPK_RET, !Z
                MOVE    PT_KEYLISTS, R0         ; else no box: the sizes of the
                ADD     5, R0                   ; pairs of III, IV, V and VI
                MOVE    4, R2
_PPK_NOBOX      MOVE    0, @R0
                ADD     2, R0
                SUB     1, R2
                RBRA    _PPK_NOBOX, !Z

_PPK_RET        SYSCALL(leave, 1)
                RET
