; ****************************************************************************
; PC Engine for MEGA65 QNICE ROM
;
; Main program that is used to build m2m-rom.rom by make_rom.sh.
; The ROM is loaded by qnice.vhd
; The execution starts at the label START_FIRMWARE.
;
; done by sy2002 in 2023 and licensed under GPL v3
; PC Engine port by Paolo Pisati in 2026, from SMS-MEGA65 P1. The HuCards
; (PC Engine, SuperGrafx) are files on the SD card that the Shell streams
; into the HuCard memory of the core (CRT/ROM loader protocol,
; CORE/vhdl/pce_load.vhd); there are no auto-loaded files. P2B: one virtual
; drive, the file of the backup RAM (CORE/vhdl/pce_bram_sd.vhd): PREP_START
; mounts /pce/bram.sav, the menu line Backup RAM picks another file. P3: a
; second one, the MB128 file /pce/mb128.sav. V1.0: HuCards only (the CD-ROM
; drive of CD1 is left out, see PCE_CD below); the core reports the size of
; its HuCard memory (PCE_HUCARD_MAX: 2.5 MB on R6, 512 KB on R3), so one
; Shell serves both boards.
; ****************************************************************************

; If the define RELEASE is defined, then the ROM will be a self-contained and
; self-starting ROM that includes the Monitor (QNICE "operating system") and
; jumps to START_FIRMWARE. In this case it is assumed, that the firmware is
; located in ROM and the variables are located in RAM.
;
; If RELEASE is not defined, then it is assumed that we are in the develop and
; debug mode so that the firmware runs in RAM and can be changed/loaded using
; the standard QNICE Monitor mechanisms such as "M/L" or QTransfer.

#define RELEASE

; LOAD_TIMING (not defined in a release): after every load of a disk image or
; a CRT/ROM, the window of the file browser shows how long it took, measured
; with the cycle counter of QNICE, and waits for Return (M2M/rom/loadtime.asm,
; from C64MEGA65 a4d9d53c). A test build that times the loads adds the line
; "#define LOAD_TIMING" here (P3 and P3B had it).

; PCE_CD (not defined in V1.0): the CD-ROM drive of CD1 (pce_cd.asm: the line
; CD-ROM, the .cue, the System Card, CD_SERVICE). It must agree with C_PCE_CD
; of CORE/vhdl/globals.vhd, which builds the CD unit and cd_link into the core,
; and with the menu of config.vhd (the line CD-ROM: PCE_OPTM_G_CDROM, the CRT/ROM
; id PCE_CR_CD); tests/release_test.py checks it. V1.0 is for HuCards only:
; without PCE_CD the Shell has no CD code.

; ----------------------------------------------------------------------------
; Firmware: M2M system
; ----------------------------------------------------------------------------

; main.asm is the mandatory, so always include it
; It jumps to START_FIRMWARE (see below) after the QNICE "operating system"
; called "Monitor" has been included and initialized
#include "../../M2M/rom/main.asm"

; The PC Engine core uses the Shell of MiSTer2MEGA65 in the version of C64MEGA65
#include "../../M2M/rom/shell.asm"

; ----------------------------------------------------------------------------
; Firmware: Main Code
; ----------------------------------------------------------------------------

START_FIRMWARE  RBRA    START_SHELL, 1

; ----------------------------------------------------------------------------
; Core specific callback functions: Submenus
; ----------------------------------------------------------------------------

; SUBMENU_SUMMARY callback function:
;
; Called when displaying the main menu for every %s that is found in the
; "headline" / starting point of any submenu in config.vhd: You are able to
; change the standard semantics when it comes to summarizing the status of the
; very submenu that is meant by the "headline" / starting point.
;
; Input:
;   R8: pointer to the string that includes the "%s"
;   R9: pointer to the menu item within the M2M$CFG_OPTM_GROUPS structure
;  R10: end-of-menu-marker: if R9 == R10: we reached end of the menu structure
; Output:
;   R8: 0, if no custom SUBMENU_SUMMARY, else:
;       string pointer to completely new headline (do not modify/re-use R8)
;   R9, R10: unchanged

SUBMENU_SUMMARY XOR     R8, R8                  ; R8 = 0 = no custom string
                RET

; ----------------------------------------------------------------------------
; Core specific callback functions: File browsing and disk image mounting
; ----------------------------------------------------------------------------

; FILTER_FILES callback function:
;
; Called by the file- and directory browser. Used to make sure that the 
; browser is only showing valid files and directories.
;
;
; Input:
;   R8: Name of the file in capital letters
;   R9: 0=file, 1=directory
;  R10: Context (CTX_* constants in sysdef.asm)
;  R11: Menu group id (see config.vhd) of the menu item that is responsible
;       for triggering FILTER_FILES
; Output:
;   R8: 0=do not filter file, i.e. show file
; PCE: in the context of loading a file, show only the files of the menu
; item: *.PCE and *.BIN for a HuCard, *.SGX for a SuperGrafx HuCard (as the
; MiSTer core). P2B: in the context of mounting (the only virtual drive is
; the file of the backup RAM) only *.SAV files. Folders are always shown.
; CD1 (PCE_CD): *.CUE on the line CD-ROM (a disc: Redump BIN/CUE).
FILTER_FILES    INCRB
                MOVE    R9, R0                  ; R0: save R9

                CMP     1, R9                   ; do not filter directories
                RBRA    _FF_SHOW, Z
                MOVE    PCE_EXT_SAV, R9         ; backup RAM file: .SAV
                CMP     CTX_MOUNT_DISKIMG, R10
                RBRA    _FF_CHECK, Z
                CMP     CTX_LOAD_ROM, R10       ; only filter in these contexts
                RBRA    _FF_SHOW, !Z

                MOVE    PCE_EXT_SGX, R9
                CMP     PCE_OPTM_G_SGX, R11
                RBRA    _FF_CHECK, Z
#ifdef PCE_CD
                MOVE    PCE_EXT_CUE, R9         ; CD1: a disc
                CMP     PCE_OPTM_G_CDROM, R11
                RBRA    _FF_CHECK, Z
