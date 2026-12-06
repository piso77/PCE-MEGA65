; ****************************************************************************
; PC Engine CD-ROM drive (CD1): the Shell side
;
; A port of the drive of MiSTer (Main_MiSTer support/pcecd: pcecdd.cpp,
; pcecd.cpp, seektime.cpp) to the M2M Shell. The CD unit of the core (rtl/cd,
; upstream) talks to it through the device cd_link (C_DEV_PCE_CDLINK):
; commands and events in, status, data requests and sectors out.
;
; * CD_MOUNT (PREP_LOAD_IMAGE of the CD line): parses the .cue sheet (Redump
;   BIN/CUE as it is, one or many .bin files), maps every .bin file into
;   extents of SD card blocks (the FAT chain, once), builds the TOC and loads
;   the System Card /pce/cd_bios.rom as the HuCard.
; * CD_SERVICE (HANDLE_CORE_IO, the main loop of the Shell): the poll of
;   MiSTer: a tick every 13, 13, 14 ms (16 ms while data is read) from the
;   millisecond counter of cd_link, the drive (Update), and the events of the
;   core (a command, data from the CPU, can-read-next, reset).
; * Sectors come from the SD card with raw block reads through the extent
;   maps: the FAT32 library is told (DEV_BUFFERED_FDH) that the buffer of the
;   SD controller is no longer its own.
;
; CD1: data tracks and the TOC of all tracks; audio tracks are played in
; silence (the position, the state and the status as MiSTer, no CD-DA data).
;
; Test hooks: with PCE_CD_TB defined, the outputs go to TB_LOG_S (status),
; TB_LOG_D (data), TB_LOG_Q (data request) and TB_ACK (events cleared) of the
; testbed (tests/pce_cd_test.py). With PCE_CD_BANK defined (every test build)
; TB_BANK follows each change of M2M$RAMROM_DEV and M2M$RAMROM_4KWIN: the
; emulator has no devices, the testbed shows the window that they select.
;
; done by Paolo Pisati in 2026 and licensed under GPL v3
; ****************************************************************************

; The cd_link device: its registers are in every window (0x7000 .. 0x701F),
; the buffer in window 0, the tables of the drive in window 1: block RAM of
; cd_link, so the TOC, the extent maps and the .cue line take no QNICE RAM
; (Paolo, 2026-12-06). The rule of the windows: the routines that the Shell
; calls (CD_INIT, CD_EJECT, CD_EJECTL, CD_OFF, CD_MOUNT, CD_SERVICE) keep the
; device and window of the Shell: they save both, select cd_link themselves
; and restore both on every way out. Inside the drive window 1 is selected
; (CD_SELDEV); only the writes into the buffer select window 0 (CD_SELBUF),
; and window 1 again right after them. After a call that selects another
; device (CD_BIOS: LI_COPY and the CRT/ROM registers) the drive touches no
; window before it selects cd_link again (CD_EJECT does it itself).
CD_DEV          .EQU    0x0105                  ; C_DEV_PCE_CDLINK in globals.vhd
CD_CRID         .EQU    2                       ; the CRT/ROM id of the CD line
CD_SYSDEV       .EQU    0x0106                  ; C_DEV_PCE_SYSCARD: the loader of the System Card

; The line CD-ROM (CRT/ROM 2) has cd_link as its device: the menu polls the
; CSR STATUS of cd_link (window 0xFFFF, written only by the drive) to show
; whether a disc is in: CRTROM_CSR_ST_OK after CD_MOUNT, idle after every
; CD_EJECT (and CD_INIT). The System Card is a HuCard for the core, but it
; has its own loader device (device 2 of pce_load.vhd): its download sets the
; HuCard and SuperGrafx devices idle, so their lines show nothing loaded.
CDL_EVENTS      .EQU    0x7000                  ; events (sticky), BUSY
CDL_ACK         .EQU    0x7001                  ; write: clears these events
CDL_MS          .EQU    0x7002                  ; milliseconds (stop while paused)
CDL_CTRL        .EQU    0x7003                  ; bit 0: CD mode after the HuCard load
CDL_STATUS      .EQU    0x7004                  ; status | message << 8
CDL_DREQ        .EQU    0x7005                  ; a data request
CDL_DATA        .EQU    0x7006                  ; send the buffer: bit 15 DM, length
CDL_COMM        .EQU    0x7010                  ; 14 bytes of the command
CDL_BUF         .EQU    0x7800                  ; window 0: 2048 bytes, one per word

; window 1: the tables (4064 words of block RAM from 0x7020; 2572 used)
CDV_TOC         .EQU    0x7020                  ; 100 tracks (the last: the end) x CD_TRKW
CDV_FX          .EQU    0x7340                  ; 100: the first extent of each file (and the next)
CDV_EXT         .EQU    0x73A4                  ; CD_MAXEXT x 4: first SD block, blocks
CDV_LINE        .EQU    0x79A4                  ; 128: a line of the .cue
CDV_ZTRK        .EQU    0x7A24                  ; 8: a track that is not there (all zero)

CDL_EV_CMD      .EQU    0x0001
CDL_EV_DOUT     .EQU    0x0002
CDL_EV_CRN      .EQU    0x0004
CDL_EV_RESET    .EQU    0x0008
CDL_BUSY        .EQU    0x0100                  ; a status, request or data is not out

; the drive (pcecd.h)
CD_ST_IDLE      .EQU    0
CD_ST_NODISC    .EQU    1
CD_ST_READ      .EQU    2
CD_ST_PLAY      .EQU    3
CD_ST_PAUSE     .EQU    4
CD_CM_SILENT    .EQU    0
CD_CM_LOOP      .EQU    1
CD_CM_INT       .EQU    2

; the TOC: CD_TRKW words per track
CD_TRKW         .EQU    8
CD_T_START      .EQU    0                       ; start (lo, hi)
CD_T_END        .EQU    2                       ; end (lo, hi)
CD_T_BASE       .EQU    4                       ; the LBA of byte 0 of the file
CD_T_FLAGS      .EQU    6
CD_T_FILE       .EQU    7
CD_F_DATA       .EQU    0x0001                  ; a data track (MODE1)
CD_F_2048       .EQU    0x0002                  ; 2048-byte sectors (else 2352)
CD_F_TRACK      .EQU    0x0004                  ; its TRACK line is there
CD_F_OPEN       .EQU    0x0008                  ; its file is known

CD_MAXEXT       .EQU    384                     ; extents of all files together

; ----------------------------------------------------------------------------
; CD_INIT: no CD mode, no disc (PREP_START)
; ----------------------------------------------------------------------------
CD_INIT         INCRB
                MOVE    CDV_ACTIVE, R0
                MOVE    CDV_SAVWIN, R1
_CDI_CLR        MOVE    0, @R0++
                CMP     R0, R1
                RBRA    _CDI_CLR, !N            ; (R0 <= R1)
                MOVE    M2M$RAMROM_DEV, R2      ; the device and window of the Shell
                MOVE    @R2, R3
                MOVE    M2M$RAMROM_4KWIN, R4
                MOVE    @R4, R5
                RSUB    CD_SELDEV, 1
                MOVE    CDV_ZTRK, R0
                MOVE    CD_TRKW, R1
_CDI_Z          MOVE    0, @R0++
                SUB     1, R1
                RBRA    _CDI_Z, !Z
                RSUB    CD_CSRIDLE, 1           ; the line CD-ROM: no disc
                MOVE    R3, @R2
                MOVE    R5, @R4
#ifdef PCE_CD_BANK
                RSUB    TB_BANK, 1
#endif
                MOVE    CDV_STATE, R0
                MOVE    CD_ST_NODISC, @R0
                MOVE    CDV_KFILE, R0
                MOVE    0xFFFF, @R0
                DECRB
                RET

; ----------------------------------------------------------------------------
; CD_EJECT: no disc (the CD mode stays: the System Card sees an empty drive)
; CD_EJECTL: the same and the CD line of the menu empty
; CD_OFF: the CD mode off (a HuCard is loaded); called before its download,
; because cd_link gives the core the CD mode at the end of every download
; All registers are kept.
; ----------------------------------------------------------------------------
CD_EJECT        INCRB
                MOVE    CDV_LOADED, R0
                MOVE    0, @R0
                MOVE    CDV_NTRK, R0
                MOVE    0, @R0
                MOVE    CDV_ENDLO, R0
                MOVE    0, @R0++
                MOVE    0, @R0
                MOVE    CDV_STATE, R0
                MOVE    CD_ST_NODISC, @R0
                MOVE    M2M$RAMROM_DEV, R2      ; the device and window of the caller
                MOVE    @R2, R3
                MOVE    M2M$RAMROM_4KWIN, R4
                MOVE    @R4, R5
                RSUB    CD_SELDEV, 1
                MOVE    CDV_TOC, R0             ; tracks[0]: the end, 0
                MOVE    CD_TRKW, R1
_CDE_Z          MOVE    0, @R0++
                SUB     1, R1
                RBRA    _CDE_Z, !Z
                RSUB    CD_CSRIDLE, 1           ; the line CD-ROM: no disc
                MOVE    R3, @R2
                MOVE    R5, @R4
#ifdef PCE_CD_BANK
                RSUB    TB_BANK, 1
#endif
                DECRB
                RET

CD_EJECTL       INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                RSUB    CD_EJECT, 1
                MOVE    CRTROM_MAN_LDF, R2
                ADD     CD_CRID, R2
                MOVE    0, @R2
                MOVE    CD_CRID, R8
                RSUB    CD_LINE0, 1
                MOVE    R0, R8
                MOVE    R1, R9
                DECRB
                RET

CD_OFF          INCRB
                MOVE    CDV_ACTIVE, R0
                MOVE    0, @R0
                RSUB    CD_EJECTL, 1
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    @R0, R1
                MOVE    M2M$RAMROM_4KWIN, R2
                MOVE    @R2, R3
                RSUB    CD_SELDEV, 1
                MOVE    CDL_CTRL, R4
                MOVE    0, @R4
                MOVE    R1, @R0
                MOVE    R3, @R2
#ifdef PCE_CD_BANK
                RSUB    TB_BANK, 1
#endif
                DECRB
                RET

; CD_CSRIDLE, CD_CSROK: the CSR STATUS of cd_link (window 0xFFFF), which the
; menu shows on the line CD-ROM: idle (no disc) or OK (a disc). They leave
; cd_link window 0xFFFF selected (the callers restore). All registers kept.
CD_CSRIDLE      INCRB
                XOR     R0, R0
                RBRA    _CCS_SET, 1
CD_CSROK        INCRB
                MOVE    CRTROM_CSR_ST_OK, R0
_CCS_SET        MOVE    R8, R1
                MOVE    R9, R2
                MOVE    R10, R3
                MOVE    CD_DEV, R8
                MOVE    CRTROM_CSR_STATUS, R9
                MOVE    R0, R10
                RSUB    CRTROM_CSR_W, 1
                MOVE    R1, R8
                MOVE    R2, R9
                MOVE    R3, R10
                DECRB
                RET

; CD_LINE0: the menu line of CRT/ROM R8 unselected (OPTM_SET); R8, R9 kept
CD_LINE0        INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                RSUB    CRTROM_M_GI, 1          ; R9: its menu index
                RBRA    _CL0_RET, !C
                MOVE    R9, R8
                XOR     R9, R9
                RSUB    OPTM_SET, 1
_CL0_RET        MOVE    R0, R8
                MOVE    R1, R9
                DECRB
                RET

; CD_SELDEV: cd_link, window 1: the tables (and the registers, which are in
; every window); CD_SELBUF: cd_link, window 0: the buffer. All registers kept.
CD_SELBUF       INCRB
                XOR     R1, R1
                RBRA    _CSD_SET, 1
CD_SELDEV       INCRB
                MOVE    1, R1
_CSD_SET        MOVE    M2M$RAMROM_DEV, R0
                MOVE    CD_DEV, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    R1, @R0
#ifdef PCE_CD_BANK
                RSUB    TB_BANK, 1
#endif
                DECRB
                RET

; ----------------------------------------------------------------------------
; CD_MOUNT: the disc of a .cue sheet into the drive, and the System Card
; Input:  R8: file handle of the .cue (at position 0); the folder of the .cue
;         is the active directory of HANDLE_DEV (the file browser)
; Output: R8: 0xFFFF = done (LOAD_IMAGE copies nothing; the CD line shows the
;             .cue), or 1 and R9: the message (the drive is empty then)
; ----------------------------------------------------------------------------
CD_MOUNT        INCRB
                MOVE    M2M$RAMROM_DEV, R0      ; the device and window of the Shell
                MOVE    @R0, R4
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    @R0, R5
                RSUB    CD_SELDEV, 1
                RSUB    CD_PARSE, 1
                CMP     0, R8
                RBRA    _CM_ERR, !Z
                RSUB    CD_BIOS, 1
                CMP     0, R8
                RBRA    _CM_ERR, !Z
                MOVE    CDV_ACTIVE, R0
                MOVE    1, @R0
                MOVE    CRTROM_MAN_LDF, R0
                ADD     CD_CRID, R0
                MOVE    1, @R0
                RSUB    CD_CSROK, 1             ; the line CD-ROM: a disc
                MOVE    0xFFFF, R8
                XOR     R9, R9
                RBRA    _CM_RET, 1
