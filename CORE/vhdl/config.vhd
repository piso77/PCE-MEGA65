----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Configuration data for the Shell
--
-- based on VIC20MEGA65 by MJoergen and sy2002 in 2023
-- based on TurboGrafx16_MiSTer by the MiSTer development team (MiSTer-devel/TurboGrafx16_MiSTer)
-- port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity config is
port (
   clk_i       : in std_logic;

   -- bits 27 .. 12:    select configuration data block; called "Selector" hereafter
   -- bits 11 downto 0: address the up to 4k the configuration data
   address_i   : in std_logic_vector(27 downto 0);

   -- config data
   data_o      : out std_logic_vector(15 downto 0)
);
end entity config;

architecture beh of config is

--------------------------------------------------------------------------------------------------------------------
-- String and character constants (specific for the Anikki-16x16 font)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant CHR_LINE_1  : character := character'val(196);
constant CHR_LINE_5  : string := CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1;
constant CHR_LINE_10 : string := CHR_LINE_5 & CHR_LINE_5;
constant CHR_LINE_50 : string := CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10;

--------------------------------------------------------------------------------------------------------------------
-- Welcome and Help Screens (Selectors 0x1000 .. 0x1FFF)
--------------------------------------------------------------------------------------------------------------------

-- define the amount of WHS array elements: between 1 and 16
constant WHS_RECORDS   : natural := 2;

-- define the maximum amount of pages per WHS array element: between 1 and 256
-- (this is necessary because Vivado does not support unconstrained arrays in a record)
constant WHS_MAX_PAGES : natural := 5;

 -- !!! DO NOT TOUCH !!!
constant SEL_WHS           : std_logic_vector(15 downto 0) := x"1000";
type WHS_INDEX_TYPE is array (0 to WHS_MAX_PAGES - 1) of natural;
type WHS_RECORD_TYPE is record
   page_count  : natural;
   page_start  : WHS_INDEX_TYPE;
   page_length : WHS_INDEX_TYPE;
end record;
type WHS_RECORD_ARRAY_TYPE is array (0 to WHS_RECORDS - 1) of WHS_RECORD_TYPE;

-- START YOUR CONFIGURATION BELOW THIS LINE

-- Define all your screens as string constants. They will be synthesized as ROMs.
-- You can name these string constants as you want to, as long as you make them part of the WHS array (see below).
--
-- WHS array position 0 is defined as the "Welcome Screen" as controled by WELCOME_ACTIVE and WELCOME_AT_RESET.
-- If you are not using a Welcome Screen but only Help menu items, then you need to leave WHS array pos. 0 empty.
--
-- WHS array position 1 and onwards is for all the Option Menu items tagged as "Help": The first one in the
-- Options menu is WHS array pos. 1, the second one in the menu is WHS array pos. 2 and so on.
--
-- Maximum 16 WHS array positions: The selector's bits 11 downto 8 select the WHS array position; 0=Welcome Screen
-- That means a maximum of 15 menu items in the Options menu can be tagged as "Help"
-- The selector's bits 7 downto 0 are selecting the page within the WHS array, so maximum 256 pages per Welcome Screen or Help menu item
--
-- Within a selector's address range, address 0 is the beginning of the string itself, while address 0xFFF of the 4k
-- window contains the amount of pages, so each zero-terminated string can be up to 4095 bytes = 4094 characters long.

-- Single source of truth for the core version: used by SCR_WELCOME, HELP_1
-- to HELP_5, CORENAME and CFG_FILE below. Development stages are named P<n>
-- until the first release; the settings file carries the stage, so a new menu
-- layout never meets the file of an older stage. P3B: the Controls submenu (padkit: the
-- sticks and the keys), 375 lines instead of 115: a new file, pcemega65-P3B.cfg.
constant CORE_VERSION : string := "P3B";

-- The OSM of this core is 32 x 28 characters (VGA_DX x VGA_DY in globals.vhd): a help page has at most
-- 26 lines of 30 characters inside the frame.
constant SCR_WELCOME : string :=

   "\n PC Engine for MEGA65 " & CORE_VERSION & "\n\n" &
   " Powered by MiSTer2MEGA65\n\n" &
   " Press Space to continue.";

constant HELP_1 : string :=

   "\n PC Engine for MEGA65 " & CORE_VERSION & "\n" &
   " Powered by MiSTer2MEGA65\n\n" &

   " MiSTer TurboGrafx16 core:\n" &
   " PC Engine and SuperGrafx\n" &
   " HuCards, CD-ROM2 discs\n\n" &

   " Load a HuCard with the menu:\n" &
   " .pce .bin, SuperGrafx .sgx,\n" &
   " up to 2.5 MB. Space on a\n" &
   " loaded HuCard ejects it.\n\n" &

   " Keys of pad 1 (defaults):\n" &
   "  Cursor keys: D-pad\n" &
   "  Space: Select, Return: Run\n" &
   "  X: button I, Z: button II\n" &
   "  6-button pad on (menu, or\n" &
   "  Auto + a 2.5 MB HuCard):\n" &
   "   A S D =  IV  V VI\n" &
   "   Z X C = III II  I\n" &
   " Joystick 1: pad 1, 2: pad 2\n" &
   " (Turbo Tap). Fire: I, B2: II.\n\n" &

   " Cursor right: more (1 of 5)\n" &
   " Space closes the help.";

-- P3B: the Controls submenu (padkit)
constant HELP_2 : string :=

   "\n PC Engine for MEGA65 " & CORE_VERSION & "\n\n" &

   " Menu line Controls:\n" &
   " Sticks: the type of each\n" &
   " stick (default 2 btn C64),\n" &
   " the PC Engine button of its\n" &
   " Fire, B2, B3, Select, Start,\n" &
   " the 6-button pad, Turbo Tap,\n" &
   " Flip joystick ports.\n" &
   " Keys: the key of each button.\n" &
   " The first entry of I and II\n" &
   " follows the 6-button pad:\n" &
   " X and Z, C and X when it is\n" &
   " on. III to VI need it on,\n" &
   " from keys and sticks.\n\n" &

   " Test the sticks: what the\n" &
   " sticks send, live. F1: the\n" &
   " keys. Run/Stop or Help: back.\n" &
   " Default sticks, Default keys:\n" &
   " the submenu to its defaults.\n\n" &

   " Cursor left/right (2 of 5)\n" &
   " Space closes the help.";

constant HELP_3 : string :=

   "\n PC Engine for MEGA65 " & CORE_VERSION & "\n\n" &

   " Backup RAM (2 KB, for all\n" &
   " HuCards): saved into the\n" &
   " file /pce/bram.sav, if it\n" &
   " exists at the start, or\n" &
   " into a 2 KB .sav file that\n" &
   " you pick in the menu: this\n" &
   " restarts the PC Engine.\n\n" &

   " MB128 (menu line MB128):\n" &
   " the same with the 128 KB\n" &
   " file /pce/mb128.sav.\n\n" &

   " Drive LED yellow: saving.\n" &
   " Wait until it is off before\n" &
   " you switch off the MEGA65.\n\n" &

   " Space on the menu line\n" &
   " stops the saving.\n\n" &

   " Cursor left/right (3 of 5)\n" &
   " Space closes the help.";

-- CD1: the CD-ROM page
constant HELP_4 : string :=

   "\n PC Engine for MEGA65 " & CORE_VERSION & "\n\n" &

   " CD-ROM2, Super CD-ROM2: on\n" &
   " the line CD-ROM pick the\n" &
   " .cue of a disc (a Redump\n" &
   " BIN/CUE folder as it is).\n" &
   " The System Card file\n" &
   " /pce/cd_bios.rom (Super\n" &
   " CD-ROM2 3.0, Japan, 256 KB)\n" &
   " loads with it and starts.\n\n" &

   " Data and ADPCM voices play.\n" &
   " No CD music (CD-DA) yet:\n" &
   " games run without it. No\n" &
   " Arcade Card, no US discs.\n\n" &

   " Space on the line ejects\n" &
   " the disc; a HuCard turns\n" &
   " the CD-ROM off. CD fast\n" &
   " seek: shorter seek times.\n\n" &

   " Cursor left/right (4 of 5)\n" &
   " Space closes the help.";