#endif
                CMP     PCE_OPTM_G_HUCARD, R11
                RBRA    _FF_SHOW, !Z
                MOVE    PCE_EXT_PCE, R9         ; HuCard: .PCE or .BIN
                RSUB    M2M$CHK_EXT, 1
                RBRA    _FF_SHOW, C
                MOVE    PCE_EXT_BIN, R9

_FF_CHECK       RSUB    M2M$CHK_EXT, 1          ; Carry = 1: right extension
                RBRA    _FF_SHOW, C
                MOVE    1, R8                   ; filter it
                RBRA    _FF_RET, 1

_FF_SHOW        XOR     R8, R8                  ; show it
_FF_RET         MOVE    R0, R9
                DECRB
                RET

; PREP_LOAD_IMAGE callback function:
;
; Some images need to be parsed, for example to extract configuration data or
; to move the file read pointer to the start position of the actual data.
; Sanity checks ("is this a valid file") can also be implemented here.
; Last but not least: The mount system supports the concept of a 2-bit
; "image type". In case this is used at the core of your choice, make sure
; you return the correct image type.
;
; Input:
;   R8: File handle: You are allowed to modify the read pointer of the handle
;   R9: Context (CTX_* constants in sysdef.asm)
;  R10: Menu group id (see config.vhd) of the menu item that is responsible
;       for triggering PREP_LOAD_IMAGE
; Output:
;   R8: 0=OK, error code otherwise
;   R9: image type if R8=0, otherwise 0 or optional ptr to error msg string
; PCE: a HuCard fits the HuCard memory of the core, which the core reports
; (PCE_HUCARD_MAX, V1.0: one Shell for both boards): 2.5 MB in the SDRAM of
; R6 (P2: Street Fighter II has 2.5 MB, the largest HuCard), 512 KB of BRAM
; on R3; a file with the 512 byte header of a copier (that the core skips,
; as the MiSTer core) may be 512 bytes longer: up to the limit + 512 bytes
; exactly, because the core finds the header by the odd 512 bytes of the
; size and the SF2 mapper by the size of 2.5 MB. Empty files are rejected. P2B: a backup RAM file
; (the context of mounting) has exactly 2048 bytes, the size of the backup
; RAM: the core copies it from and to the first 2048 bytes of the mount buffer.
; P3: on the menu line of the MB128 file (R10) exactly 131072 bytes instead;
; any other R10 (also 0: VD_NEXT_DISK) means the backup RAM line.
; CD1 (PCE_CD): on the line CD-ROM, CD_MOUNT (pce_cd.asm) parses the .cue and
; loads the System Card itself: R8 = 0xFFFF tells LOAD_IMAGE that the load is
; done (shell.asm, M2M-UPSTREAM handled-load), or R8 = 1 and R9 = its message.
; An accepted HuCard or SuperGrafx card turns the CD-ROM off (CD_OFF).
PREP_LOAD_IMAGE INCRB

                CMP     CTX_MOUNT_DISKIMG, R9   ; backup RAM file?
                RBRA    _PLI_BRAM, Z
                CMP     CTX_LOAD_ROM, R9
                RBRA    _PLI_OK, !Z
#ifdef PCE_CD
                CMP     PCE_OPTM_G_CDROM, R10   ; CD1: a disc?
                RBRA    _PLI_HUCARD, !Z
                RSUB    CD_MOUNT, 1             ; R8: 0xFFFF or 1, R9: message
                RBRA    _PLI_RET, 1
#endif
_PLI_HUCARD     MOVE    R8, R0
                ADD     FAT32$FDH_SIZE_LO, R0
                MOVE    @R0, R0                 ; R0: size, low word
                MOVE    R8, R1
                ADD     FAT32$FDH_SIZE_HI, R1
                MOVE    @R1, R1                 ; R1: size, high word
                CMP     0, R1                   ; empty file?
                RBRA    _PLI_LIMIT, !Z
                CMP     0, R0
                RBRA    _PLI_EMPTY, Z
_PLI_LIMIT      RSUB    PCE_HUCARD_MAX, 1       ; R8: the limit (high word)
                CMP     R8, R1                  ; size <= the limit?
                RBRA    _PLI_HOK, N             ; high word below the limit
                RBRA    _PLI_BIG, !Z            ; high word above the limit
                CMP     0, R0                   ; exactly the limit
                RBRA    _PLI_HOK, Z
                CMP     PCE_HDR_LO, R0          ; exactly the limit + header
                RBRA    _PLI_HOK, Z

_PLI_BIG        MOVE    PCE_S_TOO_BIG, R9       ; the text of the board
                CMP     PCE_MAX_HI, R8          ; not the 2.5 MB of R6: R3
                RBRA    _PLI_BIG1, Z
                MOVE    PCE_S_TOO_BIG_R3, R9
_PLI_BIG1       MOVE    1, R8
                RBRA    _PLI_RET, 1
_PLI_EMPTY      MOVE    1, R8
                MOVE    PCE_S_EMPTY, R9
                RBRA    _PLI_RET, 1

_PLI_BRAM       CMP     PCE_OPTM_G_MB128_FILE, R10
                RBRA    _PLI_MB128, Z
                MOVE    R8, R1
                ADD     FAT32$FDH_SIZE_HI, R1
                CMP     0, @R1                  ; high word of the size: 0
                RBRA    _PLI_BSIZE, !Z
                MOVE    R8, R0
                ADD     FAT32$FDH_SIZE_LO, R0
                CMP     PCE_BRAM_SIZE, @R0      ; low word: 2048
                RBRA    _PLI_OK, Z
_PLI_BSIZE      MOVE    1, R8
                MOVE    PCE_S_BRAM_SIZE, R9
                RBRA    _PLI_RET, 1

_PLI_MB128      MOVE    R8, R1                  ; P3: the MB128 file
                ADD     FAT32$FDH_SIZE_HI, R1
                CMP     PCE_MB128_HI, @R1       ; high word of the size: 2
                RBRA    _PLI_MSIZE, !Z
                MOVE    R8, R0
                ADD     FAT32$FDH_SIZE_LO, R0
                CMP     0, @R0                  ; low word: 0
                RBRA    _PLI_OK, Z
_PLI_MSIZE      MOVE    1, R8
                MOVE    PCE_S_MB128_SIZE, R9
                RBRA    _PLI_RET, 1