_CM_ERR         MOVE    R8, R9
                MOVE    1, R8
                RSUB    CD_EJECT, 1
                MOVE    CRTROM_MAN_LDF, R0
                ADD     CD_CRID, R0
                MOVE    0, @R0
_CM_RET         MOVE    M2M$RAMROM_DEV, R0
                MOVE    R4, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    R5, @R0
#ifdef PCE_CD_BANK
                RSUB    TB_BANK, 1
#endif
                DECRB
                RET

; ----------------------------------------------------------------------------
; CD_BIOS: the System Card /pce/cd_bios.rom (256 KB, or 256 KB and the 512
; bytes of a copier header) as the HuCard: as LOAD_IMAGE, without a progress
; bar, through its own loader device CD_SYSDEV (window 0 on); the HuCard and
; SuperGrafx lines show nothing loaded afterwards. A copy that fails ends the
; download with the status error (the core ejects the half System Card).
; With LOAD_TIMING it marks the copy and the size for LT_SHOW (loadtime.asm).
; The file is opened with the file handle of the HuCard line (unused then).
; Output: R8: 0 or the message (missing, wrong size, not readable)
; ----------------------------------------------------------------------------
CD_BIOS         INCRB
                MOVE    HNDL_RM_FILES, R0       ; R0: the file handle of the HuCard
                MOVE    @R0, R0
                MOVE    HANDLE_DEV, R8
                MOVE    R0, R9
                MOVE    CD_BIOS_NAME, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                MOVE    CD_S_BIOS, R8
                CMP     0, R10
                RBRA    _CB_RET, !Z
                MOVE    CD_S_BIOSSZ, R8
                MOVE    R0, R1
                ADD     FAT32$FDH_SIZE_HI, R1
                CMP     4, @R1
                RBRA    _CB_RET, !Z
                MOVE    R0, R1
                ADD     FAT32$FDH_SIZE_LO, R1
                MOVE    @R1, R1
                RBRA    _CB_SIZE, Z
                CMP     0x0200, R1
                RBRA    _CB_RET, !Z
_CB_SIZE        RSUB    CD_SELDEV, 1            ; the CD mode at the end of the download
                MOVE    CDL_CTRL, R1
                MOVE    1, @R1
                MOVE    CD_SYSDEV, R2           ; R2: the loader of the System Card
                MOVE    R2, R8
                MOVE    CRTROM_CSR_STATUS, R9
                MOVE    CRTROM_CSR_ST_LDNG, R10
                RSUB    CRTROM_CSR_W, 1
                MOVE    LI_PERIOD, R1           ; no progress bar
                MOVE    0, @R1++
                MOVE    0, @R1
                MOVE    R0, R8
                MOVE    R2, R9
                XOR     R10, R10                ; from window 0
#ifdef LOAD_TIMING
                MOVE    LT_C0, R8               ; load timing: the copy starts
                RSUB    LT_MARK, 1
                MOVE    R0, R8
#endif
                RSUB    LI_COPY, 1
#ifdef LOAD_TIMING
                MOVE    R8, R3                  ; load timing: the copy ended,
                MOVE    LT_C1, R8               ; the size of the System Card
                RSUB    LT_MARK, 1
                MOVE    R0, R8
                RSUB    LT_SIZE, 1
                MOVE    R3, R8
#endif
                CMP     0, R8
                RBRA    _CB_COPIED, Z
                MOVE    R2, R8                  ; the copy failed: end the
                MOVE    CRTROM_CSR_STATUS, R9   ; download (the core ejects)
                MOVE    CRTROM_CSR_ST_ERR, R10
                RSUB    CRTROM_CSR_W, 1
                MOVE    CD_S_BIOSRD, R8
                RBRA    _CB_RET, 1
_CB_COPIED      MOVE    R2, R8
                MOVE    CD_CRID, R9
                MOVE    R0, R10
                RSUB    HANDLE_CRTROM_M, 1
                MOVE    R8, R3
                MOVE    CD_S_BIOSRD, R8
                CMP     0, R3
                RBRA    _CB_RET, !Z
                MOVE    CRTROM_MAN_LDF, R1      ; no HuCard in the menu
                MOVE    0, @R1++
                MOVE    0, @R1
                XOR     R8, R8
                RSUB    CD_LINE0, 1
                MOVE    1, R8
                RSUB    CD_LINE0, 1
                XOR     R8, R8
_CB_RET         DECRB
                RET

; ----------------------------------------------------------------------------
; CD_PARSE: the TOC and the extents of the disc of a .cue sheet, as
; pcecdd_t::LoadCUE and Load (FILE, TRACK, PREGAP, INDEX 00 and 01; other
; commands are ignored). Not as MiSTer: a FILE that is not BINARY, a track
; mode other than AUDIO, MODE1/2352 and MODE1/2048, an INDEX before any FILE
; and a track without a TRACK line are refused.
; Input:  R8: file handle of the .cue; HANDLE_DEV: its folder is active
; Output: R8: 0 (the disc is in the drive: IDLE, latency 10) or the message
; ----------------------------------------------------------------------------
CD_PARSE        INCRB
                MOVE    R8, R6                  ; R6: the .cue
                RSUB    CD_EJECT, 1
                MOVE    CDV_TOC, R0             ; TOC and files: zero
                MOVE    CDV_EXT, R1
_CPA_CLR        MOVE    0, @R0++
                CMP     R0, R1
                RBRA    _CPA_CLR, !Z
                MOVE    CDV_NFILES, R0
                MOVE    0, @R0++                ; CDV_NFILES
                MOVE    0, @R0                  ; CDV_NEXT
                MOVE    CDV_EOF, R0
                MOVE    0, @R0++                ; CDV_EOF
                MOVE    0, @R0++                ; CDV_PGLO
                MOVE    0, @R0++                ; CDV_PGHI
                MOVE    0xFFFF, @R0             ; CDV_CURF
                MOVE    CDV_KFILE, R0
                MOVE    0xFFFF, @R0
                MOVE    CDV_CBV, R0
                MOVE    0, @R0
                MOVE    HANDLE_DEV, R0          ; the FAT32 parameters
                MOVE    R0, R1
                ADD     FAT32$DEV_FAT_LO, R1
                MOVE    CDV_FATLO, R2
                MOVE    @R1++, @R2++
                MOVE    @R1, @R2++              ; CDV_FATHI
                MOVE    R0, R1
                ADD     FAT32$DEV_CLUSTER_LO, R1
                MOVE    @R1++, @R2++            ; CDV_CLULO
                MOVE    @R1, @R2++              ; CDV_CLUHI
                ADD     FAT32$DEV_SECT_PER_CLUS, R0
                MOVE    @R0, R1
                XOR     R3, R3                  ; log2 of the sectors per cluster
_CPA_SH         CMP     1, R1
                RBRA    _CPA_SHD, Z
                SHR     1, R1
                AND     0x7FFF, R1
                ADD     1, R3
                RBRA    _CPA_SH, 1
_CPA_SHD        MOVE    R3, @R2                 ; CDV_SHIFT

_CPA_LINE       MOVE    R6, R8
                RSUB    CD_GETLINE, 1
                CMP     0, R8
                RBRA    _CPA_END, !Z
                MOVE    CDV_LINE, R5            ; R5: the line without leading spaces
_CPA_SP         CMP     0x0020, @R5
                RBRA    _CPA_KW, !Z
                ADD     1, R5
                RBRA    _CPA_SP, 1
_CPA_KW         MOVE    R5, R8
                MOVE    CD_KW_FILE, R9
                RSUB    CD_PREFIX, 1
                CMP     0, R10
                RBRA    _CPA_K1, Z
                RSUB    CD_PFILE, 1
                RBRA    _CPA_RES, 1
_CPA_K1         MOVE    CD_KW_TRACK, R9
                RSUB    CD_PREFIX, 1
                CMP     0, R10
                RBRA    _CPA_K2, Z
                MOVE    R5, R9
                RSUB    CD_PTRACK, 1
                RBRA    _CPA_RES, 1
_CPA_K2         MOVE    CD_KW_PREGAP, R9
                RSUB    CD_PREFIX, 1
                CMP     0, R10
                RBRA    _CPA_K3, Z
                RSUB    CD_MSF, 1               ; R9:R10: frames, R11: found
                CMP     0, R11
                RBRA    _CPA_LINE, Z
                MOVE    CDV_PGLO, R0
                ADD     R9, @R0++
                ADDC    R10, @R0
                RBRA    _CPA_LINE, 1
_CPA_K3         MOVE    CD_KW_INDEX, R9
                RSUB    CD_PREFIX, 1
                CMP     0, R10
                RBRA    _CPA_LINE, Z
                RSUB    CD_NUM2, 1              ; INDEX 00 / 0 or 01 / 1
                CMP     0, R10
                RBRA    _CPA_LINE, Z
                CMP     2, R9
                RBRA    _CPA_LINE, !N           ; 2 or more: ignored
                MOVE    R9, R4
                RSUB    CD_MSF, 1
                CMP     0, R11
                RBRA    _CPA_LINE, Z
                MOVE    R4, R8
                RSUB    CD_PINDEX, 1
_CPA_RES        CMP     0, R8                   ; 0: next line, 1: the end
                RBRA    _CPA_LINE, Z
                CMP     1, R8
                RBRA    _CPA_RET, !Z            ; the message

_CPA_END        MOVE    CDV_NTRK, R0
                MOVE    @R0, R1                 ; R1: last
                MOVE    CD_S_NOTRK, R8
                CMP     0, R1
                RBRA    _CPA_RET, Z
                MOVE    R1, R8                  ; the end of the last track if it
                SUB     1, R8                   ; is not known: toc.end + pregap
                RSUB    CD_TRKP, 1
                ADD     CD_T_END, R8
                MOVE    @R8++, R2
                OR      @R8, R2
                RBRA    _CPA_E1, !Z
                MOVE    CDV_ENDLO, R2
                MOVE    CDV_PGLO, R3
                ADD     @R3++, @R2++
                ADDC    @R3, @R2
                MOVE    @R2, @R8
                SUB     1, R2
                MOVE    @R2, @--R8
_CPA_E1         XOR     R2, R2                  ; every track with its TRACK line
_CPA_E2         MOVE    R2, R8
                RSUB    CD_TRKP, 1
                ADD     CD_T_FLAGS, R8
                MOVE    @R8, R3
                MOVE    CD_S_MODE, R8
                AND     CD_F_TRACK, R3
                RBRA    _CPA_RET, Z
                ADD     1, R2
                CMP     R1, R2
                RBRA    _CPA_E2, !Z
                MOVE    R1, R8                  ; tracks[last]: start = toc.end
                RSUB    CD_TRKP, 1
                MOVE    CDV_ENDLO, R2
                MOVE    @R2++, @R8++
                MOVE    @R2, @R8++
                MOVE    6, R2
_CPA_E3         MOVE    0, @R8++
                SUB     1, R2
                RBRA    _CPA_E3, !Z
                MOVE    CDV_LOADED, R0          ; pcecd_set_image: IDLE, latency 10
                MOVE    1, @R0
                MOVE    CDV_STATE, R0
                MOVE    CD_ST_IDLE, @R0
                MOVE    CDV_LAT, R0
                MOVE    10, @R0
                XOR     R8, R8
_CPA_RET        CMP     0, R8
                RBRA    _CPA_RET2, Z
                RSUB    CD_EJECT, 1
_CPA_RET2       DECRB
                RET

; CD_PFILE: FILE "name" BINARY (R8: behind FILE): the file opened in the
; folder of the .cue and mapped; tracks[last] gets it.
; Output: R8: 0 or the message
CD_PFILE        INCRB
_CPF_SP         CMP     0x0020, @R8
                RBRA    _CPF_1, !Z
                ADD     1, R8
                RBRA    _CPF_SP, 1
_CPF_1          MOVE    0x0020, R1              ; R1: the end mark: a space or
                CMP     0x0022, @R8             ; the closing quote
                RBRA    _CPF_2, !Z
                MOVE    0x0022, R1
                ADD     1, R8
_CPF_2          MOVE    R8, R2                  ; R2: the name
_CPF_3          MOVE    @R8, R0
                RBRA    _CPF_4, Z
                CMP     R1, R0
                RBRA    _CPF_4, Z
                ADD     1, R8
                RBRA    _CPF_3, 1
