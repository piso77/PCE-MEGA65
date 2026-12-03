// tb_core.sv: xsim bench of pce_core alone (PC Engine for MEGA65, P1, P2)
//
// Downloads a HuCard through the ioctl port like the MiSTer framework does (one byte after the
// other), runs the core and checks the screen of the test HuCard (testcard/testcard.s): the
// status block of every automatic test green (or red where a mutant must fail), the sprite, the
// SuperGrafx row; measures the PSG tone; presses all 8 pad inputs and checks the PAD row.
// Frames as PPM in the work directory (converted to PNG by run_core.sh).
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
//   board (as tb_sdram.sv): +sd_phase=<deg> +sd_t_out=<ns> +sd_t_clk_out=<ns> +sd_t_in=<ns>
//   +sd_dq_stuck=<bit>  the FPGA reads DQ<bit> as 0 while the chip drives (mutant)
//   debug (core alone): +trace=<n> the first n ROM reads of the CPU after a download;
//   +trace_from=<ns> +trace_to=<ns> the ROM side of pce_core at every clk_sys edge in the window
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
reg   [7:0] joy_0 = 8'd0;                  // 0 right, 1 left, 2 down, 3 up, 4 I, 5 II, 6 Select, 7 Run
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
integer     q_dev = 0;
reg  [27:0] q_addr = 28'd0;
reg  [15:0] q_wdata = 16'd0;
reg         q_ce = 1'b0, q_we = 1'b0;
wire [15:0] q_rdata;
wire        q_wait;
wire        m_download, m_wr, m_wait, m_eject;
wire  [7:0] m_index, m_dout;
wire [31:0] m_ext;
wire [24:0] m_addr;
integer     q_waits = 0;                   // QNICE cycles with qnice_wait high
always @(posedge qclk) if (q_ce && q_wait) q_waits = q_waits + 1;

pce_load load
(
	.qnice_clk_i(qclk), .qnice_rst_i(q_rst), .qnice_dev_i(q_dev), .qnice_addr_i(q_addr),
	.qnice_data_i(q_wdata), .qnice_ce_i(q_ce), .qnice_we_i(q_we), .qnice_data_o(q_rdata),
	.qnice_wait_o(q_wait),
	.main_clk_i(clk), .main_rst_i(reset), .main_download_o(m_download), .main_index_o(m_index),
	.main_file_ext_o(m_ext), .main_wr_o(m_wr), .main_addr_o(m_addr), .main_dout_o(m_dout),
	.main_wait_i(m_wait), .main_eject_o(m_eject)
);

// keyboard scan: one key number per clock; Z = II, Space = Select, Return = Run
integer     kb_num = 0;
always @(posedge clk) kb_num <= (kb_num == 79) ? 0 : kb_num + 1;
wire        kb_pressed_n = !((kb_num == 12 && joy_0[5]) || (kb_num == 60 && joy_0[6]) || (kb_num == 1 && joy_0[7]));
wire signed [15:0] a_left, a_right;
integer     a_volume = 20;                 // 100%
assign audio_l = a_left;
assign audio_r = a_right;