_PLI_HOK
#ifdef PCE_CD
                RSUB    CD_OFF, 1               ; CD1: a HuCard, no CD-ROM
#endif
_PLI_OK         XOR     R8, R8                  ; OK, image type 0
                XOR     R9, R9
_PLI_RET        DECRB
                RET

; PCE_HUCARD_MAX: R8 = the HuCard memory of the core, the high word of the
; size of the largest HuCard without a header (the read-only device
; PCE_HCMAX_DEV, C_DEV_PCE_HCMAX of globals.vhd; mega65.vhd: 0x0028 = 2.5 MB
; in the SDRAM of R6, 0x0008 = 512 KB of BRAM on R3). V1.0. The other
; registers and the device selection unchanged.
PCE_HUCARD_MAX  INCRB
                SUB     2, SP                   ; the device selection of the
                MOVE    SP, R8                  ; caller
                RSUB    SAVE_DEVSEL, 1
                MOVE    M2M$RAMROM_DEV, R0
                MOVE    PCE_HCMAX_DEV, @R0
                MOVE    M2M$RAMROM_4KWIN, R0
                MOVE    0, @R0
                MOVE    M2M$RAMROM_DATA, R0
                MOVE    @R0, R1                 ; R1: the high word
                MOVE    SP, R8
                RSUB    RESTORE_DEVSEL, 1
                ADD     2, SP
                MOVE    R1, R8
                DECRB
                RET

; UNLOAD_CRTROM callback function:
;
; Called by the Shell when the user presses Space on the menu line of a
; manually loadable CRT/ROM that is loaded (HANDLE_MOUNTING in shell.asm).
; The core decides what Space means there.
;
; PCE: Space on a loaded HuCard ejects it (CRTROM_M_UNLD sets the CSR
; status "idle", pce_load.vhd then ejects the HuCard: the core restarts
; without one and only the background color is left).
;
; CD1 (PCE_CD): Space on the line CD-ROM ejects the disc (CD_EJECTL): the
; System Card keeps running and sees an empty drive, the line shows <Load>.
;
; Input:  R8: CRT/ROM id (the first OPTM_G_LOAD_ROM line in config.vhd is 0)
; Output: Carry=1: Space is handled; Carry=0: Space works like Return
;         R8, R9: unchanged
UNLOAD_CRTROM
#ifdef PCE_CD
                CMP     PCE_CR_CD, R8
                RBRA    _UC_CD, Z
#endif
                RSUB    CRTROM_M_UNLD, 1
#ifdef PCE_CD
                RBRA    _UC_RET, 1
_UC_CD          RSUB    CD_EJECTL, 1
#endif
_UC_RET         OR      0x0004, SR              ; Carry = 1
                RET

; ----------------------------------------------------------------------------
; Core specific callback functions: Custom tasks
; ----------------------------------------------------------------------------

; PREP_START callback function:
;
; Called right before the core is being started. At this point, the core
; is ready to run, settings are loaded (if the core uses settings) and the
; core is still held in reset (if RESET_KEEP is on). So at this point in time,
; you can execute tasks that change the run-state of the core.
;
; Input: None
; Output:
;   R8: 0=OK, else pointer to string with error message
;   R9: 0=OK, else error code
; PCE: apply the saved HDMI Filter selection (from C16-MEGA65 V2.1): the
; framework has loaded its default into the ascal polyphase RAM and
; HELP_MENU_INIT the saved settings into M2M$CFM_DATA; the default in
; config.vhd is Scanlines, the same pair as the framework default.
; P2B: then mount the backup RAM file /pce/bram.sav (PCE_BRAM_AUTO) in an
; invisible menu session, as if the user had picked it in the menu. Whatever
; the result, the core starts: without the file the backup RAM is not saved.
; P3: the same for the MB128 file /pce/mb128.sav (drive 1), in a second session.
PREP_START      INCRB
#ifdef PCE_CD
                RSUB    CD_INIT, 1              ; CD1: no CD mode, no disc
#endif
                RSUB    LOAD_HDMI_FILTER, 1
                MOVE    PCE_BRAM_AUTO, R8       ; R8: routine of the session
                XOR     R9, R9                  ; R9: its argument: drive 0
                RSUB    SC$SESSION, 1
                MOVE    PCE_BRAM_AUTO, R8
                MOVE    1, R9                   ; drive 1: the MB128 file
                RSUB    SC$SESSION, 1
                XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET

; PCE_BRAM_AUTO: mount the backup RAM file /pce/bram.sav (P2B) or, with
; R8 = 1, the MB128 file /pce/mb128.sav as drive 1 (P3, PCE_AUTO_TAB)
;
; Runs once at the start inside the invisible menu session of PREP_START
; (SC$SESSION): HANDLE_MOUNTING mounts the file as drive 0 just as if the
; user had picked it on the menu line Backup RAM (preselected file,
; HM_PRESELECT, like VD_NEXT_DISK in vdrives.asm), and the line shows it as
; mounted. Without an SD card, without the file or with a file of another
; size nothing happens and nothing is shown: the backup RAM works as in P2,
; only it is not saved, until the user picks a file in the menu.
;
; The checks below keep HANDLE_MOUNTING away from its error windows, which
; wait for a key (a failed mount of the SD card, a rejected file), and from
; its FATAL error for a preselected file that cannot be opened.
;
; The name in the menu line is the preselected name bram.sav, so the folder
; /pce becomes the active directory of HANDLE_DEV first (FAT32 FILE_OPEN
; keeps the active directory, also for a path).
;
; HANDLE_MOUNTING checks the file once more: LOAD_IMAGE calls PREP_LOAD_IMAGE
; with SF_CONTEXT_DATA as R10, the menu group that only the menu sets (for a
; pick, OPTM_CB_SEL). In this session it would be 0, no group, and
; PREP_LOAD_IMAGE applies the 2048-byte rule of the backup RAM to every group
; but the MB128 file's (24), so the MB128 file failed (V1.0 RC main-ff47d907
; on hardware: "A backup RAM file has exactly 2048 bytes." at every start).
; So the menu group of the drive is set around the call, as the menu does,
; and the old value restored.
;
; Input:  R8: the drive (the argument of SC$SESSION): 0 bram.sav, 1 mb128.sav
; Output: R8: 0 = mounted, 1 = no SD card, 2 = no usable file /pce/bram.sav,
;             3 = HANDLE_MOUNTING did not mount it
;         R9 .. R12: not preserved (SC$IN_SESSION restores them)
PCE_BRAM_AUTO   INCRB
                MOVE    R8, R7                  ; R7: the drive
                MOVE    R8, R5
                ADD     R8, R5
                ADD     PCE_AUTO_TAB, R5        ; R5: its file name and menu group
                MOVE    1, R6                   ; R6: status: no SD card

                ; the SD card of HANDLE_DEV, as in HANDLE_MOUNTING: after a
                ; change of the card it needs a new mount
                MOVE    SD_CHANGED, R0
                CMP     0, @R0
                RBRA    _PBA_MNT, Z
                MOVE    0, @R0
                MOVE    HANDLE_DEV, R0
                MOVE    0, @R0
                RSUB    FB_RE_INIT, 1