_CPF_4          MOVE    R8, R3                  ; R3: behind the name
                MOVE    CD_KW_BINARY, R9
                SYSCALL(strstr, 1)              ; R10: 0 = not there
                MOVE    CD_S_FTYPE, R8
                CMP     0, R10
                RBRA    _CPF_RET, Z
                MOVE    0, @R3
                MOVE    CDV_NFILES, R0
                MOVE    @R0, R1                 ; R1: the new file
                MOVE    CD_S_FILES, R8
                CMP     99, R1
                RBRA    _CPF_RET, Z
                MOVE    HANDLE_DEV, R8
                MOVE    CDV_FH, R9
                MOVE    R2, R10
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)
                MOVE    CD_S_NOFILE, R8
                CMP     0, R10
                RBRA    _CPF_RET, !Z
                MOVE    R1, R2                  ; FX[file] = the next extent
                ADD     CDV_FX, R2
                MOVE    CDV_NEXT, R3
                MOVE    @R3, @R2
                MOVE    CDV_FH, R4
                ADD     FAT32$FDH_START_CLUS_LO, R4
                MOVE    @R4++, R8
                MOVE    @R4, R9
                RSUB    CD_MAPF, 1
                MOVE    R8, R4
                MOVE    CD_S_FRAG, R8
                CMP     1, R4
                RBRA    _CPF_RET, Z
                MOVE    CD_S_CHAIN, R8
                CMP     2, R4
                RBRA    _CPF_RET, Z
                ADD     1, @R0                  ; one more file
                MOVE    R1, R2                  ; FX[file + 1] = the end
                ADD     CDV_FX, R2
                ADD     1, R2
                MOVE    CDV_NEXT, R3
                MOVE    @R3, @R2
                MOVE    CDV_CURF, R2
                MOVE    R1, @R2
                MOVE    CDV_FH, R2
                ADD     FAT32$FDH_SIZE_LO, R2
                MOVE    CDV_FSZLO, R3
                MOVE    @R2++, @R3++
                MOVE    @R2, @R3
                MOVE    CDV_NTRK, R8            ; tracks[last]: this file, offset 0
                MOVE    @R8, R8
                RSUB    CD_TRKP, 1
                ADD     CD_T_BASE, R8
                MOVE    0, @R8++
                MOVE    0, @R8++
                OR      CD_F_OPEN, @R8++
                MOVE    R1, @R8
                MOVE    CDV_PGLO, R2            ; pregap 0
                MOVE    0, @R2++
                MOVE    0, @R2
                XOR     R8, R8
_CPF_RET        DECRB
                RET

; CD_PTRACK: TRACK nn mode (R8: behind TRACK, R9: the line)
; Output: R8: 0, 1 (not the next track: the end of the TOC) or the message
CD_PTRACK       INCRB
                MOVE    R9, R5                  ; R5: the line
                RSUB    CD_NUM2, 1
                XOR     R8, R8
                CMP     0, R10
                RBRA    _CPT_RET, Z             ; no number: no TRACK command
                MOVE    CDV_NTRK, R0
                MOVE    @R0, R1                 ; R1: last
                MOVE    R1, R2
                ADD     1, R2
                MOVE    1, R8
                CMP     R2, R9
                RBRA    _CPT_RET, !Z
                MOVE    R1, R8
                RSUB    CD_TRKP, 1
                ADD     CD_T_FLAGS, R8
                MOVE    R8, R2                  ; R2: the flags of tracks[last]
                MOVE    @R2, R3
                AND     CD_F_OPEN, R3           ; R3: the new flags
                MOVE    R5, R8
                MOVE    CD_KW_M2048, R9
                SYSCALL(strstr, 1)
                CMP     0, R10
                RBRA    _CPT_1, Z
                OR      CD_F_2048, R3
                OR      CD_F_DATA, R3
                RBRA    _CPT_3, 1
_CPT_1          MOVE    R5, R8
                MOVE    CD_KW_M2352, R9
                SYSCALL(strstr, 1)
                CMP     0, R10
                RBRA    _CPT_2, Z
                OR      CD_F_DATA, R3
                RBRA    _CPT_3, 1
_CPT_2          MOVE    R5, R8
                MOVE    CD_KW_AUDIO, R9
                SYSCALL(strstr, 1)
                MOVE    CD_S_MODE, R8
                CMP     0, R10
                RBRA    _CPT_RET, Z
_CPT_3          OR      CD_F_TRACK, R3
                MOVE    R3, @R2
                XOR     R8, R8                  ; no file of its own: the end of
                AND     CD_F_OPEN, R3           ; the track before is not known
                RBRA    _CPT_RET, !Z
                CMP     0, R1
                RBRA    _CPT_RET, Z
                MOVE    R1, R8
                SUB     1, R8
                RSUB    CD_TRKP, 1
                ADD     CD_T_END, R8
                MOVE    0, @R8++
                MOVE    0, @R8
                XOR     R8, R8
_CPT_RET        DECRB
                RET

; CD_PINDEX: INDEX 00 (R8 = 0) or INDEX 01 (R8 = 1) at R9:R10 frames
; Output: R8: 0, 1 (99 tracks: the end) or the message
CD_PINDEX       INCRB
                MOVE    R8, R7                  ; R7: the index
                MOVE    R9, R2                  ; R2:R3: the time
                MOVE    R10, R3
                MOVE    CDV_PGLO, R0            ; R4:R5: time + pregap
                MOVE    R2, R4
                MOVE    R3, R5
                ADD     @R0++, R4
                ADDC    @R0, R5
                MOVE    CDV_NTRK, R0
                MOVE    @R0, R1                 ; R1: last
                CMP     0, R7
                RBRA    _CPI_1, !Z
                XOR     R8, R8                  ; INDEX 00: the end of the track
                CMP     0, R1                   ; before, if it is not known
                RBRA    _CPI_RET, Z
                MOVE    R1, R8
                SUB     1, R8
                RSUB    CD_TRKP, 1
                ADD     CD_T_END, R8
                MOVE    R4, R9
                MOVE    R5, R10
                RSUB    CD_ENDSET, 1
                XOR     R8, R8
                RBRA    _CPI_RET, 1
_CPI_1          MOVE    CD_S_NOFILE, R8         ; INDEX 01: no FILE before
                MOVE    CDV_CURF, R0
                CMP     0xFFFF, @R0
                RBRA    _CPI_RET, Z
                MOVE    R1, R8
                RSUB    CD_TRKP, 1
                MOVE    R8, R6                  ; R6: tracks[last]
                MOVE    R6, R0
                ADD     CD_T_FLAGS, R0
                MOVE    @R0, R7
                AND     CD_F_OPEN, R7
                RBRA    _CPI_OPEN, !Z
                OR      CD_F_OPEN, @R0++        ; the file of the FILE line before
                MOVE    CDV_CURF, R7            ; (one .bin for many tracks)
                MOVE    @R7, @R0
                MOVE    R6, R0                  ; start = time + pregap
                MOVE    R4, @R0++
                MOVE    R5, @R0
                MOVE    R6, R0                  ; base = pregap
                ADD     CD_T_BASE, R0
                MOVE    CDV_PGLO, R7
                MOVE    @R7++, @R0++
                MOVE    @R7, @R0
                CMP     0, R1
                RBRA    _CPI_NEXT, Z
                MOVE    R1, R8                  ; the end of the track before
                SUB     1, R8
                RSUB    CD_TRKP, 1
                ADD     CD_T_END, R8
                MOVE    R4, R9
                MOVE    R5, R10
                RSUB    CD_ENDSET, 1
                RBRA    _CPI_NEXT, 1
_CPI_OPEN       MOVE    CD_S_MODE, R8           ; its own file: base = toc.end
                MOVE    @R0, R7                 ; + pregap, end = base + sectors
                AND     CD_F_TRACK, R7          ; of the file, start = base +
                RBRA    _CPI_RET, Z             ; time; toc.end = end
                MOVE    CDV_ENDLO, R0
                MOVE    @R0++, R4
                MOVE    @R0, R5
                MOVE    CDV_PGLO, R0
                ADD     @R0++, R4
                ADDC    @R0, R5
                MOVE    R6, R0
                ADD     CD_T_BASE, R0
                MOVE    R4, @R0++
                MOVE    R5, @R0
                MOVE    CDV_FSZLO, R0
                MOVE    @R0++, R8
                MOVE    @R0, R9
                MOVE    2352, R10
                MOVE    R6, R0
                ADD     CD_T_FLAGS, R0
                MOVE    @R0, R0
                AND     CD_F_2048, R0
                RBRA    _CPI_SS, Z
                MOVE    2048, R10
_CPI_SS         XOR     R11, R11
                ADD     R10, R8                 ; (size + sector - 1) / sector
                ADDC    0, R9
                SUB     1, R8
                SUBC    0, R9
                SYSCALL(divu32, 1)
                ADD     R4, R8
                ADDC    R5, R9
                MOVE    R6, R0
                ADD     CD_T_END, R0
                MOVE    R8, @R0++
                MOVE    R9, @R0
                MOVE    CDV_ENDLO, R0
                MOVE    R8, @R0++
                MOVE    R9, @R0
                ADD     R2, R4
                ADDC    R3, R5
                MOVE    R6, R0
                MOVE    R4, @R0++
                MOVE    R5, @R0
_CPI_NEXT       MOVE    CDV_NTRK, R0
                ADD     1, @R0
                XOR     R8, R8
                CMP     99, @R0
                RBRA    _CPI_RET, !Z
                MOVE    1, R8
_CPI_RET        DECRB
                RET

; CD_ENDSET: R8: the end of a track, set to R9:R10 if it is 0
CD_ENDSET       INCRB
                MOVE    @R8++, R0
                OR      @R8, R0
                RBRA    _CES_RET, !Z
                MOVE    R10, @R8
                MOVE    R9, @--R8
_CES_RET        DECRB
                RET

; CD_GETLINE: the next line of the .cue (R8: file handle) that is not empty
; into CDV_LINE, as sgets of MiSTer: CR skipped, at most 127 characters, a
; NUL ends the text. Output: R8: 0 = a line, 1 = no more lines
CD_GETLINE      INCRB
                MOVE    R8, R4
                MOVE    CDV_EOF, R2
_CGL_NEW        MOVE    CDV_LINE, R0
                XOR     R1, R1
                CMP     0, @R2
                RBRA    _CGL_EOF, !Z
_CGL_CHR        MOVE    R4, R8
                SYSCALL(f32_fread, 1)           ; R9: byte, R10: 0 or EOF
                CMP     0, R10
                RBRA    _CGL_END, !Z
                CMP     0, R9
                RBRA    _CGL_END, Z
                CMP     0x000A, R9
                RBRA    _CGL_LF, Z
                CMP     0x000D, R9
                RBRA    _CGL_CHR, Z
                CMP     127, R1
                RBRA    _CGL_CHR, Z
                MOVE    R9, @R0++
                ADD     1, R1
                RBRA    _CGL_CHR, 1
_CGL_END        MOVE    1, @R2
_CGL_LF         MOVE    0, @R0
                CMP     0, R1
                RBRA    _CGL_OK, !Z
                CMP     0, @R2
                RBRA    _CGL_NEW, Z
_CGL_EOF        MOVE    1, R8
                RBRA    _CGL_RET, 1
_CGL_OK         XOR     R8, R8
_CGL_RET        DECRB
                RET

; CD_PREFIX: does the text at R8 start with the keyword R9? R10 = 1 and R8
; behind it, otherwise R10 = 0 and R8 unchanged
CD_PREFIX       INCRB
                MOVE    R8, R0
                MOVE    R9, R1
_CPX_L          MOVE    @R1++, R2
                RBRA    _CPX_YES, Z
                CMP     @R0++, R2
                RBRA    _CPX_L, Z
                XOR     R10, R10
                RBRA    _CPX_RET, 1
_CPX_YES        MOVE    R0, R8
                MOVE    1, R10
_CPX_RET        DECRB
                RET

; CD_NUM2: up to two digits after white space (sscanf %02d): R9: the number,
; R8 behind it, R10 = 1; R10 = 0 and R8 unchanged without a digit
CD_NUM2         INCRB
                MOVE    R8, R3
_CN2_WS         MOVE    @R8, R0                 ; white space: 9 .. 13 and 32
                CMP     0x0020, R0
                RBRA    _CN2_WN, Z
                CMP     0x0009, R0
                RBRA    _CN2_W, N
                CMP     R0, 0x000D
                RBRA    _CN2_W, N
_CN2_WN         ADD     1, R8
                RBRA    _CN2_WS, 1
_CN2_W          XOR     R9, R9
                XOR     R10, R10
                MOVE    2, R1
_CN2_L          MOVE    @R8, R0
                SUB     0x0030, R0
                CMP     R0, 9
                RBRA    _CN2_D, N               ; not a digit
                MOVE    R9, R2                  ; R9 = 10 R9 + digit
                ADD     R2, R2
                ADD     R2, R2
                ADD     R9, R2
                ADD     R2, R2
                ADD     R0, R2
                MOVE    R2, R9
                MOVE    1, R10
                ADD     1, R8
                SUB     1, R1
                RBRA    _CN2_L, !Z
_CN2_D          CMP     0, R10
                RBRA    _CN2_RET, !Z
                MOVE    R3, R8
_CN2_RET        DECRB
                RET

