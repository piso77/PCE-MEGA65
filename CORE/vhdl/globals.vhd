----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Global Constants
--
-- based on VIC20MEGA65 by MJoergen and sy2002 in 2023
-- based on TurboGrafx16_MiSTer (the PC Engine core) by the MiSTer development team
-- port done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.qnice_tools.all;
use work.video_modes_pkg.all;

package globals is

----------------------------------------------------------------------------------------------------------
-- QNICE Firmware
----------------------------------------------------------------------------------------------------------

-- QNICE Firmware: Use the regular QNICE "operating system" called "Monitor" while developing and
-- debugging the firmware/ROM itself. If you are using the M2M ROM (the "Shell") as provided by the
-- framework, then always use the release version of the M2M firmware: QNICE_FIRMWARE_M2M
--
-- Hint: You need to run QNICE/tools/make-toolchain.sh to obtain "monitor.rom" and
-- you need to run CORE/m2m-rom/make_rom.sh to obtain the .rom file
constant QNICE_FIRMWARE_MONITOR   : string  := "../../../M2M/QNICE/monitor/monitor.rom";    -- debug/development
constant QNICE_FIRMWARE_M2M       : string  := "../../../CORE/m2m-rom/m2m-rom.rom";         -- release

-- Select firmware here
constant QNICE_FIRMWARE           : string  := QNICE_FIRMWARE_M2M;

----------------------------------------------------------------------------------------------------------
-- Clock Speed(s)
--
-- Important: Make sure that you use very exact numbers - down to the actual Hertz - because some cores
-- rely on these exact numbers. By default M2M supports one core clock speed. In case you need more,
-- then add all the clocks speeds here by adding more constants.
----------------------------------------------------------------------------------------------------------

-- PC Engine core clock speed (clk_sys): 100 MHz * 47.25 / 5 / 22 = 42.954545 MHz, see clk.vhd:
-- the clk_sys of the MiSTer core to the Hz (the master clock 21.477270 MHz x 2).
constant CORE_CLK_SPEED       : natural := 42_954_545;

-- System clock speed (crystal that is driving the FPGA) and QNICE clock speed
-- !!! Do not touch !!!
constant BOARD_CLK_SPEED      : natural := 100_000_000;
constant QNICE_CLK_SPEED      : natural := 50_000_000;   -- a change here has dependencies in qnice_globals.vhd

----------------------------------------------------------------------------------------------------------
-- Video Mode
----------------------------------------------------------------------------------------------------------

-- Rendering constants (in pixels)
--    VGA_*   size of the core's target output post scandoubler
--    If in doubt, use twice the values found in this link:
--    https://mister-devel.github.io/MkDocs_MiSTer/advanced/nativeres/#arcade-core-default-native-resolutions
-- The VCE shows 2160 clk_sys per line in every dot clock mode (256, 336 or 512 pixel wide
-- modes give 270, 360 or 540 pixels including the border) and 231 lines (Overscan hidden) or 242
-- (visible). The OSM overlay counts columns every 4th clk_sys (every 2nd after the scandoubler,
-- video_ce_ovl_o in main.vhd): 540 per line, of which 512 are used; 231 lines scandoubled are
-- 462, of which 448 are used. 512 x 448 = 32 x 28 characters.
constant VGA_DX               : natural := 512;
constant VGA_DY               : natural := 448;

--    FONT_*  size of one OSM character
constant FONT_FILE            : string  := "../font/Anikki-16x16-m2m.rom";
constant FONT_DX              : natural := 16;
constant FONT_DY              : natural := 16;

-- Constants for the OSM screen memory
constant CHARS_DX             : natural := VGA_DX / FONT_DX;
constant CHARS_DY             : natural := VGA_DY / FONT_DY;
constant CHAR_MEM_SIZE        : natural := CHARS_DX * CHARS_DY;
constant VRAM_ADDR_WIDTH      : natural := f_log2(CHAR_MEM_SIZE);

----------------------------------------------------------------------------------------------------------
-- PC Engine specific constants
----------------------------------------------------------------------------------------------------------

