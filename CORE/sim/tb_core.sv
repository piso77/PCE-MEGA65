// tb_core.sv: xsim bench of pce_core alone (PC Engine for MEGA65, P1, P2, P2B)
//
// Downloads a HuCard through the ioctl port like the MiSTer framework does (one byte after the
// other), runs the core and checks the screen of the test HuCard (testcard/testcard.s): the
// status block of every automatic test green (or red where a mutant must fail), the sprite, the
// SuperGrafx row; measures the PSG tone; presses all 8 pad inputs and checks the PAD row.
// Frames as PPM in the work directory (converted to PNG by run_core.sh).
//
// P2B: the backup RAM is outside pce_core (vhdl/pce_bram_sd.vhd on the full path, a model with
// the same port here), checked through the card: the BACKUP RAM row (a pattern test), the boot
// record (one more at every start of the card) and the input log it keeps there. Then the pads:
// E the 6-button pad (E1 option off: III-VI are not seen; E2 on: III, IV, V, VI one after the
// other, the log after each; E3: the option goes off while pad 1 shows the second half of the
// 6-button pad, III held: pad 1 must be back in its first half), F the Turbo Tap (F1 off: pad 2
// is not read; F2 on: up, right, down, left, I of pad 2 one after the other; the card counts
// pad 2 only while pad 1 is idle). At the end every byte of the backup RAM is compared with what
// it must hold.
// On the full path the backup RAM has its file: a model of the Shell (VD_STROBE_IM, HANDLE_IO
// with HANDLE_DRV_RD, HANDLE_DRV_WR and FLUSH_CACHE, register by register) mounts file A before
// the HuCard, serves the requests of pce_bram_sd.vhd through vdrives.vhd and writes the mount
// buffer into the file; the bench checks the file after every phase (K, E2 and F2: after every
// press, through the keys and joystick port 2), then R: file B mounted while the card runs (the
// PC Engine waits in reset while it loads, then the card starts again and counts on in file B),
// U: Space on the menu line (size 0): a new start of the card is not saved any more.
// The keys of pad 1 on the full path (Paolo's review of 2026-12-04; "the keys of pad 1" below):
// K1-K4 after A (option off: C A S D nothing; on: C = I, X = II, Z = III), E2 A S D = IV V VI, E3
// the option switched while X, Z and C are held (F2 then needs pad 1 idle), K5 and K6 after the
// new start of R (off: X = I; Z held: on III, off II).
//
// P2: the HuCard ROM is in the SDRAM. The core's controller (rtl/sdram.v of the fork) talks to
// sdr_sdram_model.sv (the chip with its protocol and timing checker) over a model of the R6
// board as in tb_sdram.sv and MSX-MEGA65: chip clock at 200.455 degrees plus the trace, pin and
// trace delays, read data checked at the FPGA pins around the capture edge (clk_ram_dq),
// contention, every refresh gap below 7.8125 us. The 2.5 MB HuCard of the SF2 mapper
// (sf2card*.pce, testcard.s with BIGCARD) also shows row 17 (SF2 BANKS) and leaves a record in
// the backup RAM that the bench reads (core alone).
//
//   +cart=<file>   HuCard (default testcard/testcard.pce); 2.5 MB (+ header): the SF2 card
//   +cart2=<file>  a second HuCard loaded after the first one (full path: after the eject),
//                  its screen is checked again (reload)
//   +sgx=1         load it as SuperGrafx HuCard (ioctl index 1): the SUPERGRAFX row must be green
//   +bad=1         the mutant (testcard_bad.pce): the ROM row and the verdict must be red
//   +frames=<p>    PPM files <p>_<x>.ppm of the checked frames (default "core")
//   +nocheck       only run (any HuCard) for +run_frames frames, dumping every 10th
//   +run_frames=n  frames after the download for +nocheck (default 60)
//   +verdict_frames=n  wait at most n frames for the verdict block (default 40)
//   +only_a        check A (the screen after the load) only, then the result (mutants)
//   +bram_count=n  (core alone) the backup RAM starts with the boot record of the card (count
//                  n) and marker bytes, else formatted and empty
//   board (as tb_sdram.sv): +sd_phase=<deg> +sd_t_out=<ns> +sd_t_clk_out=<ns> +sd_t_in=<ns>
//   +sd_dq_stuck=<bit>  the FPGA reads DQ<bit> as 0 while the chip drives (mutant)
//   debug (core alone): +trace=<n> the first n ROM reads of the CPU after a download;
//   +trace_from=<ns> +trace_to=<ns> the ROM side of pce_core at every clk_sys edge in the window
//
// V1.0: compiled with -d ROM_BRAM (run_core.sh BOARD=R3) the bench runs the R3 path: pce_core
// ROM_SDRAM 0 (main.vhd G_ROM_SDRAM 0 on the full path), the HuCard in 512 KB of BRAM; the SDRAM
// pins must stay idle (no command, CKE low, nCS high) and no ROM read may wait.
//
// Done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3.

`timescale 1ns/1ps

module tb_core;

localparam W = 600, H = 300;

reg clk = 1'b0;
always #11.640 clk = ~clk;                 // 42.95 MHz

// clk.vhd: CLKOUT0 /11 = 85.909 MHz, 2 x clk_sys and phase aligned: every rising edge of clk is
// one of clk_ram (first rising edges at 11.640 ns); clk_ram_dq 270 degrees later
reg clk_ram = 1'b1, clk_ram_dq = 1'b0;
always #5.820 clk_ram = ~clk_ram;
always @(clk_ram) clk_ram_dq <= #8.730 clk_ram;
reg sdram_init = 1'b1;                     // MMCM not locked (clk_ram): the first 100 clk_ram
initial begin
	repeat (100) @(posedge clk_ram);
	sdram_init <= 1'b0;
end

reg         reset = 1'b1;
reg  [11:0] joy_0 = 12'd0;                 // 0 right, 1 left, 2 down, 3 up, 4 I, 5 II, 6 Select, 7 Run,
reg  [11:0] joy_1 = 12'd0;                 // 8 III, 9 IV, 10 V, 11 VI (joy_1: pad 2)
reg         six_on = 1'b0, turbotap = 1'b0;   // six_on: "6-button pad: On" (P2B: six_button)
reg         six_auto = 1'b0;               // P3: "6-button pad: Auto"
integer     auto_i = 0;                    // P3: +auto=1: E with Auto first (pads_ef)
integer     mb128_i = 0;                   // P3: +mb128=1: the menu line MB128 on
reg         mb128_ena = 1'b0;
string      mb_in_name = "", mb_out_name = "";   // P3: +mb128_in / +mb128_out (core alone)
reg  [15:0] mb_a = 16'h0800, mb_d = 16'h0000;    // P3: the bk port of the MB128 (core alone: the bench)
reg         mb_we = 1'b0;
wire [15:0] mb_q;
wire        mb_written;
integer     mb_in_count = 0;               // the count of the record in +mb128_in (0: none)
integer     mb_count_exp = 0;              // +mb128_count=n: the count the record must hold after the first start
reg         hb_watch = 1'b0;               // P3: count the clk_sys with the second half of pad 1
integer     hb_count = 0;
reg         soft_rst = 1'b0;               // the reset of the M2M framework (full path)
reg         ioctl_download = 1'b0;
reg   [7:0] ioctl_index = 8'd0;
reg         ioctl_wr = 1'b0;
reg  [24:0] ioctl_addr = 25'd0;
reg   [7:0] ioctl_dout = 8'd0;
wire        ioctl_wait;
wire        ce_pix;
wire  [7:0] vid_r, vid_g, vid_b;
wire        vid_hs, vid_vs, vid_hblank, vid_vblank;
wire [15:0] audio_l, audio_r;
integer     sgx_i = 0, bad_i = 0;
integer     errors = 0;
integer     checks = 0;

`ifdef ROM_BRAM
localparam TB_ROM_SDRAM = 0;               // V1.0: the R3 path (the HuCard in 512 KB of BRAM)
`else
localparam TB_ROM_SDRAM = 1;               // the R6 path (the HuCard in the SDRAM)
`endif

// SDRAM pins of the FPGA
wire [12:0] sd_a;
wire  [1:0] sd_ba;
wire [15:0] sd_dq_fpga;
wire        sd_dqml, sd_dqmh, sd_ncs, sd_nwe, sd_nras, sd_ncas, sd_cke;