main dut
(
	.clk_main_i(clk), .rst_main_i(reset),
	.clk_sdram_i(clk_ram), .clk_sdram_dq_i(clk_ram_dq), .rst_sdram_i(sdram_init),
	.reset_soft_i(1'b0), .reset_hard_i(1'b0), .pause_i(1'b0),
	.video_retro15khz_i(1'b0), .overscan_i(1'b0), .border_black_i(1'b0), .sprites_extra_i(1'b0),
	.raw_rgb_i(1'b0), .audio_boost_i(2'b00), .rom_swap_i(1'b0),
	.kb_key_num_i(kb_num), .kb_key_pressed_n_i(kb_pressed_n),
	.joy_1_up_n_i(~joy_0[3]), .joy_1_down_n_i(~joy_0[2]), .joy_1_left_n_i(~joy_0[1]),
	.joy_1_right_n_i(~joy_0[0]), .joy_1_fire_n_i(~joy_0[4]),
	.joy_1_up_n_o(), .joy_1_down_n_o(), .joy_1_left_n_o(), .joy_1_right_n_o(), .joy_1_fire_n_o(),
	.joy_2_up_n_i(1'b1), .joy_2_down_n_i(1'b1), .joy_2_left_n_i(1'b1), .joy_2_right_n_i(1'b1),
	.joy_2_fire_n_i(1'b1),
	.joy_2_up_n_o(), .joy_2_down_n_o(), .joy_2_left_n_o(), .joy_2_right_n_o(), .joy_2_fire_n_o(),
	.video_ce_o(ce_pix), .video_ce_ovl_o(), .video_red_o(vid_r), .video_green_o(vid_g),
	.video_blue_o(vid_b), .video_vs_o(vid_vs), .video_hs_o(vid_hs), .video_hblank_o(vid_hblank),
	.video_vblank_o(vid_vblank),
	.audio_left_o(a_left), .audio_right_o(a_right), .audio_volume_i(a_volume), .audio_stereo_mix_i(2'b00),
	.ioctl_download_i(m_download), .ioctl_index_i(m_index),
	.ioctl_wr_i(m_wr), .ioctl_addr_i(m_addr), .ioctl_dout_i(m_dout), .ioctl_wait_o(m_wait),
	.eject_i(m_eject),
	.sdram_cke_o(sd_cke), .sdram_cs_n_o(sd_ncs), .sdram_ras_n_o(sd_nras), .sdram_cas_n_o(sd_ncas),
	.sdram_we_n_o(sd_nwe), .sdram_ba_o(sd_ba), .sdram_a_o(sd_a), .sdram_dqml_o(sd_dqml),
	.sdram_dqmh_o(sd_dqmh), .sdram_dq_io(sd_dq_fpga)
);

localparam [15:0] CSR = 16'hFFFF;          // the CSR window of a CRT/ROM device

task automatic qwrite(input integer dev, input [27:0] a, input [15:0] d);
	@(posedge qclk);
	q_dev <= dev; q_addr <= a; q_wdata <= d; q_ce <= 1'b1; q_we <= 1'b1;
	@(posedge qclk);
	while (q_wait) @(posedge qclk);
	q_ce <= 1'b0; q_we <= 1'b0;
endtask

task automatic qread(input integer dev, input [27:0] a, output [15:0] d);
	@(posedge qclk);
	q_dev <= dev; q_addr <= a; q_ce <= 1'b1; q_we <= 1'b0;
	@(posedge qclk);
	while (q_wait) @(posedge qclk);
	d = q_rdata;
	q_ce <= 1'b0;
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
`else
pce_core dut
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
always @(posedge clk_ram) begin
	#0.1;
	sd_rd_launch = {sd_rd_launch[2:0], sd_ncs === 1'b0 && {sd_nras, sd_ncas, sd_nwe} === 3'b101};
	if (sd_ncs === 1'b0 && {sd_nras, sd_ncas, sd_nwe} === 3'b101) sd_n_rd++;
	if (sd_ncs === 1'b0 && {sd_nras, sd_ncas, sd_nwe} === 3'b100) sd_n_wr++;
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
           ROW_VERDICT = 18;

reg  [7:0] cart [0:(1<<22)-1];             // up to 4 MB (the Shell takes 2.5 MB + 512)
integer    cart_size, fd, i, run_frames, v, vc, vdone, f0, big;
integer    dl_wait = 0;                    // clk_sys with ioctl_wait high (core alone)
integer    dl_wait0, q_waits0;
realtime   t_dl0, t_dl1;
string     cart_name, cart2_name, vname;
reg        nocheck;
integer    verdict_frames = 40;            // +verdict_frames=n: wait at most n frames for the verdict
reg        only_a;                         // +only_a: check A only (mutants: no audio, pad, eject)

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
always @(posedge clk) if ($realtime >= trace_from && $realtime <= trace_to)
	$display("%0t: ce_rom %b rd %b a %06x rdy %b dout %02x data %02x slot q %0d hold %0d cpu_slot %b rq %b%b a %06x",
	         $time, dut.ce_rom, dut.rom_rd, dut.rom_rdaddr, dut.rom_rdy, dut.rom_dout, dut.rom_data,
	         dut.rom_sdram.q, dut.rom_sdram.hold, dut.rom_sdram.cpu_slot, dut.rom_sdram.rq_req, dut.rom_sdram.rq_wr,
	         dut.rom_sdram.rq_a);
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
// controller's map: bank a[24:23], row a[21:9], column {0, a[22], a[8:1]}, byte lane a[0])
task automatic check_sdram_image();
	int          n_bad, first, w;
	logic [15:0] d;
	logic [7:0]  b;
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
// the result record of the SF2 card in the backup RAM (testcard.s, write_rec): "M65SF2", banks
// checked (319), bad banks, first bad bank (FFFF: none), ROM BANKS and SF2 BANKS results (1 pass),
// failed tests, 0, A5h
task automatic check_record();
	reg [7:0] r [0:15];
	string    magic;
	integer   n_chk, n_bad, first;
	for (int k = 0; k < 16; k++) r[k] = dut.bram[k];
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
	v = $value$plusargs("bad=%d", bad_i);
	if (!$value$plusargs("frames=%s", frames_prefix)) frames_prefix = "core";
	nocheck = $test$plusargs("nocheck");
	only_a = $test$plusargs("only_a");
	v = $value$plusargs("verdict_frames=%d", verdict_frames);
	if (!$value$plusargs("run_frames=%d", run_frames)) run_frames = 60;
`ifndef FULLPATH
	v = $value$plusargs("trace=%d", trace_n);
`endif

	read_cart(cart_name);

	repeat (100) @(posedge clk);
	reset <= 1'b0;
	repeat (100) @(posedge clk);
`ifdef FULLPATH
	repeat (20) @(posedge qclk);
	q_rst <= 1'b0;
	repeat (20) @(posedge qclk);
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
	if (only_a) begin
		finish_run();
		$finish;
	end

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
`ifndef FULLPATH
	$display("tb_core: controller: %0d clkref edges lost; CPU: %0d ROM read cycles (%0d at 7.16 MHz, %0d at 1.79 MHz), %0d of them waited for the SDRAM (%0d clk_sys in all, longest %0d)",
	         dut.rom_sdram.ref_lost, rom_cycles, rom_fast, rom_slow, rom_waited, rom_wait_clk, rom_wait_max);
	checks = checks + 1;
	if (dut.rom_sdram.ref_lost != 0) begin
		errors = errors + 1;
		$display("ERROR: the controller lost CPU cycles (clkref edges)");
	end
	// a ROM read never waits: an own slot (download word, overdue refresh) starts only when the
	// CPU made no cycle for a while, and a clkref in its hold takes the chip as a CPU slot
	checks = checks + 1;
	if (rom_waited != 0 || rom_cycles == 0) begin
		errors = errors + 1;
		$display("ERROR: %0d of %0d ROM reads of the CPU waited for the SDRAM", rom_waited, rom_cycles);
	end
`endif
	if (errors == 0) vname = "PASS"; else vname = "FAIL";
	$display("RESULT: %0d checks, %0d errors: %s", checks, errors, vname);
endtask

endmodule