constant HELP_5 : string :=

   "\n PC Engine for MEGA65 " & CORE_VERSION & "\n\n" &

   " When browsing the menu:\n\n" &

   " Help:     Open/close menu\n" &
   " Run/Stop: Leave sub-menu\n" &
   " Settings save on menu close\n\n" &

   " System reset:\n\n" &

   " Press reset shortly to reset\n" &
   " just the PC Engine; hold it\n" &
   " longer than 1.5 s to reset\n" &
   " the MEGA65.\n\n" &

   " Cursor left: back (5 of 5)\n" &
   " Space closes the help.";

-- Concatenate all your Welcome and Help screens into one large string, so that during synthesis one large string ROM can be build.
constant WHS_DATA : string := SCR_WELCOME & HELP_1 & HELP_2 & HELP_3 & HELP_4 & HELP_5;

-- The WHS array needs the start address of each page. As a best practice: Just define some constants, that you can name for example
-- just like you named the string constants and then add _START. Use the 'length attribute of VHDL to add up all previous strings
-- so that the Synthesis tool can calculate the start addresses: Your first string starts at zero, your next one at the address which
-- is equal to the length of the first one, your next one at the address which is equal to the sum of the previous ones, and so on.
constant SCR_WELCOME_START : natural := 0;
constant HELP_1_START      : natural := SCR_WELCOME'length;
constant HELP_2_START      : natural := HELP_1_START + HELP_1'length;
constant HELP_3_START      : natural := HELP_2_START + HELP_2'length;
constant HELP_4_START      : natural := HELP_3_START + HELP_3'length;
constant HELP_5_START      : natural := HELP_4_START + HELP_4'length;