`ifdef FULLPATH
// ---------------------------------------------------------------- full path: pce_load.vhd + main.vhd
// The path of the MEGA65 build without the M2M framework: the HuCard comes over the QNICE bus like
// the Shell writes it (CRT/ROM loader protocol, devices capture on the falling edge, the CPU holds
// the bus while qnice_wait is high), the keys come from a keyboard scan like m2m_keyb, the
// directions and button I from joystick port 1.
reg         qclk = 1'b0;
always #10 qclk = ~qclk;                   // 50 MHz
reg         q_rst = 1'b1;
integer     q_dev = 0;                     // 0 / 1: pce_load (HuCard / SuperGrafx), DEV_VD: vdrives
reg  [27:0] q_addr = 28'd0;
reg  [15:0] q_wdata = 16'd0;
reg         q_ce = 1'b0, q_we = 1'b0;
reg         q_busy = 1'b0;                 // one access at a time (the Shell model runs beside)
wire [15:0] q_rdata, ld_rdata, vd_rdata;
wire        q_wait, ld_wait;
localparam integer DEV_VD = 2;             // the device of vdrives.vhd (mega65.vhd: C_DEV_PCE_VDRIVES)
wire        ld_sel = (q_dev < 2);
integer     ld_dev;                        // the device number of pce_load (an integer port: no expression)
always @(*) ld_dev = ld_sel ? q_dev : 0;
assign q_rdata = ld_sel ? ld_rdata : vd_rdata;
assign q_wait  = ld_sel ? ld_wait : 1'b0;
wire        m_led;
wire [23:0] m_led_col;
wire        m_download, m_wr, m_wait, m_eject;
wire  [7:0] m_index, m_dout;
wire [31:0] m_ext;
wire [24:0] m_addr;
integer     q_waits = 0;                   // QNICE cycles with qnice_wait high
always @(posedge qclk) if (q_ce && q_wait) q_waits = q_waits + 1;

pce_load load
(
	.qnice_clk_i(qclk), .qnice_rst_i(q_rst), .qnice_dev_i(ld_dev), .qnice_addr_i(q_addr),
	.qnice_data_i(q_wdata), .qnice_ce_i(q_ce && ld_sel), .qnice_we_i(q_we && ld_sel),
	.qnice_data_o(ld_rdata), .qnice_wait_o(ld_wait),
	.main_clk_i(clk), .main_rst_i(reset), .main_download_o(m_download), .main_index_o(m_index),
	.main_file_ext_o(m_ext), .main_wr_o(m_wr), .main_addr_o(m_addr), .main_dout_o(m_dout),
	.main_wait_i(m_wait), .main_eject_o(m_eject)
);

// keyboard scan: one key number per clock. joy_0 (the pad test B, the option off): II, Select and
// Run are the keys Z, Space and Return (its directions and I are joystick port 1); every other key
// through kb_held (bit = M2M key number: the phases K, E2 and E3)
localparam integer K_RETURN = 1, K_A = 10, K_Z = 12, K_S = 13, K_D = 18, K_C = 20, K_X = 23, K_SPACE = 60;
reg  [79:0] kb_held = 80'd0;
integer     kb_num = 0;
always @(posedge clk) kb_num <= (kb_num == 79) ? 0 : kb_num + 1;
wire        kb_pressed_n = !(kb_held[kb_num] || (kb_num == K_Z && joy_0[5]) || (kb_num == K_SPACE && joy_0[6]) ||
                             (kb_num == K_RETURN && joy_0[7]));
wire signed [15:0] a_left, a_right;
integer     a_volume = 20;                 // 100%
assign audio_l = a_left;
assign audio_r = a_right;

main #(.G_BRAM_QUIET_BITS(12), .G_ROM_SDRAM(TB_ROM_SDRAM)) dut      // quiet time 82 us instead of 0.34 s
(
	.clk_main_i(clk), .rst_main_i(reset),
	.clk_sdram_i(clk_ram), .clk_sdram_dq_i(clk_ram_dq), .rst_sdram_i(sdram_init),
	.reset_soft_i(soft_rst), .reset_hard_i(1'b0), .pause_i(1'b0),
	.video_retro15khz_i(1'b0), .overscan_i(1'b0), .border_black_i(1'b0), .sprites_extra_i(1'b0),
	.raw_rgb_i(1'b0), .audio_boost_i(2'b00), .rom_swap_i(1'b0),
	.six_on_i(six_on), .six_auto_i(six_auto), .turbotap_i(turbotap), .mb128_i(mb128_ena),
	.kb_key_num_i(kb_num), .kb_key_pressed_n_i(kb_pressed_n),
	// P3B: joystick ports 1 and 2 as the pads of padkit (0 up, 1 down, 2 left, 3 right, 4 Fire), the
	// defaults of the Sticks and Keys menus (mega65.vhd), the stick test screen closed
	.pad_1_i({4'b0, joy_0[4], joy_0[0], joy_0[1], joy_0[2], joy_0[3]}),
	.pad_2_i({4'b0, joy_1[4], joy_1[0], joy_1[1], joy_1[2], joy_1[3]}),
	.pad_btn_map_i(20'h76710), .pad_key_map_i(32'hCB6540DD), .pad_test_on_i(1'b0),
	.pad_keys_o(), .six_active_o(),
	.joy_1_up_n_o(), .joy_1_down_n_o(), .joy_1_left_n_o(), .joy_1_right_n_o(), .joy_1_fire_n_o(),
	.joy_2_up_n_o(), .joy_2_down_n_o(), .joy_2_left_n_o(), .joy_2_right_n_o(), .joy_2_fire_n_o(),
	.video_ce_o(ce_pix), .video_ce_ovl_o(), .video_red_o(vid_r), .video_green_o(vid_g),
	.video_blue_o(vid_b), .video_vs_o(vid_vs), .video_hs_o(vid_hs), .video_hblank_o(vid_hblank),
	.video_vblank_o(vid_vblank),
	.audio_left_o(a_left), .audio_right_o(a_right), .audio_volume_i(a_volume), .audio_stereo_mix_i(2'b00),
	.ioctl_download_i(m_download), .ioctl_index_i(m_index),
	.ioctl_wr_i(m_wr), .ioctl_addr_i(m_addr), .ioctl_dout_i(m_dout), .ioctl_wait_o(m_wait),
	.eject_i(m_eject),
	.clk_qnice_i(qclk), .rst_qnice_i(q_rst), .qnice_bram_addr_i(q_addr), .qnice_bram_data_i(q_wdata),
	.qnice_bram_data_o(vd_rdata), .qnice_bram_ce_i(q_ce && q_dev == DEV_VD),
	.qnice_bram_we_i(q_we && q_dev == DEV_VD), .drive_led_o(m_led), .drive_led_col_o(m_led_col),
	.qnice_cdl_addr_i(28'd0), .qnice_cdl_data_i(16'd0), .qnice_cdl_data_o(), .qnice_cdl_ce_i(1'b0),
	.qnice_cdl_we_i(1'b0), .cd_fast_seek_i(1'b0),
	.sdram_cke_o(sd_cke), .sdram_cs_n_o(sd_ncs), .sdram_ras_n_o(sd_nras), .sdram_cas_n_o(sd_ncas),
	.sdram_we_n_o(sd_nwe), .sdram_ba_o(sd_ba), .sdram_a_o(sd_a), .sdram_dqml_o(sd_dqml),
	.sdram_dqmh_o(sd_dqmh), .sdram_dq_io(sd_dq_fpga)
);

localparam [15:0] CSR = 16'hFFFF;          // the CSR window of a CRT/ROM device

task automatic qwrite(input integer dev, input [27:0] a, input [15:0] d);
	@(posedge qclk);
	while (q_busy) @(posedge qclk);
	q_busy = 1'b1;
	q_dev <= dev; q_addr <= a; q_wdata <= d; q_ce <= 1'b1; q_we <= 1'b1;
	@(posedge qclk);
	while (q_wait) @(posedge qclk);
	q_ce <= 1'b0; q_we <= 1'b0;
	q_busy = 1'b0;
endtask

task automatic qread(input integer dev, input [27:0] a, output [15:0] d);
	@(posedge qclk);
	while (q_busy) @(posedge qclk);
	q_busy = 1'b1;
	q_dev <= dev; q_addr <= a; q_ce <= 1'b1; q_we <= 1'b0;
	@(posedge qclk);
	while (q_wait) @(posedge qclk);
	d = q_rdata;
	q_ce <= 1'b0;
	q_busy = 1'b0;
endtask

// wait until PARSEST of the device is st (polled like the Shell), at most n reads
task automatic qwait_status(input integer dev, input [15:0] st, input integer n, input string what);
	reg [15:0] v;
	integer k;
	v = 16'hFFFF;
	for (k = 0; k < n && v != st; k = k + 1) qread(dev, {CSR, 12'h010}, v);
	checks = checks + 1;
	if (v != st) begin
		errors = errors + 1;
		$display("ERROR: %s: PARSEST %0d after %0d reads, expected %0d", what, v, k, st);
	end else
		$display("  ok: %s: PARSEST %0d after %0d reads", what, v, k);
endtask

// ---------------------------------------------------------------- the Shell and the backup RAM file (P2B)
// The Shell side of virtual drive 0 (M2M/rom/vdrives.asm, shell.asm), register by register:
// VD_STROBE_IM (size, read-only, type, then the strobe of img_mounted), HANDLE_IO with
// HANDLE_DRV_RD (sd_rd: acknowledge, the mount buffer byte by byte into the backup RAM, end of
// the acknowledge), HANDLE_DRV_WR (sd_wr: the backup RAM byte by byte into the mount buffer, then
// the acknowledge) and FLUSH_CACHE (once vdrives.vhd allows it after its anti-thrashing delay:
// the mount buffer into the file, here at once, then cache_dirty 0). The bench sets the delay to
// 1 ms (config.vhd: 2000 ms). The loop rests while the Shell loads a HuCard (sh_on 0), as the
// Shell does not run HANDLE_IO then.
localparam [27:0] VD_W1 = {16'h0001, 12'h000};      // window 1: drive 0
reg   [7:0] sh_mbuf [0:2047];              // the mount buffer (mega65.vhd)
reg   [7:0] sh_file [0:2047];              // the file on the SD card
integer     sh_loads = 0, sh_saves = 0, sh_flushes = 0, sh_bad = 0;
reg         sh_on = 1'b0;
integer     led_green = 0, led_yellow = 0; // clk_sys with the drive LED on, green / yellow
always @(posedge clk) if (m_led === 1'b1) begin
	if (m_led_col == 24'hFFFF00) led_yellow = led_yellow + 1;
	else if (m_led_col == 24'h00FF00) led_green = led_green + 1;
end

task automatic vd_strobe(input [31:0] size);
	reg [15:0] v;
	qwrite(DEV_VD, 28'h0000002, size[15:0]);
	qwrite(DEV_VD, 28'h0000003, size[31:16]);
	qwrite(DEV_VD, 28'h0000001, 16'h0000);
	qwrite(DEV_VD, 28'h0000004, 16'h0000);
	qread(DEV_VD, 28'h0000000, v);
	qwrite(DEV_VD, 28'h0000000, v | 16'h0001);
	qwrite(DEV_VD, 28'h0000000, v & 16'hFFFE);
endtask

// the request of the drive: one request for the whole file (2048 bytes from LBA 0)
function automatic [15:0] known(input [15:0] v);
	for (int i = 0; i < 16; i++) known[i] = (v[i] === 1'b1);
endfunction

task automatic sh_request(input string what, output integer n);
	reg [15:0] r, bh, bl, win, offs;
	qread(DEV_VD, VD_W1 | 28'h4, bh);
	qread(DEV_VD, VD_W1 | 28'h3, bl);
	qread(DEV_VD, VD_W1 | 28'h5, r);
	qread(DEV_VD, VD_W1 | 28'h6, win);
	qread(DEV_VD, VD_W1 | 28'h7, offs);
	// vdrives.vhd leaves bits 31-15 of the byte count (VD_SIZEB) without a driver: 0 in the FPGA,
	// X in xsim; the Shell reads them as 0 like the FPGA gives them
	bh = known(bh); bl = known(bl); r = known(r); win = known(win); offs = known(offs);
	n = r;
	if (bh != 0 || bl != 0 || r != 2048 || win != 0 || offs != 0) begin
		sh_bad = sh_bad + 1;
		$display("%0t ns: ERROR: Shell: %s request: byte %04x%04x, %0d bytes, window %0d offset %0d (expected the whole file)",
		         $time, what, bh, bl, r, win, offs);
		n = 0;
	end
endtask

task automatic sh_drv_rd();
	integer n;
	sh_request("sd_rd", n);
	qwrite(DEV_VD, VD_W1 | 28'hA, 16'h0001);                   // VD_ACK 1
	for (int k = 0; k < n; k++) begin
		qwrite(DEV_VD, 28'h0000005, k[15:0]);                    // VD_B_ADDR
		qwrite(DEV_VD, 28'h0000006, {8'h00, sh_mbuf[k]});        // VD_B_DOUT
		qwrite(DEV_VD, 28'h0000007, 16'h0001);                   // VD_B_WREN
		qwrite(DEV_VD, 28'h0000007, 16'h0000);
	end
	qwrite(DEV_VD, VD_W1 | 28'hA, 16'h0000);                   // VD_ACK 0
	sh_loads = sh_loads + 1;
	$display("%0t ns: Shell: sd_rd served (%0d bytes into the backup RAM)", $time, n);
endtask

task automatic sh_drv_wr();
	integer n;
	reg [15:0] d;
	sh_request("sd_wr", n);
	for (int k = 0; k < n; k++) begin
		qwrite(DEV_VD, 28'h0000005, k[15:0]);                    // VD_B_ADDR
		qread(DEV_VD, VD_W1 | 28'hB, d);                         // VD_B_DIN
		sh_mbuf[k] = d[7:0];
	end
	qwrite(DEV_VD, VD_W1 | 28'hA, 16'h0001);                   // VD_ACK 1, 0
	qwrite(DEV_VD, VD_W1 | 28'hA, 16'h0000);
	sh_saves = sh_saves + 1;
	$display("%0t ns: Shell: sd_wr served (%0d bytes into the mount buffer)", $time, n);
endtask

task automatic sh_flush();
	qwrite(DEV_VD, VD_W1 | 28'hD, 16'h0001);                   // VD_CACHE_FLUSHING
	for (int k = 0; k < 2048; k++) sh_file[k] = sh_mbuf[k];
	qwrite(DEV_VD, VD_W1 | 28'hC, 16'h0000);                   // VD_CACHE_DIRTY 0
	sh_flushes = sh_flushes + 1;
	$display("%0t ns: Shell: the mount buffer written into the file", $time);
endtask

initial begin : shell_loop
	reg [15:0] r;
	wait (sh_on);
	qwrite(DEV_VD, VD_W1 | 28'hF, 16'd1);                      // anti-thrashing delay: 1 ms
	forever begin
		if (!sh_on) wait (sh_on);
		qread(DEV_VD, VD_W1 | 28'h8, r);                         // VD_RD
		if (r[0]) sh_drv_rd();
		qread(DEV_VD, VD_W1 | 28'h9, r);                         // VD_WR
		if (r[0]) sh_drv_wr();
		qread(DEV_VD, VD_W1 | 28'hC, r);                         // VD_CACHE_DIRTY
		if (r[0]) begin
			qread(DEV_VD, VD_W1 | 28'hE, r);                     // VD_CACHE_FLUSH_ST
			if (r[0]) sh_flush();
		end
		repeat (50) @(posedge qclk);
	end
end

// LOAD_IMAGE: the file into the mount buffer, then the strobe; wait until the drive asked for it
// and the Shell copied it into the backup RAM (the PC Engine waits in reset meanwhile: the LED is
// green)
task automatic vd_mount_file(input string what);
	integer n0, g0, t;
	n0 = sh_loads;
	g0 = led_green;
	for (int k = 0; k < 2048; k++) sh_mbuf[k] = sh_file[k];
	vd_strobe(32'd2048);
	for (t = 0; t < 5000 && sh_loads == n0; t = t + 1) #1000;
	repeat (100) @(posedge clk);
	checks = checks + 1;
	if (sh_loads != n0 + 1 || led_green == g0) begin
		errors = errors + 1;
		$display("ERROR: %s: %0d loads (expected 1), the LED green for %0d clk_sys", what, sh_loads - n0, led_green - g0);
	end else
		$display("  ok: %s: loaded into the backup RAM after %0d us, the drive LED green for %0d clk_sys meanwhile",
		         what, t, led_green - g0);
endtask
`else
// ---------------------------------------------------------------- backup RAM (core alone, P2B)
// pce_bram_sd.vhd on the full path; here a model with its port A: one clk_sys from the address
// to the data
reg   [7:0] bram_m [0:2047];
reg  [10:0] bram_a_reg = 11'd0;
wire [10:0] bram_a;
wire  [7:0] bram_d;
wire        bram_we;
wire  [7:0] bram_q;
always @(posedge clk) begin
	if (bram_we) bram_m[bram_a] <= bram_d;
	bram_a_reg <= bram_a;