; CD_MSF: mm:ss:ff (sscanf "%02d:%02d:%02d") at R8: R9:R10 = ff + 75 ss +
; 4500 mm, R11 = 1, R8 behind it; R11 = 0 if it is not there
CD_MSF          INCRB
                XOR     R4, R4
                RSUB    CD_NUM2, 1
                CMP     0, R10
                RBRA    _CMS_RET, Z
                MOVE    R9, R0                  ; R0: mm
                CMP     0x003A, @R8++
                RBRA    _CMS_RET, !Z
                RSUB    CD_NUM2, 1
                CMP     0, R10
                RBRA    _CMS_RET, Z
                MOVE    R9, R1                  ; R1: ss
                CMP     0x003A, @R8++
                RBRA    _CMS_RET, !Z
                RSUB    CD_NUM2, 1
                CMP     0, R10
                RBRA    _CMS_RET, Z
                MOVE    R9, R2                  ; R2: ff
                MOVE    R8, R3
                MOVE    R0, R8
                MOVE    4500, R9
                SYSCALL(mulu, 1)                ; R11:R10
                MOVE    R10, R5
                MOVE    R11, R6
                MOVE    R1, R8
                MOVE    75, R9
                SYSCALL(mulu, 1)
                ADD     R10, R5
                ADDC    R11, R6
                ADD     R2, R5
                ADDC    0, R6
                MOVE    R5, R9
                MOVE    R6, R10
                MOVE    R3, R8
                MOVE    1, R4
_CMS_RET        MOVE    R4, R11
                DECRB
                RET

; CD_TRKP: R8: a track (0 .. 99) -> R8: its entry in the TOC; any other
; number (also -1): an entry of zeros
CD_TRKP         CMP     R8, 99
                RBRA    _CTP_Z, N
                SHL     3, R8
                AND     0xFFF8, R8
                ADD     CDV_TOC, R8
                RET
_CTP_Z          MOVE    CDV_ZTRK, R8
                RET

; ----------------------------------------------------------------------------
; The extents: CD_MAPF maps a file, CD_LOOKUP finds a byte of it, CD_READF
; copies bytes of it; CD_SDPREP and CD_SDRD do the raw block reads
; ----------------------------------------------------------------------------

; CD_SDPREP: before raw block reads: the file handle that owns the buffer of
; the SD controller writes it back (if it is dirty) and gives it up, so the
; FAT32 library reads its block again when it needs it. R8 .. R12 kept.
CD_SDPREP       INCRB
                MOVE    HANDLE_DEV, R0
                ADD     FAT32$DEV_BUFFERED_FDH, R0
                CMP     0, @R0
                RBRA    _CSP_RET, Z
                MOVE    R8, R1
                MOVE    R9, R2
                MOVE    @R0, R8
                SYSCALL(f32_fflush, 1)
                MOVE    0, @R0
                MOVE    CDV_CBV, R3
                MOVE    0, @R3
                MOVE    R1, R8
                MOVE    R2, R9
_CSP_RET        DECRB
                RET

; CD_SDRD: SD block R8:R9 into the buffer, unless it is there (our last read,
; the address registers still at it); an error is counted. R8, R9 kept.
CD_SDRD         INCRB
                MOVE    CDV_CBV, R2
                CMP     0, @R2
                RBRA    _CSR_GO, Z
                MOVE    IO$SD_ADDR_LO, R0
                CMP     @R0++, R8
                RBRA    _CSR_GO, !Z
                CMP     @R0, R9
                RBRA    _CSR_GO, !Z
                DECRB
                RET
_CSR_GO         MOVE    IO$SD_ADDR_LO, R0
                MOVE    R8, @R0++
                MOVE    R9, @R0
                MOVE    IO$SD_CSR, R0
                MOVE    SD$CMD_READ, @R0
_CSR_W          MOVE    @R0, R1
                AND     SD$BIT_BUSY, R1
                RBRA    _CSR_W, !Z
                MOVE    1, @R2
                MOVE    @R0, R1
                AND     SD$BIT_ERROR, R1
                RBRA    _CSR_RET, Z
                MOVE    0, @R2
                MOVE    CDV_ERRS, R1
                ADD     1, @R1
_CSR_RET        DECRB
                RET

; CD_MAPF: the cluster chain from cluster R8:R9 as extents of SD blocks
; (first block, blocks) after the ones in use (CDV_NEXT). An empty file
; (cluster 0) has none. Output: R8: 0, 1 (more than CD_MAXEXT extents) or 2
; (a free or reserved cluster in the chain)
CD_MAPF         INCRB
                CMP     0, R9
                RBRA    _CMF_GO, !Z
                CMP     2, R8
                RBRA    _CMF_DONE, N            ; (2 > R8)
_CMF_GO         MOVE    R8, R0                  ; R0:R1: the cluster
                MOVE    R9, R1
                MOVE    CDV_XSLO, R2
                MOVE    R0, @R2++
                MOVE    R1, @R2
                RSUB    CD_SDPREP, 1
                MOVE    IO$SD_DATA_POS, R5
                MOVE    IO$SD_DATA, R6
_CMF_SEC        MOVE    R0, R8                  ; its FAT block: FAT + cluster >> 7
                SHR     7, R8
                AND     0x01FF, R8
                MOVE    R1, R9
                SHL     9, R9
                AND     0xFE00, R9
                OR      R9, R8
                MOVE    R1, R9
                SHR     7, R9
                AND     0x01FF, R9
                MOVE    CDV_FATLO, R2
                ADD     @R2++, R8
                ADDC    @R2, R9
                RSUB    CD_SDRD, 1
                MOVE    R0, R7                  ; R7: its byte in the block
                AND     0x007F, R7
                SHL     2, R7
                AND     0x01FC, R7
_CMF_ENT        MOVE    R7, @R5                 ; the entry: R10 (lo) : R11 (hi)
                MOVE    @R6, R10
                ADD     1, R7
                MOVE    R7, @R5
                MOVE    @R6, R9
                SWAP    R9, R9
                OR      R9, R10
                ADD     1, R7
                MOVE    R7, @R5
                MOVE    @R6, R11
                ADD     1, R7
                MOVE    R7, @R5
                MOVE    @R6, R9
                SWAP    R9, R9
                OR      R9, R11
                AND     0x0FFF, R11
                ADD     1, R7
                ADD     1, R0                   ; next = cluster + 1?
                ADDC    0, R1
                CMP     R0, R10
                RBRA    _CMF_BRK, !Z
                CMP     R1, R11
                RBRA    _CMF_BRK, !Z
                CMP     0x0200, R7
                RBRA    _CMF_ENT, !Z
                RBRA    _CMF_SEC, 1
_CMF_BRK        SUB     1, R0                   ; the extent ends at the cluster
                SUBC    0, R1
                MOVE    CDV_NEXT, R2
                MOVE    @R2, R2
                CMP     CD_MAXEXT, R2
                RBRA    _CMF_FULL, Z
                SHL     2, R2
                AND     0xFFFC, R2
                ADD     CDV_EXT, R2             ; R2: the new extent
                MOVE    CDV_XSLO, R3
                MOVE    @R3++, R8               ; R8:R9: its first cluster
                MOVE    @R3, R9
                MOVE    R0, R3                  ; R3:R4: clusters
                MOVE    R1, R4
                SUB     R8, R3
                SUBC    R9, R4
                ADD     1, R3
                ADDC    0, R4
                SUB     2, R8                   ; first block: CLU + (cluster - 2)
                SUBC    0, R9                   ; << shift
                MOVE    CDV_SHIFT, R12
                MOVE    @R12, R12
                RBRA    _CMF_SHD, Z
_CMF_SH         ADD     R8, R8
                ADDC    R9, R9
                ADD     R3, R3
                ADDC    R4, R4
                SUB     1, R12
                RBRA    _CMF_SH, !Z
_CMF_SHD        MOVE    CDV_CLULO, R12
                ADD     @R12++, R8
                ADDC    @R12, R9
                MOVE    R8, @R2++
                MOVE    R9, @R2++
                MOVE    R3, @R2++
                MOVE    R4, @R2
                MOVE    CDV_NEXT, R12
                ADD     1, @R12
                CMP     0x0FFF, R11             ; the end of the chain?
                RBRA    _CMF_NOEOC, !Z
                CMP     0xFFF8, R10
                RBRA    _CMF_DONE, !N           ; (0xFFF8 <= R10)
_CMF_NOEOC      CMP     0, R11                  ; 0 and 1: free, reserved
                RBRA    _CMF_OK, !Z
                CMP     2, R10
                RBRA    _CMF_BAD, N
_CMF_OK         MOVE    R10, R0                 ; a new extent at the next one
                MOVE    R11, R1
                MOVE    CDV_XSLO, R2
                MOVE    R0, @R2++
                MOVE    R1, @R2
                RBRA    _CMF_SEC, 1
_CMF_DONE       XOR     R8, R8
                RBRA    _CMF_RET, 1
_CMF_FULL       MOVE    1, R8
                RBRA    _CMF_RET, 1
_CMF_BAD        MOVE    2, R8
_CMF_RET        DECRB
                RET

; CD_LOOKUP: byte R8:R9 of file R10 -> CDV_BLO/BHI: its SD block, CDV_WITHIN:
; the byte in it, CDV_REMLO/HI: the blocks of the extent from there. The
; search starts at the cached extent of the file, or at its first one.
; Output: R8: 0, or 1 (beyond the file)
CD_LOOKUP       INCRB
                MOVE    R8, R0
                AND     0x01FF, R0
                MOVE    CDV_WITHIN, R2
                MOVE    R0, @R2
                MOVE    R8, R2                  ; R2:R3: the block of the file
                SHR     9, R2
                AND     0x007F, R2
                MOVE    R9, R3
                SHL     7, R3
                AND     0xFF80, R3
                OR      R3, R2
                MOVE    R9, R3
                SHR     9, R3
                AND     0x007F, R3
                MOVE    R10, R5
                ADD     CDV_FX, R5
                MOVE    @R5++, R7               ; R7: the first extent of the file
                MOVE    @R5, R6                 ; R6: the first of the next file
                MOVE    CDV_KFILE, R5
                CMP     @R5++, R10
                RBRA    _LK_FROM0, !Z
                MOVE    @R5++, R4               ; R4: the cached extent
                MOVE    @R5++, R0               ; R0:R1: blocks before it
                MOVE    @R5, R1
                CMP     R1, R3
                RBRA    _LK_FROM0, N            ; (R1 > R3)
                RBRA    _LK_SCAN, !Z
                CMP     R0, R2
                RBRA    _LK_SCAN, !N            ; (R0 <= R2)
_LK_FROM0       MOVE    R7, R4
                XOR     R0, R0
                XOR     R1, R1
_LK_SCAN        MOVE    R4, R5
                SHL     2, R5
                AND     0xFFFC, R5
                ADD     CDV_EXT, R5
                ADD     2, R5                   ; R5: the blocks of extent R4
_LK_LOOP        CMP     R6, R4
                RBRA    _LK_BEYOND, Z
                MOVE    R0, R8
                MOVE    R1, R9
                ADD     @R5++, R8
                ADDC    @R5, R9
                CMP     R9, R3
                RBRA    _LK_FOUND, N            ; (R9 > R3)
                RBRA    _LK_NEXT, !Z
                CMP     R8, R2
                RBRA    _LK_FOUND, N            ; (R8 > R2)
_LK_NEXT        MOVE    R8, R0
                MOVE    R9, R1
                ADD     1, R4
                ADD     3, R5
                RBRA    _LK_LOOP, 1
_LK_FOUND       MOVE    CDV_KFILE, R5
                MOVE    R10, @R5++
                MOVE    R4, @R5++
                MOVE    R0, @R5++
                MOVE    R1, @R5
                SUB     R2, R8                  ; blocks left (with this one)
                SUBC    R3, R9
                MOVE    CDV_REMLO, R5
                MOVE    R8, @R5++
                MOVE    R9, @R5
                SUB     R0, R2
                SUBC    R1, R3
                SHL     2, R4
                AND     0xFFFC, R4
                ADD     CDV_EXT, R4
                ADD     @R4++, R2
                ADDC    @R4, R3
                MOVE    CDV_BLO, R5
                MOVE    R2, @R5++
                MOVE    R3, @R5
                XOR     R8, R8
                RBRA    _LK_RET, 1
_LK_BEYOND      MOVE    1, R8
_LK_RET         DECRB
                RET

; CD_READF: R11 bytes from byte R8:R9 of file R10 to R12 (one per word)
; Output: R8: 0, or 1 (beyond the file)
CD_READF        INCRB
                MOVE    R12, R2                 ; R2: destination
                MOVE    R11, R3                 ; R3: bytes left
                MOVE    R8, R0                  ; R0:R1: the byte of the file
                MOVE    R9, R1
                MOVE    R10, R7                 ; R7: the file
                RSUB    CD_LOOKUP, 1
                CMP     0, R8
                RBRA    _RF_RET, !Z
                RSUB    CD_SELBUF, 1            ; the copies: window 0
_RF_BLK         MOVE    CDV_BLO, R10
                MOVE    @R10++, R8
                MOVE    @R10, R9
                RSUB    CD_SDRD, 1
                MOVE    CDV_WITHIN, R9
                MOVE    @R9, R9                 ; R9: the byte in the block
                MOVE    0x0200, R4
                SUB     R9, R4                  ; R4: the rest of the block
                CMP     R4, R3
                RBRA    _RF_N, !N               ; (R4 <= R3)
                MOVE    R3, R4
_RF_N           SUB     R4, R3
                ADD     R4, R0
                ADDC    0, R1
                MOVE    IO$SD_DATA_POS, R5
                MOVE    IO$SD_DATA, R6
                MOVE    R4, R11                 ; R11: groups of 4
                SHR     2, R11
                AND     0x3FFF, R11
                RBRA    _RF_REST, Z
