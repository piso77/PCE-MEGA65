// tb_core.sv: xsim bench of pce_core alone (PC Engine for MEGA65, P1)
//
// Downloads a HuCard through the ioctl port like the MiSTer framework does (one byte after the
// other), runs the core and checks the screen of the test HuCard (testcard/testcard.s): the
// status block of every automatic test green (or red where a mutant must fail), the sprite, the
// SuperGrafx row; measures the PSG tone; presses all 8 pad inputs and checks the PAD row.
// Frames as PPM in the work directory (converted to PNG by run_core.sh).
//
//   +cart=<file>   HuCard (default testcard/testcard.pce)
//   +sgx=1         load it as SuperGrafx HuCard (ioctl index 1): the SUPERGRAFX row must be green
//   +bad=1         the mutant (testcard_bad.pce): the ROM row and the verdict must be red
//   +frames=<p>    PPM files <p>_<x>.ppm of the checked frames (default "core")
//   +nocheck       only run (any HuCard) for +run_frames frames, dumping every 10th
//   +run_frames=n  frames after the download for +nocheck (default 60)
//
// Done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3.

`timescale 1ns/1ps

module tb_core;

localparam W = 600, H = 300;

reg clk = 1'b0;
always #11.640 clk = ~clk;                 // 42.95 MHz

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
	.clk_main_i(clk), .rst_main_i(reset), .reset_soft_i(1'b0), .reset_hard_i(1'b0), .pause_i(1'b0),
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
	.eject_i(m_eject)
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
	.card_loaded()
);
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

integer errors = 0;
integer checks = 0;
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
           ROW_VBL = 11, ROW_TIMER = 12, ROW_VCE = 13, ROW_SGX = 14, ROW_PAD = 15, ROW_VERDICT = 18;

reg  [7:0] cart [0:(1<<20)-1];
integer    cart_size, fd, i, run_frames, v, vc, vdone;
string     cart_name, vname;
reg        nocheck;

initial begin
	if (!$value$plusargs("cart=%s", cart_name)) cart_name = "testcard/testcard.pce";
	v = $value$plusargs("sgx=%d", sgx_i);
	v = $value$plusargs("bad=%d", bad_i);
	if (!$value$plusargs("frames=%s", frames_prefix)) frames_prefix = "core";
	nocheck = $test$plusargs("nocheck");
	if (!$value$plusargs("run_frames=%d", run_frames)) run_frames = 60;

	fd = $fopen(cart_name, "rb");
	if (fd == 0) begin $display("ERROR: cannot open %s", cart_name); $finish; end
	cart_size = $fread(cart, fd);
	$fclose(fd);
	if (sgx_i) vname = "SuperGrafx"; else vname = "PC Engine";
	if (bad_i) vname = {vname, ", mutant"};
	$display("HuCard %s: %0d bytes, %s", cart_name, cart_size, vname);

	repeat (100) @(posedge clk);
	reset <= 1'b0;
	repeat (100) @(posedge clk);

`ifdef FULLPATH
	// the Shell: status "loading", the bytes window by window, the size, status "OK", poll
	repeat (20) @(posedge qclk);
	q_rst <= 1'b0;
	repeat (20) @(posedge qclk);
	qwrite(sgx_i, {CSR, 12'h000}, 16'h0001);
	for (i = 0; i < cart_size; i = i + 1) begin
		qwrite(sgx_i, {i[27:12], i[11:0]}, {8'h00, cart[i]});
		if ((i & 32'h1FFFF) == 32'h1FFFF) $display("  %0d KB at %0t", (i + 1) / 1024, $time);
	end
	qwrite(sgx_i, {CSR, 12'h001}, cart_size[15:0]);
	qwrite(sgx_i, {CSR, 12'h002}, cart_size[31:16]);
	qwrite(sgx_i, {CSR, 12'h000}, 16'h0003);
	qwait_status(sgx_i, 16'h0002, 1000, "load: the core took the HuCard");
	$display("QNICE: %0d bytes, %0d wait cycles", cart_size, q_waits);
`else
	// download like hps_io: index 0 (.pce) or 1 (.sgx)
	ioctl_index    <= sgx_i ? 8'd1 : 8'd0;
	ioctl_download <= 1'b1;
	repeat (16) @(posedge clk);
	for (i = 0; i < cart_size; i = i + 1) begin
		ioctl_addr <= i;
		ioctl_dout <= cart[i];
		ioctl_wr   <= 1'b1;
		@(posedge clk);
		ioctl_wr   <= 1'b0;
		@(posedge clk);
		while (ioctl_wait) @(posedge clk);
		if ((i & 32'h1FFFF) == 32'h1FFFF) $display("  %0d KB at %0t", (i + 1) / 1024, $time);
	end
	repeat (16) @(posedge clk);
	ioctl_download <= 1'b0;
`endif
	$display("download done at %0t", $time);
	counting = 1'b1;

	if (nocheck) begin
		while (frame_no < run_frames) begin
			next_frame();
			if (frame_no % 10 == 9) dump_ppm($sformatf("%s_%03d.ppm", frames_prefix, frame_no + 1));
		end
		$display("xsim: %0d frames, done", frame_no);
		$finish;
	end

	// A: wait for the verdict block (the automatic tests take about 15 frames), at most 40 frames
	vc = -1;
	vdone = 0;
	while (frame_no < 40 && !vdone) begin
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
	dump_ppm($sformatf("%s_A.ppm", frames_prefix));
	find_origin();
	$display("check A (frame %0d, %0d x %0d, BG origin at (%0d,%0d)):", frame_no, last_w, last_h, ox, oy);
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
	expect_row(ROW_VERDICT, bad_i ? C_RED : C_GREEN, "verdict");
	expect_bg(3*8+3, 3*8+2, C_WHITE, "title text (M)");
	expect_bg(3*8+7, 3*8+2, C_BLUE, "title text (gap)");
	expect_bg(28*8, 4, C_BLUE, "background");
	expect_bg(224+8, 176+8, C_MAGENTA, "sprite");
	expect_bg(224+20, 176+8, C_BLUE, "right of the sprite");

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
	if (errors == 0) vname = "PASS"; else vname = "FAIL";
	$display("RESULT: %0d checks, %0d errors: %s", checks, errors, vname);
	$finish;
end

endmodule
