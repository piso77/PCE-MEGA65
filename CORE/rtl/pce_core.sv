//============================================================================
//  PC Engine for MEGA65: the MiSTer TurboGrafx16 core without the MiSTer framework
//
//  Based on TurboGrafx16.sv of the MiSTer core (MiSTer-devel/TurboGrafx16_MiSTer 827d45f)
//  and on pce_p0_top.sv of the P0 study. This file keeps the logic of TurboGrafx16.sv for
//  what P1, P2 and P2B support and drops the rest:
//
//    kept     pce_top (CPU, VCE, VDC, SuperGrafx VDC + VPC, RAM, Populous RAM), the HuCard
//             download (512-byte header, SuperGrafx by the file type, Populous detection,
//             ROM Data Swap), the palette RAM, color_mix, the PSG low-pass filter, the audio
//             mixer and the Master Audio Boost compressor, the input logic of the pads (P2B:
//             pads 1 and 2, the 6-button pads of the "Controller: 6 Buttons" option and the
//             Turbo Tap of the "Turbo Tap" option, as upstream; P3: the 6-button protocol also
//             as "Auto": only for HuCards of 2.5 MB, see six_active)
//    changed  P2: the HuCard ROM is in the SDRAM of the R6 board (rtl/sdram.v of the fork,
//             MEGA65 version, on clk_ram as upstream), up to 2.5 MB plus a header (Street
//             Fighter II); the download comes as bytes (pce_load.vhd) and is put together
//             into the 16-bit words of hps_io WIDE here, ioctl_wait holds the loader until a
//             word is in the SDRAM; with no HuCard loaded
//             the ROM reads FFh (the CPU then only reads, the VCE keeps the video timing);
//             the video runs on clk_sys (upstream: CLK_VIDEO = 2 x clk_sys), the pixel
//             enable is VIDEO_CE_FS itself; pause holds the CPU (CPU_PAUSE_EN) and mutes the
//             audio; P2B: the backup RAM (2 KB, open at page F7 as upstream does without the
//             CD unit) is outside (vhdl/pce_bram_sd.vhd: one file on the SD card for all
//             HuCards), the bram_* ports are BRM_* of pce_top
//    CD1      the CD-ROM unit of pce_top (CD_UNIT 1: SCSI, ADPCM with the MSM5205, CD-DA and
//             subcode FIFOs, the CD RAM and the Super CD RAM in the SDRAM) and its link to the drive
//             of the Shell (vhdl/pce_cd_link.vhd), wired as TurboGrafx16.sv does with hps_ext and
//             ioctl; the CD unit is on only in CD mode (cd_en: the System Card was loaded with CTRL
//             bit 0 of cd_link set; upstream: cd_en for a mounted image); the audio mix with CD-DA
//             and ADPCM as upstream (the boost options off); pause also stops the CD unit.
//             V1.0: only with the parameter CD = 1 (main.vhd G_CD, C_PCE_CD of globals.vhd); V1.0
//             builds CD = 0: pce_top without the CD unit (CD_UNIT 0, as P1 to P3), never CD mode
//    V1.0     the MEGA65 R3 board has no SDRAM: with the parameter ROM_SDRAM = 0 the HuCard ROM is
//             512 KB of block RAM, the path of P1 (no wait states, no ioctl_wait; the SDRAM pins
//             idle); 1 (every other board): the SDRAM of P2. main.vhd G_ROM_SDRAM, from the board
//             (mega65.vhd). The CD needs the SDRAM (its CD RAM): CD = 1 only with ROM_SDRAM = 1
//    dropped  Arcade Card (CD3), cheats, turbo buttons, mouse, pachinko, XE-1AP, SNAC, DDR3, OSD
//             button
//
//  Every name is declared before its first use (Vivado Synth 8-3848, xsim implicit nets).
//
//  MEGA65 port done by Paolo Pisati <p.pisati@gmail.com> in 2026. The machine HDL of the
//  MiSTer core carries no license (see CORE/p1/NOTES.md, open issues).
//============================================================================