_RF_U           MOVE    R9, @R5
                MOVE    @R6, @R2++
                ADD     1, R9
                MOVE    R9, @R5
                MOVE    @R6, @R2++
                ADD     1, R9
                MOVE    R9, @R5
                MOVE    @R6, @R2++
                ADD     1, R9
                MOVE    R9, @R5
                MOVE    @R6, @R2++
                ADD     1, R9
                SUB     1, R11
                RBRA    _RF_U, !Z
_RF_REST        AND     3, R4
                RBRA    _RF_CD, Z
_RF_C           MOVE    R9, @R5
                MOVE    @R6, @R2++
                ADD     1, R9
                SUB     1, R4
                RBRA    _RF_C, !Z
_RF_CD          CMP     0, R3
                RBRA    _RF_OK, Z
                MOVE    CDV_WITHIN, R8          ; more: the next block
                MOVE    0, @R8
                MOVE    CDV_REMLO, R8
                SUB     1, @R8++
                SUBC    0, @R8
                MOVE    @R8, R9
                SUB     1, R8
                OR      @R8, R9
                RBRA    _RF_LK, Z
                MOVE    CDV_BLO, R8             ; the same extent
                ADD     1, @R8++
                ADDC    0, @R8
                RBRA    _RF_BLK, 1
_RF_LK          RSUB    CD_SELDEV, 1            ; the next extent (window 1)
                MOVE    R0, R8
                MOVE    R1, R9
                MOVE    R7, R10
                RSUB    CD_LOOKUP, 1
                CMP     0, R8
                RBRA    _RF_RET, !Z
                RSUB    CD_SELBUF, 1
                RBRA    _RF_BLK, 1
_RF_OK          XOR     R8, R8
_RF_RET         RSUB    CD_SELDEV, 1            ; window 1 again
                DECRB
                RET

; CD_RDSEC: the 2048 bytes of the data sector CDV_LBA of track CDV_INDEX into
; the buffer of cd_link (file byte (lba - base) x 2352 + 16, or x 2048)
CD_RDSEC        INCRB
                MOVE    CDV_INDEX, R8
                MOVE    @R8, R8
                RSUB    CD_TRKP, 1
                MOVE    R8, R0                  ; R0: the track
                MOVE    CDV_LBALO, R1           ; R2:R3: lba - base
                MOVE    @R1++, R2
                MOVE    @R1, R3
                MOVE    R0, R4
                ADD     CD_T_BASE, R4
                SUB     @R4++, R2
                SUBC    @R4, R3
                MOVE    R0, R4
                ADD     CD_T_FLAGS, R4
                MOVE    @R4++, R5
                MOVE    @R4, R7                 ; R7: the file
                AND     CD_F_2048, R5
                RBRA    _RS_2352, Z
                MOVE    R2, R8                  ; x 2048
                SHL     11, R8
                AND     0xF800, R8
                MOVE    R3, R9
                SHL     11, R9
                AND     0xF800, R9
                MOVE    R2, R6
                SHR     5, R6
                AND     0x07FF, R6
                OR      R6, R9
                RBRA    _RS_READ, 1
_RS_2352        MOVE    R2, R8                  ; x 2352 + 16
                MOVE    2352, R9
                SYSCALL(mulu, 1)
                MOVE    R10, R4
                MOVE    R11, R5
                MOVE    R3, R8
                MOVE    2352, R9
                SYSCALL(mulu, 1)
                ADD     R10, R5
                ADD     16, R4
                ADDC    0, R5
                MOVE    R4, R8
                MOVE    R5, R9
_RS_READ        RSUB    CD_SDPREP, 1
                MOVE    R7, R10
                MOVE    2048, R11
                MOVE    CDL_BUF, R12
                RSUB    CD_READF, 1
                CMP     0, R8
                RBRA    _RS_RET, Z
                MOVE    CDV_ERRS, R0
                ADD     1, @R0
_RS_RET         DECRB
                RET

; ----------------------------------------------------------------------------
; CD_SERVICE: the drive in the main loop of the Shell (HANDLE_CORE_IO), as
; pcecd_poll: the tick when it is due, then the events of the core
; ----------------------------------------------------------------------------
CD_SERVICE      INCRB
                MOVE    CDV_ACTIVE, R0
                CMP     0, @R0
                RBRA    _CS_RET0, Z
                MOVE    M2M$RAMROM_DEV, R0      ; the device and window of the Shell
                MOVE    CDV_SAVDEV, R1
                MOVE    @R0, @R1++
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    @R0, @R1
                RSUB    CD_SELDEV, 1
                MOVE    SD_CHANGED, R0          ; a new SD card: the extents are
                CMP     0, @R0                  ; gone, the disc too
                RBRA    _CS_TICK, Z
                MOVE    CDV_LOADED, R0
                CMP     0, @R0
                RBRA    _CS_TICK, Z
                RSUB    CD_EJECTL, 1
_CS_TICK        MOVE    CDL_MS, R0
                MOVE    @R0, R1                 ; R1: now
                MOVE    CDV_ARMED, R3
                MOVE    CDV_PT, R2              ; @R2: the time of the next tick
                CMP     0, @R3
                RBRA    _CS_ARMED, !Z
                MOVE    1, @R3
                MOVE    R1, @R2
                ADD     13, @R2
_CS_ARMED       SUB     @R2, R1                 ; now - next: negative = not yet
                AND     0x8000, R1
                RBRA    _CS_EV, !Z
                RSUB    CD_TICK, 1
#ifdef PCE_CD_TB
                RSUB    TB_CHK1, 1              ; the rule: window 1 again
#endif
_CS_EV          MOVE    CDL_EVENTS, R0
                MOVE    @R0, R7
                AND     0x000F, R7
                RBRA    _CS_DONE, Z
                MOVE    CDL_ACK, R0
                MOVE    R7, @R0
#ifdef PCE_CD_TB
                MOVE    R7, R8
                RSUB    TB_ACK, 1
#endif
                MOVE    R7, R6
                AND     CDL_EV_CMD, R6
                RBRA    _CS_E1, Z
                MOVE    CDL_COMM, R0            ; the command
                MOVE    CDV_COMM, R1
                MOVE    14, R2
_CS_CMD         MOVE    @R0++, R3
                AND     0x00FF, R3
                MOVE    R3, @R1++
                SUB     1, R2
                RBRA    _CS_CMD, !Z
                RSUB    CD_CMDEXEC, 1
#ifdef PCE_CD_TB
                RSUB    TB_CHK1, 1              ; the rule: window 1 again
#endif
_CS_E1          MOVE    R7, R6
                AND     CDL_EV_DOUT, R6         ; data from the CPU (MODESELECT6)
                RBRA    _CS_E2, Z
                XOR     R8, R8
                RSUB    CD_SENDST, 1
_CS_E2          MOVE    R7, R6
                AND     CDL_EV_CRN, R6
                RBRA    _CS_E3, Z
                MOVE    CDV_CRN, R0
                MOVE    1, @R0
_CS_E3          AND     CDL_EV_RESET, R7
                RBRA    _CS_DONE, Z
                RSUB    CD_DRVRESET, 1
                MOVE    CDV_ARMED, R0
                MOVE    0, @R0
_CS_DONE        MOVE    CDV_SAVDEV, R1
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    @R1++, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    @R1, @R0
#ifdef PCE_CD_BANK
                RSUB    TB_BANK, 1
#endif
_CS_RET0        DECRB
                RET

; CD_TICK: the next tick 16 ms later while data is read, otherwise 13, 13,
; 14 ms (adj, a uint8 of MiSTer); the status or the data request when the
; latency is over; then the drive (Update)
CD_TICK         INCRB
                MOVE    CDV_PT, R2
                MOVE    CDV_LAT, R0
                MOVE    @R0, R0                 ; R0: latency
                RBRA    _CT_13, !Z
                MOVE    CDV_STATE, R1
                CMP     CD_ST_READ, @R1
                RBRA    _CT_13, !Z
                ADD     16, @R2
                RBRA    _CT_OUT, 1
_CT_13          MOVE    CDV_ADJ, R1
                MOVE    @R1, R3
                ADD     13, @R2
                CMP     3, R3
                RBRA    _CT_A1, !Z
                ADD     1, @R2
_CT_A1          CMP     R3, 3
                RBRA    _CT_A2, !N              ; (adj <= 3)
                MOVE    3, R3
_CT_A2          SUB     1, R3
                AND     0x00FF, R3
                RBRA    _CT_A3, !Z
                MOVE    3, R3
_CT_A3          MOVE    R3, @R1
_CT_OUT         CMP     0, R0
                RBRA    _CT_UPD, !Z
                MOVE    CDV_HASST, R1
                CMP     0, @R1
                RBRA    _CT_DREQ, Z
                MOVE    0, @R1
                MOVE    CDV_STAT, R8
                MOVE    @R8, R8
                RSUB    CD_SENDST, 1
                RBRA    _CT_UPD, 1
_CT_DREQ        MOVE    CDV_DREQ, R1
                CMP     0, @R1
                RBRA    _CT_UPD, Z
                MOVE    0, @R1
                RSUB    CD_WAITIDLE, 1
                MOVE    CDL_DREQ, R1
                MOVE    1, @R1
#ifdef PCE_CD_TB
                RSUB    TB_LOG_Q, 1
#endif
_CT_UPD         RSUB    CD_UPDATE, 1
                DECRB
                RET

; CD_UPDATE: pcecdd_t::Update; the subcode Q bytes of this moment are made
; only if they can be sent at the end (a READSUBQ outside of READ)
CD_UPDATE       INCRB
                MOVE    CDV_SUBQ, R0
                CMP     0, @R0
                RBRA    _CU_ST, Z
                MOVE    CDV_STATE, R0
                CMP     CD_ST_READ, @R0
                RBRA    _CU_ST, Z
                RSUB    CD_MKSUBQ, 1
_CU_ST          MOVE    CDV_STATE, R0
                MOVE    @R0, R0
                CMP     CD_ST_READ, R0
                RBRA    _CU_READ, Z
                CMP     CD_ST_PLAY, R0
                RBRA    _CU_PLAY, Z
                MOVE    CDV_SUBQ, R1            ; PAUSE, IDLE, NODISC
                MOVE    @R1, R6
                MOVE    0, @R1
                CMP     CD_ST_PAUSE, R0
                RBRA    _CU_SQ, !Z
                MOVE    CDV_LAT, R1
                CMP     0, @R1
                RBRA    _CU_SQ, Z
                SUB     1, @R1
                RBRA    _CU_SQ, 1

_CU_READ        MOVE    CDV_LAT, R1
                CMP     0, @R1
                RBRA    _CU_R1, Z
                SUB     1, @R1
                RBRA    _CU_RET, 1
_CU_R1          MOVE    CDV_INDEX, R2
                MOVE    CDV_NTRK, R1
                CMP     @R1, @R2
                RBRA    _CU_R2, N               ; (last > index)
                MOVE    CDV_STATE, R1
                MOVE    CD_ST_IDLE, @R1
                RBRA    _CU_RET, 1
_CU_R2          MOVE    CDV_CRN, R1
                CMP     0, @R1
                RBRA    _CU_RET, Z
                MOVE    0, @R1
                MOVE    @R2, R8
                RSUB    CD_TRKP, 1
                MOVE    R8, R3                  ; R3: the track
                ADD     CD_T_FLAGS, R8
                MOVE    @R8, R8
                AND     CD_F_DATA, R8
                RBRA    _CU_R3, Z
                RSUB    CD_WAITIDLE, 1
                RSUB    CD_RDSEC, 1
                MOVE    2048, R8
                RSUB    CD_SENDDATA, 1
_CU_R3          MOVE    CDV_CNT, R1
                SUB     1, @R1
                RBRA    _CU_R4, !Z
                MOVE    CDV_HASST, R1           ; the last one: status GOOD
                MOVE    1, @R1++
                MOVE    0, @R1                  ; CDV_STAT
                MOVE    CDV_STATE, R1
                MOVE    CD_ST_IDLE, @R1
_CU_R4          MOVE    CDV_LBALO, R1
                ADD     1, @R1++
                ADDC    0, @R1
                MOVE    @R1, R6                 ; R5:R6: lba
                SUB     1, R1
                MOVE    @R1, R5
                ADD     CD_T_END, R3            ; lba >= end: the next track
                MOVE    @R3++, R7
                CMP     @R3, R6
                RBRA    _CU_RET, N
                RBRA    _CU_R5, !Z
                CMP     R7, R5
                RBRA    _CU_RET, N
_CU_R5          MOVE    CDV_INDEX, R1
                ADD     1, @R1
                RBRA    _CU_RET, 1

_CU_PLAY        MOVE    CDV_LAT, R1
                CMP     0, @R1
                RBRA    _CU_P1, Z
                SUB     1, @R1
                RBRA    _CU_PSQ, 1
_CU_P1          MOVE    CDV_ADLY, R1
                CMP     0, @R1
                RBRA    _CU_P2, Z
                SUB     1, @R1
                RBRA    _CU_PSQ, 1