_PBA_MNT        MOVE    HANDLE_DEV, R8
                CMP     0, @R8                  ; SD card mounted already?
                RBRA    _PBA_CD, !Z             ; yes
                RSUB    WAIT_FOR_SD, 1          ; (done by HELP_MENU_INIT)
                MOVE    1, R9                   ; partition 1
                SYSCALL(f32_mnt_sd, 1)
                MOVE    VD_SDGEN, R0            ; a new mount of the card
                ADD     1, @R0
                CMP     0, R9                   ; R9: error code, 0 = OK
                RBRA    _PBA_CD, Z
                MOVE    HANDLE_DEV, R0          ; failed: not mounted
                MOVE    0, @R0
                RBRA    _PBA_RET, 1

                ; /pce/bram.sav with exactly 2048 bytes?
_PBA_CD         MOVE    2, R6                   ; R6: status: no usable file
                MOVE    HANDLE_DEV, R8
                MOVE    PCE_BRAM_DIR, R9
                XOR     R10, R10                ; separator: /
                SYSCALL(f32_cd, 1)              ; R9: error code, 0 = OK
                CMP     0, R9
                RBRA    _PBA_RET, !Z
                MOVE    HANDLE_DEV, R8
                MOVE    _DIRBR_FH, R9           ; the scratch file handle
                MOVE    @R5, R10                ; the name (as LOAD_IMAGE)
                XOR     R11, R11
                SYSCALL(f32_fopen, 1)           ; R10: error code, 0 = OK
                CMP     0, R10
                RBRA    _PBA_RET, !Z
                MOVE    R9, R8                  ; R8: file handle
                MOVE    CTX_MOUNT_DISKIMG, R9   ; R9: context
                MOVE    R5, R10
                ADD     1, R10
                MOVE    @R10, R10               ; R10: menu group
                RSUB    PREP_LOAD_IMAGE, 1
                CMP     0, R8
                RBRA    _PBA_RET, !Z

                ; mount it like a file picked in the file browser
                MOVE    3, R6                   ; R6: status: not mounted
                MOVE    HM_PRESELECT, R0
                MOVE    @R5, @R0
                MOVE    SF_CONTEXT_DATA, R1     ; the menu group of the line, as the
                MOVE    @R1, R2                 ; menu sets it (OPTM_CB_SEL): LOAD_IMAGE
                MOVE    R5, R3                  ; checks the file again with it
                ADD     1, R3                   ; (R10 of PREP_LOAD_IMAGE)
                MOVE    @R3, @R1
                MOVE    R7, R8                  ; R8: the drive
                XOR     R9, R9                  ; R9: no Space
                XOR     R10, R10                ; R10: virtual drive mode
                RSUB    HANDLE_MOUNTING, 1
                MOVE    R2, @R1                 ; SF_CONTEXT_DATA as before
                MOVE    0, @R0                  ; the preselection is used up
                MOVE    R7, R8
                RSUB    VD_MOUNTED, 1           ; Carry = 1: the drive is mounted
                RBRA    _PBA_RET, !C

                ; select the menu line and set its menu bit, as the menu does
                ; for a mount by the user
                RSUB    VD_MENGRP, 1            ; R9: menu index of the drive
                RBRA    _PBA_RET, !C
                MOVE    R9, R8
                MOVE    1, R9
                RSUB    M2M$FORCE_MENU, 1
                XOR     R6, R6                  ; R6: status: mounted

_PBA_RET        MOVE    R6, R8
                DECRB
                RET


; HANDLE_CORE_IO callback function:
;
; Called from HANDLE_IO in every iteration of the main loop and of all
; blocking wait loops (see shell.asm). CD1 (PCE_CD): the CD-ROM drive
; (CD_SERVICE of pce_cd.asm), first and as before. P3B: then the CSR to the
; register of the
; stick test screen (PT_CORE_IO of the padkit file stick_test.asm, it keeps
; every register): the core gives the PC Engine the sticks of a port only
; while the joystick bit of that port is on, as the framework does with the
; lines (it never gates the paddle pins, where buttons 2 and 3 are).
;
; Input/Output: none; all registers are preserved
HANDLE_CORE_IO  SYSCALL(enter, 1)
#ifdef PCE_CD
                RSUB    CD_SERVICE, 1           ; CD1: the CD-ROM drive (pce_cd.asm)
#endif
                RSUB    PT_CORE_IO, 1           ; P3B: the sticks (pce_controls.asm)
                SYSCALL(leave, 1)
                RET