end
assign bram_q = bram_m[bram_a_reg];

pce_core #(.ROM_SDRAM(TB_ROM_SDRAM)) dut
(
	.clk_sys(clk),
	.clk_ram(clk_ram),
	.clk_ram_dq(clk_ram_dq),
	.sdram_init(sdram_init),
	.reset(reset),
	.pause(1'b0),
	.overscan(1'b0),
	.border_black(1'b0),
	.sprites_extra(1'b0),
	.raw_rgb(1'b0),
	.audio_boost(2'b00),
	.rom_swap(1'b0),
	.joy_0(joy_0),
	.joy_1(joy_1),
	.six_on(six_on),
	.six_auto(six_auto),
	.six_active(),
	.turbotap(turbotap),
	.bram_addr(bram_a),
	.bram_data(bram_d),
	.bram_wr(bram_we),
	.bram_q(bram_q),
	.mb128_ena(mb128_ena),
	.mb128_clk(clk),
	.mb128_addr(mb_a),
	.mb128_din(mb_d),
	.mb128_we(mb_we),
	.mb128_dout(mb_q),
	.mb128_written(mb_written),
	.cd_mode(1'b0), .cd_en(), .cd_comm(), .cd_comm_send(), .cd_dout_send(), .cd_data_end(),
	.cd_reset(), .cd_stat(16'd0), .cd_stat_get(1'b0), .cd_dout_req(1'b0), .cd_data(8'd0),
	.cd_data_wr(1'b0), .cd_dm(1'b0),
	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_wait(ioctl_wait),
	.eject(1'b0),
	.ce_pix(ce_pix),
	.vid_r(vid_r),
	.vid_g(vid_g),
	.vid_b(vid_b),
	.vid_hs(vid_hs),
	.vid_vs(vid_vs),
	.vid_hblank(vid_hblank),
	.vid_vblank(vid_vblank),
	.audio_l(audio_l),
	.audio_r(audio_r),
	.card_loaded(),
	.SDRAM_A(sd_a),
	.SDRAM_BA(sd_ba),
	.SDRAM_DQ(sd_dq_fpga),
	.SDRAM_DQML(sd_dqml),
	.SDRAM_DQMH(sd_dqmh),
	.SDRAM_nCS(sd_ncs),
	.SDRAM_nWE(sd_nwe),
	.SDRAM_nRAS(sd_nras),
	.SDRAM_nCAS(sd_ncas),
	.SDRAM_CKE(sd_cke)
);
`endif

// ---------------------------------------------------------------- SDRAM board and chip (P2)
// As tb_sdram.sv and the bench of MSX-MEGA65, but the FPGA's DQ drive is not visible from here
// (inside the core; main.vhd is VHDL on the full path): it is what the FPGA pins carry while the
// chip's data is not on them.
localparam real T_SD = 11.640;
real sd_phase = 200.455, sd_t_out = 3.5, sd_t_clk_out = 3.5, sd_t_in = 1.0, sd_t_su = 0.3, sd_t_h = 0.3;
int  sd_stuck = -1;
int  sd_errors = 0;
int  sd_pa;                                // xsim: $value$plusargs only works when assigned
initial begin
	sd_pa = $value$plusargs("sd_phase=%f", sd_phase);
	sd_pa = $value$plusargs("sd_t_out=%f", sd_t_out);
	sd_pa = $value$plusargs("sd_t_clk_out=%f", sd_t_clk_out);
	sd_pa = $value$plusargs("sd_t_in=%f", sd_t_in);
	sd_pa = $value$plusargs("sd_dq_stuck=%d", sd_stuck);
	$display("tb_core: SDRAM model, chip clock %.3f deg + %.2f ns, pins %.2f ns, back %.2f ns%s",
	         sd_phase, sd_t_clk_out, sd_t_out, sd_t_in,
	         sd_stuck >= 0 ? $sformatf(", DQ%0d stuck at 0 (mutant)", sd_stuck) : "");
end

function automatic void sd_fail(input string msg);
	sd_errors++;
	if (sd_errors <= 20) $display("%0t ns: tb_core: ERROR SDRAM %s", $time, msg);
endfunction

// the chip's data on the way back, with the stuck bit of the mutant
function automatic logic [15:0] sd_back(input logic [15:0] d);
	sd_back = d;
	if (sd_stuck >= 0 && sd_stuck < 16 && d[sd_stuck] !== 1'bz) sd_back[sd_stuck] = 1'b0;
endfunction

logic        sd_clk_chip = 1'b0;
logic [21:0] sd_pins_chip;
logic [15:0] sd_fpga_at_chip = 16'hzzzz, sd_chip_at_fpga = 16'hzzzz;
wire  [15:0] sd_dq_chip, sd_fpga_drv;
always @(clk_ram) sd_clk_chip <= #(sd_phase / 360.0 * T_SD + sd_t_clk_out) clk_ram;
always @(sd_cke, sd_ncs, sd_nras, sd_ncas, sd_nwe, sd_ba, sd_a, sd_dqml, sd_dqmh)
	sd_pins_chip <= #(sd_t_out) {sd_cke, sd_ncs, sd_nras, sd_ncas, sd_nwe, sd_ba, sd_a, sd_dqml, sd_dqmh};
for (genvar gi = 0; gi < 16; gi++) begin : g_sd_drv
	assign sd_fpga_drv[gi] = sd_chip_at_fpga[gi] === 1'bz ? sd_dq_fpga[gi] : 1'bz;
end
always @(sd_fpga_drv) sd_fpga_at_chip <= #(sd_t_out) sd_fpga_drv;
always @(u_chip.dq_drv) sd_chip_at_fpga <= #(sd_t_in) sd_back(u_chip.dq_drv);
assign sd_dq_chip = sd_fpga_at_chip;
assign sd_dq_fpga = sd_chip_at_fpga;

sdr_sdram_model u_chip (
	.clk(sd_clk_chip), .cke(sd_pins_chip[21]), .cs_n(sd_pins_chip[20]), .ras_n(sd_pins_chip[19]),
	.cas_n(sd_pins_chip[18]), .we_n(sd_pins_chip[17]), .ba(sd_pins_chip[16:15]), .a(sd_pins_chip[14:2]),
	.dqml(sd_pins_chip[1]), .dqmh(sd_pins_chip[0]), .dq(sd_dq_chip)
);

// contention: the chip drives a known level, the FPGA pin shows X, so the FPGA drives too
int sd_n_contention = 0;
always @(sd_dq_fpga, sd_chip_at_fpga)
	for (int k = 0; k < 16; k++)
		if (sd_chip_at_fpga[k] !== 1'bz && sd_chip_at_fpga[k] !== 1'bx && sd_dq_fpga[k] === 1'bx) begin
			sd_n_contention++;
			if (sd_n_contention <= 5) sd_fail($sformatf("DQ%0d driven by the FPGA and the chip at once", k));
			break;
		end

// read data at the FPGA pins: stable and known around the capture edge, the clk_ram_dq edge
// before the 3rd clk_ram edge after the READ edge (no fork: threads forked from an always block
// are never freed in xsim)
realtime  sd_dq_chg = 0.0, sd_hold_until = -1.0;
int       sd_n_capture = 0;
bit [3:0] sd_rd_launch = 4'b0;
always @(sd_dq_fpga) begin
	if ($realtime < sd_hold_until)
		sd_fail($sformatf("read data changed %.3f ns after the capture edge (hold %.1f)",
		                  $realtime - (sd_hold_until - sd_t_h), sd_t_h));
	sd_dq_chg = $realtime;
end

// commands at the FPGA pins: reads, writes, refresh gaps (8192 in 64 ms: every gap at most
// 7.8125 us; the controller makes at most 612 clk = 7.12 us)
realtime sd_last_ref = -1.0, sd_max_ref_gap = 0.0;
int      sd_n_ref = 0, sd_n_rd = 0, sd_n_wr = 0;
int      sd_n_cmd = 0, sd_cke_seen = 0, sd_ncs_seen = 0;   // V1.0, R3 path: must stay 0
always @(posedge clk_ram) begin
	#0.1;
	sd_rd_launch = {sd_rd_launch[2:0], sd_ncs === 1'b0 && {sd_nras, sd_ncas, sd_nwe} === 3'b101};
	if (sd_ncs === 1'b0 && {sd_nras, sd_ncas, sd_nwe} === 3'b101) sd_n_rd++;
	if (sd_ncs === 1'b0 && {sd_nras, sd_ncas, sd_nwe} === 3'b100) sd_n_wr++;
	if (sd_ncs !== 1'b1 && {sd_nras, sd_ncas, sd_nwe} !== 3'b111) sd_n_cmd++;   // any command (or X)
	if (sd_cke !== 1'b0) sd_cke_seen++;
	if (sd_ncs !== 1'b1) sd_ncs_seen++;
	if (sd_ncs === 1'b0 && {sd_nras, sd_ncas, sd_nwe} === 3'b001) begin
		if (sd_last_ref >= 0.0) begin
			if ($realtime - sd_last_ref > sd_max_ref_gap) sd_max_ref_gap = $realtime - sd_last_ref;
			if ($realtime - sd_last_ref > 7812.5)
				sd_fail($sformatf("refresh gap %.1f ns (8192 in 64 ms: at most 7812.5)", $realtime - sd_last_ref));
		end
		sd_last_ref = $realtime;
		sd_n_ref++;
	end
end
always @(posedge clk_ram_dq) if (sd_rd_launch[2]) begin
	realtime te;
	te = $realtime;
	sd_n_capture++;
	sd_hold_until = te + sd_t_h;
	if (sd_dq_chg > te - sd_t_su || $isunknown(sd_dq_fpga))
		sd_fail($sformatf("read data not stable %.1f ns before the capture edge %.3f (%04x, last change %.3f)",
		                  sd_t_su, te, sd_dq_fpga, sd_dq_chg));
end

`ifndef FULLPATH
// white box (core alone): did the CPU wait for the SDRAM? A CPU cycle starts with clkref (ce_rom,
// one clk_sys, two clk_sys after the CPU looked at ROM_RDY) and lasts 6 clk_sys at 7.16 MHz or 24
// at 1.79 MHz up to the next clkref. A ROM read cycle (rom_rd with ce_rom) has no other wait
// source than ROM_RDY (the VDC holds only VDC / VCE cycles), so every clk_sys more is a clock the
// CPU waited for the SDRAM.
integer cyc_len = 0, rom_cycles = 0, rom_fast = 0, rom_slow = 0;
integer rom_waited = 0, rom_wait_clk = 0, rom_wait_max = 0, cyc_w;
reg     cyc_on = 1'b0, cyc_rom = 1'b0;
always @(posedge clk) begin
	cyc_len = cyc_len + 1;
	if (!dut.card_loaded || dut.core_reset || dut.cart_download)
		cyc_on = 1'b0;
	else if (dut.ce_rom === 1'b1) begin
		if (cyc_on && cyc_rom) begin
			rom_cycles = rom_cycles + 1;
			if (cyc_len == 6) rom_fast = rom_fast + 1;
			else if (cyc_len == 24) rom_slow = rom_slow + 1;
			else begin
				cyc_w = (cyc_len < 24) ? cyc_len - 6 : cyc_len - 24;
				rom_waited = rom_waited + 1;
				rom_wait_clk = rom_wait_clk + cyc_w;
				if (cyc_w > rom_wait_max) rom_wait_max = cyc_w;
			end
		end
		cyc_on = 1'b1;
		cyc_rom = (dut.rom_rd === 1'b1);
		cyc_len = 0;
	end
end
`endif

// ---------------------------------------------------------------- frame capture
reg  [23:0] fb [0:W*H-1];
integer     cx = 0, cy = 0, last_w = 0, last_h = 0;
integer     frame_no = 0;                  // frames completed since the download ended
reg         counting = 1'b0;
reg         prev_hb = 1'b1, prev_vb = 1'b1;
string      frames_prefix = "core";
event       frame_done;

task automatic dump_ppm(input string name);
	integer f, i, j;
	reg [23:0] p;
	if (last_w <= 0 || last_h <= 0) return;
	f = $fopen(name, "w");
	$fwrite(f, "P3\n%0d %0d\n255\n", last_w, last_h);
	for (j = 0; j < last_h; j = j + 1) begin
		for (i = 0; i < last_w; i = i + 1) begin
			p = fb[j*W+i];
			$fwrite(f, "%0d %0d %0d\n", p[23:16], p[15:8], p[7:0]);
		end
	end
	$fclose(f);
endtask

always @(posedge clk) begin
	if (ce_pix) begin
		if (!vid_hblank && !vid_vblank) begin
			if (cx < W && cy < H) fb[cy*W+cx] <= {vid_r, vid_g, vid_b};
			cx <= cx + 1;
		end
		if (vid_hblank && !prev_hb) begin
			if (cx > 0) begin
				last_w <= cx;
				cy <= cy + 1;
			end
			cx <= 0;
		end
		if (vid_vblank && !prev_vb) begin
			if (cy > 0) begin
				last_h <= cy;
				if (counting) frame_no <= frame_no + 1;
				-> frame_done;
			end
			cy <= 0;
			cx <= 0;
		end
		prev_hb <= vid_hblank;
		prev_vb <= vid_vblank;
	end
end

// ---------------------------------------------------------------- color classes
localparam C_OTHER = 0, C_WHITE = 1, C_GREEN = 2, C_RED = 3, C_YELLOW = 4, C_MAGENTA = 5,
           C_BLUE = 6, C_BLACK = 7;

function automatic integer cls(input [23:0] p);
	reg [7:0] r, g, b;
	r = p[23:16]; g = p[15:8]; b = p[7:0];
	if (r >= 8'hC0 && g >= 8'hC0 && b >= 8'hC0) cls = C_WHITE;
	else if (r < 8'h40 && b < 8'h40 && g >= 8'hC0) cls = C_GREEN;
	else if (g < 8'h40 && b < 8'h40 && r >= 8'hC0) cls = C_RED;
	else if (b < 8'h40 && r >= 8'hC0 && g >= 8'hC0) cls = C_YELLOW;
	else if (g < 8'h40 && r >= 8'hC0 && b >= 8'hC0) cls = C_MAGENTA;
	else if (r < 8'h40 && g < 8'h40 && b >= 8'h60) cls = C_BLUE;
	else if (r < 8'h20 && g < 8'h20 && b < 8'h20) cls = C_BLACK;
	else cls = C_OTHER;
endfunction

function automatic string cname(input integer c);
	case (c)
		C_WHITE: cname = "white";     C_GREEN: cname = "green";   C_RED: cname = "red";
		C_YELLOW: cname = "yellow";   C_MAGENTA: cname = "magenta"; C_BLUE: cname = "blue";
		C_BLACK: cname = "black";
		default: cname = "other";
	endcase
endfunction

integer ox = -1, oy = -1;                  // screen position of BG pixel (0,0)

// the marker block (BG 8,16) is the first white pixel of the frame
task automatic find_origin();
	integer i, j;
	ox = -1; oy = -1;
	for (j = 0; j < last_h && ox < 0; j = j + 1)
		for (i = 0; i < last_w && ox < 0; i = i + 1)
			if (cls(fb[j*W+i]) == C_WHITE) begin
				ox = i - 8;
				oy = j - 16;
			end
endtask

function automatic integer bgcls(input integer x, input integer y);
	if (ox < 0 || ox + x >= last_w || oy + y >= last_h || ox + x < 0 || oy + y < 0) bgcls = -1;
	else bgcls = cls(fb[(oy+y)*W+ox+x]);
endfunction

task automatic expect_bg(input integer x, input integer y, input integer c, input string what);
	integer got;
	string  gname, ename;
	got = bgcls(x, y);
	if (got < 0) gname = "outside"; else gname = cname(got);
	ename = cname(c);
	checks = checks + 1;
	if (got != c) begin
		errors = errors + 1;
		$display("ERROR: %s at BG (%0d,%0d): %s, expected %s", what, x, y, gname, ename);
	end else
		$display("  ok: %s at BG (%0d,%0d): %s", what, x, y, gname);
endtask

// P3: the MB128 through its bk port (core alone): a file into its RAM, its RAM into a file, the
// record of the test card (the last 128 bytes, unit 1023); then bk_address parked at 0800h, as
// pce_bram_sd.vhd keeps it
task automatic mb_word(input [15:0] w, output [15:0] q);
	@(posedge clk);
	mb_a <= w;
	repeat (2) @(posedge clk);
	#1;
	q = mb_q;
endtask

task automatic mb_load_file(input string name);
	integer fd, n;
	reg [7:0] b [0:131071];
	fd = $fopen(name, "rb");
	if (fd == 0) begin $display("ERROR: cannot open %s", name); errors = errors + 1; return; end
	n = $fread(b, fd);
	$fclose(fd);
	if (n != 131072) begin $display("ERROR: %s: %0d bytes (expected 131072)", name, n); errors = errors + 1; end
	for (int w = 0; w < 65536; w++) begin
		@(posedge clk);
		mb_a <= w; mb_d <= {b[2 * w + 1], b[2 * w]}; mb_we <= 1'b1;
	end
	@(posedge clk);
	mb_we <= 1'b0; mb_a <= 16'h0800;
	mb_in_count = 0;
	if (b[1023*128] == "M" && b[1023*128+1] == "6" && b[1023*128+2] == "5" && b[1023*128+3] == "M" &&
	    b[1023*128+4] == "B" && b[1023*128+5] == "1" && b[1023*128+9] == 8'h5A)
		mb_in_count = {b[1023*128+7], b[1023*128+6]};
	$display("MB128: %s loaded (%0d bytes), record count %0d", name, n, mb_in_count);
endtask

task automatic mb_dump(input string name);
	integer fd;
	reg [15:0] q;
	fd = $fopen(name, "wb");
	for (int w = 0; w < 65536; w++) begin
		mb_word(w, q);
		$fwrite(fd, "%c%c", q[7:0], q[15:8]);
	end
	$fclose(fd);
	mb_a <= 16'h0800;
	$display("MB128: written into %s", name);
endtask

task automatic mb_check_record(input integer count);
	reg [15:0] q [0:4];
	reg [7:0] r [0:9];
	for (int i = 0; i < 5; i++) mb_word(16'd65472 + i, q[i]);   // byte 1023 * 128 = word 65472
	mb_a <= 16'h0800;
	for (int i = 0; i < 5; i++) begin r[2 * i] = q[i][7:0]; r[2 * i + 1] = q[i][15:8]; end
	checks = checks + 1;
	if (r[0] != "M" || r[1] != "6" || r[2] != "5" || r[3] != "M" || r[4] != "B" || r[5] != "1" ||
	    {r[7], r[6]} != count || r[8] != (r[6] ^ r[7] ^ 8'hA5) || r[9] != 8'h5A) begin
		errors = errors + 1;
		$display("ERROR: MB128 record: %02x %02x %02x %02x %02x %02x %02x %02x %02x %02x (expected M65MB1, count %0d)",
		         r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], count);
	end else
		$display("  ok: MB128 record in the RAM of the MB128 (through its bk port): M65MB1, count %0d", count);
endtask

// status block of a row (column 24)
task automatic expect_row(input integer row, input integer c, input string what);
	expect_bg(24*8+4, row*8+4, c, what);
endtask

// ---------------------------------------------------------------- audio
integer     a_min = 32767, a_max = -32768, a_cross = 0, a_xs = 0;
reg         a_win1 = 1'b0, a_win2 = 1'b0, a_hi = 1'b0;
integer     a_mid = 0;
integer     p_min = 32767, p_max = -32768, f_min = 32767, f_max = -32768;
`ifndef FULLPATH
always @(posedge clk) if (a_win1) begin
	if ($signed(dut.psg_sl) < p_min) p_min = $signed(dut.psg_sl);
	if ($signed(dut.psg_sl) > p_max) p_max = $signed(dut.psg_sl);
	if ($signed(dut.psg_l_filt) < f_min) f_min = $signed(dut.psg_l_filt);
	if ($signed(dut.psg_l_filt) > f_max) f_max = $signed(dut.psg_l_filt);
end
`endif
always @(posedge clk) begin
	if ((a_win1 || a_win2) && ^audio_l === 1'bx) a_xs = a_xs + 1;
	if (a_win1) begin
		if ($signed(audio_l) < a_min) a_min = $signed(audio_l);
		if ($signed(audio_l) > a_max) a_max = $signed(audio_l);
	end
	if (a_win2) begin
		// crossings of the middle with a hysteresis of a quarter of the swing
		if (!a_hi && $signed(audio_l) > a_mid + (a_max - a_min) / 4) begin a_hi = 1'b1; a_cross = a_cross + 1; end
		if ( a_hi && $signed(audio_l) < a_mid - (a_max - a_min) / 4) begin a_hi = 1'b0; a_cross = a_cross + 1; end
	end
end

task automatic next_frame();
	@(frame_done);
	#1;
endtask

task automatic wait_frames(input integer n);
	integer t;
	t = frame_no + n;
	while (frame_no < t) @(posedge clk);
endtask

// ---------------------------------------------------------------- the run
localparam ROW_CPU = 5, ROW_BLOCK = 6, ROW_SPEED = 7, ROW_RAM = 8, ROW_ROM = 9, ROW_DMA = 10,
           ROW_VBL = 11, ROW_TIMER = 12, ROW_VCE = 13, ROW_SGX = 14, ROW_PAD = 15, ROW_SF2 = 17,
           ROW_VERDICT = 18, ROW_BRAM = 19, ROW_BOOT = 20, ROW_SIX = 21, ROW_TAP = 22,
           ROW_MB = 23, ROW_MBCNT = 24;   // P3

reg  [7:0] cart [0:(1<<22)-1];             // up to 4 MB (the Shell takes 2.5 MB + 512)
integer    cart_size, fd, i, run_frames, v, vc, vdone, f0, big;
integer    dl_wait = 0;                    // clk_sys with ioctl_wait high (core alone)
integer    dl_wait0, q_waits0;
realtime   t_dl0, t_dl1;
string     cart_name, cart2_name, vname;
reg        nocheck;
integer    verdict_frames = 40;            // +verdict_frames=n: wait at most n frames for the verdict
reg        only_a;                         // +only_a: check A only (mutants: no audio, pad, eject)

// ---------------------------------------------------------------- backup RAM images (P2B)
reg  [7:0] img_new [0:2047];               // made by make_image
reg  [7:0] img_ref [0:2047];               // the backup RAM (the file) as it started
integer    boot_base = -1;                 // the count of the boot record at the start (-1: none)
integer    boots = 0;                      // starts of the card since then
string     s_boot = "M65BRM", s_log = "M65PAD";

// formatted (header "HUBM", end 8800h, next free 8010h, zeros); mark != 0: marker bytes at
// 100h-1FFh and in the pattern area 7C0h-7CFh (k xor mark: the card must put them back); count
// >= 0: the boot record of the card with that count
task automatic make_image(input integer count, input [7:0] mark);
	for (int k = 0; k < 2048; k++) img_new[k] = 8'h00;
	img_new[0] = "H"; img_new[1] = "U"; img_new[2] = "B"; img_new[3] = "M";
	img_new[4] = 8'h00; img_new[5] = 8'h88; img_new[6] = 8'h10; img_new[7] = 8'h80;
	if (mark != 8'h00) begin
		for (int k = 'h100; k < 'h200; k++) img_new[k] = k[7:0] ^ mark;
		for (int k = 'h7C0; k < 'h7D0; k++) img_new[k] = k[7:0] ^ mark;
	end
	if (count >= 0) begin
		for (int k = 0; k < 6; k++) img_new['h7F0 + k] = s_boot[k];
		img_new['h7F6] = count[7:0];
		img_new['h7F7] = count[15:8];
		img_new['h7F8] = count[7:0] ^ count[15:8] ^ 8'hA5;
		img_new['h7F9] = 8'h5A;
	end
endtask

// a byte of the backup RAM (core alone) or of its file (full path)
function automatic [7:0] img_byte(input integer k);
`ifdef FULLPATH
	img_byte = sh_file[k];
`else
	img_byte = bram_m[k];
`endif
endfunction

// every byte of the backup RAM (core alone) or of the file (full path) against img_ref: the card
// may only have changed its boot record (count boot_base + boots, or boots without a record at
// the start), its input log (pad 1, III-VI, pad 2) and its SF2 record (big card, check_record)
task automatic check_image(input string what, input [7:0] log_pad, input [7:0] log_six, input [7:0] log_tap);
	integer   n_bad, cnt, o;
	reg [7:0] e;
	string    first;
	n_bad = 0;
	first = "";
	cnt = (boot_base >= 0 ? boot_base : 0) + boots;
	for (int k = 0; k < 2048; k++) begin
		e = img_ref[k];
		if (k >= 'h7E0 && k < 'h7F0) begin
			o = k - 'h7E0;
			if (o < 6) e = s_log[o];
			else if (o == 6) e = log_pad;
			else if (o == 7) e = log_six;
			else if (o == 8) e = log_tap;
			else if (o == 15) e = 8'hA5;
			else e = 8'h00;
		end
		if (k >= 'h7F0 && k < 'h7FA) begin
			o = k - 'h7F0;
			if (o < 6) e = s_boot[o];
			else if (o == 6) e = cnt[7:0];
			else if (o == 7) e = cnt[15:8];
			else if (o == 8) e = cnt[7:0] ^ cnt[15:8] ^ 8'hA5;
			else e = 8'h5A;
		end
		if (!(big && k >= 'h7D0 && k < 'h7E0) && img_byte(k) !== e) begin
			if (n_bad < 4) first = {first, $sformatf(" %03x: %02x, expected %02x;", k, img_byte(k), e)};
			n_bad = n_bad + 1;
		end
	end
	checks = checks + 1;
	if (n_bad != 0) begin
		errors = errors + 1;
		$display("ERROR: %s: %0d bytes of the backup RAM%s wrong:%s", what, n_bad,
`ifdef FULLPATH
		         " file",
`else
		         "",
`endif
		         first);
	end else
		$display("  ok: %s: all 2048 bytes as expected (boot count %04x, log %02x %02x %02x)", what, cnt,
		         log_pad, log_six, log_tap);
endtask

// pad 1 (keys and joystick port 1 on the full path) or pad 2 (joystick port 2): press for 2
// frames, release for 1, then byte idx of the input log (0 pad 1, 1 III-VI, 2 pad 2) must be val
task automatic press_check(input integer pad, input [11:0] bits, input integer idx, input [7:0] val, input string what);
	reg [7:0] got;
	if (pad == 0) joy_0 <= bits; else joy_1 <= bits;
	wait_frames(2);
	joy_0 <= 12'd0;
	joy_1 <= 12'd0;
	wait_frames(1);
	got = img_byte('h7E6 + idx);
	checks = checks + 1;
	if (got !== val) begin
		errors = errors + 1;
		$display("ERROR: %s: log byte %0d %02x, expected %02x", what, idx, got, val);
	end else
		$display("  ok: %s: log byte %0d %02x", what, idx, got);
endtask

`ifdef FULLPATH
// ---------------------------------------------------------------- the keys of pad 1 (full path)
// The keys since Paolo's review of 2026-12-04: "6-button pad" off X = I, Z = II, C A S D nothing;
// on (the Avenue Pad 6) C = I, X = II, Z = III, A = IV, S = V, D = VI. The card logs only what it
// has seen since its start, so every check needs inputs that this start of the card has not seen
// yet: K1-K4 come right after A, K5 and K6 after the new start of phase R.
//   K1 option off: C A S D held together: nothing (log 00 00)
//   K2 option on:  C = I (not II, not III: log 10 00)
//   K3 option on:  X = II (not III: log 30 00)
//   K4 option on:  Z = III (log 30 01)
//   E2 option on:  A, S, D = IV, V, VI (log 03, 07, 0F)
//   E3 the option switched while X, Z and C are held, C last and released with the option off;
//      F2 then sees pad 2 only if pad 1 is idle (nothing stuck)
//   K5 option off: X = I (not II: log 10 00)
//   K6 Z held: option on III (not II: log 10 01), then off with Z still held: II (log 30 01)
// tb_keys.sv checks every input of pad 1 in both modes and every switch in detail (main.vhd with a
// stub of pce_core).

function automatic [79:0] keyset(input integer a, input integer b = -1, input integer c = -1,
                                 input integer d = -1);
	keyset = 80'd0;
	keyset[a] = 1'b1;
	if (b >= 0) keyset[b] = 1'b1;
	if (c >= 0) keyset[c] = 1'b1;
	if (d >= 0) keyset[d] = 1'b1;
endfunction

// keys held for 2 frames, released for 1: the whole file (the log: pad 1, III-VI, pad 2 00) must
// be as expected
task automatic key_check(input [79:0] keys, input [7:0] log_pad, input [7:0] log_six, input string what);
	kb_held <= keys;
	wait_frames(2);
	kb_held <= 80'd0;
	wait_frames(1);
	check_image(what, log_pad, log_six, 8'h00);
endtask

task automatic keys_k();
	$display("K: the keys of pad 1 (frame %0d):", frame_no);
	six_on <= 1'b0;
	key_check(keyset(K_C, K_A, K_S, K_D), 8'h00, 8'h00, "K1: option off, C A S D held: nothing seen");
	six_on <= 1'b1;
	wait_frames(1);
	key_check(keyset(K_C), 8'h10, 8'h00, "K2: option on, C = I");
	key_check(keyset(K_X), 8'h30, 8'h00, "K3: option on, X = II");
	key_check(keyset(K_Z), 8'h30, 8'h01, "K4: option on, Z = III");
	six_on <= 1'b0;
	wait_frames(1);
endtask

// after the new start of phase R: the card reads the pads only after its tests (about 14 frames)
task automatic keys_k_r();
	integer f, c;
	c = -1;
	for (f = 0; f < 30 && c != C_GREEN; f = f + 1) begin
		next_frame();
		find_origin();
		if (ox >= 0) c = bgcls(24*8+4, ROW_VERDICT*8+4);
	end
	checks = checks + 1;
	if (c != C_GREEN) begin
		errors = errors + 1;
		$display("ERROR: K5: the card shows no verdict after the new start of R (%0d frames)", f);
	end else
		$display("  ok: K5: the card ran its tests again (the verdict after %0d more frames)", f);
	six_on <= 1'b0;
	key_check(keyset(K_X), 8'h10, 8'h00, "K5: option off, X = I");
	six_on <= 1'b1;
	wait_frames(1);
	kb_held <= keyset(K_Z);
	wait_frames(2);
	check_image("K6: option on, Z held: III", 8'h10, 8'h01, 8'h00);
	six_on <= 1'b0;
	wait_frames(2);
	check_image("K6: then option off, Z still held: II", 8'h30, 8'h01, 8'h00);
	kb_held <= 80'd0;
	wait_frames(1);
endtask
`endif

// E: the 6-button pad, F: the Turbo Tap. Core alone F runs with the 6-button pad on, as in P2B
// (a 6-button pad 1 and pad 2 on the Turbo Tap at once); on the full path with the option off,
// as the stuck check of E3 (the review of 2026-12-04)
`ifndef FULLPATH
always @(posedge clk) if (hb_watch && dut.high_buttons === 1'b1) hb_count = hb_count + 1;
`endif

task automatic pads_ef();
	string six_name [0:3];
	string tap_name [0:4];
	reg [11:0] tap_bit [0:4];
	integer t;
	six_name[0] = "III"; six_name[1] = "IV"; six_name[2] = "V"; six_name[3] = "VI";
	tap_name[0] = "up"; tap_name[1] = "right"; tap_name[2] = "down"; tap_name[3] = "left"; tap_name[4] = "I (fire)";
	tap_bit[0] = 12'h008; tap_bit[1] = 12'h001; tap_bit[2] = 12'h004; tap_bit[3] = 12'h002; tap_bit[4] = 12'h010;
`ifndef FULLPATH
	six_on <= 1'b0;
	press_check(0, 12'hF00, 1, 8'h00, "E1: option off, III-VI pressed: a 2-button pad, nothing seen");
	if (auto_i) begin
		// P3, +auto=1: "6-button pad: Auto". The bench's own rule: the protocol only for a file of
		// 2.5 MB (with or without the 512-byte header: big). A 2.5 MB card then shows III-VI (EA,
		// the steps of E2); a smaller card never shows the second half of the pad (white box:
		// high_buttons never 1 while Auto is on, III-VI not seen) and six_active stays low
		six_auto <= 1'b1;
		wait_frames(1);
		checks = checks + 1;
		if (dut.six_active !== big[0]) begin
			errors = errors + 1;
			$display("ERROR: EA: Auto with a %0d-byte HuCard: six_active %b, expected %b", cart_size, dut.six_active, big[0]);
		end else
			$display("  ok: EA: Auto with a %0d-byte HuCard: six_active %b", cart_size, dut.six_active);
		hb_count = 0;
		hb_watch = 1'b1;
		if (big)
			for (int k = 0; k < 4; k++)
				press_check(0, 12'h100 << k, 1, (8'h02 << k) - 8'h01, {"EA: Auto, 2.5 MB HuCard, ", six_name[k]});
		else
			press_check(0, 12'hF00, 1, 8'h00, "EA: Auto, a smaller HuCard, III-VI pressed: nothing seen");
		hb_watch = 1'b0;
		checks = checks + 1;
		if (big ? (hb_count == 0) : (hb_count != 0)) begin
			errors = errors + 1;
			$display("ERROR: EA: Auto: pad 1 showed its second half for %0d clk_sys (expected %s)", hb_count, big ? "some" : "none");
		end else
			$display("  ok: EA: Auto: pad 1 showed its second half for %0d clk_sys (%s)", hb_count,
			         big ? "the 6-button protocol" : "never: a 2-button pad");
		six_auto <= 1'b0;
	end
	six_on <= 1'b1;
	wait_frames(1);
	if (!(auto_i && big))
		for (int k = 0; k < 4; k++)
			press_check(0, 12'h100 << k, 1, (8'h02 << k) - 8'h01, {"E2: 6-button pad, ", six_name[k]});
	// E3: the option goes off while pad 1 shows the second half of the 6-button pad (between the
	// two scans of a frame; white box: high_buttons) and III is held. pce_core must clear the half
	// (P2B decision 10), or pad 1 stays in it (all four directions low, III-VI as buttons) until the
	// option goes on again. Then the option goes on again for F, as in P2B
	joy_0 <= 12'h100;
	wait_frames(1);
	for (t = 0; t < 2000000 && dut.high_buttons !== 1'b1; t = t + 1) @(posedge clk);
	six_on <= 1'b0;
	wait_frames(1);
	joy_0 <= 12'd0;
	wait_frames(1);
	checks = checks + 1;
	if (t >= 2000000 || dut.high_buttons !== 1'b0) begin
		errors = errors + 1;
		$display("ERROR: E3: the option off in the second half of the 6-button pad (after %0d clk_sys), III held: the half is %b afterwards (expected 0)",
		         t, dut.high_buttons);
	end else
		$display("  ok: E3: the option off while pad 1 showed its second half, III held: back to the first half");
	six_on <= 1'b1;
	wait_frames(1);
	turbotap <= 1'b0;
	press_check(1, 12'h01A, 2, 8'h00, "F1: no Turbo Tap, pad 2 up, left, I pressed: not read");
`else
	six_on <= 1'b1;
	wait_frames(1);
	key_check(keyset(K_A), 8'hFF, 8'h03, "E2: 6-button pad, IV (key A)");
	key_check(keyset(K_S), 8'hFF, 8'h07, "E2: 6-button pad, V (key S)");
	key_check(keyset(K_D), 8'hFF, 8'h0F, "E2: 6-button pad, VI (key D)");
	// E3: steps of 20 us (the keyboard scan takes 1.9 us; the card reads the pad once per frame and
	// its log has seen all of these buttons): X held (option on: II, off: I, on: II), Z held (on:
	// III, off: II, on: III), C held (on: I, off: nothing) for a frame, then released with the
	// option still off. C comes last: a button that stays pressed after the option went off (a
	// latch of the option-on mapping) must still be there for F2, so the option does not go on
	// again before it
	kb_held <= keyset(K_X);
	#20000;
	six_on <= 1'b0;
	#20000;
	six_on <= 1'b1;
	#20000;
	kb_held <= keyset(K_Z);
	#20000;
	six_on <= 1'b0;
	#20000;
	six_on <= 1'b1;
	#20000;
	kb_held <= keyset(K_C);
	#20000;
	six_on <= 1'b0;
	wait_frames(1);
	kb_held <= 80'd0;
	wait_frames(1);
	$display("E3: the option switched while X, Z and C were held, C released with the option off (F2: nothing stuck)");
`endif
	turbotap <= 1'b1;
	wait_frames(1);
	for (int k = 0; k < 5; k++)
		press_check(1, tap_bit[k], 2, (8'h02 << k) - 8'h01, {"F2: Turbo Tap, pad 2 ", tap_name[k]});
	next_frame();
	dump_ppm($sformatf("%s_EF.ppm", frames_prefix));
	$display("check EF (frame %0d):", frame_no);
	expect_row(ROW_SIX, C_GREEN, "6-BUTTON (III-VI seen)");
	expect_row(ROW_TAP, C_GREEN, "TURBO TAP (pad 2 seen)");
	expect_row(ROW_PAD, C_GREEN, "PAD (still)");
	expect_row(ROW_VERDICT, C_GREEN, "verdict (still)");
endtask

`ifdef FULLPATH
// R: file B while the card runs: the PC Engine waits in reset while it loads, then the card starts
// again and counts on from the record of file B
task automatic phase_r();
	make_image('h1233, 8'hC3);
	for (int k = 0; k < 2048; k++) begin sh_file[k] = img_new[k]; img_ref[k] = img_new[k]; end
	boot_base = 'h1233;
	boots = 0;
	vd_mount_file("R: file B mounted while the card runs");
	boots = 1;
	wait_frames(4);
	check_image("R: file B after the new start of the card", 8'h00, 8'h00, 8'h00);
	next_frame();
	dump_ppm($sformatf("%s_R.ppm", frames_prefix));
	expect_row(ROW_PAD, C_YELLOW, "R: PAD (the card started again)");
	expect_row(ROW_BOOT, C_GREEN, "R: BOOT COUNT (the record of file B)");
endtask

// U: Space on the menu line: the strobe with size 0; a new start of the card (the reset of the
// framework) writes its boot record into the backup RAM, but nothing into the file
task automatic phase_u();
	integer s0, n_bad, y0;
	vd_strobe(32'd0);
	#20000;
	s0 = sh_saves;
	y0 = led_yellow;
	for (int k = 0; k < 2048; k++) img_ref[k] = sh_file[k];
	soft_rst <= 1'b1;
	repeat (200) @(posedge clk);
	soft_rst <= 1'b0;
	wait_frames(3);
	next_frame();
	dump_ppm($sformatf("%s_U.ppm", frames_prefix));
	expect_row(ROW_PAD, C_YELLOW, "U: PAD (the card started again after the reset)");
	n_bad = 0;
	for (int k = 0; k < 2048; k++) if (sh_file[k] !== img_ref[k]) n_bad = n_bad + 1;
	checks = checks + 1;
	if (sh_saves != s0 || n_bad != 0 || led_yellow != y0 || m_led !== 1'b0) begin
		errors = errors + 1;
		$display("ERROR: U: after Space on the menu line: %0d saves, %0d bytes of the file changed, LED yellow for %0d clk_sys, LED %b",
		         sh_saves - s0, n_bad, led_yellow - y0, m_led);
	end else
		$display("  ok: U: after Space on the menu line the new start of the card is not saved (no sd_wr, file unchanged, LED off)");
endtask
`endif

task automatic read_cart(input string name);
	fd = $fopen(name, "rb");
	if (fd == 0) begin $display("ERROR: cannot open %s", name); $finish; end
	cart_size = $fread(cart, fd);
	$fclose(fd);
	big = (cart_size & ~32'h3FF) == 32'h280000;
	if (sgx_i) vname = "SuperGrafx"; else vname = "PC Engine";
	if (bad_i) vname = {vname, ", mutant"};
	if (big) vname = {vname, ", 2.5 MB: SF2 mapper"};
	$display("HuCard %s: %0d bytes, %s", name, cart_size, vname);
endtask

`ifndef FULLPATH
always @(posedge clk) if (ioctl_download && ioctl_wait) dl_wait = dl_wait + 1;

// +trace=<n>: the ROM side of pce_core for n clk_sys after the download (debug)
integer trace_n = 0, trace_left = 0;
reg trace_prev_rd = 1'b0;
// +trace_from=<ns> +trace_to=<ns>: every clk_sys edge in the window (debug)
real trace_from = -1.0, trace_to = -1.0;
initial begin
	v = $value$plusargs("trace_from=%f", trace_from);
	v = $value$plusargs("trace_to=%f", trace_to);
end
`ifndef ROM_BRAM
always @(posedge clk) if ($realtime >= trace_from && $realtime <= trace_to)
	$display("%0t: ce_rom %b rd %b a %06x rdy %b dout %02x data %02x slot q %0d hold %0d cpu_slot %b rq %b%b a %06x",
	         $time, dut.ce_rom, dut.rom_rd, dut.rom_rdaddr, dut.rom_rdy, dut.rom_dout, dut.rom_data,
	         dut.g_rom_sdram.rom_sdram.q, dut.g_rom_sdram.rom_sdram.hold, dut.g_rom_sdram.rom_sdram.cpu_slot,
	         dut.g_rom_sdram.rom_sdram.rq_req, dut.g_rom_sdram.rom_sdram.rq_wr, dut.g_rom_sdram.rom_sdram.rq_a);
`endif
always @(posedge clk) if (trace_left > 0 && dut.ce_rom) begin
	if (dut.rom_rd || trace_prev_rd) begin
		trace_left = trace_left - 1;
		$display("%0t: CPU cycle: rd %b a %06x (data of the cycle before %02x, rdy %b)",
		         $time, dut.rom_rd, dut.rom_rdaddr, dut.rom_data, dut.rom_rdy);
	end
	trace_prev_rd = dut.rom_rd;
end
`endif

// the SDRAM holds the file after the download (white box: the memory of the chip model; the
// controller's map: bank a[24:23], row a[21:9], column {0, a[22], a[8:1]}, byte lane a[0]).
// V1.0, R3 path (ROM_BRAM): the BRAM of pce_core holds it instead (core alone: white box; both
// addresses wrap at 512 KB, so the last 512 bytes of a 512 KB card with a header are on the header)
task automatic check_sdram_image();
	int          n_bad, first, w;
	logic [15:0] d;
	logic [7:0]  b;
`ifdef ROM_BRAM
	logic [7:0]  img [int];
	n_bad = 0;
	first = -1;
`ifndef FULLPATH
	for (int o = 0; o < cart_size; o++) img[o & 32'h7FFFF] = cart[o];
	foreach (img[a]) begin
		b = a[0] ? dut.g_rom_bram.rom_hi[a[18:1]] : dut.g_rom_bram.rom_lo[a[18:1]];
		if (b !== img[a]) begin
			if (first < 0) first = a;
			n_bad++;
		end
	end
	checks = checks + 1;
	if (n_bad != 0) begin
		errors = errors + 1;
		$display("ERROR: BRAM image: %0d of %0d bytes differ from the file, the first at %05x", n_bad, img.num(), first);
	end else
		$display("  ok: the BRAM holds the %0d bytes of the file (%0d addresses)", cart_size, img.num());
`endif
	return;
`endif
	n_bad = 0;
	first = -1;
	for (int o = 0; o < cart_size; o++) begin
		w = {o[24:23], o[21:9], 1'b0, o[22], o[8:1]};
		d = u_chip.mem.exists(w) ? u_chip.mem[w] : 16'hxxxx;
		b = o[0] ? d[15:8] : d[7:0];
		if (b !== cart[o]) begin
			if (first < 0) first = o;
			n_bad++;
		end
	end
	checks = checks + 1;
	if (n_bad != 0) begin
		errors = errors + 1;
		$display("ERROR: SDRAM image: %0d of %0d bytes differ from the file, the first at %06x", n_bad, cart_size, first);
	end else
		$display("  ok: the SDRAM holds the %0d bytes of the file", cart_size);
endtask

// the rate is measured from byte 2 on: the first word waits for the power-up of the SDRAM
task automatic download();
`ifdef FULLPATH
	// the Shell: status "loading", the bytes window by window, the size, status "OK", poll
	sh_on = 1'b0;
	qwrite(sgx_i, {CSR, 12'h000}, 16'h0001);
	for (i = 0; i < cart_size; i = i + 1) begin
		if (i == 2) begin t_dl0 = $realtime; q_waits0 = q_waits; end
		qwrite(sgx_i, {i[27:12], i[11:0]}, {8'h00, cart[i]});
		if ((i & 32'h7FFFF) == 32'h7FFFF) $display("  %0d KB at %0t", (i + 1) / 1024, $time);
	end
	t_dl1 = $realtime;
	qwrite(sgx_i, {CSR, 12'h001}, cart_size[15:0]);
	qwrite(sgx_i, {CSR, 12'h002}, cart_size[31:16]);
	qwrite(sgx_i, {CSR, 12'h000}, 16'h0003);
	qwait_status(sgx_i, 16'h0002, 1000, "load: the core took the HuCard");
	sh_on = 1'b1;
	$display("QNICE: %0d bytes, %0d wait cycles (%.2f per byte after the first word), %.1f ns per byte",
	         cart_size, q_waits, real'(q_waits - q_waits0) / (cart_size - 2),
	         (t_dl1 - t_dl0) / (cart_size - 2));
`else
	// download like hps_io: index 0 (.pce) or 1 (.sgx)
	ioctl_index    <= sgx_i ? 8'd1 : 8'd0;
	ioctl_download <= 1'b1;
	repeat (16) @(posedge clk);
	for (i = 0; i < cart_size; i = i + 1) begin
		if (i == 2) begin t_dl0 = $realtime; dl_wait0 = dl_wait; end
		ioctl_addr <= i;
		ioctl_dout <= cart[i];
		ioctl_wr   <= 1'b1;
		@(posedge clk);
		ioctl_wr   <= 1'b0;
		@(posedge clk);
		while (ioctl_wait) @(posedge clk);
		if ((i & 32'h7FFFF) == 32'h7FFFF) $display("  %0d KB at %0t", (i + 1) / 1024, $time);
	end
	t_dl1 = $realtime;
	repeat (16) @(posedge clk);
	ioctl_download <= 1'b0;
	$display("ioctl: %0d bytes, ioctl_wait high %0d clk_sys (%.2f per byte after the first word), %.1f ns per byte",
	         cart_size, dl_wait, real'(dl_wait - dl_wait0) / (cart_size - 2), (t_dl1 - t_dl0) / (cart_size - 2));
`endif
	$display("download done at %0t", $time);
	boots = boots + 1;                     // the card starts
	check_sdram_image();
`ifndef FULLPATH
	trace_left = trace_n;
`endif
	counting = 1'b1;
endtask

// A: wait for the verdict block (the automatic tests take about 15 frames), at most 40 frames,
// then check every row
task automatic check_screen(input string tag);
	vc = -1;
	vdone = 0;
	ox = -1;
	f0 = frame_no;
	while (frame_no - f0 < verdict_frames && !vdone) begin
		next_frame();
		if (ox < 0) find_origin();
		if (ox >= 0) begin
			vc = bgcls(24*8+4, ROW_VERDICT*8+4);
			if (vc == C_GREEN || vc == C_RED) vdone = 1;
		end
		if (frame_no % 5 == 0) begin
			if (vc < 0) vname = "-"; else vname = cname(vc);
			$display("  frame %0d (%0d x %0d), origin (%0d,%0d), verdict block %s", frame_no, last_w, last_h,
			         ox, oy, vname);
			dump_ppm($sformatf("%s_%03d.ppm", frames_prefix, frame_no));
		end
	end
	next_frame();
	dump_ppm($sformatf("%s_%s.ppm", frames_prefix, tag));
	find_origin();
	$display("check %s (frame %0d, %0d x %0d, BG origin at (%0d,%0d)):", tag, frame_no, last_w, last_h, ox, oy);
	checks = checks + 1;
	if (ox < 0) begin
		errors = errors + 1;
		$display("ERROR: no marker block: no picture");
	end
	expect_row(ROW_CPU,   C_GREEN, "CPU");
	expect_row(ROW_BLOCK, C_GREEN, "BLOCK MOVES");
	expect_row(ROW_SPEED, C_GREEN, "CPU SPEED");
	expect_row(ROW_RAM,   C_GREEN, "WORK RAM");
	if (bad_i) expect_row(ROW_ROM, C_RED, "ROM BANKS (mutant: must fail)");
	else       expect_row(ROW_ROM, C_GREEN, "ROM BANKS");
	expect_row(ROW_DMA,   C_GREEN, "VRAM DMA");
	expect_row(ROW_VBL,   C_GREEN, "VBL + RASTER IRQ");
	expect_row(ROW_TIMER, C_GREEN, "TIMER IRQ");
	expect_row(ROW_VCE,   C_GREEN, "VCE PALETTE");
	if (sgx_i) expect_row(ROW_SGX, C_GREEN, "SUPERGRAFX");
	else       expect_row(ROW_SGX, C_BLUE, "SUPERGRAFX (none)");
	expect_row(ROW_PAD,   C_YELLOW, "PAD (no input yet)");
	if (big) expect_row(ROW_SF2, C_GREEN, "SF2 BANKS 64-319");
	else     expect_row(ROW_SF2, C_BLUE, "SF2 BANKS (none: 512 KB card)");
	expect_row(ROW_VERDICT, bad_i ? C_RED : C_GREEN, "verdict");
	expect_row(ROW_BRAM,  C_GREEN, "BACKUP RAM");
	if (boot_base >= 0 || boots > 1) expect_row(ROW_BOOT, C_GREEN, "BOOT COUNT (the record was there)");
	else                             expect_row(ROW_BOOT, C_YELLOW, "BOOT COUNT (a new record: 1)");
	expect_row(ROW_SIX,   C_YELLOW, "6-BUTTON (no input yet)");
	expect_row(ROW_TAP,   C_YELLOW, "TURBO TAP (no input yet)");
	if (mb128_i) begin
		expect_row(ROW_MB, C_GREEN, "MB128 (the record written and read back)");
		if (mb_in_count > 0 || boots > 1) expect_row(ROW_MBCNT, C_GREEN, "MB128 COUNT (the record was there)");
		else                              expect_row(ROW_MBCNT, C_YELLOW, "MB128 COUNT (a new record: 1)");
`ifndef FULLPATH
		if (boots == 1) mb_check_record(mb_count_exp > 0 ? mb_count_exp : mb_in_count + 1);
`endif
	end else begin
		expect_row(ROW_MB, C_BLUE, "MB128 (none: the menu line MB128 off)");
		expect_row(ROW_MBCNT, C_BLUE, "MB128 COUNT (none)");
	end
	expect_bg(3*8+3, 3*8+2, C_WHITE, "title text (M)");
	expect_bg(3*8+7, 3*8+2, C_BLUE, "title text (gap)");
	expect_bg(28*8, 4, C_BLUE, "background");
	expect_bg(224+8, 176+8, C_MAGENTA, "sprite");
	expect_bg(224+20, 176+8, C_BLUE, "right of the sprite");
`ifndef FULLPATH
	if (big) check_record();
`endif
endtask

`ifndef FULLPATH
// the result record of the SF2 card in the backup RAM at 7D0h (testcard.s, write_rec): "M65SF2", banks
// checked (319), bad banks, first bad bank (FFFF: none), ROM BANKS and SF2 BANKS results (1 pass),
// failed tests, 0, A5h
task automatic check_record();
	reg [7:0] r [0:15];
	string    magic;
	integer   n_chk, n_bad, first;
	for (int k = 0; k < 16; k++) r[k] = bram_m['h7D0 + k];
	magic = "";
	for (int k = 0; k < 6; k++) magic = $sformatf("%s%c", magic, r[k]);
	n_chk = {r[7], r[6]};
	n_bad = r[8];
	first = {r[10], r[9]};
	$display("record in the backup RAM: \"%s\", %0d banks checked, %0d bad, first bad %0d, ROM %0d, SF2 %0d, fails %0d, end %02x",
	         magic, n_chk, n_bad, first == 16'hFFFF ? -1 : first, r[11], r[12], r[13], r[15]);
	checks = checks + 1;
	if (magic != "M65SF2" || r[15] !== 8'hA5 || r[14] !== 8'h00) begin
		errors = errors + 1;
		$display("ERROR: no complete record of the SF2 card in the backup RAM");
	end else if (n_chk != 319 || n_bad != 0 || first != 16'hFFFF || r[11] !== 8'd1 || r[12] !== 8'd1 || r[13] !== 8'd0) begin
		errors = errors + 1;
		$display("ERROR: the record of the SF2 card shows a failure");
	end else
		$display("  ok: the record of the SF2 card: all 319 banks right");
endtask
`endif

initial begin
	if (!$value$plusargs("cart=%s", cart_name)) cart_name = "testcard/testcard.pce";
	if (!$value$plusargs("cart2=%s", cart2_name)) cart2_name = "";
	v = $value$plusargs("sgx=%d", sgx_i);
	v = $value$plusargs("auto=%d", auto_i);
	v = $value$plusargs("mb128=%d", mb128_i);
	v = $value$plusargs("mb128_count=%d", mb_count_exp);
	mb128_ena = (mb128_i != 0);
	if (!$value$plusargs("mb128_in=%s", mb_in_name)) mb_in_name = "";
	if (!$value$plusargs("mb128_out=%s", mb_out_name)) mb_out_name = "";
	v = $value$plusargs("bad=%d", bad_i);
	if (!$value$plusargs("frames=%s", frames_prefix)) frames_prefix = "core";
	nocheck = $test$plusargs("nocheck");
	only_a = $test$plusargs("only_a");
	v = $value$plusargs("verdict_frames=%d", verdict_frames);
	if (!$value$plusargs("run_frames=%d", run_frames)) run_frames = 60;
`ifndef FULLPATH
	v = $value$plusargs("trace=%d", trace_n);
`endif

`ifndef FULLPATH
	if (mb_in_name != "") mb_load_file(mb_in_name);
`endif
	read_cart(cart_name);

	// P2B: the backup RAM at the start: core alone formatted (+bram_count: with a boot record),
	// full path file A with a boot record (41h) and marker bytes
`ifdef FULLPATH
	make_image('h41, 8'h3C);
	boot_base = 'h41;
	for (int k = 0; k < 2048; k++) begin sh_file[k] = img_new[k]; img_ref[k] = img_new[k]; end
`else
	if ($value$plusargs("bram_count=%d", v)) begin
		make_image(v, 8'h3C);
		boot_base = v;
	end else
		make_image(-1, 8'h00);
	for (int k = 0; k < 2048; k++) begin bram_m[k] = img_new[k]; img_ref[k] = img_new[k]; end
`endif

	repeat (100) @(posedge clk);
	reset <= 1'b0;
	repeat (100) @(posedge clk);
`ifdef FULLPATH
	repeat (20) @(posedge qclk);
	q_rst <= 1'b0;
	repeat (20) @(posedge qclk);
	// P2B: the Shell mounts the backup RAM file at the start (PREP_START), before any HuCard
	sh_on = 1'b1;
	vd_mount_file("A: file A mounted at the start");
`endif
	download();

	if (nocheck) begin
		while (frame_no < run_frames) begin
			next_frame();
			if (frame_no % 10 == 9) dump_ppm($sformatf("%s_%03d.ppm", frames_prefix, frame_no + 1));
		end
		$display("xsim: %0d frames, done", frame_no);
		$finish;
	end

	check_screen("A");
	check_image("A: after the start of the card", 8'h00, 8'h00, 8'h00);
	if (only_a) begin
		finish_run();
		$finish;
	end
`ifdef FULLPATH
	// K1-K4: the keys of pad 1 while the log of the card has seen nothing yet
	keys_k();
`endif

	// audio: swing in 2 frames, then the crossings in the next 2 frames (440 Hz: about 29)
	a_win1 = 1'b1;
	wait_frames(2);
	a_win1 = 1'b0;
	a_mid = (a_min + a_max) / 2;
	a_win2 = 1'b1;

	// pad: up, right, I, Select (2 frames), then down, left, II, Run (2 frames)
	joy_0 <= 8'b0101_1001;
	wait_frames(2);
	joy_0 <= 8'd0;
	a_win2 = 1'b0;
	$display("audio: min %0d max %0d, %0d crossings in 2 frames (440 Hz: about 29), %0d unknown samples", a_min, a_max, a_cross, a_xs);
`ifndef FULLPATH
	$display("  PSG out (left) %0d .. %0d, filter out %0d .. %0d", p_min, p_max, f_min, f_max);
`endif
	checks = checks + 1;
	if (a_max - a_min < 500 || a_cross < 22 || a_cross > 37 || a_xs != 0) begin
		errors = errors + 1;
		$display("ERROR: no 440 Hz tone on the left channel");
	end
	// the five silent channels add (next to) nothing: the tone is centered on 0
	checks = checks + 1;
	if (a_mid > (a_max - a_min) / 4 || a_mid < -(a_max - a_min) / 4) begin
		errors = errors + 1;
		$display("ERROR: the tone is not centered on 0 (middle %0d)", a_mid);
	end
	wait_frames(1);
	joy_0 <= 8'b1010_0110;
	wait_frames(2);
	joy_0 <= 8'd0;
	wait_frames(2);
	next_frame();
	dump_ppm($sformatf("%s_B.ppm", frames_prefix));
	$display("check B (frame %0d):", frame_no);
	expect_row(ROW_PAD, C_GREEN, "PAD (all 8 inputs seen)");
	expect_row(ROW_CPU, C_GREEN, "CPU (still)");
`ifdef FULLPATH
	check_image("B: after the pad test", 8'hFF, 8'h01, 8'h00);   // III: K4
`else
	check_image("B: after the pad test", 8'hFF, 8'h00, 8'h00);
`endif
`ifdef FULLPATH
	checks = checks + 1;
	if (led_yellow == 0 || m_led !== 1'b0) begin
		errors = errors + 1;
		$display("ERROR: B: the drive LED: yellow for %0d clk_sys while saving, now %b (expected off: saved)", led_yellow, m_led);
	end else
		$display("  ok: B: the drive LED was yellow while saving (%0d clk_sys), now off", led_yellow);
`endif

	// E, F: the 6-button pad and the Turbo Tap
	pads_ef();
	check_image("EF: after the 6-button and Turbo Tap tests", 8'hFF, 8'h0F, 8'h1F);
`ifdef FULLPATH
	// R: another file (K5, K6: the keys again after its new start of the card), U: no file
	phase_r();
	keys_k_r();
	phase_u();
`endif

`ifdef FULLPATH
	// C: Space on the menu line: status "idle", the core forgets the HuCard and restarts: the VDC
	// display is off after the reset, only the background color is left
	qwrite(sgx_i, {CSR, 12'h000}, 16'h0000);
	qwait_status(sgx_i, 16'h0000, 1000, "eject: the device is idle");
	wait_frames(4);
	next_frame();
	dump_ppm($sformatf("%s_C.ppm", frames_prefix));
	$display("check C (frame %0d, ejected):", frame_no);
	checks = checks + 1;
	if (cls(fb[(oy+ROW_CPU*8+4)*W+ox+24*8+4]) == C_GREEN || cls(fb[(oy+3*8+2)*W+ox+3*8+3]) == C_WHITE) begin
		errors = errors + 1;
		$display("ERROR: the test screen is still there after the eject");
	end else
		$display("  ok: the test screen is gone after the eject");
`endif

	// D: reload: a second HuCard over the first one
	if (cart2_name != "") begin
		read_cart(cart2_name);
		download();
		check_screen("D");
`ifndef FULLPATH
		check_image("D: after the start of the second HuCard", 8'h00, 8'h00, 8'h00);
`endif
	end

	finish_run();
	$finish;
end

// the SDRAM summary and the result
task automatic finish_run();
	u_chip.report();
	$display("tb_core: SDRAM: %0d writes, %0d reads, %0d refreshes (longest gap %.1f ns), %0d reads captured, %0d bench errors, %0d chip model errors, %0d contentions",
	         sd_n_wr, sd_n_rd, sd_n_ref, sd_max_ref_gap, sd_n_capture, sd_errors, u_chip.errors, sd_n_contention);
	checks = checks + 1;
	if (sd_errors + u_chip.errors != 0) begin
		errors = errors + 1;
		$display("ERROR: SDRAM protocol, timing or board errors");
	end
`ifdef ROM_BRAM
	// V1.0, R3: the HuCard is in the BRAM, the SDRAM is never touched
	$display("tb_core: R3 path (ROM_SDRAM 0): SDRAM pins idle: %0s (%0d commands, CKE high %0d, nCS low %0d)",
	         (sd_n_cmd == 0 && sd_cke_seen == 0 && sd_ncs_seen == 0) ? "yes" : "NO", sd_n_cmd, sd_cke_seen, sd_ncs_seen);
	checks = checks + 1;
	if (sd_n_cmd != 0 || sd_cke_seen != 0 || sd_ncs_seen != 0) begin
		errors = errors + 1;
		$display("ERROR: the R3 path drove the SDRAM pins");
	end
`endif
`ifndef FULLPATH
`ifdef ROM_BRAM
	$display("tb_core: BRAM: CPU: %0d ROM read cycles (%0d at 7.16 MHz, %0d at 1.79 MHz), %0d of them waited (%0d clk_sys in all, longest %0d)",
	         rom_cycles, rom_fast, rom_slow, rom_waited, rom_wait_clk, rom_wait_max);
	checks = checks + 1;
	if (rom_fast == 0) begin
		errors = errors + 1;
		$display("ERROR: no ROM read at 7.16 MHz: the R3 path was not tested at full speed");
	end
`else
	$display("tb_core: controller: %0d clkref edges lost; CPU: %0d ROM read cycles (%0d at 7.16 MHz, %0d at 1.79 MHz), %0d of them waited for the SDRAM (%0d clk_sys in all, longest %0d)",
	         dut.g_rom_sdram.rom_sdram.ref_lost, rom_cycles, rom_fast, rom_slow, rom_waited, rom_wait_clk, rom_wait_max);
	checks = checks + 1;
	if (dut.g_rom_sdram.rom_sdram.ref_lost != 0) begin
		errors = errors + 1;
		$display("ERROR: the controller lost CPU cycles (clkref edges)");
	end
`endif
	// a ROM read never waits: an own slot (download word, overdue refresh) starts only when the
	// CPU made no cycle for a while, and a clkref in its hold takes the chip as a CPU slot
	checks = checks + 1;
	if (rom_waited != 0 || rom_cycles == 0) begin
		errors = errors + 1;
		$display("ERROR: %0d of %0d ROM reads of the CPU waited for the SDRAM", rom_waited, rom_cycles);
	end
`endif
`ifdef FULLPATH
	$display("tb_core: Shell: %0d loads, %0d saves, %0d writes into the file, %0d bad requests; drive LED green %0d, yellow %0d clk_sys",
	         sh_loads, sh_saves, sh_flushes, sh_bad, led_green, led_yellow);
	checks = checks + 1;
	if (sh_bad != 0 || sh_saves == 0 || sh_flushes == 0) begin
		errors = errors + 1;
		$display("ERROR: the Shell saw bad requests or never saved");
	end
`endif
	if (errors == 0) vname = "PASS"; else vname = "FAIL";
`ifndef FULLPATH
	if (mb_out_name != "") mb_dump(mb_out_name);
`endif
	$display("RESULT: %0d checks, %0d errors: %s", checks, errors, vname);
endtask

endmodule