_CU_P2          MOVE    CDV_LBALO, R1
                MOVE    @R1++, R8
                MOVE    @R1, R9
                RSUB    CD_TRKBYLBA, 1
                MOVE    CDV_INDEX, R1
                MOVE    R8, @R1
                MOVE    CDV_CFIRST, R2          ; CD1: no CD-DA data; the position
                MOVE    @R2, R3                 ; moves 1 + CDDAFirst sectors
                ADD     1, R3
                MOVE    0, @R2
                MOVE    CDV_LBALO, R1
                ADD     R3, @R1++
                ADDC    0, @R1
                MOVE    CDV_LBALO, R1           ; the end: lba > CDDAEnd, a data
                MOVE    @R1++, R8               ; track, index > last
                MOVE    @R1, R9
                MOVE    CDV_CENDLO, R1
                MOVE    @R1++, R10
                MOVE    @R1, R11
                RSUB    CD_SGT, 1
                CMP     0, R8
                RBRA    _CU_PEND, !Z
                MOVE    CDV_INDEX, R1
                MOVE    @R1, R8
                MOVE    CDV_NTRK, R2
                CMP     R8, @R2
                RBRA    _CU_PEND, N
                RSUB    CD_TRKP, 1
                ADD     CD_T_FLAGS, R8
                MOVE    @R8, R8
                AND     CD_F_DATA, R8
                RBRA    _CU_PSQ, Z
_CU_PEND        MOVE    CDV_CMODE, R1
                CMP     CD_CM_LOOP, @R1
                RBRA    _CU_PIDLE, !Z
                MOVE    CDV_CSTLO, R1
                MOVE    CDV_LBALO, R2
                MOVE    @R1++, @R2++
                MOVE    @R1, @R2
                RBRA    _CU_PINT, 1
_CU_PIDLE       MOVE    CDV_STATE, R1
                MOVE    CD_ST_IDLE, @R1
_CU_PINT        MOVE    CDV_INTP, R1
                CMP     0, @R1
                RBRA    _CU_PSQ, Z
                MOVE    0, @R1
                XOR     R8, R8
                RSUB    CD_SENDST, 1
_CU_PSQ         MOVE    CDV_SUBQ, R1
                MOVE    @R1, R6
                MOVE    0, @R1

_CU_SQ          CMP     0, R6                   ; R6: send the subcode Q
                RBRA    _CU_RET, Z
                RSUB    CD_WAITIDLE, 1
                RSUB    CD_SELBUF, 1
                MOVE    CDV_Q, R0
                MOVE    CDL_BUF, R1
                MOVE    10, R2
_CU_SQL         MOVE    @R0++, @R1++
                SUB     1, R2
                RBRA    _CU_SQL, !Z
                RSUB    CD_SELDEV, 1
                MOVE    10, R8
                RSUB    CD_SENDDATA, 1
                XOR     R8, R8
                RSUB    CD_SENDST, 1
_CU_RET         DECRB
                RET

; CD_MKSUBQ: the 10 bytes of READSUBQ into CDV_Q: 2 PAUSE / 0 PLAY / 3,
; 0, track, 1, the time in the track and on the disc (BCD)
CD_MKSUBQ       INCRB
                MOVE    CDV_Q, R7
                MOVE    CDV_STATE, R0
                MOVE    @R0, R0
                MOVE    3, R1
                CMP     CD_ST_PAUSE, R0
                RBRA    _CQ_1, !Z
                MOVE    2, R1
_CQ_1           CMP     CD_ST_PLAY, R0
                RBRA    _CQ_2, !Z
                XOR     R1, R1
_CQ_2           MOVE    R1, @R7++
                MOVE    0, @R7++
                MOVE    CDV_INDEX, R0
                MOVE    @R0, R8
                ADD     1, R8
                RSUB    CD_BCD, 1
                MOVE    R8, @R7++
                MOVE    1, @R7++
                MOVE    CDV_INDEX, R0
                MOVE    @R0, R8
                RSUB    CD_TRKP, 1
                MOVE    CDV_LBALO, R0
                MOVE    @R0++, R2
                MOVE    @R0, R3
                MOVE    R2, R4                  ; R4:R5: lba
                MOVE    R3, R5
                SUB     @R8++, R2               ; lba - start of the track
                SUBC    @R8, R3
                MOVE    R2, R8
                MOVE    R3, R9
                MOVE    R7, R10
                RSUB    CD_PUTMSF, 1
                ADD     150, R4
                ADDC    0, R5
                MOVE    R4, R8
                MOVE    R5, R9
                RSUB    CD_PUTMSF, 1
                DECRB
                RET

; CD_DRVRESET: pcecdd_t::Reset
CD_DRVRESET     INCRB
                MOVE    CDV_LAT, R0
                MOVE    CDV_CNT, R1
_CDR_L          MOVE    0, @R0++
                CMP     R0, R1
                RBRA    _CDR_L, !Z
                MOVE    CDV_STATE, R0
                MOVE    CD_ST_IDLE, @R0
                MOVE    CDV_LOADED, R1
                CMP     0, @R1
                RBRA    _CDR_RET, !Z
                MOVE    CD_ST_NODISC, @R0
_CDR_RET        DECRB
                RET

; ----------------------------------------------------------------------------
; The outputs. The buffer of cd_link may be written only when it is not
; busy (CD_WAITIDLE, at most 65536 rounds): a status, a data request or data
; that was given before is out then.
; ----------------------------------------------------------------------------
CD_WAITIDLE     INCRB
                MOVE    CDL_EVENTS, R0
                XOR     R1, R1
_CWI_L          MOVE    @R0, R2
                AND     CDL_BUSY, R2
                RBRA    _CWI_RET, Z
                SUB     1, R1
                RBRA    _CWI_L, !Z
_CWI_RET        DECRB
                RET

; CD_SENDST: status R8 (status | message << 8)
CD_SENDST       INCRB
                RSUB    CD_WAITIDLE, 1
                MOVE    CDL_STATUS, R0
                MOVE    R8, @R0
#ifdef PCE_CD_TB
                RSUB    TB_LOG_S, 1
#endif
                DECRB
                RET

; CD_SENDDATA: the first R8 bytes of the buffer to the SCSI FIFO (DM = 1)
CD_SENDDATA     INCRB
                MOVE    CDL_DATA, R0
                MOVE    R8, R1
                OR      0x8000, R1
                MOVE    R1, @R0
#ifdef PCE_CD_TB
                RSUB    TB_LOG_D, 1
#endif
                DECRB
                RET

; ----------------------------------------------------------------------------
; CD_CMDEXEC: pcecdd_t::CommandExec for the command in CDV_COMM
; ----------------------------------------------------------------------------
CD_CMDEXEC      INCRB
                MOVE    CDV_INTP, R0
                MOVE    0, @R0
                MOVE    CDV_COMM, R7            ; R7: the command
                MOVE    @R7, R0
                CMP     0x0000, R0
                RBRA    _CX_TU, Z
                CMP     0x0003, R0
                RBRA    _CX_RS, Z
                CMP     0x00DE, R0
                RBRA    _CX_GDI, Z
                CMP     0x0008, R0
                RBRA    _CX_READ, Z
                CMP     0x0015, R0
                RBRA    _CX_MSEL, Z
                CMP     0x00D8, R0
                RBRA    _CX_SAPSP, Z
                CMP     0x00D9, R0
                RBRA    _CX_SAPEP, Z
                CMP     0x00DA, R0
                RBRA    _CX_PAUSE, Z
                CMP     0x00DD, R0
                RBRA    _CX_SUBQ, Z
                MOVE    0x0005, R8              ; ILLEGAL REQUEST, INVALID COMMAND
                MOVE    0x0020, R9
                RSUB    CD_SENSE, 1
                MOVE    CDV_HASST, R0
                MOVE    0, @R0
                MOVE    1, R8                   ; CHECK CONDITION
                RBRA    _CX_ST, 1

_CX_TU          MOVE    CDV_STATE, R0           ; TEST UNIT READY
                CMP     CD_ST_NODISC, @R0
                RBRA    _CX_GOOD, !Z
                MOVE    0x0002, R8              ; NOT READY, NO DISC
                MOVE    0x000B, R9
                RSUB    CD_SENSE, 1
                MOVE    1, R8
                RBRA    _CX_ST, 1

_CX_RS          RSUB    CD_WAITIDLE, 1          ; REQUEST SENSE: 18 bytes
                RSUB    CD_SELBUF, 1
                MOVE    CDL_BUF, R0
                MOVE    R0, R1
                MOVE    18, R2
_CX_RS1         MOVE    0, @R1++
                SUB     1, R2
                RBRA    _CX_RS1, !Z
                MOVE    0x0070, @R0
                MOVE    CDV_SENSE, R1
                MOVE    R0, R2
                ADD     2, R2
                MOVE    @R1, @R2                ; key
                MOVE    0, @R1++
                MOVE    R0, R2
                ADD     7, R2
                MOVE    0x000A, @R2
                ADD     5, R2
                MOVE    @R1, @R2++              ; asc, ascq, fru
                MOVE    0, @R1++
                MOVE    @R1, @R2++
                MOVE    0, @R1++
                MOVE    @R1, @R2
                MOVE    0, @R1
                RSUB    CD_SELDEV, 1
                MOVE    18, R8
                RSUB    CD_SENDDATA, 1
                RBRA    _CX_GOOD, 1

_CX_GDI         RSUB    CD_WAITIDLE, 1          ; GETDIRINFO: 4 bytes
                MOVE    CDL_BUF, R6
                MOVE    R7, R0
                ADD     1, R0
                MOVE    @R0++, R1
                CMP     1, R1
                RBRA    _CX_GD1, Z
                CMP     2, R1
                RBRA    _CX_GD2, Z
                MOVE    CDV_NTRK, R8            ; 0 (and others): the tracks
                MOVE    @R8, R8
                RSUB    CD_BCD, 1
                RSUB    CD_SELBUF, 1
                MOVE    1, @R6++
                MOVE    R8, @R6++
                MOVE    0, @R6++
                MOVE    0, @R6
                RBRA    _CX_GD4, 1
_CX_GD1         MOVE    CDV_ENDLO, R1           ; 1: the end of the disc
                MOVE    @R1++, R8
                MOVE    @R1, R9
                XOR     R4, R4
                RBRA    _CX_GD3, 1
_CX_GD2         MOVE    @R0, R8                 ; 2: a track: start, type
                RSUB    CD_U8, 1
                SUB     1, R8
                RSUB    CD_TRKP, 1
                MOVE    R8, R1
                ADD     CD_T_FLAGS, R1
                MOVE    @R1, R4
                AND     CD_F_DATA, R4
                SHL     2, R4
                AND     0x0004, R4
                MOVE    @R8++, R1
                MOVE    @R8, R9
                MOVE    R1, R8
_CX_GD3         ADD     150, R8                 ; (the TOC read: window 1)
                ADDC    0, R9
                MOVE    R6, R10
                RSUB    CD_SELBUF, 1
                RSUB    CD_PUTMSF, 1
                MOVE    R4, @R10
_CX_GD4         RSUB    CD_SELDEV, 1
                MOVE    4, R8
                RSUB    CD_SENDDATA, 1
                RBRA    _CX_GOOD, 1

_CX_READ        MOVE    R7, R0                  ; READ6: lba (21 bit), count
                ADD     1, R0
                MOVE    @R0++, R3
                AND     0x001F, R3              ; R2:R3: the new lba
                MOVE    @R0++, R2
                SWAP    R2, R2
                AND     0xFF00, R2
                OR      @R0++, R2
                MOVE    @R0, R4                 ; R4: count, 0 = 256
                RBRA    _CX_R1, !Z
                MOVE    256, R4
_CX_R1          MOVE    CDV_CNT, R0
                MOVE    R4, @R0
                MOVE    R2, R8
                MOVE    R3, R9
                RSUB    CD_TRKBYLBA, 1
                MOVE    CDV_INDEX, R0
                MOVE    R8, @R0
                XOR     R5, R5                  ; R5: latency
                MOVE    CDV_LBALO, R0
                CMP     @R0++, R2
                RBRA    _CX_R3, !Z
                CMP     @R0, R3
                RBRA    _CX_R3, !Z
                CMP     120, R4                 ; the same lba: 120 sectors: 0,
                RBRA    _CX_R5, Z               ; 252: 5
                MOVE    5, R5
                CMP     252, R4
                RBRA    _CX_R5, Z
                XOR     R5, R5
_CX_R3          MOVE    R7, R0
                ADD     13, R0
                MOVE    @R0, R1
                AND     0x0080, R1              ; fast seek
                RBRA    _CX_R5, !Z
                MOVE    CDV_LBALO, R0
                MOVE    @R0++, R8
                MOVE    @R0, R9
                MOVE    R2, R10
                MOVE    R3, R11
                RSUB    CD_SEEK, 1
                MOVE    R8, R5
                MOVE    CDV_ADLY, R0
                MOVE    0, @R0
_CX_R5          MOVE    CDV_LAT, R0
                MOVE    R5, @R0
                MOVE    CDV_LBALO, R0
                MOVE    R2, @R0++
                MOVE    R3, @R0
                MOVE    CDV_CRN, R0
                MOVE    1, @R0
                MOVE    CDV_STATE, R0
                MOVE    CD_ST_READ, @R0
                RBRA    _CX_RET, 1