-- V1.0: the CD-ROM (CD1: the CD unit of pce_top, cd_link, the System Card device and the CD drive of the
-- Shell) is left out of the build: V1.0 is for HuCards only, the CD comes back in V1.1 with CD music.
-- The CD code stays in the repository. With false nothing of it is built: pce_core.sv gets CD 0 (no CD
-- unit), main.vhd has no cd_link, mega65.vhd decodes neither C_DEV_PCE_CDLINK nor C_DEV_PCE_SYSCARD.
-- The menu (config.vhd), the file list C_CRTROMS_MAN below and the Shell (m2m-rom.asm: #define PCE_CD,
-- which must agree; tests/release_test.py checks it) have no CD lines in V1.0: V1.1 puts back the lines
-- of the P3B menu (the line CD-ROM, CD fast seek, the CD page of the help), the CD-ROM entry of
-- C_CRTROMS_MAN, C_MENU_CD_FAST in mega65.vhd and CORE/cd.xdc in CORE-R6.xpr. The CD also needs the
-- SDRAM (the CD RAM): on R3 it stays off whatever this says (mega65.vhd).
constant C_PCE_CD             : boolean := false;

-- The HuCards come from the SD card: the Shell writes the file into one of the loader devices
-- of pce_load.vhd (CRT/ROM loader protocol: the file in 4K windows from window 0 on, the CSR in
-- window 0xFFFF), which streams it into the core like the MiSTer framework does (ioctl).
-- Order of C_CRTROMS_MAN = order of the OPTM_G_LOAD_ROM lines in config.vhd; m2m-rom.asm knows
-- both orders (PCE_CR_*).
constant C_DEV_PCE_HUCARD     : std_logic_vector(15 downto 0) := x"0100";     -- HuCard (*.pce, *.bin), ioctl index 0
constant C_DEV_PCE_SGX        : std_logic_vector(15 downto 0) := x"0101";     -- SuperGrafx HuCard (*.sgx), ioctl index 1
-- P2B: the backup RAM file (one virtual drive: pce_bram_sd.vhd in main.vhd, its mount buffer in mega65.vhd)
constant C_DEV_PCE_VDRIVES    : std_logic_vector(15 downto 0) := x"0102";     -- vdrives.vhd of the backup RAM
constant C_DEV_PCE_MOUNT      : std_logic_vector(15 downto 0) := x"0103";     -- mount buffer of the backup RAM file (2 KB)
-- P3: the MB128 file (drive 1 of the same vdrives.vhd)
constant C_DEV_PCE_MB128      : std_logic_vector(15 downto 0) := x"0104";     -- mount buffer of the MB128 file (128 KB)
constant C_DEV_PCE_CDLINK     : std_logic_vector(15 downto 0) := x"0105";     -- CD1: cd_link (pce_cd_link.vhd); its CSR
                                                                               -- (window 0xFFFF) is the one of the line CD-ROM
                                                                               -- (V1.0: only with C_PCE_CD)
constant C_DEV_PCE_SYSCARD    : std_logic_vector(15 downto 0) := x"0106";     -- CD1 S3: the System Card (pce_load device 2,
                                                                               -- ioctl index 0 "PCE"); not a menu line
                                                                               -- (V1.0: only with C_PCE_CD)
-- P3B: the sticks (padkit, vhdl/padkit; mega65.vhd)
constant C_DEV_PCE_PAD        : std_logic_vector(15 downto 0) := x"0107";     -- the register of the stick test screen
                                                                               -- (padkit pad_register.vhd, the Shell: stick_test.asm)
constant C_DEV_PCE_PADMODE    : std_logic_vector(15 downto 0) := x"0108";     -- read only, bit 0: the 6-button protocol is on
                                                                               -- (pce_core six_active): the key of a "follow" line
-- V1.0: the HuCard memory of the core (R6: the SDRAM, R3: block RAM; mega65.vhd)
constant C_DEV_PCE_HCMAX      : std_logic_vector(15 downto 0) := x"0109";     -- read only: the high word of the largest
                                                                               -- HuCard without its header: 0x0028 = 2.5 MB
                                                                               -- (R6), 0x0008 = 512 KB (R3); the Shell
                                                                               -- limit (PCE_HC_MAX in m2m-rom.asm)