; OSM_SEL_POST callback function:
;
; Called each time the user selects something in the on-screen-menu (OSM),
; and while the OSM is still visible. This means, that this callback function
; is called on each press of one of the valid selection keys with the
; exception that pressing a selection key while hovering over a submenu entry
; or exit point does not call this function. All the functionality and
; semantics associated with a certain menu item is already handled by the
; framework when OSM_SELECTED is called, so you are not able to change the
; basic semantics but you are able to add core specific additional
; "intelligent" semantics and behaviors.
;
; Input:
;   R8: selected menu group (as defined in config.vhd)
;   R9: selected item within menu group
;       in case of single selected items: 0=not selected, 1=selected
;   R10: OPTM_KEY_SELECT (by default means "Return") or
;        OPTM_KEY_SELALT (by default means "Space")
; Output:
;   R8: 0=OK, else pointer to string with error message
;   R9: 0=OK, else error code
OSM_SEL_POST    INCRB
                CMP     PCE_OPTM_G_PAD_TEST, R8         ; P3B: Test the sticks
                RBRA    _OSM_SEL_PADT, Z
                CMP     PCE_OPTM_G_DEF_STICKS, R8       ; P3B: Default sticks
                RBRA    _OSM_SEL_DSTK, Z
                CMP     PCE_OPTM_G_DEF_KEYS, R8         ; P3B: Default keys
                RBRA    _OSM_SEL_DKEY, Z
                CMP     PCE_OPTM_G_HDMI_FILTER, R8      ; HDMI Filter changed:
                RBRA    _OSM_SEL_PST_R, !Z              ; new coefficients, no
                RSUB    LOAD_HDMI_FILTER, 1             ; reset
                RBRA    _OSM_SEL_PST_R, 1

                ; P3B: Test the sticks is an action, not a setting: the line
                ; is cleared at once (never shown or saved as selected), the
                ; KEYS block gets the keys of the 6-button protocol of the
                ; moment (PCE_PT_KEYS), then the stick test screen runs until
                ; Run/Stop or Help (PT_RUN of the padkit file stick_test.asm),
                ; which draws the menu again when it ends
_OSM_SEL_PADT   MOVE    PCE_OSM_PAD_TEST, R8
                XOR     R9, R9
                RSUB    M2M$FORCE_MENU, 1
                RSUB    PCE_PT_KEYS, 1
                RSUB    PT_RUN, 1
                RBRA    _OSM_SEL_PST_R, 1

                ; P3B: Default sticks and Default keys are actions too: the
                ; line is cleared at once, then the lists of the submenu go
                ; back to their defaults (PCE_DEFAULTS; Default sticks also
                ; turns Turbo Tap and Flip joystick ports off) and the submenu
                ; is drawn again, so that each "%s" shows the new selection.
                ; The menu stays open (OPTM_RUN draws the cursor again); the
                ; settings file gets the change when the menu closes.
_OSM_SEL_DSTK   MOVE    PCE_OSM_DEF_STICKS, R8
                XOR     R9, R9
                RSUB    M2M$FORCE_MENU, 1
                MOVE    PCE_OSM_TURBOTAP, R8            ; R9 = 0: off
                RSUB    M2M$FORCE_MENU, 1
                MOVE    PCE_OSM_FLIP_JOYS, R8
                RSUB    M2M$FORCE_MENU, 1
                MOVE    PCE_DEF_STICKS, R8              ; the stick types, the
                MOVE    PCE_DEF_STICKS_N, R9            ; button lists and the
                RBRA    _OSM_SEL_DEF, 1                 ; 6-button pad
_OSM_SEL_DKEY   MOVE    PCE_OSM_DEF_KEYS, R8
                XOR     R9, R9
                RSUB    M2M$FORCE_MENU, 1
                MOVE    PCE_KEYLISTS, R8                ; the eight Keys lists
                MOVE    PT_KEYCOUNT, R9
_OSM_SEL_DEF    RSUB    PCE_DEFAULTS, 1
                RSUB    OPTM_SHOW, 1

_OSM_SEL_PST_R  XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET

; OSM_SEL_PRE callback function:
;
; Identical to the OSM_SEL_POST callback function (see above) but it is being
; called before the functionality and semantics associated with a certain
; menu item has been handled by the framework.
OSM_SEL_PRE     INCRB
                XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET

; ----------------------------------------------------------------------------
; Core specific callback functions: Custom messages
; ----------------------------------------------------------------------------

; CUSTOM_MSG callback function:
;
; Called in various situations where the Shell needs to output a message
; to the end user. The situations and contexts are described in sysdef.asm
;
; Input:
;   R8: Situation (CMSG_* constants in sysdef.asm)
;   R9: Context   (CTX_* constants in sysdef.asm)
; Output:
;   R8: 0=no custom message available, otherwise pointer to string

CUSTOM_MSG      XOR     R8, R8                  ; no custom messages
                RET

; ----------------------------------------------------------------------------
; Core specific callback functions: Keyboard shortcuts
; ----------------------------------------------------------------------------

; The SC_KEY callback lives in its own file so that a testbed can include it
#include "shortcuts_pce.asm"

; ----------------------------------------------------------------------------
; Core specific constants and strings
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; HDMI Filter (from C64MEGA65)
; ----------------------------------------------------------------------------

; LOAD_HDMI_FILTER: Read the saved HDMI Filter selection from M2M$CFM_DATA
; and configure ascal accordingly. Called from PREP_START (boot) and
; OSM_SEL_POST (runtime). Eight options, single-select: exactly one of the
; PCE_OSM_HDMI_FLT_* bits is set at any time -- OPTM_G_STDSEL in config.vhd
; guarantees a default ("Scanlines") if the saved SD config file is missing
; or empty.
;
; Two execution shapes, both encoded in HDMI_FLT_TABLE rows
; (OSM_bit, ASCAL_MODE_word, H_label, V_label):
;
;   * Native modes (No Filter / Sharp Bilinear / Bicubic) -> write the
;                  matching mode word (NEAREST / SBILINEAR / BICUBIC) to
;                  M2M$ASCAL_MODE. The H/V labels are 0 sentinels: we skip
;                  the polyphase RAM write entirely and let ascal run its
;                  built-in scaler datapath.
;   * Polyphase modes (Smooth / Lanczos / Scanlines / CRT (S-Video) /
;                  CRT (Composite)) -> write POLYPHASE then push the
;                  (H_label, V_label) pair into the ascal polyphase RAM
;                  via M2M$LOAD_POLYPHASE.
;
; This routine assumes ASCAL_USAGE=1 (AUSE_CUSTOM) in config.vhd, which
; tells ASCAL_INIT to clear M2M$CSR bit 11 and leave M2M$ASCAL_MODE
; writable. If a future core sets ASCAL_USAGE back to 2 (AUSE_AUTO), the
; mode writes below silently no-op.
;
; Input:  None
; Output: R8 = 0, R9 = 0 on success
LOAD_HDMI_FILTER INCRB
                MOVE    HDMI_FLT_TABLE, R0
                MOVE    8, R1                   ; option count