module pce_core
#(
	parameter CD = 0,               // V1.0: 1 = the CD unit (CD1), 0 = HuCards only (V1.0)
	parameter ROM_SDRAM = 1         // V1.0: 1 = the HuCard ROM in the SDRAM (R6), 0 = 512 KB of BRAM (R3)
)
(
	input         clk_sys,          // 42.954545 MHz
	input         clk_ram,          // 85.909091 MHz = 2 x clk_sys, rising edges aligned (SDRAM controller)
	input         clk_ram_dq,       // clk_ram 270 degrees later: the SDRAM read data pad registers
	input         sdram_init,       // MMCM not locked (clk_ram domain): SDRAM power-up sequence
	input         reset,            // any reset of the framework (synchronous)
	input         pause,            // hold the CPU and mute the audio (menu open)

	// options (MiSTer status bits of TurboGrafx16.sv in brackets)
	input         overscan,         // Overscan: Visible (242 lines) [17]
	input         border_black,     // Border Color: Black [15]
	input         sprites_extra,    // Sprites per line: Extra [11]
	input         raw_rgb,          // Colors: Raw RGB [28]
	input   [1:0] audio_boost,      // Master Audio Boost: 0 no, 1 2x, 2 4x [19:18]
	input         rom_swap,         // ROM Data Swap (bit-reversed dumps) [3]

	// pads 1 and 2, active high, MiSTer order: 0 right, 1 left, 2 down, 3 up, 4 I, 5 II,
	// 6 Select, 7 Run, 8 III, 9 IV, 10 V, 11 VI (III-VI: 6-button pads)
	input  [11:0] joy_0,
	input  [11:0] joy_1,
	input         six_on,           // "6-button pad: On" (upstream Controller: 6 Buttons [30:29] = 2)
	input         six_auto,         // P3: "6-button pad: Auto": the protocol only for HuCards of 2.5 MB
	output        six_active,       // P3: the 6-button protocol is on (main.vhd: the keys of pad 1)
	input         turbotap,         // Turbo Tap [2]: pad 2 (and none as pads 3-5) after pad 1

	// backup RAM (pce_top BRM_*): outside, vhdl/pce_bram_sd.vhd
	output [10:0] bram_addr,
	output  [7:0] bram_data,
	output        bram_wr,
	input   [7:0] bram_q,
	// P3: the MB128 (Memory Base 128) on the pad port, as TurboGrafx16.sv wires it (mb128_ena,
	// mb128_Active); its RAM for the file through the bk port of mb128.sv (pce_bram_sd.vhd)
	input         mb128_ena,        // the menu line "MB128" (upstream: status[21], MB128 Enabled)
	input         mb128_clk,        // the clock of the bk port (the QNICE clock)
	input  [15:0] mb128_addr,       // bk_address: 16-bit words of the file
	input  [15:0] mb128_din,
	input         mb128_we,
	output [15:0] mb128_dout,
	output        mb128_written,    // bk_written (clk_sys): set by every bit that the MB128 writes

	// CD1: the CD unit and its link (vhdl/pce_cd_link.vhd); all on clk_sys
	input         cd_mode,          // CTRL bit 0 of cd_link: CD mode after the end of the next download
	output        cd_en,            // CD mode: the CD unit is on
	output [95:0] cd_comm,          // the bytes of a command (pce_top CD_COMM)
	output        cd_comm_send,
	output        cd_dout_send,     // data from the CPU (MODESELECT6)
	output        cd_data_end,      // can read next
	output        cd_reset,         // the SCSI reset of the CPU (a level)
	input  [15:0] cd_stat,          // status | message << 8
	input         cd_stat_get,
	input         cd_dout_req,
	input   [7:0] cd_data,          // a byte for the SCSI FIFO
	input         cd_data_wr,
	input         cd_dm,

	// HuCard download from pce_load.vhd: bytes in order from offset 0 (hps_io ioctl, 8 bit)
	input         ioctl_download,
	input   [7:0] ioctl_index,      // 0: PC Engine / TurboGrafx-16, 1: SuperGrafx
	input         ioctl_wr,
	input  [24:0] ioctl_addr,
	input   [7:0] ioctl_dout,
	output        ioctl_wait,
	input         eject,            // one clock: forget the HuCard

	// video: 24-bit color, active high syncs and blanks
	output reg    ce_pix = 1'b0,
	output  [7:0] vid_r,
	output  [7:0] vid_g,
	output  [7:0] vid_b,
	output        vid_hs,
	output        vid_vs,
	output        vid_hblank,
	output        vid_vblank,

	// audio, signed
	output [15:0] audio_l,
	output [15:0] audio_r,

	output reg    card_loaded = 1'b0,

	// SDRAM (R6: IS42S16320F-6) with the HuCard ROM; the chip clock comes from the wrapper
	// (ROM_SDRAM = 0: unused, the pins idle)
	output [12:0] SDRAM_A,
	output  [1:0] SDRAM_BA,
	inout  [15:0] SDRAM_DQ,
	output        SDRAM_DQML,
	output        SDRAM_DQMH,
	output        SDRAM_nCS,
	output        SDRAM_nWE,
	output        SDRAM_nRAS,
	output        SDRAM_nCAS,
	output        SDRAM_CKE
);

//////////////////////////////////////////////////////////////////////////////
// Declarations (all of them first, see the header)
//////////////////////////////////////////////////////////////////////////////