constant C_DEV_VFILTERS      : std_logic_vector(15 downto 0) := x"010B";     -- HDMI filter coefficients (read-only BRAM, video_filters.vhd)

----------------------------------------------------------------------------------------------------------
-- Virtual Drive Management System
----------------------------------------------------------------------------------------------------------

-- Virtual drive management system (handled by vdrives.vhd and the firmware)
-- If you are not using virtual drives, make sure that:
--    C_VDNUM        is 0
--    C_VD_DEVICE    is x"EEEE"
--    C_VD_BUFFER    is (x"EEEE", x"EEEE")
-- Otherwise make sure that you wire C_VD_DEVICE in the qnice_ramrom_devices process and that you
-- have as many appropriately sized RAM buffers for disk images as you have drives
-- P2B: drive 0 is the backup RAM file (2048 bytes, the menu line "Backup RAM"; the Shell mounts
-- /pce/bram.sav at the start, see PCE_BRAM_AUTO in m2m-rom.asm)
type vd_buf_array is array(natural range <>) of std_logic_vector;
constant C_VDNUM              : natural := 2;                                          -- amount of virtual drives; maximum is 15
constant C_VD_DEVICE          : std_logic_vector(15 downto 0) := C_DEV_PCE_VDRIVES;    -- device number of vdrives.vhd device
constant C_VD_BUFFER          : vd_buf_array := (  C_DEV_PCE_MOUNT,                   -- drive 0: the backup RAM
                                                   C_DEV_PCE_MB128,                   -- drive 1: the MB128 (P3)
                                                   x"EEEE");                           -- Always finish the array using x"EEEE"

----------------------------------------------------------------------------------------------------------
-- System for handling simulated cartridges and ROM loaders
----------------------------------------------------------------------------------------------------------

type crtrom_buf_array is array(natural range<>) of std_logic_vector;
constant ENDSTR : character := character'val(0);

-- Cartridges and ROMs can be stored into QNICE devices, HyperRAM and SDRAM
constant C_CRTROMTYPE_DEVICE     : std_logic_vector(15 downto 0) := x"0000";
constant C_CRTROMTYPE_HYPERRAM   : std_logic_vector(15 downto 0) := x"0001";
constant C_CRTROMTYPE_SDRAM      : std_logic_vector(15 downto 0) := x"0002";           -- @TODO/RESERVED for future R4 boards

-- Types of automatically loaded ROMs:
-- If a mandatory file is missing, then the core outputs the missing file and goes fatal
constant C_CRTROMTYPE_MANDATORY  : std_logic_vector(15 downto 0) := x"0003";
constant C_CRTROMTYPE_OPTIONAL   : std_logic_vector(15 downto 0) := x"0004";

-- Manually loadable ROMs and cartridges as defined in config.vhd
--
-- If you are not using this, then make sure that:
--    C_CRTROMS_MAN_NUM   is 0
--    C_CRTROMS_MAN       is (x"EEEE", x"EEEE", x"EEEE")
-- Each entry of the array consists of two constants:
--    1) Type of CRT or ROM: Load to a QNICE device, load into HyperRAM, load into SDRAM
--    2) If (1) = QNICE device, then this is the device ID
--       else it is a 4k window in HyperRAM or in SDRAM
-- In case we are loading to a QNICE device, then the control and status register is located at the 4k window 0xFFFF.
-- @TODO: See @TODO for more details about the control and status register
-- V1.0: two lines; with the CD (C_PCE_CD, V1.1) a third one, the line CD-ROM:
--    C_CRTROMTYPE_DEVICE, C_DEV_PCE_CDLINK: CD-ROM (*.cue); the Shell loads it (pce_cd.asm), the menu polls
--    the CSR STATUS of cd_link (C_CRTROMS_MAN_NUM 3)
constant C_CRTROMS_MAN_NUM       : natural := 2;                                       -- Amount of manually loadable ROMs and carts, maximum is 16
constant C_CRTROMS_MAN           : crtrom_buf_array := ( C_CRTROMTYPE_DEVICE, C_DEV_PCE_HUCARD,  -- HuCard:     (*.pce, *.bin)
                                                         C_CRTROMTYPE_DEVICE, C_DEV_PCE_SGX,     -- SuperGrafx: (*.sgx)
                                                         x"EEEE");                     -- Always finish the array using x"EEEE"