_LHF_LOOP       MOVE    @R0++, R8               ; R8 = OSM bit for this option
                RSUB    M2M$GET_SETTING, 1
                CMP     1, R9                   ; selected?
                RBRA    _LHF_FOUND, Z           ; yes -> apply this row
                ADD     4, R0                   ; no -> skip MODE, H, V, HSRC
                SUB     1, R1
                RBRA    _LHF_LOOP, !Z

                ; Defensive fallback: no bit set. Force Scanlines preset
                ; (polyphase mode + Lanczos2_12 / Scan_Br_110_80).
                MOVE    M2M$ASCAL_MODE, R2
                MOVE    M2M$ASCAL_POLYPHASE, @R2
                MOVE    LANCZOS2_12,    R8
                MOVE    SCAN_BR_110_80, R9
                RSUB    M2M$LOAD_POLYPHASE, 1
                RBRA    _LHF_RET, 1

_LHF_FOUND      MOVE    @R0++, R3               ; R3 = ASCAL_MODE word
                MOVE    M2M$ASCAL_MODE, R2
                MOVE    R3, @R2                 ; write mode register
                MOVE    @R0++, R8               ; R8 = H label (0 = sentinel)
                MOVE    @R0++, R9               ; R9 = V label (0 = sentinel)
                MOVE    R9, R5                  ; R9 is reused below, keep V
                MOVE    @R0,   R4               ; R4 = HSRC (0 = H is in ROM)
                ; HSRC is checked first: on a BRAM row the H column is unused
                ; and holds 0, which would otherwise look like the native-mode
                ; sentinel and skip the polyphase write altogether.
                CMP     0, R4                   ; H in the video-filter BRAM?
                RBRA    _LHF_BRAM, !Z           ; yes -> stream it into ascal
                CMP     0, R8                   ; native-mode sentinel?
                RBRA    _LHF_RET, Z             ; yes -> done, no RAM write
                RBRA    _LHF_GO, 1              ; no -> H and V are ROM pointers

                ; H lives in the video-filter BRAM: stream it into the ascal
                ; polyphase RAM. This runs once per filter selection and is not
                ; performance critical, so it copies word by word rather than
                ; buffering a blob in QNICE RAM, which would cost 256 words of
                ; a RAM budget that has far less slack than it looks.
_LHF_BRAM       SUB     1, R4                   ; R4 = BRAM slot
                MOVE    R4, R8
                MOVE    M2M$ASCAL_PP_HORIZ, R9
                RSUB    _LHF_STREAM, 1          ; H half -> ascal
                CMP     PCE_FLT_SAME, R5        ; V = the same blob as H?
                RBRA    _LHF_BRAM_V, !Z         ; no -> V is a ROM pointer
                MOVE    R4, R8                  ; yes -> stream the same slot
                MOVE    M2M$ASCAL_PP_VERT, R9
                RSUB    _LHF_STREAM, 1
                RBRA    _LHF_RET, 1

                ; V still lives in the Shell ROM: copy it the framework way.
                ; R0 holds the table pointer, so use R6 for the device register.
_LHF_BRAM_V     MOVE    M2M$RAMROM_DEV, R6
                MOVE    M2M$ASCAL_PPHASE, @R6
                MOVE    M2M$RAMROM_4KWIN, R6
                MOVE    0, @R6
                MOVE    R5, R8                  ; R8 = V pointer (Shell ROM)
                MOVE    M2M$RAMROM_DATA, R9
                ADD     M2M$ASCAL_PP_VERT, R9
                MOVE    ASCAL_FILTER_LEN, R10
                SYSCALL(memcpy, 1)
                RBRA    _LHF_RET, 1

_LHF_GO         RSUB    M2M$LOAD_POLYPHASE, 1

_LHF_RET        XOR     R8, R8
                XOR     R9, R9
                DECRB
                RET

; _LHF_STREAM Copy one 256-word coefficient blob from the video-filter BRAM
;             (C_DEV_VFILTERS) straight into the ascal polyphase RAM, one
;             word at a time, flipping the QNICE device select between the two.
;
;             M2M$LOAD_POLYPHASE cannot do this for us: it takes ordinary
;             memory pointers and claims the 4K window for the ascal device
;             itself, and only one device can be selected at a time. The blob
;             sits at slot * 0x100 inside window 0, matching the layout in
;             ../vhdl/video_filters.vhd and the generator in make_rom.sh.
;
;             M2M$RAMROM_4KWIN is a single global register, not per device, so
;             it is set once; only the device select alternates in the loop.
;
; Input:  R8 = BRAM slot (0 .. 2)
;         R9 = ascal offset (M2M$ASCAL_PP_HORIZ or M2M$ASCAL_PP_VERT)
; Output: -   (enter/leave preserve R8..R12 for the caller)
_LHF_STREAM     SYSCALL(enter, 1)

                MOVE    M2M$RAMROM_4KWIN, R0    ; both devices use window 0
                MOVE    0, @R0
                MOVE    M2M$RAMROM_DEV, R0      ; R0 = device select register

                MOVE    R8, R1                  ; R1 = source pointer
                SHL     8, R1                   ; slot * 0x100
                ADD     M2M$RAMROM_DATA, R1
                MOVE    M2M$RAMROM_DATA, R2     ; R2 = destination pointer
                ADD     R9, R2
                MOVE    ASCAL_FILTER_LEN, R3    ; R3 = words to go

_LHF_STRM_L     MOVE    VFILTERS_DEV, @R0       ; select the filter BRAM
                MOVE    @R1++, R5               ; read one coefficient
                MOVE    M2M$ASCAL_PPHASE, @R0   ; select the ascal polyphase RAM
                MOVE    R5, @R2++               ; write it
                SUB     1, R3
                RBRA    _LHF_STRM_L, !Z

                SYSCALL(leave, 1)
                RET