wire        cart_download;
reg         old_download = 1'b0;
reg   [5:0] eject_cnt = 6'd0;
wire        core_reset;

// HuCard download and ROM
reg   [7:0] lo_byte = 8'd0;
reg  [15:0] word_in = 16'd0;
reg         rom_wr = 1'b0;          // toggles: a word for the SDRAM (we_req); BRAM: a write pulse
// ioctl_wait from a register of its own, not an output reg: xsim gives the VHDL port of main.vhd
// no value until a Verilog output reg first changes (its initializer makes no event), so
// pce_load.vhd saw X and waited forever after the first byte; the hardware is the same
reg         ioctl_wait_r = 1'b0;
wire        rom_wrack;              // the SDRAM controller's we_ack (clk_ram)
wire [15:0] romwr_d;
reg  [23:0] romwr_a = 24'd0;
reg   [1:0] populous = 2'b00;
reg         sgx = 1'b0;
wire [21:0] rom_rdaddr;
wire        rom_rd;
wire        ce_rom;
wire        rom_rdy;                // the SDRAM controller's rd_rdy (clk_ram); BRAM: always 1
wire  [7:0] rom_dout;               // the SDRAM controller's dout (clk_ram); BRAM: the read byte
wire  [7:0] rom_data;

// CD1: the CD unit
reg         cd_en_r = 1'b0;
wire [21:0] cd_ram_a;               // CD RAM / Super CD RAM: "1000" & CPU_A(17:0)
wire        cd_ram_rd, cd_ram_wr;
wire  [7:0] cd_ram_do;
wire        wr_dl;                  // a download word is on its way into the SDRAM

// pads
wire  [1:0] joy_out;
wire  [3:0] joy_in;
reg  [15:0] joy_data;
reg   [3:0] joy_latch = 4'h0;
reg   [2:0] joy_port = 3'd0;
reg   [1:0] last_gp = 2'b00;
reg         high_buttons = 1'b0;
wire        sf2_card;               // P3: the HuCard has 2.5 MB (ROM_SZ = 280h, the SF2 mapper)
wire        six_button;             // P3: On, or Auto with a 2.5 MB HuCard

// video
wire  [2:0] r, g, b;
wire        hs, vs, hbl, vbl;
wire        bw;
wire        ce_vid;
reg   [2:0] r_d = 3'd0, g_d = 3'd0, b_d = 3'd0;
reg         hs_d = 1'b0, vs_d = 1'b0, hbl_d = 1'b1, vbl_d = 1'b1, bw_d = 1'b0;
wire [23:0] pal_color;
wire  [7:0] r1, g1, b1;

// audio
wire [15:0] cdda_sl, cdda_sr, adpcm_s, psg_sl, psg_sr;
reg   [4:0] div_audio = 5'd0;
reg         psg_ce = 1'b0;
reg         adpcm_ce = 1'b0;
wire [15:0] psg_l_filt, psg_r_filt;
wire [15:0] adpcm_filt;
reg  [16:0] adpcm_boost = 17'd0;
reg  [17:0] pre_l = 18'd0, pre_r = 18'd0;
reg  [17:0] audio_lr = 18'd0, audio_rr = 18'd0;
reg  [15:0] cmp_l = 16'd0, cmp_r = 16'd0;
wire [15:0] mix_l, mix_r;

//////////////////////////////////////////////////////////////////////////////
// Reset, download, eject
//////////////////////////////////////////////////////////////////////////////