-- Automatically loaded ROMs: These ROMs are loaded before the core starts
--
-- Works similar to manually loadable ROMs and cartridges and each line item has two additional parameters:
--    1) and 2) see above
--    3) Mandatory or optional ROM
--    4) Start address of ROM file name within C_CRTROM_AUTO_NAMES
-- If you are not using this, then make sure that:
--    C_CRTROMS_AUTO_NUM  is 0
--    C_CRTROMS_AUTO      is (x"EEEE", x"EEEE", x"EEEE", x"EEEE", x"EEEE")
-- How to pass the filenames of the ROMs to the framework:
--    C_CRTROMS_AUTO_NAMES is a concatenation of all filenames (see config.vhd's WHS_DATA for an example of how to concatenate)
--    The start addresses of the filename can be determined similarly to how it is done in config.vhd's HELP_x_START
--    using a concatenated addition and VHDL's string length operator.
--    IMPORTANT: a) The framework is not doing any consistency or error check when it comes to C_CRTROMS_AUTO_NAMES, so you
--                  need to be extra careful that the string itself plus the start position of the namex are correct.
--               b) Don't forget to zero-terminate each of your substrings of C_CRTROMS_AUTO_NAMES by adding "& ENDSTR;"
--               c) Don't forget to finish the C_CRTROMS_AUTO array with x"EEEE"

-- PC Engine: none (a HuCard needs no BIOS)
constant C_CRTROMS_AUTO_NUM      : natural := 0;                                       -- Amount of automatically loadable ROMs and carts, maximum is 16
constant C_CRTROMS_AUTO_NAMES    : string  := "" & ENDSTR;
constant C_CRTROMS_AUTO          : crtrom_buf_array := ( x"EEEE", x"EEEE", x"EEEE", x"EEEE",
                                                         x"EEEE");                     -- Always finish the array using x"EEEE"

----------------------------------------------------------------------------------------------------------
-- Audio filters
--
-- If you use audio filters, then you need to copy the correct values from the MiSTer core
-- that you are porting: sys/sys_top.v
----------------------------------------------------------------------------------------------------------

-- Sample values from the C64: @TODO: Adjust to your needs
constant audio_flt_rate : std_logic_vector(31 downto 0) := std_logic_vector(to_signed(7056000, 32));
constant audio_cx       : std_logic_vector(39 downto 0) := std_logic_vector(to_signed(4258969, 40));
constant audio_cx0      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(3, 8));
constant audio_cx1      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(2, 8));
constant audio_cx2      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(1, 8));
constant audio_cy0      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed(-6216759, 24));
constant audio_cy1      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed( 6143386, 24));
constant audio_cy2      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed(-2023767, 24));
constant audio_att      : std_logic_vector( 4 downto 0) := "00000";
constant audio_mix      : std_logic_vector( 1 downto 0) := "00"; -- 0 - no mix, 1 - 25%, 2 - 50%, 3 - 100% (mono)

----------------------------------------------------------------------------------------------------------
-- File browser of the Shell
----------------------------------------------------------------------------------------------------------

-- The file browser keeps the names of the current folder in a RAM of the framework (QNICE device
-- 0x0008, see M2M/rom/dirbrowse.asm) and its list in the QNICE RAM. C_FB_NAMES_AW is the address
-- width of the RAM in 16-bit words: 12 = 4K words (2 RAMB36) .. 16 = 64K words (32 RAMB36).
-- 16 holds about 2,800 names of 45 characters. CORE/m2m-rom/make_rom.sh passes it to the Shell.
constant C_FB_NAMES_AW        : natural := 16;

end package globals;