; Filter table: (OSM_bit, ASCAL_MODE_word, H_label, V_label) per option, in
; OPTM_ITEMS display order. The first three rows use ascal native modes
; (NEAREST / SBILINEAR / BICUBIC); their H and V are 0 sentinels so the
; dispatcher skips the polyphase RAM write for them. The remaining five
; rows all select polyphase (mode 100) and provide real coefficient table
; labels.
;
; See M2M/video_filters/README.md for per-blob perceptual notes and
; CORE/vhdl/config.vhd for the OPTM_ITEMS / OPTM_GROUPS structure.
HDMI_FLT_TABLE  .DW PCE_OSM_HDMI_FLT_NO_FILTER,     M2M$ASCAL_NEAREST,   0,                   0,                PCE_FLT_ROM
                .DW PCE_OSM_HDMI_FLT_SHARP,         M2M$ASCAL_SBILINEAR, 0,                   0,                PCE_FLT_ROM
                .DW PCE_OSM_HDMI_FLT_BICUBIC,       M2M$ASCAL_BICUBIC,   0,                   0,                PCE_FLT_ROM
                .DW PCE_OSM_HDMI_FLT_SMOOTH,        M2M$ASCAL_POLYPHASE, 0,                   PCE_FLT_SAME,     PCE_FLT_GS_SHARP
                .DW PCE_OSM_HDMI_FLT_LANCZOS,       M2M$ASCAL_POLYPHASE, LANCZOS2_12,         LANCZOS2_12,      PCE_FLT_ROM
                .DW PCE_OSM_HDMI_FLT_SCANLINES,     M2M$ASCAL_POLYPHASE, LANCZOS2_12,         SCAN_BR_110_80,   PCE_FLT_ROM

                ; As long as we are not supporting the full filter and
                ; post-processing chain of MiSTer:
                ;
                ; Both CRT rows reuse SCAN_BR_110_80 as the V file (same as
                ; Scanlines mode). CRT_Sim_*_V is a deep ~40% mid-phase plateau
                ; designed to be combined with the MiSTer gamma LUT + shadow mask;
                ; M2M V2.1 supports neither, so standalone the plateau crushes
                ; bright content into a dark band. The Composite vs S-Video
                ; character lives entirely in the H file (Composite has heavy
                ; horizontal blur, S-Video has mild softening), so swapping only
                ; the V file preserves the perceptual distinction while restoring
                ; near-unity mean brightness.
                .DW PCE_OSM_HDMI_FLT_CRT_SVIDEO,    M2M$ASCAL_POLYPHASE, 0,                   SCAN_BR_110_80,   PCE_FLT_CRT_SVID
                .DW PCE_OSM_HDMI_FLT_CRT_COMPOSITE, M2M$ASCAL_POLYPHASE, 0,                   SCAN_BR_110_80,   PCE_FLT_CRT_COMP

; Coefficient blob sources for the 5 polyphase options.
;
; LANCZOS2_12 and SCAN_BR_110_80 stay in the Shell ROM: they are linked via the
; M2M framework file M2M/rom/filters.asm (included from M2M/rom/shell.asm) and
; M2M/rom/gencfg.asm calls LOAD_ASCAL_FLT for them at boot.
;
; The three other blobs live in the video-filter BRAM
; (../vhdl/video_filters.vhd, generated as ../vhdl/video_filters.rom by
; make_rom.sh). Their HSRC values below are slot + 1, because 0 means that
; the H column is an ordinary memory pointer.
PCE_FLT_ROM         .EQU 0x0000     ; H column is a memory pointer (or 0 = native)
PCE_FLT_GS_SHARP    .EQU 0x0001     ; BRAM slot 0: GS_Sharpness_050
PCE_FLT_CRT_COMP    .EQU 0x0002     ; BRAM slot 1: CRT_Sim_Composite_H
PCE_FLT_CRT_SVID    .EQU 0x0003     ; BRAM slot 2: CRT_Sim_SVideo_H
PCE_FLT_SAME        .EQU 0xFFFF     ; V column: use the same staged blob as H
VFILTERS_DEV        .EQU 0x010B     ; C_DEV_VFILTERS in ../vhdl/globals.vhd


; auto-generated file that constains the menu indexes from mega65.vhd
#include "osm_const.asm"

; CRT/ROM ids: the order of C_CRTROMS_MAN in globals.vhd and of the
; OPTM_G_LOAD_ROM lines in config.vhd
PCE_CR_HUCARD   .EQU    0
PCE_CR_SGX      .EQU    1
#ifdef PCE_CD
PCE_CR_CD       .EQU    2                       ; CD1: the line CD-ROM (CD_CRID)
#endif

; the largest HuCard file: the limit of the core (PCE_HUCARD_MAX: 2.5 MB on
; R6, high word 0x28, low word 0; 512 KB on R3, high word 0x08), or the
; limit + the 512 byte header of a copier. PCE_MAX_HI: the limit of R6 (the
; text of PCE_S_TOO_BIG; any other limit gets PCE_S_TOO_BIG_R3)
PCE_MAX_HI      .EQU    0x0028
PCE_HDR_LO      .EQU    0x0200
PCE_HCMAX_DEV   .EQU    0x0109                  ; C_DEV_PCE_HCMAX of globals.vhd

PCE_EXT_PCE     .ASCII_W ".PCE"
PCE_EXT_BIN     .ASCII_W ".BIN"
PCE_EXT_SGX     .ASCII_W ".SGX"
PCE_EXT_SAV     .ASCII_W ".SAV"
#ifdef PCE_CD
PCE_EXT_CUE     .ASCII_W ".CUE"
#endif

PCE_S_TOO_BIG   .ASCII_W "\n\nThe file is too big: a\nHuCard has up to 2.5 MB.\n"
PCE_S_TOO_BIG_R3 .ASCII_W "\n\nThe file is too big: on a\nMEGA65 R3, a HuCard has\nup to 512 KB.\n"
PCE_S_EMPTY     .ASCII_W "\n\nThe file is empty.\n"
PCE_S_BRAM_SIZE .ASCII_W "\n\nA backup RAM file has\nexactly 2048 bytes.\n"
PCE_S_MB128_SIZE .ASCII_W "\n\nAn MB128 file has\nexactly 131072 bytes.\n"