assign cart_download = ioctl_download & (ioctl_index[5:0] <= 6'h01);

always @(posedge clk_sys) begin
	old_download <= cart_download;
	if (eject) begin
		card_loaded <= 1'b0;
		eject_cnt   <= 6'd63;
	end else if (eject_cnt != 6'd0)
		eject_cnt <= eject_cnt - 6'd1;
	if (cart_download)
		card_loaded <= 1'b0;
	else if (old_download)
		card_loaded <= 1'b1;
end

assign core_reset = reset | (eject_cnt != 6'd0);

// CD1: CD mode follows CTRL bit 0 of cd_link at the end of a download (the System Card) and ends
// with the start of the next download or an eject (upstream: on with a mounted image, off with a
// cart download; an eject of the disc keeps it, as the drive is then empty)
always @(posedge clk_sys) begin
	if (cart_download | eject | (CD == 0))
		cd_en_r <= 1'b0;
	else if (old_download)
		cd_en_r <= cd_mode;
end

assign cd_en = cd_en_r;

//////////////////////////////////////////////////////////////////////////////
// The machine
//////////////////////////////////////////////////////////////////////////////

pce_top #(.LITE(0), .CD_UNIT(CD), .CHEATS(0)) pce_top
(
	.RESET(core_reset | cart_download),
	.COLD_RESET(cart_download),

	.CLK(clk_sys),

	.ROM_RD(rom_rd),
	.ROM_RDY(rom_rdy),
	.ROM_A(rom_rdaddr),
	.ROM_DO(rom_data),
	.ROM_SZ(romwr_a[23:12]),
	.ROM_POP(populous[romwr_a[9]]),
	.ROM_CLKEN(ce_rom),

	.BRM_A(bram_addr),
	.BRM_DO(bram_q),
	.BRM_DI(bram_data),
	.BRM_WE(bram_wr),

	.GG_EN(1'b0),
	.GG_CODE(129'd0),
	.GG_RESET(1'b0),
	.GG_AVAIL(),

	.SP64(sprites_extra),
	.SGX(sgx),

	.JOY_OUT(joy_out),
	.JOY_IN(joy_in),

	.CD_EN(cd_en_r),
	.AC_EN(1'b0),                    // CD3: the Arcade Card

	.CD_RAM_A(cd_ram_a),
	.CD_RAM_DO(cd_ram_do),
	.CD_RAM_DI(rom_data),            // the SDRAM read data, as ROM_DO (upstream: the same bus)
	.CD_RAM_RD(cd_ram_rd),
	.CD_RAM_WR(cd_ram_wr),

	.CD_STAT(cd_stat[7:0]),
	.CD_MSG(cd_stat[15:8]),
	.CD_STAT_GET(cd_stat_get),

	.CD_COMM(cd_comm),
	.CD_COMM_SEND(cd_comm_send),

	.CD_DOUT_REQ(cd_dout_req),
	.CD_DOUT(),                      // the Shell does not need the 10 bytes of MODESELECT6
	.CD_DOUT_SEND(cd_dout_send),

	.CD_REGION(1'b0),                // CD3: the US System Card
	.CD_RESET(cd_reset),

	.CD_DATA(cd_data),
	.CD_DATA_WR(cd_data_wr),
	.CD_AUDIO_WR(1'b0),              // CD2: CD-DA and subcode
	.CD_SUBCD_WR(1'b0),
	.CD_DATA_END(cd_data_end),
	.CD_DM(cd_dm),

	.CDDA_SL(cdda_sl),
	.CDDA_SR(cdda_sr),
	.ADPCM_S(adpcm_s),
	.PSG_SL(psg_sl),
	.PSG_SR(psg_sr),

	.BG_EN(1'b1),
	.SPR_EN(1'b1),
	.GRID_EN(2'd0),
	.CPU_PAUSE_EN(pause),

	.ReducedVBL(overscan),
	.BORDER_EN(~border_black),
	.VIDEO_R(r),
	.VIDEO_G(g),
	.VIDEO_B(b),
	.VIDEO_BW(bw),
	.VIDEO_CE(),
	.VIDEO_CE_FS(ce_vid),
	.VIDEO_VS(vs),
	.VIDEO_HS(hs),
	.VIDEO_HBL(hbl),
	.VIDEO_VBL(vbl)
);

//////////////////////////////////////////////////////////////////////////////
// HuCard ROM in the SDRAM (P2): up to 2.5 MB plus a 512-byte header
//
// rtl/sdram.v of the fork (MEGA65 version) on clk_ram = 2 x clk_sys, as upstream: a ROM read
// starts with the CPU's clkref (ce_rom) and is in rom_dout, with rom_rdy, on the clk_ram edge
// before the clk_sys edge where the CPU looks at ROM_RDY (no wait states). On that same clk_sys
// edge HUC6280.vhd takes the data bus into its CPU_DI register, which the CPU core uses one
// clock later: rom_dout must go to ROM_DO directly, as upstream does (a clk_sys register in
// between makes the CPU take the data of the read before in the 7.16 MHz mode). The download
// writes 16-bit words with the we_req / we_ack toggle (rom_wr); ioctl_wait holds pce_load.vhd
// from the second byte of a word until the word is in the SDRAM, as upstream does with the
// ioctl_wait of hps_io.
//
// The file goes in as it is, header included, at byte offset romwr_a; reads add 200h when the
// file has a 512-byte header (romwr_a bit 9), as upstream does. The Shell refuses files above
// 2.5 MB plus 512 bytes (Street Fighter II with a header).
//
// CD1: the CD RAM (64 KB, banks 80-87) and the Super CD RAM (192 KB, banks 68-7F) are in the same
// SDRAM, as upstream maps them: byte address {001, cd_ram_a} = 600000h-63FFFFh (bank 0, above
// the 2.5 MB of the largest HuCard). In a CPU cycle the CPU reads or writes exactly one of ROM or
// CD RAM (pce_top gates ROM_RD with CD_RAM_CS_N in CD mode), so the slot of the cycle serves it:
// the SDRAM schedule of P2 does not change. A write of the CPU is a byte write (we): the same byte
// on both halves of the word, DQMH / DQML mask the other one (sdram.v, byte masks at q = 3).
// The download keeps the write address until its last word is in (ioctl_wait_r), as upstream
// keeps it while cart_download is high.
//////////////////////////////////////////////////////////////////////////////

assign romwr_d = rom_swap ?
		{ word_in[8], word_in[9], word_in[10], word_in[11], word_in[12], word_in[13], word_in[14], word_in[15],
		  word_in[0], word_in[1], word_in[2],  word_in[3],  word_in[4],  word_in[5],  word_in[6],  word_in[7] }
		: word_in;

generate if (CD != 0 && ROM_SDRAM == 0) begin : g_cd_needs_sdram
	$error("pce_core: CD = 1 needs ROM_SDRAM = 1 (the CD RAM is in the SDRAM)");
end endgenerate

generate if (ROM_SDRAM != 0) begin : g_rom_sdram

always @(posedge clk_sys) begin
	if (ioctl_wr & cart_download) begin
		if (~ioctl_addr[0])
			lo_byte <= ioctl_dout;
		else begin
			word_in    <= {ioctl_dout, lo_byte};
			rom_wr     <= ~rom_wr;
			ioctl_wait_r <= 1'b1;
		end
	end

	if (~old_download && cart_download) begin
		romwr_a  <= 24'd0;
		populous <= 2'b11;
		sgx      <= ioctl_index[0];
	end else if (ioctl_wait_r && rom_wr == rom_wrack) begin
		ioctl_wait_r <= 1'b0;
		if ((romwr_a[23:4] == 'h212) || (romwr_a[23:4] == 'h1f2)) begin
			case (romwr_a[3:0])
				 6: if (romwr_d != 'h4F50) populous[romwr_a[13]] <= 1'b0;
				 8: if (romwr_d != 'h5550) populous[romwr_a[13]] <= 1'b0;
				10: if (romwr_d != 'h4F4C) populous[romwr_a[13]] <= 1'b0;
				12: if (romwr_d != 'h5355) populous[romwr_a[13]] <= 1'b0;
				default: ;
			endcase
		end
		romwr_a <= romwr_a + 24'd2;
	end
end

sdram #(.CLK_DDIO(0), .DQ_CLK(1)) rom_sdram
(
	.SDRAM_DQ(SDRAM_DQ),
	.SDRAM_A(SDRAM_A),
	.SDRAM_DQML(SDRAM_DQML),
	.SDRAM_DQMH(SDRAM_DQMH),
	.SDRAM_BA(SDRAM_BA),
	.SDRAM_nCS(SDRAM_nCS),
	.SDRAM_nWE(SDRAM_nWE),
	.SDRAM_nRAS(SDRAM_nRAS),
	.SDRAM_nCAS(SDRAM_nCAS),
	.SDRAM_CLK(),
	.SDRAM_CKE(SDRAM_CKE),

	.init(sdram_init),
	.clk(clk_ram),
	.clk_dq(clk_ram_dq),
	.clkref(ce_rom),

	.raddr(rom_rd ? {3'b000, rom_rdaddr + (romwr_a[9] ? 22'h200 : 22'h0)} : {3'b001, cd_ram_a}),
	.rd((rom_rd | cd_ram_rd) & ce_rom),
	.rd_rdy(rom_rdy),
	.dout(rom_dout),

	.waddr(wr_dl ? {1'b0, romwr_a} : {3'b001, cd_ram_a}),
	.din(wr_dl ? romwr_d : {cd_ram_do, cd_ram_do}),
	.we(~wr_dl & cd_ram_wr & ce_rom),
	.we_req(rom_wr),
	.we_ack(rom_wrack)
);

assign wr_dl    = cart_download | ioctl_wait_r;

end else begin : g_rom_bram

//////////////////////////////////////////////////////////////////////////////
// V1.0, R3: the HuCard ROM in 512 KB of BRAM (the path of P1), written as 16-bit words, read as
// bytes
//
// The file goes in as it is, header included, at byte offset romwr_a; reads add 200h when the
// file has a 512-byte header (romwr_a bit 9), as upstream does. Both addresses wrap at 512 KB,
// so a 512 KB HuCard with header (524800 bytes) also fits: its last 512 bytes land on the
// header. The Shell refuses bigger files (the core reports its limit: C_DEV_PCE_HCMAX of
// mega65.vhd). A read takes one clk_sys (the registered BRAM output), no wait states
// (ROM_RDY 1), no ioctl_wait: one word per two download bytes, at once. The SDRAM pins idle.
//////////////////////////////////////////////////////////////////////////////

wire [18:0] rom_ba = rom_rdaddr[18:0] + (romwr_a[9] ? 19'h200 : 19'h0);
reg   [7:0] rom_q_lo = 8'hFF;
reg   [7:0] rom_q_hi = 8'hFF;
reg         rom_q_sel = 1'b0;

always @(posedge clk_sys) begin
	rom_wr <= 1'b0;
	if (ioctl_wr & cart_download) begin
		if (~ioctl_addr[0])
			lo_byte <= ioctl_dout;
		else begin
			word_in <= {ioctl_dout, lo_byte};
			rom_wr  <= 1'b1;
		end
	end

	if (~old_download && cart_download) begin
		romwr_a  <= 24'd0;
		populous <= 2'b11;
		sgx      <= ioctl_index[0];
	end else if (rom_wr & cart_download) begin
		if ((romwr_a[23:4] == 'h212) || (romwr_a[23:4] == 'h1f2)) begin
			case (romwr_a[3:0])
				 6: if (romwr_d != 'h4F50) populous[romwr_a[13]] <= 1'b0;
				 8: if (romwr_d != 'h5550) populous[romwr_a[13]] <= 1'b0;
				10: if (romwr_d != 'h4F4C) populous[romwr_a[13]] <= 1'b0;
				12: if (romwr_d != 'h5355) populous[romwr_a[13]] <= 1'b0;
				default: ;
			endcase
		end
		romwr_a <= romwr_a + 24'd2;
	end
end

(* ram_style = "block" *) reg [7:0] rom_lo [0:262143];
(* ram_style = "block" *) reg [7:0] rom_hi [0:262143];

integer i;
initial begin
	for (i = 0; i < 262144; i = i + 1) begin
		rom_lo[i] = 8'hFF;
		rom_hi[i] = 8'hFF;
	end
end

always @(posedge clk_sys) begin
	if (rom_wr & cart_download) begin
		rom_lo[romwr_a[18:1]] <= romwr_d[7:0];
		rom_hi[romwr_a[18:1]] <= romwr_d[15:8];
	end
end

always @(posedge clk_sys) begin
	rom_q_lo  <= rom_lo[rom_ba[18:1]];
	rom_q_hi  <= rom_hi[rom_ba[18:1]];
	rom_q_sel <= rom_ba[0];
end

assign rom_dout   = rom_q_sel ? rom_q_hi : rom_q_lo;
assign rom_rdy    = 1'b1;
assign rom_wrack  = 1'b0;
assign wr_dl      = 1'b0;

assign SDRAM_A    = 13'd0;
assign SDRAM_BA   = 2'd0;
assign SDRAM_DQ   = 16'hZZZZ;
assign SDRAM_DQML = 1'b0;
assign SDRAM_DQMH = 1'b0;
assign SDRAM_nCS  = 1'b1;
assign SDRAM_nWE  = 1'b1;
assign SDRAM_nRAS = 1'b1;
assign SDRAM_nCAS = 1'b1;
assign SDRAM_CKE  = 1'b0;

end endgenerate

assign rom_data   = ~card_loaded ? 8'hFF : rom_dout;
assign ioctl_wait = ioctl_wait_r;

//////////////////////////////////////////////////////////////////////////////
// Pads (TurboGrafx16.sv input logic: 2 or 6 buttons, Turbo Tap; no turbo buttons, mouse,
// pachinko, XE-1AP)
//
// The CPU writes SEL (joy_out[0]) and CLR (joy_out[1]) and reads 4 bits, active low: SEL 1
// up, right, down, left; SEL 0 I, II, Select, Run. CLR high starts a scan: the Turbo Tap at
// pad 1 again, and a 6-button pad switches between its two halves on every CLR (high_buttons):
// in the second half SEL 1 reads 0000 (all directions at once: how a game finds the pad) and
// SEL 0 reads III, IV, V, VI. The Turbo Tap goes to the next pad on every rising edge of SEL
// while CLR is low: pad 1, pad 2, then pads 3-5 (none plugged in: nothing pressed). Without
// the Turbo Tap every read is pad 1, as with a pad in the port of the console.
//////////////////////////////////////////////////////////////////////////////

always @(*) begin
	case (joy_port)
		3'd0:    joy_data = ~{4'hF, joy_0[11:8], joy_0[1], joy_0[2], joy_0[0], joy_0[3], joy_0[7:6], joy_0[5:4]};
		3'd1:    joy_data = ~{4'hF, joy_1[11:8], joy_1[1], joy_1[2], joy_1[0], joy_1[3], joy_1[7:6], joy_1[5:4]};
		default: joy_data = 16'h0FFF;    // pads 3-5 (none plugged in) and beyond
	endcase
end

always @(posedge clk_sys) begin
	if (core_reset | cart_download | ~six_button)
		high_buttons <= 1'b0;

	joy_latch <= joy_data[{high_buttons, joy_out[0], 2'b00} +: 4];
	last_gp   <= joy_out;

	if (joy_out[1]) begin
		joy_port  <= 3'd0;
		joy_latch <= 4'h0;
		if (~last_gp[1] && six_button)
			high_buttons <= ~high_buttons;
	end else if (joy_out[0] && ~last_gp[0] && turbotap)
		joy_port <= joy_port + 3'd1;
end

// P3: the MB128 sits between the console and the pads, as upstream: CLR clocks it, SEL is its
// data, and while it is active it answers instead of the pads (with the menu line "MB128" off
// it never sees a clock)
wire       mb128_active;
wire [3:0] mb128_data;

MB128 i_mb128
(
	.reset      (core_reset | cart_download),
	.clk_sys    (clk_sys),
	.i_Clk      (mb128_ena & joy_out[1]),
	.i_Data     (joy_out[0]),
	.o_Active   (mb128_active),
	.o_Data     (mb128_data),
	.bk_clk     (mb128_clk),
	.bk_address (mb128_addr),
	.bk_din     (mb128_din),
	.bk_dout    (mb128_dout),
	.bk_we      (mb128_we),
	.bk_written (mb128_written)
);

assign joy_in = (mb128_ena & mb128_active) ? mb128_data : joy_latch;

// P3: "6-button pad: Auto" turns the 6-button protocol on only for a HuCard of 2.5 MB: ROM_SZ =
// 280h, the size at which pce_top switches on the SF2 mapper (romwr_a counts the bytes of the
// download, a 512-byte header does not change bits 23-12). Street Fighter II' Champion Edition
// is the only HuCard among upstream's 6-button games; with any other card a game that knows
// only the 2-button pad would see all four directions held in every other frame (the second
// half of the pad reads 0000 on SEL 1, as a real Avenue Pad 6 switched to 6 buttons does).
// No HuCard loaded (card_loaded low: during a download, after an eject): the size does not count.
assign sf2_card   = card_loaded & (romwr_a[23:12] == 12'h280);
assign six_button = six_on | (six_auto & sf2_card);
assign six_active = six_button;

//////////////////////////////////////////////////////////////////////////////
// Video: palette and color_mix on clk_sys; the inputs are delayed by one clock so that
// the palette RAM output and the syncs belong to the same pixel
//////////////////////////////////////////////////////////////////////////////

always @(posedge clk_sys) begin
	ce_pix <= ce_vid;
	r_d    <= r;
	g_d    <= g;
	b_d    <= b;
	bw_d   <= bw;
	hs_d   <= hs;
	vs_d   <= vs;
	hbl_d  <= hbl;
	vbl_d  <= vbl;
end

dpram #(
	.addr_width(9),
	.data_width(24),
	.mem_init_file("../palette.mif")
) palette_ram (
	.clock(clk_sys),
	.address_a({g,r,b}),
	.data_a(24'd0),
	.enable_a(1'b1),
	.wren_a(1'b0),
	.q_a(pal_color),
	.cs_a(1'b1),
	.address_b(9'd0),
	.data_b(24'd0),
	.enable_b(1'b1),
	.wren_b(1'b0),
	.q_b(),
	.cs_b(1'b1)
);

assign {r1, g1, b1} = raw_rgb ? {{r_d,r_d,r_d[2:1]}, {g_d,g_d,g_d[2:1]}, {b_d,b_d,b_d[2:1]}} : pal_color;

color_mix color_mix
(
	.clk_vid(clk_sys),
	.ce_pix(ce_pix),
	.mix(bw_d ? 3'd5 : 3'd0),

	.R_in(r1),
	.G_in(g1),
	.B_in(b1),
	.HSync_in(hs_d),
	.VSync_in(vs_d),
	.HBlank_in(hbl_d),
	.VBlank_in(vbl_d),

	.R_out(vid_r),
	.G_out(vid_g),
	.B_out(vid_b),
	.HSync_out(vid_hs),
	.VSync_out(vid_vs),
	.HBlank_out(vid_hblank),
	.VBlank_out(vid_vblank)
);

//////////////////////////////////////////////////////////////////////////////
// Audio (TurboGrafx16.sv: PSG low-pass, mixer, Master Audio Boost; CD1: CD-DA and ADPCM with its
// low-pass as upstream, "CD Audio Boost" and "ADPCM Audio Boost" off: status[20] and [22] = 0)
//////////////////////////////////////////////////////////////////////////////

localparam [3:0] comp_f1 = 4;
localparam [3:0] comp_a1 = 2;
localparam       comp_x1 = ((32767 * (comp_f1 - 1)) / ((comp_f1 * comp_a1) - 1)) + 1; // +1 to make sure it won't overflow
localparam       comp_b1 = comp_x1 * comp_a1;

localparam [3:0] comp_f2 = 8;
localparam [3:0] comp_a2 = 4;
localparam       comp_x2 = ((32767 * (comp_f2 - 1)) / ((comp_f2 * comp_a2) - 1)) + 1; // +1 to make sure it won't overflow
localparam       comp_b2 = comp_x2 * comp_a2;

function [15:0] compr;
	input [15:0] inp;
	input        boost4;
	reg   [15:0] v, v1, v2;
	begin
		v  = inp[15] ? (~inp) + 1'd1 : inp;
		v1 = (v < comp_x1[15:0]) ? (v * comp_a1) : (((v - comp_x1[15:0])/comp_f1) + comp_b1[15:0]);
		v2 = (v < comp_x2[15:0]) ? (v * comp_a2) : (((v - comp_x2[15:0])/comp_f2) + comp_b2[15:0]);
		v  = boost4 ? v2 : v1;
		compr = inp[15] ? ~(v-1'd1) : v;
	end
endfunction

always @(posedge clk_sys) begin
	div_audio <= div_audio + 1'd1;
	adpcm_ce  <= &div_audio[4:0];
	psg_ce    <= &div_audio[3:0];
end

IIR_filter #(
	.coeff_x   (0.00200339512841342642),
	.coeff_x0  (2),
	.coeff_x1  (1),
	.coeff_x2  (0),
	.coeff_y0  (-1.95511712863912712201),
	.coeff_y1  (0.95667938324280066276),
	.coeff_y2  (0),
	.stereo    (1)
) psg_filter (
	.clk       (clk_sys),
	.reset     (core_reset),         // upstream: open (0); the reset clears the filter state, so that
	                                 // the simulation starts at 0 like the FPGA does (no X forever)
	.ce        (psg_ce),
	.sample_ce (1'b1),
	.cx(40'd0), .cx0(8'd0), .cx1(8'd0), .cx2(8'd0), .cy0(24'd0), .cy1(24'd0), .cy2(24'd0),
	.input_l   (psg_sl),
	.input_r   (psg_sr),
	.output_l  (psg_l_filt),
	.output_r  (psg_r_filt)
);

IIR_filter #(
	.coeff_x   (0.00002488367092441635),
	.coeff_x0  (3),
	.coeff_x1  (3),
	.coeff_x2  (1),
	.coeff_y0  (-2.94383188882174362533),
	.coeff_y1  (2.88923013608993572987),
	.coeff_y2  (-0.94537670406128904155),
	.stereo    (0)
) adpcm_filter (
	.clk       (clk_sys),
	.reset     (core_reset),         // as the PSG filter
	.ce        (adpcm_ce),
	.sample_ce (1'b1),
	.cx(40'd0), .cx0(8'd0), .cx1(8'd0), .cx2(8'd0), .cy0(24'd0), .cy1(24'd0), .cy2(24'd0),
	.input_l   (adpcm_s),
	.input_r   (16'd0),
	.output_l  (adpcm_filt),
	.output_r  ()
);

always @(posedge clk_sys) begin
	adpcm_boost <= {adpcm_filt[15], adpcm_filt};     // "ADPCM Audio Boost" off
	pre_l    <= {{2{cdda_sl[15]}}, cdda_sl} + {{2{psg_l_filt[15]}}, psg_l_filt} + {adpcm_boost[16], adpcm_boost};
	pre_r    <= {{2{cdda_sr[15]}}, cdda_sr} + {{2{psg_r_filt[15]}}, psg_r_filt} + {adpcm_boost[16], adpcm_boost};
	// "CD Audio Boost" off (TurboGrafx16.sv status[20] = 0): x 1.25
	audio_lr <= $signed(pre_l) + ($signed(pre_l) >>> 2);
	audio_rr <= $signed(pre_r) + ($signed(pre_r) >>> 2);
	cmp_l    <= compr(audio_lr[17:2], audio_boost[1]);
	cmp_r    <= compr(audio_rr[17:2], audio_boost[1]);
end

assign mix_l   = (audio_boost != 2'd0) ? cmp_l : audio_lr[17:2];
assign mix_r   = (audio_boost != 2'd0) ? cmp_r : audio_rr[17:2];
assign audio_l = pause ? 16'd0 : mix_l;
assign audio_r = pause ? 16'd0 : mix_r;

endmodule