-- Fill the WHS array with page start addresses and the length of each page.
-- Make sure that array element 0 is always your Welcome page. If you don't use a welcome page, fill everything with zeros.
constant WHS : WHS_RECORD_ARRAY_TYPE := (
   --- Welcome Screen
   (page_count    => 1,
    page_start    => (SCR_WELCOME_START,  0, 0, 0, 0),
    page_length   => (SCR_WELCOME'length, 0, 0, 0, 0)),

   --- Help pages
   (page_count    => 5,
    page_start    => (HELP_1_START,  HELP_2_START,  HELP_3_START,  HELP_4_START,  HELP_5_START),
    page_length   => (HELP_1'length, HELP_2'length, HELP_3'length, HELP_4'length, HELP_5'length))
);

--------------------------------------------------------------------------------------------------------------------
-- Set start folder for file browser and specify config file for menu persistence (Selectors 0x0100 and 0x0101)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant SEL_DIR_START     : std_logic_vector(15 downto 0) := x"0100";
constant SEL_CFG_FILE      : std_logic_vector(15 downto 0) := x"0101";

-- START YOUR CONFIGURATION BELOW THIS LINE

constant DIR_START         : string := "/pce";
constant CFG_FILE          : string := "/pce/pcemega65-" & CORE_VERSION & ".cfg";

--------------------------------------------------------------------------------------------------------------------
-- General configuration settings: Reset, Pause, OSD behavior, Ascal, etc. (Selector 0x0110)
--------------------------------------------------------------------------------------------------------------------

constant SEL_GENERAL       : std_logic_vector(15 downto 0) := x"0110";  -- !!! DO NOT TOUCH !!!

-- START YOUR CONFIGURATION BELOW THIS LINE

-- at a minimum, keep the reset line active for this amount of "QNICE loops" (see gencfg.asm).
-- "0" means: deactivate this feature
constant RESET_COUNTER     : natural := 100;

-- put the core in PAUSE state if any OSD opens
constant OPTM_PAUSE        : boolean := true;    -- the core pauses while the menu is open only if "Pause when menu open" is on (status[27])

-- show the welcome screen in general
constant WELCOME_ACTIVE    : boolean := false;

-- shall the welcome screen also be shown after the core is reset?
-- (only relevant if WELCOME_ACTIVE is true)
constant WELCOME_AT_RESET  : boolean := false;

-- keyboard and joystick connection during reset and OSD
constant KEYBOARD_AT_RESET : boolean := false;
constant JOY_1_AT_RESET    : boolean := false;
constant JOY_2_AT_RESET    : boolean := false;

constant KEYBOARD_AT_OSD   : boolean := false;
constant JOY_1_AT_OSD      : boolean := false;
constant JOY_2_AT_OSD      : boolean := false;

-- Avalon Scaler settings (see ascal.vhd, used for HDMI output only)
-- 0=set ascal mode (via QNICE's ascal_mode_o) to the value of the config.vhd constant ASCAL_MODE
-- 1=do nothing, leave ascal mode alone, custom QNICE assembly code can still change it via M2M$ASCAL_MODE
--               and QNICE's CSR will be set to not automatically sync ascal_mode_i
-- 2=keep ascal mode in sync with the QNICE input register ascal_mode_i:
--   use this if you want to control the ascal mode for example via the Options menu
--   where you would wire the output of certain options menu bits with ascal_mode_i
constant ASCAL_USAGE       : natural := 1;   -- the Shell sets the ascal mode per HDMI Filter (LOAD_HDMI_FILTER in m2m-rom.asm)
constant ASCAL_MODE        : natural := 0;   -- see ascal.vhd for the meaning of this value

-- Save on-screen-display settings if the file specified by CFG_FILE exists and if it has
-- the length of OPTM_SIZE bytes. If the first byte of the file has the value 0xFF then it
-- is considered as "default", i.e. the menu items specified by OPTM_G_STDSEL are selected.
-- If the file does not exists, then settings are not saved and OPTM_G_STDSEL always denotes the standard settings.
constant SAVE_SETTINGS     : boolean := true;

-- Delay in ms between the last write request to a virtual drive from the core and the start of the
-- cache flushing (i.e. writing to the SD card). Since every new write from the core invalidates the cache,
-- and therefore leads to a completely new writing of the cache (flushing), this constant prevents thrashing.
-- The default is 2 seconds (2000 ms). Should be reasonable for many systems, but if you have a very fast
-- or very slow system, you might need to change this constant.
--
-- Constraint (@TODO): Currently we have only one constant for all virtual drives, i.e. the delay is
-- the same for all virtual drives. This might be absolutely OK; future will tell. If we need to have
-- more flexibility: vdrives.vhd already supports one delay per virtual drive. All what would need
-- to be done in such a case is: Enhance config.vhd to have more constants plus enhance the initialization
-- routine VD_INIT in vdrives.asm (tagged by @TODO) to store different values in the appropriate registers.
constant VD_ANTI_THRASHING_DELAY : natural := 2000;

-- Amount of bytes saved in one iteration of the background saving (buffer flushing) process
-- Constraint (@TODO): Similar constraint as in VD_ANTI_THRASHING_DELAY: Only one value for all drives.
-- shell.asm and shell_vars.asm already supports distinct values per drive; config.vhd and VD_INIT would
-- needs to be updated in case we would need this feature in future
constant VD_ITERATION_SIZE       : natural := 100;

--------------------------------------------------------------------------------------------------------------------
-- Name and version of the core  (Selector 0x0200)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant SEL_CORENAME      : std_logic_vector(15 downto 0) := x"0200";

-- START YOUR CONFIGURATION BELOW THIS LINE

-- Currently this is only used in the debug console. Use the welcome screen and the
-- help system to display the name and version of your core to the end user
constant CORENAME          : string := "PC Engine for MEGA65 " & CORE_VERSION;

--------------------------------------------------------------------------------------------------------------------
-- "Help" menu / Options menu  (Selectors 0x0300 .. 0x0312): DO NOT TOUCH
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!! Selectors for accessing the menu configuration data
constant SEL_OPTM_ITEMS       : std_logic_vector(15 downto 0) := x"0300";
constant SEL_OPTM_GROUPS      : std_logic_vector(15 downto 0) := x"0301";
constant SEL_OPTM_STDSEL      : std_logic_vector(15 downto 0) := x"0302";
constant SEL_OPTM_LINES       : std_logic_vector(15 downto 0) := x"0303";
constant SEL_OPTM_START       : std_logic_vector(15 downto 0) := x"0304";
constant SEL_OPTM_ICOUNT      : std_logic_vector(15 downto 0) := x"0305";
constant SEL_OPTM_MOUNT_DRV   : std_logic_vector(15 downto 0) := x"0306";
constant SEL_OPTM_SINGLESEL   : std_logic_vector(15 downto 0) := x"0307";
constant SEL_OPTM_MOUNT_STR   : std_logic_vector(15 downto 0) := x"0308";
constant SEL_OPTM_DIMENSIONS  : std_logic_vector(15 downto 0) := x"0309";
constant SEL_OPTM_DEPS        : std_logic_vector(15 downto 0) := x"0313";
constant SEL_OPTM_SAVING_STR  : std_logic_vector(15 downto 0) := x"030A";
constant SEL_OPTM_HELP        : std_logic_vector(15 downto 0) := x"0310";
constant SEL_OPTM_CRTROM      : std_logic_vector(15 downto 0) := x"0311";
constant SEL_OPTM_CRTROM_STR  : std_logic_vector(15 downto 0) := x"0312";

-- !!! DO NOT TOUCH !!! Configuration constants for OPTM_GROUPS (shell.asm and menu.asm expect them to be like this)
constant OPTM_G_TEXT       : integer := 16#00000#;         -- text that cannot be selected
constant OPTM_G_CLOSE      : integer := 16#000FF#;        -- menu items that closes menu
constant OPTM_G_STDSEL     : integer := 16#00100#;        -- item within a group that is selected by default
constant OPTM_G_LINE       : integer := 16#00200#;        -- draw a line at this position
constant OPTM_G_START      : integer := 16#00400#;        -- selector / cursor position after startup (only use once!)
                                                          -- 16#00800# is used in OPTM_G_MOUNT_DRV (OPTM_G_SINGLESEL)
constant OPTM_G_HEADLINE   : integer := 16#01000#;        -- like OPTM_G_TEXT but will be shown in a brigher color
                                                          -- 16#02000# is used in OPTM_G_HELP (plus OPTM_G_SINGLESEL)
                                                          -- 16#04000# is used in OPTM_G_SUBMENU
constant OPTM_G_SINGLESEL  : integer := 16#08000#;        -- single select item
constant OPTM_G_MOUNT_DRV  : integer := 16#08800#;        -- line item means: mount drive; first occurance = drive 0, second = drive 1, ...
constant OPTM_G_HELP       : integer := 16#0A000#;        -- line item means: help screen; first occurance = WHS(1), second = WHS(2), ...
constant OPTM_G_SUBMENU    : integer := 16#0C000#;        -- starts/ends a section that is treated as submenu
constant OPTM_G_LOAD_ROM   : integer := 16#18000#;        -- line item means: load ROM; first occurance = rom 0, second = rom 1, ...

constant OPTM_G_DEPENDENT  : integer := 16#20000000#;      -- dependent line (smart dependencies, see OPTM_DEP below): visible only
                                                           -- while one of the mother-group items in a 4-bit item mask is selected (bit 29)

constant OPTM_GTC          : natural := 30;                -- Amount of significant bits in OPTM_G_* constants (max 30: 2**31 overflows
                                                           -- the integer range expression below); was 17 before the smart-dependencies feature

-- @TODO/REMINDER: If we added in future more configuration constants that are not meant to be saved in the
-- configuration file, such as OPTM_G_MOUNT_DRV and OPTM_G_LOAD_ROM, then we need to make sure that we
-- also extend _ROSMS_4A and _ROSMC_NEXTBIT in options.asm accordingly.
-- Also: Right now OPTM_G_SUBMENU cannot have a "selected" state (and therefore cannot be saved in the config file)
-- and therefore _ROSMS_4A and _ROSMC_NEXTBIT are not yet handling the situation. If we decided to change that in future,
-- we would need to define the right semantics everywhere.

--------------------------------------------------------------------------------------------------------------------
-- "Help" menu / Options menu: START YOUR CONFIGURATION BELOW THIS LINE
--------------------------------------------------------------------------------------------------------------------

-- Strings with which %s will be replaced in case the menu item is of type OPTM_G_MOUNT_DRV
constant OPTM_S_MOUNT      : string := "<Not saved>";       -- no file mounted (P2B: backup RAM, drive 0; P3: MB128, drive 1)
constant OPTM_S_CRTROM     : string := "<Load>";            -- no ROM/CRT loaded, yet
constant OPTM_S_SAVING     : string := "<Saving>";          -- the internal write cache is dirty and not yet written back to the SD card

-- Size of menu and menu items
-- CAUTION: 1. End each line (also the last one) with a \n and make sure empty lines / separator lines are only consisting of a "\n"
--             Do use a lower case \n. If you forget one of them or if you use upper case, you will run into undefined behavior.
--          2. Start each line that contains an actual menu item (multi- or single-select) with a Space character,
--             otherwise you will experience visual glitches.
constant OPTM_SIZE         : natural := 375;  -- amount of items including empty lines:
                                             -- needs to be equal to the number of lines in OPTM_ITEMS and amount of items in OPTM_GROUPS
                                             -- IMPORTANT: If SAVE_SETTINGS is true and OPTM_SIZE changes: Make sure to re-generate and
                                             -- and re-distribute the config file. You can make a new one using M2M/tools/make_config.sh

-- Net size of the Options menu on the screen in characters (excluding the frame, which is hardcoded to two characters)
-- Without submenus: Use OPTM_SIZE as height, otherwise count how large the actually visible main menu is.
constant OPTM_DX           : natural := 24;
constant OPTM_DY           : natural := 24;  -- the main menu: 24 lines (P3B; the Sticks submenu has 19, the Key lists 18)

constant OPTM_ITEMS        : string :=

   " PC Engine for MEGA65\n"      &
   "\n"                           &
   " HuCard:%s\n"                 &  -- HuCard *.pce *.bin (CRT/ROM 0); Space ejects
   " SuperGrafx:%s\n"             &  -- SuperGrafx HuCard *.sgx (CRT/ROM 1); Space ejects
   " CD-ROM:%s\n"                 &  -- CD1: a disc *.cue (CRT/ROM 2) and the System Card; Space ejects the disc
   " Backup RAM:%s\n"             &  -- P2B: the backup RAM file *.sav (drive 0); Space stops saving
   " MB128 file:%s\n"             &  -- P3: the MB128 file *.sav (drive 1); Space stops saving
   "\n"                           &
   " Overscan visible\n"          &  -- 242 lines instead of 231 (upstream "Overscan")
   " Border: Black\n"             &  -- upstream "Border Color: Black"
   " Sprites: No limit\n"         &  -- upstream "Sprites per line: Extra" (no flicker)
   " Colors: Raw RGB\n"           &  -- upstream "Colors: Raw RGB" instead of the original palette
   " Audio Boost: %s\n"           &  -- Master Audio Boost submenu
   " Master Audio Boost\n"        &
   "\n"                           &
   " No\n"                        &
   " 2x\n"                        &
   " 4x\n"                        &
   "\n"                           &
   " Back to main menu\n"         &
   " ROM Data Swap\n"             &  -- bit-reversed HuCard dumps (upstream "ROM Data Swap")
   " Controls\n"                  &  -- P3B: the submenus Sticks and Keys (padkit); was "6-button pad: %s"
   " Controls\n"                  &
   "\n"                           &
   " Sticks\n"                    &  -- the sticks (padkit vhdl/padkit, mega65.vhd), Turbo Tap, Flip
   " Sticks\n"                    &
   "\n"                           &
   " Port 1: %s\n"                &  -- the stick type of port 1 (pad_pkg.vhd STICK_*)
   " Port 1 stick type\n"         &
   "\n"                           &
   " 1 button\n"                  &
   " 2 btn C64\n"                 &
   " 3 btn C64\n"                 &
   " 5 btn C64\n"                 &
   " 2 btn Amiga\n"               &
   " 3 btn Amiga\n"               &
   "\n"                           &
   " Back\n"                      &
   " Port 2: %s\n"                &  -- the stick type of port 2 (pad_pkg.vhd STICK_*)
   " Port 2 stick type\n"         &
   "\n"                           &
   " 1 button\n"                  &
   " 2 btn C64\n"                 &
   " 3 btn C64\n"                 &
   " 5 btn C64\n"                 &
   " 2 btn Amiga\n"               &
   " 3 btn Amiga\n"               &
   "\n"                           &
   " Back\n"                      &
   "\n"                           &
   " Fire: %s\n"                  &  -- the PC Engine button of the stick's Fire (both ports)
   " Stick Fire\n"                &
   "\n"                           &
   " I \n"                        &
   " II\n"                        &
   " III\n"                       &
   " IV\n"                        &
   " V \n"                        &
   " VI\n"                        &
   " Select\n"                    &
   " Run\n"                       &
   " Nothing\n"                   &
   "\n"                           &
   " Back\n"                      &
   " B2: %s\n"                    &  -- the PC Engine button of the stick's B2 (both ports)
   " Stick button 2 (B2)\n"       &
   "\n"                           &
   " I \n"                        &
   " II\n"                        &
   " III\n"                       &
   " IV\n"                        &
   " V \n"                        &
   " VI\n"                        &
   " Select\n"                    &
   " Run\n"                       &
   " Nothing\n"                   &
   "\n"                           &
   " Back\n"                      &
   " B3: %s\n"                    &  -- the PC Engine button of the stick's B3 (both ports)
   " Stick button 3 (B3)\n"       &
   "\n"                           &
   " I \n"                        &
   " II\n"                        &
   " III\n"                       &
   " IV\n"                        &
   " V \n"                        &
   " VI\n"                        &
   " Select\n"                    &
   " Run\n"                       &
   " Nothing\n"                   &
   "\n"                           &
   " Back\n"                      &
   " Select: %s\n"                &  -- the PC Engine button of the stick's Select (both ports)
   " Stick Select\n"              &
   "\n"                           &
   " I \n"                        &
   " II\n"                        &
   " III\n"                       &
   " IV\n"                        &
   " V \n"                        &
   " VI\n"                        &
   " Select\n"                    &
   " Run\n"                       &
   " Nothing\n"                   &
   "\n"                           &
   " Back\n"                      &
   " Start: %s\n"                 &  -- the PC Engine button of the stick's Start (both ports)
   " Stick Start\n"               &
   "\n"                           &
   " I \n"                        &
   " II\n"                        &
   " III\n"                       &
   " IV\n"                        &
   " V \n"                        &
   " VI\n"                        &
   " Select\n"                    &
   " Run\n"                       &
   " Nothing\n"                   &
   "\n"                           &
   " Back\n"                      &
   "\n"                           &
   " 6-button pad: %s\n"          &  -- P3: Off / Auto / On (P2B: one switch; upstream "Controller: 6 Buttons"); P3B: in Sticks
   " 6-button pad\n"              &
   "\n"                           &
   " Off\n"                       &
   " Auto\n"                      &
   " On\n"                        &
   "\n"                           &
   " Back\n"                      &
   " Turbo Tap\n"                 &  -- P2B: pad 2 = joystick port 2 (upstream "Turbo Tap")
   " Flip joystick ports\n"       &  -- P3B: flipped in mega65.vhd after the stick decoders
   "\n"                           &
   " Test the sticks\n"           &  -- an action: m2m-rom.asm OSM_SEL_POST shows the stick test screen
   " Default sticks\n"            &  -- an action: every line of Sticks to its default
   "\n"                           &
   " Back\n"                      &
   " Keys\n"                      &  -- the key of each PC Engine button (pad 1)
   " Keys\n"                      &
   "\n"                           &
   " I: %s\n"                     &  -- the key of I: the first line follows the 6-button protocol
   " Key for I\n"                 &
   "\n"                           &
   " X (C in 6-btn)\n"            &
   " Z \n"                        &
   " X \n"                        &
   " C \n"                        &
   " V \n"                        &
   " A \n"                        &
   " S \n"                        &
   " D \n"                        &
   " Q \n"                        &
   " W \n"                        &
   " 1 \n"                        &
   " 2 \n"                        &
   " Space\n"                     &
   " Return\n"                    &
   "\n"                           &
   " Back\n"                      &
   " II: %s\n"                    &  -- the key of II: the first line follows the 6-button protocol
   " Key for II\n"                &
   "\n"                           &
   " Z (X in 6-btn)\n"            &
   " Z \n"                        &
   " X \n"                        &
   " C \n"                        &
   " V \n"                        &
   " A \n"                        &
   " S \n"                        &
   " D \n"                        &
   " Q \n"                        &
   " W \n"                        &
   " 1 \n"                        &
   " 2 \n"                        &
   " Space\n"                     &
   " Return\n"                    &
   "\n"                           &
   " Back\n"                      &
   " III: %s\n"                   &  -- the key of III
   " Key for III\n"               &
   "\n"                           &
   " Z \n"                        &
   " X \n"                        &
   " C \n"                        &
   " V \n"                        &
   " A \n"                        &
   " S \n"                        &
   " D \n"                        &
   " Q \n"                        &
   " W \n"                        &
   " 1 \n"                        &
   " 2 \n"                        &
   " Space\n"                     &
   " Return\n"                    &
   "\n"                           &
   " Back\n"                      &
   " IV: %s\n"                    &  -- the key of IV
   " Key for IV\n"                &
   "\n"                           &
   " Z \n"                        &
   " X \n"                        &
   " C \n"                        &
   " V \n"                        &
   " A \n"                        &
   " S \n"                        &
   " D \n"                        &
   " Q \n"                        &
   " W \n"                        &
   " 1 \n"                        &
   " 2 \n"                        &
   " Space\n"                     &
   " Return\n"                    &
   "\n"                           &
   " Back\n"                      &
   " V: %s\n"                     &  -- the key of V
   " Key for V\n"                 &
   "\n"                           &
   " Z \n"                        &
   " X \n"                        &
   " C \n"                        &
   " V \n"                        &
   " A \n"                        &
   " S \n"                        &
   " D \n"                        &
   " Q \n"                        &
   " W \n"                        &
   " 1 \n"                        &
   " 2 \n"                        &
   " Space\n"                     &
   " Return\n"                    &
   "\n"                           &
   " Back\n"                      &
   " VI: %s\n"                    &  -- the key of VI
   " Key for VI\n"                &
   "\n"                           &
   " Z \n"                        &
   " X \n"                        &
   " C \n"                        &
   " V \n"                        &
   " A \n"                        &
   " S \n"                        &
   " D \n"                        &
   " Q \n"                        &
   " W \n"                        &
   " 1 \n"                        &
   " 2 \n"                        &
   " Space\n"                     &
   " Return\n"                    &
   "\n"                           &
   " Back\n"                      &
   " Select: %s\n"                &  -- the key of Select
   " Key for Select\n"            &
   "\n"                           &
   " Z \n"                        &
   " X \n"                        &
   " C \n"                        &
   " V \n"                        &
   " A \n"                        &
   " S \n"                        &
   " D \n"                        &
   " Q \n"                        &
   " W \n"                        &
   " 1 \n"                        &
   " 2 \n"                        &
   " Space\n"                     &
   " Return\n"                    &
   "\n"                           &
   " Back\n"                      &
   " Run: %s\n"                   &  -- the key of Run
   " Key for Run\n"               &
   "\n"                           &
   " Z \n"                        &
   " X \n"                        &
   " C \n"                        &
   " V \n"                        &
   " A \n"                        &
   " S \n"                        &
   " D \n"                        &
   " Q \n"                        &
   " W \n"                        &
   " 1 \n"                        &
   " 2 \n"                        &
   " Space\n"                     &
   " Return\n"                    &
   "\n"                           &
   " Back\n"                      &
   "\n"                           &
   " Default keys\n"              &  -- an action: every line of Keys to its default
   "\n"                           &
   " Back\n"                      &
   "\n"                           &
   " Back to main menu\n"         &
   " MB128\n"                     &  -- P3: the Memory Base 128 on the pad port (upstream "MB128", Disabled)
   " CD fast seek\n"              &  -- CD1: upstream "CD Seek: Fast" (byte 13 bit 7 of a command to the drive)
   " Pause when menu open\n"      &  -- with OPTM_PAUSE
   " Volume: %s\n"                &  -- Volume submenu
   " Volume Control\n"            &
   "\n"                           &
   " 100%\n"                      &
   " 90%\n"                       &
   " 80%\n"                       &
   " 70%\n"                       &
   " 60%\n"                       &
   " 50%\n"                       &
   " 40%\n"                       &
   " 30%\n"                       &
   " 20%\n"                       &
   " 10%\n"                       &
   " 0%\n"                        &
   "\n"                           &
   " Stereo: %s\n"                &  -- Stereo Mix submenu, nested inside the Volume submenu
   " Stereo Mix\n"                &
   "\n"                           &
   " Full Stereo\n"               &
   " Wide Stereo\n"               &
   " Narrow Stereo\n"             &
   " Mono\n"                      &
   "\n"                           &
   " Back\n"                      &
   "\n"                           &
   " Back to main menu\n"         &
   " HDMI: %s\n"                  &  -- HDMI submenu
   " HDMI Display Mode\n"         &
   "\n"                           &
   " 16:9 720p 50 Hz\n"           &
   " 16:9 720p 60 Hz\n"           &  -- the PC Engine is a 60 Hz machine (NTSC)
   " 4:3  576p 50 Hz\n"           &
   " 5:4  576p 50 Hz\n"           &
   " 4:3  480p 60 Hz\n"           &
   " 3:2  480p 59.94 Hz\n"        &
   " 4:3  600p 60 Hz\n"           &
   "\n"                           &
   " HDMI: Flicker-free\n"        &
   " HDMI: DVI (no sound)\n"      &
   " Filter: %s\n"                &  -- HDMI Filter submenu, nested inside the HDMI submenu (LOAD_HDMI_FILTER)
   " HDMI Filter\n"               &
   "\n"                           &
   " No Filter\n"                 &
   " Sharp Bilinear\n"            &
   " Bicubic\n"                   &
   " Smooth\n"                    &
   " Lanczos\n"                   &
   " Scanlines\n"                 &
   " CRT (S-Video)\n"             &
   " CRT (Composite)\n"           &
   "\n"                           &
   " Back\n"                      &
   "\n"                           &
   " Back to main menu\n"         &
   " VGA: %s\n"                   &  -- VGA submenu
   " VGA Display Mode\n"          &
   "\n"                           &
   " Standard\n"                  &
   "\n"                           &
   " Retro 15 kHz mode\n"         &
   "\n"                           &
   " 15 kHz with HS/VS\n"         &
   " 15 kHz with CSYNC\n"         &
   "\n"                           &
   " Back to main menu\n"         &
   " OSM: %s\n"                   &  -- OSM submenu
   " OSM Scaling\n"               &
   "\n"                           &
   " 100%\n"                      &
   " 89%\n"                       &
   " 80%\n"                       &
   " 73%\n"                       &
   " 67%\n"                       &
   " 62%\n"                       &
   " 57%\n"                       &
   " 53%\n"                       &
   " 50%\n"                       &
   "\n"                           &
   " Back to main menu\n"         &
   " About & Help\n"              &
   " Close Menu\n"               ;

constant OPTM_G_HUCARD      : integer := 1;  -- used in CORE/m2m-rom/m2m-rom.asm (as PCE_OPTM_G_*)
constant OPTM_G_SGX         : integer := 2;
constant OPTM_G_OVERSCAN    : integer := 3;
constant OPTM_G_BORDER      : integer := 4;
constant OPTM_G_SPRITES     : integer := 5;
constant OPTM_G_RAW_RGB     : integer := 6;
constant OPTM_G_BOOST       : integer := 7;
constant OPTM_G_ROM_SWAP    : integer := 8;
constant OPTM_G_BRAM        : integer := 9;   -- P2B: the backup RAM file (drive 0)
constant OPTM_G_FLIP_JOYS   : integer := 10;
constant OPTM_G_PAUSE       : integer := 11;
constant OPTM_G_SIX_BUTTON  : integer := 12;  -- P2B; P3: Off / Auto / On
constant OPTM_G_TURBOTAP    : integer := 13;  -- P2B
constant OPTM_G_MB128_FILE  : integer := 24;  -- P3: the MB128 file (drive 1)
constant OPTM_G_MB128      : integer := 25;  -- P3: the MB128 on the pad port (off at the start, as upstream)
constant OPTM_G_CDROM       : integer := 26;  -- CD1: the CD-ROM line (CRT/ROM 2: a .cue and the System Card)
constant OPTM_G_CD_FAST     : integer := 27;  -- CD1: CD fast seek (off at the start, as upstream: Normal)
constant OPTM_G_HDMI_MODES  : integer := 16;
constant OPTM_G_HDMI_FF     : integer := 17;
constant OPTM_G_HDMI_DVI    : integer := 18;
constant OPTM_G_HDMI_FILTER : integer := 19;
constant OPTM_G_VGA_MODES   : integer := 21;
constant OPTM_G_OSM_MODE    : integer := 22;
constant OPTM_G_ABOUT_HELP  : integer := 23;
constant OPTM_G_VOLUME      : integer := 31;
constant OPTM_G_STEREO_MIX  : integer := 32;
constant OPTM_G_PAD_TEST    : integer := 33;  -- P3B (padkit): "Test the sticks", an action of CORE/m2m-rom
constant OPTM_G_PAD_TYPE1   : integer := 34;  -- P3B: the stick type of port 1 and 2
constant OPTM_G_PAD_TYPE2   : integer := 35;
constant OPTM_G_MAP_FIRE    : integer := 36;  -- P3B: the PC Engine button of each stick button (both ports)
constant OPTM_G_MAP_B2      : integer := 37;
constant OPTM_G_MAP_B3      : integer := 38;
constant OPTM_G_MAP_SELECT  : integer := 39;
constant OPTM_G_MAP_START   : integer := 40;
constant OPTM_G_KEY_I       : integer := 41;  -- P3B: the key of each PC Engine button (pad 1)
constant OPTM_G_KEY_II      : integer := 42;
constant OPTM_G_KEY_III     : integer := 43;
constant OPTM_G_KEY_IV      : integer := 44;
constant OPTM_G_KEY_V       : integer := 45;
constant OPTM_G_KEY_VI      : integer := 46;
constant OPTM_G_KEY_SELECT  : integer := 47;
constant OPTM_G_KEY_RUN     : integer := 48;
constant OPTM_G_DEF_STICKS  : integer := 49;  -- P3B: "Default sticks" and "Default keys", actions of CORE/m2m-rom
constant OPTM_G_DEF_KEYS    : integer := 50;

-- Smart dependencies (dependency format 2, magic 0x2DEF, see M2M/rom/optm_deps.asm): bits 28..25 are a 4-bit mask of
-- mother-group items, so a line can be visible for more than one selected item of its mother group:
-- OPTM_DEP(m, i) = visible while item i (0-based, in menu order) of the group m is selected,
-- OPTM_DEP2(m, a, b) = visible while item a or item b is selected.
function OPTM_DEP(mother : natural; item : natural) return natural is
begin
   return OPTM_G_DEPENDENT + ((2 ** item) * 16#02000000#) + (mother * 16#00020000#);
end function OPTM_DEP;
function OPTM_DEP2(mother : natural; item_a : natural; item_b : natural) return natural is
begin
   return OPTM_G_DEPENDENT + ((2 ** item_a + 2 ** item_b) * 16#02000000#) + (mother * 16#00020000#);
end function OPTM_DEP2;

-- !!! DO NOT TOUCH !!!
type OPTM_GTYPE is array (0 to OPTM_SIZE - 1) of integer range 0 to 2**OPTM_GTC- 1;

constant OPTM_GROUPS : OPTM_GTYPE := (
   OPTM_G_HEADLINE,                                               -- PC Engine for MEGA65
   OPTM_G_LINE,                                                   -- 
   OPTM_G_HUCARD + OPTM_G_LOAD_ROM + OPTM_G_START,                -- HuCard:%s
   OPTM_G_SGX + OPTM_G_LOAD_ROM,                                  -- SuperGrafx:%s
   OPTM_G_CDROM + OPTM_G_LOAD_ROM,                                -- CD-ROM:%s
   OPTM_G_BRAM + OPTM_G_MOUNT_DRV,                                -- Backup RAM:%s
   OPTM_G_MB128_FILE + OPTM_G_MOUNT_DRV,                          -- MB128 file:%s
   OPTM_G_LINE,                                                   -- 
   OPTM_G_OVERSCAN + OPTM_G_SINGLESEL,                            -- Overscan visible
   OPTM_G_BORDER + OPTM_G_SINGLESEL,                              -- Border: Black
   OPTM_G_SPRITES + OPTM_G_SINGLESEL,                             -- Sprites: No limit
   OPTM_G_RAW_RGB + OPTM_G_SINGLESEL,                             -- Colors: Raw RGB
   OPTM_G_SUBMENU,                                                -- Audio Boost: %s
   OPTM_G_HEADLINE,                                               -- Master Audio Boost
   OPTM_G_LINE,                                                   -- 
   OPTM_G_BOOST + OPTM_G_STDSEL,                                  -- No
   OPTM_G_BOOST,                                                  -- 2x
   OPTM_G_BOOST,                                                  -- 4x
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back to main menu
   OPTM_G_ROM_SWAP + OPTM_G_SINGLESEL,                            -- ROM Data Swap
   OPTM_G_SUBMENU,                                                -- Controls
   OPTM_G_HEADLINE,                                               -- Controls
   OPTM_G_LINE,                                                   -- 
   OPTM_G_SUBMENU,                                                -- Sticks
   OPTM_G_HEADLINE,                                               -- Sticks
   OPTM_G_LINE,                                                   -- 
   OPTM_G_SUBMENU,                                                -- Port 1: %s
   OPTM_G_HEADLINE,                                               -- Port 1 stick type
   OPTM_G_LINE,                                                   -- 
   OPTM_G_PAD_TYPE1,                                              -- 1 button
   OPTM_G_PAD_TYPE1 + OPTM_G_STDSEL,                              -- 2 btn C64
   OPTM_G_PAD_TYPE1,                                              -- 3 btn C64
   OPTM_G_PAD_TYPE1,                                              -- 5 btn C64
   OPTM_G_PAD_TYPE1,                                              -- 2 btn Amiga
   OPTM_G_PAD_TYPE1,                                              -- 3 btn Amiga
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- Port 2: %s
   OPTM_G_HEADLINE,                                               -- Port 2 stick type
   OPTM_G_LINE,                                                   -- 
   OPTM_G_PAD_TYPE2,                                              -- 1 button
   OPTM_G_PAD_TYPE2 + OPTM_G_STDSEL,                              -- 2 btn C64
   OPTM_G_PAD_TYPE2,                                              -- 3 btn C64
   OPTM_G_PAD_TYPE2,                                              -- 5 btn C64
   OPTM_G_PAD_TYPE2,                                              -- 2 btn Amiga
   OPTM_G_PAD_TYPE2,                                              -- 3 btn Amiga
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_LINE,                                                   -- 
   OPTM_G_SUBMENU,                                                -- Fire: %s
   OPTM_G_HEADLINE,                                               -- Stick Fire
   OPTM_G_LINE,                                                   -- 
   OPTM_G_MAP_FIRE + OPTM_G_STDSEL,                               -- I 
   OPTM_G_MAP_FIRE,                                               -- II
   OPTM_G_MAP_FIRE,                                               -- III
   OPTM_G_MAP_FIRE,                                               -- IV
   OPTM_G_MAP_FIRE,                                               -- V 
   OPTM_G_MAP_FIRE,                                               -- VI
   OPTM_G_MAP_FIRE,                                               -- Select
   OPTM_G_MAP_FIRE,                                               -- Run
   OPTM_G_MAP_FIRE,                                               -- Nothing
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- B2: %s
   OPTM_G_HEADLINE,                                               -- Stick button 2 (B2)
   OPTM_G_LINE,                                                   -- 
   OPTM_G_MAP_B2,                                                 -- I 
   OPTM_G_MAP_B2 + OPTM_G_STDSEL,                                 -- II
   OPTM_G_MAP_B2,                                                 -- III
   OPTM_G_MAP_B2,                                                 -- IV
   OPTM_G_MAP_B2,                                                 -- V 
   OPTM_G_MAP_B2,                                                 -- VI
   OPTM_G_MAP_B2,                                                 -- Select
   OPTM_G_MAP_B2,                                                 -- Run
   OPTM_G_MAP_B2,                                                 -- Nothing
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- B3: %s
   OPTM_G_HEADLINE,                                               -- Stick button 3 (B3)
   OPTM_G_LINE,                                                   -- 
   OPTM_G_MAP_B3,                                                 -- I 
   OPTM_G_MAP_B3,                                                 -- II
   OPTM_G_MAP_B3,                                                 -- III
   OPTM_G_MAP_B3,                                                 -- IV
   OPTM_G_MAP_B3,                                                 -- V 
   OPTM_G_MAP_B3,                                                 -- VI
   OPTM_G_MAP_B3,                                                 -- Select
   OPTM_G_MAP_B3 + OPTM_G_STDSEL,                                 -- Run
   OPTM_G_MAP_B3,                                                 -- Nothing
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- Select: %s
   OPTM_G_HEADLINE,                                               -- Stick Select
   OPTM_G_LINE,                                                   -- 
   OPTM_G_MAP_SELECT,                                             -- I 
   OPTM_G_MAP_SELECT,                                             -- II
   OPTM_G_MAP_SELECT,                                             -- III
   OPTM_G_MAP_SELECT,                                             -- IV
   OPTM_G_MAP_SELECT,                                             -- V 
   OPTM_G_MAP_SELECT,                                             -- VI
   OPTM_G_MAP_SELECT + OPTM_G_STDSEL,                             -- Select
   OPTM_G_MAP_SELECT,                                             -- Run
   OPTM_G_MAP_SELECT,                                             -- Nothing
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- Start: %s
   OPTM_G_HEADLINE,                                               -- Stick Start
   OPTM_G_LINE,                                                   -- 
   OPTM_G_MAP_START,                                              -- I 
   OPTM_G_MAP_START,                                              -- II
   OPTM_G_MAP_START,                                              -- III
   OPTM_G_MAP_START,                                              -- IV
   OPTM_G_MAP_START,                                              -- V 
   OPTM_G_MAP_START,                                              -- VI
   OPTM_G_MAP_START,                                              -- Select
   OPTM_G_MAP_START + OPTM_G_STDSEL,                              -- Run
   OPTM_G_MAP_START,                                              -- Nothing
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_LINE,                                                   -- 
   OPTM_G_SUBMENU,                                                -- 6-button pad: %s
   OPTM_G_HEADLINE,                                               -- 6-button pad
   OPTM_G_LINE,                                                   -- 
   OPTM_G_SIX_BUTTON,                                             -- Off
   OPTM_G_SIX_BUTTON + OPTM_G_STDSEL,                             -- Auto
   OPTM_G_SIX_BUTTON,                                             -- On
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_TURBOTAP + OPTM_G_SINGLESEL,                            -- Turbo Tap
   OPTM_G_FLIP_JOYS + OPTM_G_SINGLESEL,                           -- Flip joystick ports
   OPTM_G_LINE,                                                   -- 
   OPTM_G_PAD_TEST + OPTM_G_SINGLESEL,                            -- Test the sticks
   OPTM_G_DEF_STICKS + OPTM_G_SINGLESEL,                          -- Default sticks
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- Keys
   OPTM_G_HEADLINE,                                               -- Keys
   OPTM_G_LINE,                                                   -- 
   OPTM_G_SUBMENU,                                                -- I: %s
   OPTM_G_HEADLINE,                                               -- Key for I
   OPTM_G_LINE,                                                   -- 
   OPTM_G_KEY_I + OPTM_G_STDSEL,                                  -- X (C in 6-btn)
   OPTM_G_KEY_I,                                                  -- Z 
   OPTM_G_KEY_I,                                                  -- X 
   OPTM_G_KEY_I,                                                  -- C 
   OPTM_G_KEY_I,                                                  -- V 
   OPTM_G_KEY_I,                                                  -- A 
   OPTM_G_KEY_I,                                                  -- S 
   OPTM_G_KEY_I,                                                  -- D 
   OPTM_G_KEY_I,                                                  -- Q 
   OPTM_G_KEY_I,                                                  -- W 
   OPTM_G_KEY_I,                                                  -- 1 
   OPTM_G_KEY_I,                                                  -- 2 
   OPTM_G_KEY_I,                                                  -- Space
   OPTM_G_KEY_I,                                                  -- Return
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- II: %s
   OPTM_G_HEADLINE,                                               -- Key for II
   OPTM_G_LINE,                                                   -- 
   OPTM_G_KEY_II + OPTM_G_STDSEL,                                 -- Z (X in 6-btn)
   OPTM_G_KEY_II,                                                 -- Z 
   OPTM_G_KEY_II,                                                 -- X 
   OPTM_G_KEY_II,                                                 -- C 
   OPTM_G_KEY_II,                                                 -- V 
   OPTM_G_KEY_II,                                                 -- A 
   OPTM_G_KEY_II,                                                 -- S 
   OPTM_G_KEY_II,                                                 -- D 
   OPTM_G_KEY_II,                                                 -- Q 
   OPTM_G_KEY_II,                                                 -- W 
   OPTM_G_KEY_II,                                                 -- 1 
   OPTM_G_KEY_II,                                                 -- 2 
   OPTM_G_KEY_II,                                                 -- Space
   OPTM_G_KEY_II,                                                 -- Return
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- III: %s
   OPTM_G_HEADLINE,                                               -- Key for III
   OPTM_G_LINE,                                                   -- 
   OPTM_G_KEY_III + OPTM_G_STDSEL,                                -- Z 
   OPTM_G_KEY_III,                                                -- X 
   OPTM_G_KEY_III,                                                -- C 
   OPTM_G_KEY_III,                                                -- V 
   OPTM_G_KEY_III,                                                -- A 
   OPTM_G_KEY_III,                                                -- S 
   OPTM_G_KEY_III,                                                -- D 
   OPTM_G_KEY_III,                                                -- Q 
   OPTM_G_KEY_III,                                                -- W 
   OPTM_G_KEY_III,                                                -- 1 
   OPTM_G_KEY_III,                                                -- 2 
   OPTM_G_KEY_III,                                                -- Space
   OPTM_G_KEY_III,                                                -- Return
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- IV: %s
   OPTM_G_HEADLINE,                                               -- Key for IV
   OPTM_G_LINE,                                                   -- 
   OPTM_G_KEY_IV,                                                 -- Z 
   OPTM_G_KEY_IV,                                                 -- X 
   OPTM_G_KEY_IV,                                                 -- C 
   OPTM_G_KEY_IV,                                                 -- V 
   OPTM_G_KEY_IV + OPTM_G_STDSEL,                                 -- A 
   OPTM_G_KEY_IV,                                                 -- S 
   OPTM_G_KEY_IV,                                                 -- D 
   OPTM_G_KEY_IV,                                                 -- Q 
   OPTM_G_KEY_IV,                                                 -- W 
   OPTM_G_KEY_IV,                                                 -- 1 
   OPTM_G_KEY_IV,                                                 -- 2 
   OPTM_G_KEY_IV,                                                 -- Space
   OPTM_G_KEY_IV,                                                 -- Return
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- V: %s
   OPTM_G_HEADLINE,                                               -- Key for V
   OPTM_G_LINE,                                                   -- 
   OPTM_G_KEY_V,                                                  -- Z 
   OPTM_G_KEY_V,                                                  -- X 
   OPTM_G_KEY_V,                                                  -- C 
   OPTM_G_KEY_V,                                                  -- V 
   OPTM_G_KEY_V,                                                  -- A 
   OPTM_G_KEY_V + OPTM_G_STDSEL,                                  -- S 
   OPTM_G_KEY_V,                                                  -- D 
   OPTM_G_KEY_V,                                                  -- Q 
   OPTM_G_KEY_V,                                                  -- W 
   OPTM_G_KEY_V,                                                  -- 1 
   OPTM_G_KEY_V,                                                  -- 2 
   OPTM_G_KEY_V,                                                  -- Space
   OPTM_G_KEY_V,                                                  -- Return
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- VI: %s
   OPTM_G_HEADLINE,                                               -- Key for VI
   OPTM_G_LINE,                                                   -- 
   OPTM_G_KEY_VI,                                                 -- Z 
   OPTM_G_KEY_VI,                                                 -- X 
   OPTM_G_KEY_VI,                                                 -- C 
   OPTM_G_KEY_VI,                                                 -- V 
   OPTM_G_KEY_VI,                                                 -- A 
   OPTM_G_KEY_VI,                                                 -- S 
   OPTM_G_KEY_VI + OPTM_G_STDSEL,                                 -- D 
   OPTM_G_KEY_VI,                                                 -- Q 
   OPTM_G_KEY_VI,                                                 -- W 
   OPTM_G_KEY_VI,                                                 -- 1 
   OPTM_G_KEY_VI,                                                 -- 2 
   OPTM_G_KEY_VI,                                                 -- Space
   OPTM_G_KEY_VI,                                                 -- Return
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- Select: %s
   OPTM_G_HEADLINE,                                               -- Key for Select
   OPTM_G_LINE,                                                   -- 
   OPTM_G_KEY_SELECT,                                             -- Z 
   OPTM_G_KEY_SELECT,                                             -- X 
   OPTM_G_KEY_SELECT,                                             -- C 
   OPTM_G_KEY_SELECT,                                             -- V 
   OPTM_G_KEY_SELECT,                                             -- A 
   OPTM_G_KEY_SELECT,                                             -- S 
   OPTM_G_KEY_SELECT,                                             -- D 
   OPTM_G_KEY_SELECT,                                             -- Q 
   OPTM_G_KEY_SELECT,                                             -- W 
   OPTM_G_KEY_SELECT,                                             -- 1 
   OPTM_G_KEY_SELECT,                                             -- 2 
   OPTM_G_KEY_SELECT + OPTM_G_STDSEL,                             -- Space
   OPTM_G_KEY_SELECT,                                             -- Return
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_SUBMENU,                                                -- Run: %s
   OPTM_G_HEADLINE,                                               -- Key for Run
   OPTM_G_LINE,                                                   -- 
   OPTM_G_KEY_RUN,                                                -- Z 
   OPTM_G_KEY_RUN,                                                -- X 
   OPTM_G_KEY_RUN,                                                -- C 
   OPTM_G_KEY_RUN,                                                -- V 
   OPTM_G_KEY_RUN,                                                -- A 
   OPTM_G_KEY_RUN,                                                -- S 
   OPTM_G_KEY_RUN,                                                -- D 
   OPTM_G_KEY_RUN,                                                -- Q 
   OPTM_G_KEY_RUN,                                                -- W 
   OPTM_G_KEY_RUN,                                                -- 1 
   OPTM_G_KEY_RUN,                                                -- 2 
   OPTM_G_KEY_RUN,                                                -- Space
   OPTM_G_KEY_RUN + OPTM_G_STDSEL,                                -- Return
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_LINE,                                                   -- 
   OPTM_G_DEF_KEYS + OPTM_G_SINGLESEL,                            -- Default keys
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back to main menu
   OPTM_G_MB128 + OPTM_G_SINGLESEL,                               -- MB128
   OPTM_G_CD_FAST + OPTM_G_SINGLESEL,                             -- CD fast seek
   OPTM_G_PAUSE + OPTM_G_SINGLESEL + OPTM_G_STDSEL,               -- Pause when menu open
   OPTM_G_SUBMENU,                                                -- Volume: %s
   OPTM_G_HEADLINE,                                               -- Volume Control
   OPTM_G_LINE,                                                   -- 
   OPTM_G_VOLUME + OPTM_G_STDSEL,                                 -- 100%
   OPTM_G_VOLUME,                                                 -- 90%
   OPTM_G_VOLUME,                                                 -- 80%
   OPTM_G_VOLUME,                                                 -- 70%
   OPTM_G_VOLUME,                                                 -- 60%
   OPTM_G_VOLUME,                                                 -- 50%
   OPTM_G_VOLUME,                                                 -- 40%
   OPTM_G_VOLUME,                                                 -- 30%
   OPTM_G_VOLUME,                                                 -- 20%
   OPTM_G_VOLUME,                                                 -- 10%
   OPTM_G_VOLUME,                                                 -- 0%
   OPTM_G_LINE,                                                   -- 
   OPTM_G_SUBMENU,                                                -- Stereo: %s
   OPTM_G_HEADLINE,                                               -- Stereo Mix
   OPTM_G_LINE,                                                   -- 
   OPTM_G_STEREO_MIX + OPTM_G_STDSEL,                             -- Full Stereo
   OPTM_G_STEREO_MIX,                                             -- Wide Stereo
   OPTM_G_STEREO_MIX,                                             -- Narrow Stereo
   OPTM_G_STEREO_MIX,                                             -- Mono
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back to main menu
   OPTM_G_SUBMENU,                                                -- HDMI: %s
   OPTM_G_HEADLINE,                                               -- HDMI Display Mode
   OPTM_G_LINE,                                                   -- 
   OPTM_G_HDMI_MODES,                                             -- 16:9 720p 50 Hz
   OPTM_G_HDMI_MODES + OPTM_G_STDSEL,                             -- 16:9 720p 60 Hz
   OPTM_G_HDMI_MODES,                                             -- 4:3  576p 50 Hz
   OPTM_G_HDMI_MODES,                                             -- 5:4  576p 50 Hz
   OPTM_G_HDMI_MODES,                                             -- 4:3  480p 60 Hz
   OPTM_G_HDMI_MODES,                                             -- 3:2  480p 59.94 Hz
   OPTM_G_HDMI_MODES,                                             -- 4:3  600p 60 Hz
   OPTM_G_LINE,                                                   -- 
   OPTM_G_HDMI_FF + OPTM_G_SINGLESEL + OPTM_G_STDSEL,             -- HDMI: Flicker-free
   OPTM_G_HDMI_DVI + OPTM_G_SINGLESEL,                            -- HDMI: DVI (no sound)
   OPTM_G_SUBMENU,                                                -- Filter: %s
   OPTM_G_HEADLINE,                                               -- HDMI Filter
   OPTM_G_LINE,                                                   -- 
   OPTM_G_HDMI_FILTER,                                            -- No Filter
   OPTM_G_HDMI_FILTER,                                            -- Sharp Bilinear
   OPTM_G_HDMI_FILTER,                                            -- Bicubic
   OPTM_G_HDMI_FILTER,                                            -- Smooth
   OPTM_G_HDMI_FILTER,                                            -- Lanczos
   OPTM_G_HDMI_FILTER + OPTM_G_STDSEL,                            -- Scanlines
   OPTM_G_HDMI_FILTER,                                            -- CRT (S-Video)
   OPTM_G_HDMI_FILTER,                                            -- CRT (Composite)
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back to main menu
   OPTM_G_SUBMENU,                                                -- VGA: %s
   OPTM_G_HEADLINE,                                               -- VGA Display Mode
   OPTM_G_LINE,                                                   -- 
   OPTM_G_VGA_MODES + OPTM_G_STDSEL,                              -- Standard
   OPTM_G_LINE,                                                   -- 
   OPTM_G_TEXT,                                                   -- Retro 15 kHz mode
   OPTM_G_LINE,                                                   -- 
   OPTM_G_VGA_MODES,                                              -- 15 kHz with HS/VS
   OPTM_G_VGA_MODES,                                              -- 15 kHz with CSYNC
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back to main menu
   OPTM_G_SUBMENU,                                                -- OSM: %s
   OPTM_G_HEADLINE,                                               -- OSM Scaling
   OPTM_G_LINE,                                                   -- 
   OPTM_G_OSM_MODE + OPTM_G_STDSEL,                               -- 100%
   OPTM_G_OSM_MODE,                                               -- 89%
   OPTM_G_OSM_MODE,                                               -- 80%
   OPTM_G_OSM_MODE,                                               -- 73%
   OPTM_G_OSM_MODE,                                               -- 67%
   OPTM_G_OSM_MODE,                                               -- 62%
   OPTM_G_OSM_MODE,                                               -- 57%
   OPTM_G_OSM_MODE,                                               -- 53%
   OPTM_G_OSM_MODE,                                               -- 50%
   OPTM_G_LINE,                                                   -- 
   OPTM_G_CLOSE + OPTM_G_SUBMENU,                                 -- Back to main menu
   OPTM_G_ABOUT_HELP + OPTM_G_HELP,                               -- About & Help
   OPTM_G_CLOSE                                                   -- Close Menu
); -- OPTM_GROUPS

--------------------------------------------------------------------------------------------------------------------
-- !!! CAUTION: M2M FRAMEWORK CODE !!! DO NOT TOUCH ANYTHING BELOW THIS LINE !!!
--------------------------------------------------------------------------------------------------------------------

--------------------------------------------------------------------------------------------------------------------
-- Address Decoding
--------------------------------------------------------------------------------------------------------------------

begin

addr_decode : process(clk_i)
   -- return ASCII value of given string at the position defined by index (zero-based)
   pure function str2data(str : string; index : integer) return std_logic_vector is
   variable strpos : integer;
   begin
      strpos := index + 1;
      if strpos <= str'length then
         return std_logic_vector(to_unsigned(character'pos(str(strpos)), 16));
      else
         return X"0000"; -- zero terminated strings
      end if;
   end function str2data;

   -- return the dimensions of the Options menu
   pure function getDXDY(dx, dy, index: natural) return std_logic_vector is
   begin
      case index is
         when 0 => return std_logic_vector(to_unsigned(dx + 2, 16));
         when 1 => return std_logic_vector(to_unsigned(dy + 2, 16));
         when others => return X"0000";
      end case;
   end function getDXDY;

   -- convert bool to std_logic_vector
   pure function bool2slv(b: boolean) return std_logic_vector is
   begin
      if b then
         return x"0001";
      else
         return x"0000";
      end if;
   end function bool2slv;

   -- return the General Configuration settings
   function getGenConf(index: natural) return std_logic_vector is
   begin
      case index is
         when 1      => return std_logic_vector(to_unsigned(RESET_COUNTER, 16));
         when 2      => return bool2slv(OPTM_PAUSE);
         when 3      => return bool2slv(WELCOME_ACTIVE);
         when 4      => return bool2slv(WELCOME_AT_RESET);
         when 5      => return bool2slv(KEYBOARD_AT_RESET);
         when 6      => return bool2slv(JOY_1_AT_RESET);
         when 7      => return bool2slv(JOY_2_AT_RESET);
         when 8      => return bool2slv(KEYBOARD_AT_OSD);
         when 9      => return bool2slv(JOY_1_AT_OSD);
         when 10     => return bool2slv(JOY_2_AT_OSD);
         when 11     => return std_logic_vector(to_unsigned(ASCAL_USAGE, 16));
         when 12     => return std_logic_vector(to_unsigned(ASCAL_MODE, 16));
         when 13     => return std_logic_vector(to_unsigned(VD_ANTI_THRASHING_DELAY, 16));
         when 14     => return std_logic_vector(to_unsigned(VD_ITERATION_SIZE, 16));
         when 15     => return bool2slv(SAVE_SETTINGS);
         when others => return x"0000";
      end case;
   end function getGenConf;

   variable index           : integer;
   variable whs_page_index  : integer;
   variable whs_array_index : integer;

begin

   if falling_edge(clk_i) then

      index := to_integer(unsigned(address_i(11 downto 0)));
      whs_page_index  := to_integer(unsigned(address_i(19 downto 12)));
      whs_array_index := to_integer(unsigned(address_i(23 downto 20)));

      data_o <= x"EEEE";

      -----------------------------------------------------------------------------------
      -- Welcome & Help System: upper 4 bits of address equal SEL_WHS' upper 4 bits
      -----------------------------------------------------------------------------------

      if address_i(27 downto 24) = SEL_WHS(15 downto 12) then

         if  whs_array_index < WHS_RECORDS then
            if index = 4095 then
               data_o <= std_logic_vector(to_unsigned(WHS(whs_array_index).page_count, 16));
            else
               if index < WHS(whs_array_index).page_length(whs_page_index) then
                  data_o <= str2data(WHS_DATA, WHS(whs_array_index).page_start(whs_page_index) + index);
               else
                  data_o <= (others => '0'); -- zero-terminated strings
               end if;
            end if;
         end if;

      -----------------------------------------------------------------------------------
      -- All other selectors, which are 16-bit values
      -----------------------------------------------------------------------------------

      else

         case address_i(27 downto 12) is
            when SEL_GENERAL           => data_o <= getGenConf(index);
            when SEL_DIR_START         => data_o <= str2data(DIR_START, index);
            when SEL_CFG_FILE          => data_o <= str2data(CFG_FILE, index);
            when SEL_CORENAME          => data_o <= str2data(CORENAME, index);
            when SEL_OPTM_ITEMS        => data_o <= str2data(OPTM_ITEMS, index);
            when SEL_OPTM_MOUNT_STR    => data_o <= str2data(OPTM_S_MOUNT, index);
            when SEL_OPTM_CRTROM_STR   => data_o <= str2data(OPTM_S_CRTROM, index);
            when SEL_OPTM_SAVING_STR   => data_o <= str2data(OPTM_S_SAVING, index);
            when SEL_OPTM_GROUPS       => data_o <= std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(15)) &
                                                    std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(14)) & "0" &
                                                    std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(12)) & "0000" &
                                                    std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(7 downto 0));
            when SEL_OPTM_STDSEL       => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(8));
            when SEL_OPTM_LINES        => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(9));
            when SEL_OPTM_START        => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(10));
            when SEL_OPTM_MOUNT_DRV    => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(11));
            when SEL_OPTM_HELP         => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(13));
            when SEL_OPTM_SINGLESEL    => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(15));
            when SEL_OPTM_CRTROM       => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(16));
            when SEL_OPTM_ICOUNT       => data_o <= std_logic_vector(to_unsigned(OPTM_SIZE, 16));   -- osm_control is 512 bits
            when SEL_OPTM_DIMENSIONS   => data_o <= getDXDY(OPTM_DX, OPTM_DY, index);
            when SEL_OPTM_DEPS         => if index = 4095 then               -- smart dependencies (OPTM_DEP):
                                            data_o <= x"2DEF";               -- magic "DEPendency Format 2" feature probe
                                          else                               -- per line: {000, flag(b29), item mask(b28..25), mother(b24..17)}
                                            data_o <= "000" &
                                                      std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(29)) &
                                                      std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(28 downto 25)) &
                                                      std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(24 downto 17));
                                          end if;

            when others                => null;
         end case;
      end if;
   end if;
end process;

end architecture beh;