; P2B: the backup RAM file: its size, the file that PREP_START mounts
PCE_BRAM_SIZE   .EQU    0x0800
PCE_BRAM_DIR    .ASCII_W "/pce"
PCE_BRAM_NAME   .ASCII_W "bram.sav"
; P3: the MB128 file: its size (high word 2, low word 0), the file that
; PREP_START mounts as drive 1; PCE_BRAM_AUTO: name and menu group per drive
PCE_MB128_HI    .EQU    0x0002
PCE_MB128_NAME  .ASCII_W "mb128.sav"
PCE_AUTO_TAB    .DW     PCE_BRAM_NAME, PCE_OPTM_G_BRAM
                .DW     PCE_MB128_NAME, PCE_OPTM_G_MB128_FILE

; CD1: the CD-ROM drive (MiSTer pcecd on the Shell) and the System Card (V1.0:
; not built, see PCE_CD)
#ifdef PCE_CD
#include "pce_cd.asm"
#endif

; P3B: the Controls submenu: the stick test screen of padkit, Default sticks,
; Default keys
#include "pce_controls.asm"

; This needs to be the last thing before the "Variables" sections starts
END_OF_ROM      .DW 0

; ----------------------------------------------------------------------------
; Variables: Need to be located in RAM
; ----------------------------------------------------------------------------

#ifdef RELEASE
                .ORG    0x8000                  ; RAM starts at 0x8000
#endif

; M2M shell variables
#include "../../M2M/rom/shell_vars.asm"
#include "../../M2M/rom/shortcuts_vars.asm"

; CD1: the variables of the drive (95 words; its TOC and extent maps are in
; window 1 of cd_link, not in QNICE RAM); V1.0: not built, see PCE_CD
#ifdef PCE_CD
#include "pce_cd_vars.asm"
#endif

; P3B: the variables of the stick test screen (padkit, 73 words) and the Keys
; lists of its KEYS block for the 6-button protocol of the moment
; (PCE_PT_KEYS in pce_controls.asm: PT_KEYCOUNT pairs)
#include "stick_test_vars.asm"
PT_KEYLISTS     .BLOCK  16

; ----------------------------------------------------------------------------
; Heap and Stack: Need to be located in RAM after the variables
; ----------------------------------------------------------------------------

; The On-Screen-Menu uses the heap for several data structures. This heap
; is located before the main system heap in memory.
; You need to deduct MENU_HEAP_SIZE from the actual heap size below.
; Example: If your HEAP_SIZE would be 29999, then you write 29999-5573=24426
; instead, but when doing the sanity check calculations, you use 29999
;
; 5573 words comfortably fit the current menu: 373 items, 26 submenus and a
; 3008-character OPTM_ITEMS string give budget 1 = 22 + 3008 + 4 * 373 = 4522
; words (record header + item string + the groups/stdsel/lines/dependency
; arrays, one word per item each). Budget 2 = (2 * VDRIVES_NUM + submenus +
; CRTROM_MAN_NUM) x OSM width = 32 x 26 = 832 words for the "%s" replacement
; strings and the parking slots of the drives. Peak use is 4522 + 832 = 5354,
; leaving 219 words of headroom (menu_test.py wants 180; V1.0 RC3: "(6-btn)" in
; the Keys lines III-VI, 32 characters more; V1.0: the lines CD-ROM
; and CD fast seek and their CRT/ROM slot are gone, the size stays that of P3B,
; where 190 were left, as in the Lynx core; P3B: the Controls submenu with
; Sticks and Keys, 260 more lines and
; 18 more submenus, took the menu heap from 2320 to 5573 words; with the 89
; words of the stick test variables and 120 more words of stack, see there,
; the file browser heap went from 27888 to 24426 words: (24426 - 259) / 7 =
; 3452 entries instead of 3947; S3: 2304 -> 2320 for the third CRT/ROM line;
; CD1: the lines CD-ROM and CD fast seek, two separators fewer; P3: two
; drives, nine more lines; P2B had a peak of 1887 in 2176 words; see
; LOG_HEAP1/LOG_HEAP2 on the serial console for the live numbers).
; The OPTM_ITEMS string is read through a 4K window of config.vhd, so it must
; stay below 4096 characters (3008 now); pce_menu_check.py checks it.
MENU_HEAP_SIZE  .EQU 5573

#ifndef RELEASE

; heap for storing the sorted structure of the current directory entries
; this needs to be the last variable before the monitor variables as it is
; only defined as "BLOCK 1" to avoid a large amount of null-values in
; the ROM file
HEAP_SIZE       .EQU 1595                       ; 7168 - 5573 = 1595
HEAP            .BLOCK 1

; in RELEASE mode: 27k of heap which leads to a better user experience when
; it comes to folders with a lot of files
#else

HEAP_SIZE       .EQU 24426                      ; 29999 - 5573 = 24426
HEAP            .BLOCK 1

; The monitor variables use 22 words, round to 32 for being safe and subtract
; it from FF00 because this is at the moment the highest address that we
; can use as RAM: 0xFEE0
; Mind the menu: OPTM_RUN and OPTM_SHOW each reserve one stack word per menu
; line (373 lines today), so a much larger menu needs a larger stack.
; V1.0: the stack starts at 0xFEE0 and ends at HEAP + 29999 (HEAP 0x82BA in
; m2m-rom.lis): 1783 words. The browser keeps B_STACK_SIZE (768) at its top;
; while a callback of the menu draws the menu again (a help page, the stick
; test screen, Default sticks, Default keys) OPTM_RUN and OPTM_SHOW hold
; 2 x 374 + 3 = 751 words of the rest, and 262 stay free
; (tests/rom_listing_test.py computes it from the listing and wants at least
; 100). P3B had HEAP 0x8349 (with the variables of the CD drive and of
; LOAD_TIMING), 1640 words of stack and 115 free, as the Lynx core; P3 had a
; total of 30208 and 1520 words of stack, of which the menu of 115 lines held
; 235.

                .ORG    0xFEE0                  ; @TODO: automate calculation
#endif

; STACK_SIZE: Size of the global stack and should be a minimum of 768 words
; after you subtract B_STACK_SIZE.
; B_STACK_SIZE: Size of local stack of the the file- and directory browser. It
; should also have a minimum size of 768 words. If you are not using the
; Shell, then B_STACK_SIZE is not used.
STACK_SIZE      .EQU    1536
B_STACK_SIZE    .EQU    768

#include "../../M2M/rom/main_vars.asm"