_CX_MSEL        MOVE    R7, R0                  ; MODESELECT6: data or GOOD
                ADD     4, R0
                CMP     0, @R0
                RBRA    _CX_GOOD, Z
                MOVE    CDV_DREQ, R0
                MOVE    1, @R0
                RBRA    _CX_RET, 1

_CX_SAPSP       RSUB    CD_SAPLBA, 1            ; SAPSP: R2:R3 the start
                MOVE    R8, R2
                MOVE    R9, R3
                MOVE    R7, R0
                ADD     9, R0
                MOVE    @R0, R0
                AND     0x00C0, R0
                CMP     0x0080, R0
                RBRA    _CX_SP1, !Z
                MOVE    R7, R0                  ; a track: 1 .. last
                ADD     2, R0
                MOVE    @R0, R8
                RSUB    CD_U8, 1
                CMP     0, R8
                RBRA    _CX_SPT1, !Z
                MOVE    1, R8
                RBRA    _CX_SPT2, 1
_CX_SPT1        MOVE    CDV_NTRK, R0
                CMP     R8, @R0
                RBRA    _CX_SPT2, !N            ; (track <= last)
                MOVE    @R0, R8
_CX_SPT2        SUB     1, R8
                RSUB    CD_TRKP, 1
                MOVE    @R8++, R2
                MOVE    @R8, R3
_CX_SP1         MOVE    R7, R0
                ADD     13, R0
                MOVE    @R0, R1
                AND     0x0080, R1
                RBRA    _CX_SP3, Z
                XOR     R5, R5                  ; fast seek: 0, 0
                XOR     R6, R6
                RBRA    _CX_SP4, 1
_CX_SP3         MOVE    CDV_LBALO, R0
                MOVE    @R0++, R8
                MOVE    @R0, R9
                MOVE    R2, R10
                MOVE    R3, R11
                RSUB    CD_SEEK, 1
                MOVE    16, R6                  ; R6: audiodelay
                MOVE    R8, R5                  ; R5: latency
                CMP     R8, 16
                RBRA    _CX_SP5, !N             ; (ticks <= 16)
                SUB     16, R5
                RBRA    _CX_SP4, 1
_CX_SP5         XOR     R6, R6
_CX_SP4         MOVE    CDV_LAT, R0
                MOVE    R5, @R0
                MOVE    CDV_ADLY, R0
                MOVE    R6, @R0
                MOVE    CDV_LBALO, R0
                MOVE    R2, @R0++
                MOVE    R3, @R0
                MOVE    CDV_CSTLO, R0
                MOVE    R2, @R0++
                MOVE    R3, @R0
                MOVE    R2, R8
                MOVE    R3, R9
                RSUB    CD_TRKBYLBA, 1
                MOVE    CDV_INDEX, R0
                MOVE    R8, @R0
                MOVE    CDV_ENDLO, R0
                MOVE    CDV_CENDLO, R1
                MOVE    @R0++, @R1++
                MOVE    @R0, @R1
                MOVE    R7, R0
                ADD     1, R0
                MOVE    @R0, R1
                MOVE    CDV_CMODE, R0
                MOVE    R1, @R0
                MOVE    CDV_CFIRST, R0
                MOVE    1, @R0
                MOVE    CDV_STATE, R0
                MOVE    CD_ST_PLAY, @R0
                CMP     CD_CM_SILENT, R1
                RBRA    _CX_SP6, !Z
                MOVE    CD_ST_PAUSE, @R0
_CX_SP6         MOVE    CDV_HASST, R0           ; the status waits for the latency
                MOVE    1, @R0++
                MOVE    0, @R0
                RBRA    _CX_RET, 1

_CX_SAPEP       RSUB    CD_SAPLBA, 1            ; SAPEP: R2:R3 the end
                MOVE    R8, R2
                MOVE    R9, R3
                MOVE    R7, R0
                ADD     9, R0
                MOVE    @R0, R0
                AND     0x00C0, R0
                CMP     0x0080, R0
                RBRA    _CX_EP1, !Z
                MOVE    R7, R0
                ADD     2, R0
                MOVE    @R0, R8
                RSUB    CD_U8, 1
                CMP     0, R8
                RBRA    _CX_EPT1, !Z
                MOVE    1, R8
_CX_EPT1        SUB     1, R8                   ; track - 1 >= last: the end
                MOVE    CDV_NTRK, R0
                CMP     @R0, R8
                RBRA    _CX_EPT2, N             ; (last > track - 1)
                MOVE    CDV_ENDLO, R0
                MOVE    @R0++, R2
                MOVE    @R0, R3
                RBRA    _CX_EP1, 1
_CX_EPT2        RSUB    CD_TRKP, 1
                MOVE    @R8++, R2
                MOVE    @R8, R3
_CX_EP1         MOVE    R7, R0
                ADD     1, R0
                MOVE    @R0, R1                 ; R1: the mode
                MOVE    CDV_CMODE, R0
                MOVE    R1, @R0
                MOVE    CDV_CENDLO, R0
                MOVE    R2, @R0++
                MOVE    R3, @R0
                MOVE    CDV_STATE, R0
                MOVE    CD_ST_PLAY, @R0
                CMP     CD_CM_SILENT, R1
                RBRA    _CX_EP3, !Z
                MOVE    CD_ST_IDLE, @R0
_CX_EP3         CMP     CD_CM_INT, R1
                RBRA    _CX_GOOD, !Z
                MOVE    CDV_INTP, R0
                MOVE    1, @R0
                RBRA    _CX_RET, 1

_CX_PAUSE       MOVE    CDV_STATE, R0
                MOVE    CD_ST_PAUSE, @R0
                RBRA    _CX_GOOD, 1

_CX_SUBQ        MOVE    CDV_SUBQ, R0
                MOVE    1, @R0
                RBRA    _CX_RET, 1

_CX_GOOD        XOR     R8, R8
_CX_ST          RSUB    CD_SENDST, 1
_CX_RET         DECRB
                RET

; CD_SENSE: the sense data: key R8, asc R9, ascq 0, fru 0
CD_SENSE        INCRB
                MOVE    CDV_SENSE, R0
                MOVE    R8, @R0++
                MOVE    R9, @R0++
                MOVE    0, @R0++
                MOVE    0, @R0
                DECRB
                RET

; CD_SAPLBA: R8:R9: the address of SAPSP / SAPEP: comm[9] & C0h = 40h: MSF
; (BCD comm[2..4]) - 150, otherwise comm[3..5]
CD_SAPLBA       INCRB
                MOVE    CDV_COMM, R7
                MOVE    R7, R0
                ADD     9, R0
                MOVE    @R0, R0
                AND     0x00C0, R0
                CMP     0x0040, R0
                RBRA    _CSL_MSF, Z
                MOVE    R7, R0
                ADD     3, R0
                MOVE    @R0++, R9
                MOVE    @R0++, R8
                SWAP    R8, R8
                AND     0xFF00, R8
                OR      @R0, R8
                RBRA    _CSL_RET, 1
_CSL_MSF        MOVE    R7, R0
                ADD     2, R0
                MOVE    @R0++, R8
                RSUB    CD_U8, 1
                MOVE    R8, R1                  ; minutes
                MOVE    @R0++, R8
                RSUB    CD_U8, 1
                MOVE    R8, R2                  ; seconds
                MOVE    @R0, R8
                RSUB    CD_U8, 1
                MOVE    R8, R3                  ; frames
                MOVE    R1, R8
                MOVE    4500, R9
                SYSCALL(mulu, 1)
                MOVE    R10, R4
                MOVE    R11, R5
                MOVE    R2, R8
                MOVE    75, R9
                SYSCALL(mulu, 1)
                ADD     R10, R4
                ADDC    R11, R5
                ADD     R3, R4
                ADDC    0, R5
                SUB     150, R4
                SUBC    0, R5
                MOVE    R4, R8
                MOVE    R5, R9
_CSL_RET        DECRB
                RET

; CD_TRKBYLBA: GetTrackByLBA: R8:R9 lba (signed) -> R8: the first track
; whose end is above it, at most last
CD_TRKBYLBA     INCRB
                MOVE    R8, R0
                MOVE    R9, R1
                XOR     R2, R2
                MOVE    CDV_NTRK, R3
                MOVE    @R3, R3
                MOVE    CDV_TOC, R4
                ADD     CD_T_END, R4
_CTB_L          CMP     R3, R2
                RBRA    _CTB_D, Z
                MOVE    @R4++, R8
                MOVE    @R4, R9
                MOVE    R0, R10
                MOVE    R1, R11
                RSUB    CD_SGT, 1
                CMP     0, R8
                RBRA    _CTB_D, !Z
                ADD     1, R2
                ADD     7, R4
                RBRA    _CTB_L, 1
_CTB_D          MOVE    R2, R8
                DECRB
                RET

; CD_SGT: R8 = 1 if R8:R9 > R10:R11 (signed 32 bit), else 0
CD_SGT          CMP     R9, R11
                RBRA    _SGT_Y, V
                RBRA    _SGT_N, !Z
                CMP     R8, R10
                RBRA    _SGT_Y, N
_SGT_N          XOR     R8, R8
                RET
_SGT_Y          MOVE    1, R8
                RET

; CD_PUTMSF: the time of lba R8:R9 (signed) as BCD m, s, f to R10 (R10 behind
; it afterwards), as LBAToMSF and BCD of MiSTer (uint8, C truncation)
CD_PUTMSF       INCRB
                MOVE    R10, R7
                XOR     R6, R6                  ; R6: negative
                MOVE    R9, R0
                AND     0x8000, R0
                RBRA    _CPM_P, Z
                MOVE    1, R6
                NOT     R8, R8
                NOT     R9, R9
                ADD     1, R8
                ADDC    0, R9
_CPM_P          MOVE    75, R10
                XOR     R11, R11
                SYSCALL(divu32, 1)
                MOVE    R10, R2                 ; R2: f
                MOVE    60, R10
                XOR     R11, R11
                SYSCALL(divu32, 1)
                MOVE    R10, R1                 ; R1: s
                MOVE    R8, R0                  ; R0: m
                MOVE    3, R3
                MOVE    R7, R4
_CPM_L          CMP     3, R3
                RBRA    _CPM_1, !Z
                MOVE    R0, R8
                RBRA    _CPM_N, 1
_CPM_1          CMP     2, R3
                RBRA    _CPM_2, !Z
                MOVE    R1, R8
                RBRA    _CPM_N, 1
_CPM_2          MOVE    R2, R8
_CPM_N          CMP     0, R6
                RBRA    _CPM_B, Z
                NOT     R8, R8
                ADD     1, R8
_CPM_B          RSUB    CD_BCD, 1
                MOVE    R8, @R4++
                SUB     1, R3
                RBRA    _CPM_L, !Z
                MOVE    R4, R10
                DECRB
                RET

; CD_BCD: R8 -> BCD of its low byte (MiSTer BCD of a uint8)
CD_BCD          INCRB
                AND     0x00FF, R8
                XOR     R0, R0
_CBC_L          CMP     R8, 9
                RBRA    _CBC_D, !N              ; (R8 <= 9)
                SUB     10, R8
                ADD     1, R0
                RBRA    _CBC_L, 1
_CBC_D          SHL     4, R0
                AND     0xFFF0, R0
                OR      R0, R8
                AND     0x00FF, R8
                DECRB
                RET

; CD_U8: R8 (a BCD byte) -> its value, as U8 of MiSTer
CD_U8           INCRB
                MOVE    R8, R0
                AND     0x000F, R8
                SHR     4, R0
                AND     0x000F, R0
                MOVE    R0, R1
                ADD     R1, R1
                ADD     R1, R1
                ADD     R0, R1
                ADD     R1, R1
                ADD     R1, R8
                DECRB
                RET

; ----------------------------------------------------------------------------
; CD_SEEK: the seek time in ticks, (int)(get_cd_seek_ms(from, to) / 13.33),
; with integers (tests/pce_cd_seek.py checks every reachable case).
; Input: R8:R9 from, R10:R11 to (signed) Output: R8: ticks
; The time in a fixed-point scale: x 8000 (classes 2-5), x 19500 (class 6):
;   d <= 3: 33 ms; d < 7: 150 + rot x 0.75; td <= 80: 283 + rot x 0.75;
;   td <= 160: 366 + rot x 0.75; td <= 644: 366 + rot x 0.75 + (td - 161) x
;   16.66 / 80; else: 600 + rot x 0.5 + (td - 644) x 16.66 / 195, td =
;   I + 1606.48 k (I: tracks, k: groups between); CD_SKR75 = rot x 0.75 x
;   8000, CD_SKR50 = rot x 0.5 x 19500, CD_SKKF = 1606.48 k x 1666 per group.
; ----------------------------------------------------------------------------
CD_SEEK         INCRB
                MOVE    R8, R0                  ; R0:R1: from
                MOVE    R9, R1
                MOVE    R10, R2                 ; R2:R3: to
                MOVE    R11, R3
                XOR     R4, R4                  ; R4: ticks
                CMP     R1, 5                   ; from, to above 360000 (also
                RBRA    _CSK_RET, N             ; below 0): 0 (as C)
                RBRA    _CSK_1, !Z
                CMP     R0, 0x7E40
                RBRA    _CSK_RET, N
_CSK_1          CMP     R3, 5
                RBRA    _CSK_RET, N
                RBRA    _CSK_2, !Z
                CMP     R2, 0x7E40
                RBRA    _CSK_RET, N
_CSK_2          MOVE    R2, R5                  ; R5:R6: d = |to - from|
                MOVE    R3, R6
                SUB     R0, R5
                SUBC    R1, R6
                MOVE    R6, R7
                AND     0x8000, R7
                RBRA    _CSK_3, Z
                NOT     R5, R5
                NOT     R6, R6
                ADD     1, R5
                ADDC    0, R6
_CSK_3          MOVE    2, R4                   ; d <= 3: 33 ms, 2 ticks
                CMP     0, R6
                RBRA    _CSK_4, !Z
                CMP     R5, 3
                RBRA    _CSK_RET, !N
_CSK_4          MOVE    R0, R8
                MOVE    R1, R9
                MOVE    R2, R10
                MOVE    R3, R11
                RSUB    CD_SEEKI, 1             ; R8:R9: I, R10: k, R11: to group
                MOVE    R11, R7
                ADD     R7, R7                  ; R7: the table index (2 words)
                CMP     0, R6                   ; d < 7: class 2
                RBRA    _CSK_5, !Z
                CMP     R5, 6
                RBRA    _CSK_5, N
                MOVE    0x4F80, R0              ; 150 x 8000
                MOVE    0x0012, R1
                RBRA    _CSK_R75, 1
_CSK_5          MOVE    R9, R2                  ; I < 0: class 3
                AND     0x8000, R2
                RBRA    _CSK_C3, !Z
                CMP     0, R10                  ; k > 0 (or I > 65535): class 6
                RBRA    _CSK_C6, !Z
                CMP     0, R9
                RBRA    _CSK_C6, !Z
                CMP     R8, 80
                RBRA    _CSK_C3, !N
                CMP     R8, 160
                RBRA    _CSK_C4, !N
                CMP     R8, 644
                RBRA    _CSK_C6, N
                SUB     161, R8                 ; class 5: 366 + rot x 0.75 +
                MOVE    1666, R9                ; (I - 161) x 1666
                SYSCALL(mulu, 1)
                MOVE    0xAD80, R0
                MOVE    0x002C, R1
                ADD     R10, R0
                ADDC    R11, R1
                RBRA    _CSK_R75, 1
_CSK_C3         MOVE    0x8BC0, R0              ; 283 x 8000
                MOVE    0x0022, R1
                RBRA    _CSK_R75, 1
_CSK_C4         MOVE    0xAD80, R0              ; 366 x 8000
                MOVE    0x002C, R1
_CSK_R75        MOVE    R7, R2
                ADD     CD_SKR75, R2
                ADD     @R2++, R0
                ADDC    @R2, R1
                MOVE    0xA090, R10             ; / 13.33 x 8000
                MOVE    0x0001, R11
                RBRA    _CSK_DIV, 1
_CSK_C6         CMP     1, R11                  ; the one case where C rounds up
                RBRA    _CSK_6, !Z
                CMP     9, R10
                RBRA    _CSK_6, !Z
                CMP     0, R9
                RBRA    _CSK_6, !Z
                MOVE    144, R4
                CMP     771, R8
                RBRA    _CSK_RET, Z
_CSK_6          MOVE    R10, R6                 ; R6: k
                MOVE    1666, R9                ; I x 1666
                SYSCALL(mulu, 1)
                MOVE    0x2818, R0              ; 600 x 19500 - 644 x 1666
                MOVE    0x00A2, R1
                ADD     R10, R0
                ADDC    R11, R1
                MOVE    R7, R2
                ADD     CD_SKR50, R2
                ADD     @R2++, R0
                ADDC    @R2, R1
                ADD     R6, R6
                ADD     CD_SKKF, R6
                ADD     @R6++, R0
                ADDC    @R6, R1
                MOVE    0xF75F, R10             ; / 13.33 x 19500
                MOVE    0x0003, R11
_CSK_DIV        MOVE    R0, R8
                MOVE    R1, R9
                SYSCALL(divu32, 1)
                MOVE    R8, R4
_CSK_RET        MOVE    R4, R8
                DECRB
                RET

; CD_SEEKI: the groups of from (R8:R9) and to (R10:R11) and the tracks
; between them: R8:R9: I (signed), R10: k, R11: the group of to
CD_SEEKI        INCRB
                MOVE    R8, R0                  ; R0:R1: from
                MOVE    R9, R1
                MOVE    R10, R2                 ; R2:R3: to
                MOVE    R11, R3
                RSUB    CD_SGRP, 1
                MOVE    R8, R4                  ; R4: si
                MOVE    R2, R8
                MOVE    R3, R9
                RSUB    CD_SGRP, 1
                MOVE    R8, R5                  ; R5: ti
                CMP     R4, R5
                RBRA    _CSI_SAME, Z
                RBRA    _CSI_DOWN, N            ; (si > ti)
                MOVE    R4, R8                  ; ti > si: (S.end - from) / spr S
                RSUB    CD_GEND, 1              ; + (to - T.start) / spr T
                SUB     R0, R8
                SUBC    R1, R9
                MOVE    R4, R10
                RSUB    CD_SDIV, 1
                MOVE    R8, R6
                MOVE    R9, R7
                MOVE    R5, R8
                RSUB    CD_GSTART, 1
                MOVE    R2, R10
                MOVE    R3, R11
                SUB     R8, R10
                SUBC    R9, R11
                MOVE    R10, R8
                MOVE    R11, R9
                MOVE    R5, R10
                RSUB    CD_SDIV, 1
                MOVE    R5, R10
                SUB     R4, R10
                RBRA    _CSI_END, 1
_CSI_DOWN       MOVE    R4, R8                  ; si > ti: (from - S.start) / spr S
                RSUB    CD_GSTART, 1            ; + (T.end - to) / spr T
                MOVE    R0, R10
                MOVE    R1, R11
                SUB     R8, R10
                SUBC    R9, R11
                MOVE    R10, R8
                MOVE    R11, R9
                MOVE    R4, R10
                RSUB    CD_SDIV, 1
                MOVE    R8, R6
                MOVE    R9, R7
                MOVE    R5, R8
                RSUB    CD_GEND, 1
                SUB     R2, R8
                SUBC    R3, R9
                MOVE    R5, R10
                RSUB    CD_SDIV, 1
                MOVE    R4, R10
                SUB     R5, R10
_CSI_END        ADD     R6, R8                  ; I = the sum
                ADDC    R7, R9
                SUB     1, R10                  ; k = the groups between
                RBRA    _CSI_RET, 1
_CSI_SAME       MOVE    R2, R8                  ; the same group: |to - from| / spr
                MOVE    R3, R9
                SUB     R0, R8
                SUBC    R1, R9
                MOVE    R9, R6
                AND     0x8000, R6
                RBRA    _CSI_S1, Z
                NOT     R8, R8
                NOT     R9, R9
                ADD     1, R8
                ADDC    0, R9
_CSI_S1         MOVE    R5, R10
                RSUB    CD_SDIV, 1
                XOR     R10, R10
_CSI_RET        MOVE    R5, R11
                DECRB
                RET

; CD_SDIV: R8:R9 (signed) / sectors per revolution of group R10 (10 + R10),
; truncated toward 0 (C); R10, R11 changed
CD_SDIV         INCRB
                ADD     10, R10
                MOVE    R9, R0
                AND     0x8000, R0
                RBRA    _CSD_P, Z
                NOT     R8, R8
                NOT     R9, R9
                ADD     1, R8
                ADDC    0, R9
_CSD_P          XOR     R11, R11
                SYSCALL(divu32, 1)
                CMP     0, R0
                RBRA    _CSD_RET, Z
                NOT     R8, R8
                NOT     R9, R9
                ADD     1, R8
                ADDC    0, R9
_CSD_RET        DECRB
                RET

; CD_SGRP: R8:R9: a sector -> R8: its group (beyond the last group: 0, as C)
CD_SGRP         INCRB
                MOVE    CD_SKEND, R0
                XOR     R1, R1
_CSG_L          MOVE    @R0++, R2
                MOVE    @R0++, R3
                CMP     R9, R3
                RBRA    _CSG_NO, N              ; (R9 > R3)
                RBRA    _CSG_YES, !Z
                CMP     R8, R2
                RBRA    _CSG_YES, !N            ; (R8 <= R2)
_CSG_NO         ADD     1, R1
                CMP     14, R1
                RBRA    _CSG_L, !Z
                XOR     R1, R1
_CSG_YES        MOVE    R1, R8
                DECRB
                RET

; CD_GEND, CD_GSTART: R8: a group -> R8:R9: its last, its first sector
CD_GEND         INCRB
                MOVE    R8, R0
                ADD     R0, R0
                ADD     CD_SKEND, R0
                MOVE    @R0++, R8
                MOVE    @R0, R9
                DECRB
                RET
CD_GSTART       CMP     0, R8
                RBRA    _CGS_0, Z
                SUB     1, R8
                RSUB    CD_GEND, 1
                ADD     1, R8
                ADDC    0, R9
                RET
_CGS_0          XOR     R9, R9
                RET

; the groups of the seek model (lo, hi): the last sector of each
CD_SKEND        .DW     0x311C, 0x0000, 0x7624, 0x0000, 0xC173, 0x0000, 0x1308, 0x0001
                .DW     0x6AE4, 0x0001, 0xC906, 0x0001, 0x2D6F, 0x0002, 0x981E, 0x0002
                .DW     0x0914, 0x0003, 0x8050, 0x0003, 0xFDD3, 0x0003, 0x819C, 0x0004
                .DW     0x0BAC, 0x0005, 0x14D4, 0x0005
CD_SKR75        .DW     0x3834, 0x000C, 0x7118, 0x000D, 0xA9FC, 0x000E, 0xE2A4, 0x000F
                .DW     0x1B88, 0x0011, 0x546C, 0x0012, 0x8D50, 0x0013, 0xC5F8, 0x0014
                .DW     0xFEDC, 0x0015, 0x37C0, 0x0017, 0x70A4, 0x0018, 0xA94C, 0x0019
                .DW     0xE230, 0x001A, 0x1B14, 0x001C
CD_SKR50        .DW     0xDB55, 0x0013, 0xD7C7, 0x0015, 0xD439, 0x0017, 0xD04A, 0x0019
                .DW     0xCCBD, 0x001B, 0xC930, 0x001D, 0xC5A2, 0x001F, 0xC1B3, 0x0021
                .DW     0xBE26, 0x0023, 0xBA98, 0x0025, 0xB70B, 0x0027, 0xB31C, 0x0029
                .DW     0xAF8E, 0x002B, 0xAC00, 0x002D
CD_SKKF         .DW     0x0000, 0x0000, 0xD6AB, 0x0028, 0xAD57, 0x0051, 0x8403, 0x007A
                .DW     0x5AAE, 0x00A3, 0x315A, 0x00CC, 0x0806, 0x00F5, 0xDEB1, 0x011D
                .DW     0xB55D, 0x0146, 0x8C09, 0x016F, 0x62B4, 0x0198, 0x3960, 0x01C1
                .DW     0x100C, 0x01EA

CD_KW_FILE      .ASCII_W "FILE"
CD_KW_TRACK     .ASCII_W "TRACK"
CD_KW_PREGAP    .ASCII_W "PREGAP"
CD_KW_INDEX     .ASCII_W "INDEX"
CD_KW_BINARY    .ASCII_W "BINARY"
CD_KW_M2048     .ASCII_W "MODE1/2048"
CD_KW_M2352     .ASCII_W "MODE1/2352"
CD_KW_AUDIO     .ASCII_W "AUDIO"
CD_BIOS_NAME    .ASCII_W "/pce/cd_bios.rom"

CD_S_NOFILE     .ASCII_W "\n\nA file of the .cue is\nmissing.\n"
CD_S_FTYPE      .ASCII_W "\n\nThe .cue has a file\nthat is not BINARY.\n"
CD_S_MODE       .ASCII_W "\n\nThe .cue has a track\nthat is not AUDIO,\nMODE1/2352 or 2048.\n"
CD_S_FILES      .ASCII_W "\n\nThe .cue has more\nthan 99 files.\n"
CD_S_FRAG       .ASCII_W "\n\nThe files of the disc\nare too fragmented:\ncopy them again.\n"
CD_S_CHAIN      .ASCII_W "\n\nA file of the disc is\ndamaged (FAT32).\n"
CD_S_NOTRK      .ASCII_W "\n\nThe .cue has no track.\n"
CD_S_BIOS       .ASCII_W "\n\nThe System Card is\nmissing: /pce/cd_bios.rom\n(256 KB) is needed.\n"
CD_S_BIOSSZ     .ASCII_W "\n\nThe System Card\n/pce/cd_bios.rom must have\n262144 bytes (256 KB), or\n262656 with a header.\n"
CD_S_BIOSRD     .ASCII_W "\n\nThe System Card\n/pce/cd_bios.rom could not\nbe read.\n"
