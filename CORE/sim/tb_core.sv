// tb_core.sv: xsim bench of sms_core alone (Sega Master System for MEGA65, P1)
//
// Downloads a cartridge through the ioctl port like the MiSTer framework does (one byte after
// the other, ioctl_wait honoured), runs the core and checks the screen of the test cartridge
// (testcart.asm): every automatic test line green, the background dark green, the sprites
// (the ninth one not drawn), the PSG tone; then presses the pad, Pause/Start and the reset
// button and checks the two input lines. Frames as PPM in the work directory.
//
//   +cart=<file>   cartridge (default testcart.sms)
//   +gg=1          Game Gear cartridge (index 2)
//   +pal=1         PAL
//   +frames=<p>    PPM files <p>_<n>.ppm of the checked frames (default "core")
//   +nocheck       only run (any cartridge) for +run_frames frames
//   +run_frames=n  frames after the download for +nocheck (default 30), dumping every 5th
//
// Done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3.

`timescale 1ns/1ps

module tb_core;

localparam W = 320, H = 320;

reg clk = 1'b0;
always #9.312 clk = ~clk;                  // 53.69 MHz

reg         reset = 1'b1;
reg         pal = 1'b0;
reg         gg = 1'b0;
reg   [6:0] joy_0 = 7'd0;
reg   [6:0] joy_1 = 7'd0;
reg         reset_button = 1'b0;
reg         ioctl_download = 1'b0;
reg   [7:0] ioctl_index = 8'd1;
reg  [31:0] ioctl_file_ext = 32'd0;
reg         ioctl_wr = 1'b0;
reg  [24:0] ioctl_addr = 25'd0;
reg   [7:0] ioctl_dout = 8'd0;
wire        ioctl_wait;
wire        ce_pix;
wire  [7:0] vid_r, vid_g, vid_b;
wire        vid_hs, vid_vs, vid_hblank, vid_vblank, gg_mode;
wire [15:0] audio_l, audio_r;

`ifdef FULLPATH
// ---------------------------------------------------------------- full path: sms_load.vhd + main.vhd
// The path of the MEGA65 build without the M2M framework: the cartridge comes over the QNICE bus
// like the Shell writes it (CRT/ROM loader protocol, devices capture on the falling edge, the CPU
// holds the bus while qnice_wait is high), the keys come from a keyboard scan like m2m_keyb.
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

sms_load load
(
	.qnice_clk_i(qclk), .qnice_rst_i(q_rst), .qnice_dev_i(q_dev), .qnice_addr_i(q_addr),
	.qnice_data_i(q_wdata), .qnice_ce_i(q_ce), .qnice_we_i(q_we), .qnice_data_o(q_rdata),
	.qnice_wait_o(q_wait),
	.main_clk_i(clk), .main_rst_i(reset), .main_download_o(m_download), .main_index_o(m_index),
	.main_file_ext_o(m_ext), .main_wr_o(m_wr), .main_addr_o(m_addr), .main_dout_o(m_dout),
	.main_wait_i(m_wait), .main_eject_o(m_eject)
);

// keyboard scan: one key number per clock; X = button 2, Return = Pause/Start, F3 = reset button
integer     kb_num = 0;
always @(posedge clk) kb_num <= (kb_num == 79) ? 0 : kb_num + 1;
wire        kb_pressed_n = !((kb_num == 23 && joy_0[5]) || (kb_num == 1 && joy_0[6]) || (kb_num == 5 && reset_button));
wire signed [15:0] a_left, a_right;
integer     a_volume = 20;                 // 100%
assign audio_l = a_left;
assign audio_r = a_right;

main dut
(
	.clk_main_i(clk), .rst_main_i(reset), .reset_soft_i(1'b0), .reset_hard_i(1'b0), .pause_i(1'b0),
	.video_retro15khz_i(1'b0), .pal_i(pal), .region_jp_i(1'b0), .fm_enable_i(1'b0), .border_i(1'b0),
	.sprites_all_i(1'b0), .gg_full_i(1'b0), .mapper_i(4'd0),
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
	.ioctl_download_i(m_download), .ioctl_index_i(m_index), .ioctl_file_ext_i(m_ext),
	.ioctl_wr_i(m_wr), .ioctl_addr_i(m_addr), .ioctl_dout_i(m_dout), .ioctl_wait_o(m_wait),
	.eject_i(m_eject), .gg_mode_o(gg_mode)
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
sms_core dut
(
	.clk_sys(clk),
	.reset(reset),
	.pause(1'b0),
	.pal(pal),
	.region_jp(1'b0),
	.fm_enable(1'b0),
	.border(1'b0),
	.sprites_all(1'b0),
	.gg_full(1'b0),
	.mapper_sel(4'd0),
	.joy_0(joy_0),
	.joy_1(joy_1),
	.reset_button(reset_button),
	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_file_ext(ioctl_file_ext),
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
	.gg_mode(gg_mode),
	.audio_l(audio_l),
	.audio_r(audio_r)
);
`endif

// ---------------------------------------------------------------- frame capture
reg  [23:0] fb [0:W*H-1];
integer     cx = 0, cy = 0, last_w = 0, last_h = 0;
integer     frame_no = 0;                  // frames completed since the download ended
reg         counting = 1'b0;
reg         prev_hb = 1'b1, prev_vb = 1'b1;
reg         dump_req = 1'b0;
integer     dump_id = 0;
string      frames_prefix = "core";
event       frame_done;

task automatic dump_ppm(input string name);
	integer f, i, j;
	reg [23:0] p;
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
           C_DKGREEN = 6, C_DKRED = 7, C_BLUE = 8;

function automatic integer cls(input [23:0] p);
	reg [7:0] r, g, b;
	r = p[23:16]; g = p[15:8]; b = p[7:0];
	if (r >= 8'hC0 && g >= 8'hC0 && b >= 8'hC0) cls = C_WHITE;
	else if (r < 8'h40 && b < 8'h40 && g >= 8'hC0) cls = C_GREEN;
	else if (g < 8'h40 && b < 8'h40 && r >= 8'hC0) cls = C_RED;
	else if (b < 8'h40 && r >= 8'hC0 && g >= 8'hC0) cls = C_YELLOW;
	else if (g < 8'h40 && r >= 8'hC0 && b >= 8'hC0) cls = C_MAGENTA;
	else if (r < 8'h40 && b < 8'h40 && g >= 8'h60) cls = C_DKGREEN;
	else if (g < 8'h40 && b < 8'h40 && r >= 8'h60) cls = C_DKRED;
	else if (r < 8'h40 && g < 8'h40 && b >= 8'h80) cls = C_BLUE;
	else cls = C_OTHER;
endfunction

function automatic string cname(input integer c);
	case (c)
		C_WHITE: cname = "white";     C_GREEN: cname = "green";   C_RED: cname = "red";
		C_YELLOW: cname = "yellow";   C_MAGENTA: cname = "magenta";
		C_DKGREEN: cname = "dark green"; C_DKRED: cname = "dark red"; C_BLUE: cname = "blue";
		default: cname = "other";
	endcase
endfunction

integer errors = 0;
integer checks = 0;

task automatic expect_px(input integer x, input integer y, input integer c, input string what);
	integer got;
	got = cls(fb[y*W+x]);
	checks = checks + 1;
	if (got != c) begin
		errors = errors + 1;
		$display("ERROR: %s at (%0d,%0d): %s (%06h), expected %s", what, x, y, cname(got), fb[y*W+x], cname(c));
	end else
		$display("  ok: %s at (%0d,%0d): %s", what, x, y, cname(got));
endtask

// ---------------------------------------------------------------- audio
integer     a_min = 32767, a_max = -32768, a_cross = 0, a_xs = 0;
reg         a_win1 = 1'b0, a_win2 = 1'b0, a_hi = 1'b0;
integer     a_mid = 0;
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

task automatic wait_frames(input integer n);
	integer t;
	t = frame_no + n;
	while (frame_no < t) @(posedge clk);
endtask

// ---------------------------------------------------------------- the run
reg  [7:0] cart [0:(1<<20)-1];
integer    cart_size, fd, i, run_frames;
string     cart_name;
reg        nocheck;

initial begin
	if (!$value$plusargs("cart=%s", cart_name)) cart_name = "testcart.sms";
	if ($test$plusargs("gg")) begin
		integer v;
		if ($value$plusargs("gg=%d", v)) gg = (v != 0);
	end
	if ($test$plusargs("pal")) begin
		integer v;
		if ($value$plusargs("pal=%d", v)) pal = (v != 0);
	end
	if (!$value$plusargs("frames=%s", frames_prefix)) frames_prefix = "core";
	nocheck = $test$plusargs("nocheck");
	if (!$value$plusargs("run_frames=%d", run_frames)) run_frames = 30;

	fd = $fopen(cart_name, "rb");
	if (fd == 0) begin $display("ERROR: cannot open %s", cart_name); $finish; end
	cart_size = $fread(cart, fd);
	$fclose(fd);
	$display("cartridge %s: %0d bytes, %s, %s", cart_name, cart_size, gg ? "Game Gear" : "Master System", pal ? "PAL" : "NTSC");

	repeat (100) @(posedge clk);
	reset <= 1'b0;
	repeat (100) @(posedge clk);

`ifdef FULLPATH
	// the Shell: status "loading", the bytes window by window, the size, status "OK", poll
	repeat (20) @(posedge qclk);
	q_rst <= 1'b0;
	repeat (20) @(posedge qclk);
	qwrite(gg ? 1 : 0, {CSR, 12'h000}, 16'h0001);
	for (i = 0; i < cart_size; i = i + 1) begin
		qwrite(gg ? 1 : 0, {i[27:12], i[11:0]}, {8'h00, cart[i]});
		if ((i & 32'h1FFFF) == 32'h1FFFF) $display("  %0d KB at %0t", (i + 1) / 1024, $time);
	end
	qwrite(gg ? 1 : 0, {CSR, 12'h001}, cart_size[15:0]);
	qwrite(gg ? 1 : 0, {CSR, 12'h002}, cart_size[31:16]);
	qwrite(gg ? 1 : 0, {CSR, 12'h000}, 16'h0003);
	qwait_status(gg ? 1 : 0, 16'h0002, 1000, "load: the core took the cartridge");
	$display("QNICE: %0d bytes, %0d wait cycles", cart_size, q_waits);
`else
	// download like hps_io: index 1 (SMS/SG) or 2 (GG), the extension for .sg/.sc detection
	ioctl_index    <= gg ? 8'd2 : 8'd1;
	ioctl_file_ext <= gg ? {"G", "G", 8'd0, 8'd0} : {"S", "M", "S", 8'd0};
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
			@(frame_done);
			if (frame_no % 5 == 4) dump_ppm($sformatf("%s_%03d.ppm", frames_prefix, frame_no + 1));
		end
		$display("xsim: %0d frames, done", frame_no);
		$finish;
	end

	// A: automatic tests done (they take about 6 frames after the reset)
	wait_frames(9);
	@(frame_done);
	dump_ppm($sformatf("%s_A.ppm", frames_prefix));
	$display("check A (frame %0d, %0d x %0d):", frame_no, last_w, last_h);
	for (i = 5; i <= 11; i = i + 1) expect_px(24*8+4, i*8+4, C_GREEN, $sformatf("status row %0d", i));
	expect_px(24*8+4, 13*8+4, C_YELLOW, "PAD status (no input yet)");
	expect_px(24*8+4, 14*8+4, C_YELLOW, "RESET status (no input yet)");
	expect_px(22*8+4, 4*8+4, C_DKGREEN, "background");
	expect_px(10, 10, C_DKGREEN, "corner (GG: outside the window)");
	expect_px(6*8+2, 16*8+3, C_WHITE, "verdict text");
	expect_px(56+2, 152, C_MAGENTA, "sprite 1");
	expect_px(152+2, 152, C_MAGENTA, "sprite 8");
	expect_px(168+2, 152, C_DKGREEN, "sprite 9 (over the limit of 8)");
	if (last_w != 256 || last_h != 192) begin
		errors = errors + 1;
		$display("ERROR: frame %0d x %0d, expected 256 x 192", last_w, last_h);
	end

	// audio: swing in 2 frames, then the crossings in the next 2 frames (440 Hz: about 29)
	a_win1 = 1'b1;
	wait_frames(2);
	a_win1 = 1'b0;
	a_mid = (a_min + a_max) / 2;
	a_win2 = 1'b1;

	// inputs: up+left+1, down+right+2, Pause/Start, reset button (2 frames each, 1 apart)
	// joy bits: 0 right, 1 left, 2 down, 3 up, 4 button 1, 5 button 2, 6 Pause/Start
	joy_0 <= 7'b0011010;   // U (3), L (1), B1 (4)
	wait_frames(2);
	joy_0 <= 7'd0;
	a_win2 = 1'b0;
	$display("audio: min %0d max %0d, %0d crossings in 2 frames (440 Hz: about 29), %0d unknown samples", a_min, a_max, a_cross, a_xs);
	checks = checks + 1;
	if (a_max - a_min < 500 || a_cross < 22 || a_cross > 37 || a_xs != 0) begin
		errors = errors + 1;
		$display("ERROR: no 440 Hz tone on the left channel");
	end
	wait_frames(1);
	joy_0 <= 7'b0100101;   // D (2), R (0), B2 (5)
	wait_frames(2);
	joy_0 <= 7'd0;
	wait_frames(1);
	joy_0 <= 7'b1000000;   // Pause (SMS: NMI) / Start (GG: port 00h)
	wait_frames(2);
	joy_0 <= 7'd0;
	wait_frames(1);
	reset_button <= 1'b1;
	wait_frames(2);
	reset_button <= 1'b0;
	wait_frames(2);
	@(frame_done);
	dump_ppm($sformatf("%s_B.ppm", frames_prefix));
	$display("check B (frame %0d):", frame_no);
	expect_px(24*8+4, 13*8+4, C_GREEN, "PAD status (all seen)");
	expect_px(24*8+4, 14*8+4, C_GREEN, "RESET status (seen)");
	for (i = 5; i <= 11; i = i + 1) expect_px(24*8+4, i*8+4, C_GREEN, $sformatf("status row %0d", i));

`ifdef FULLPATH
	// C: Space on the menu line: status "idle", the core forgets the cartridge and restarts,
	// the VDP resets with the display off (only the backdrop color is left)
	qwrite(gg ? 1 : 0, {CSR, 12'h000}, 16'h0000);
	qwait_status(gg ? 1 : 0, 16'h0000, 1000, "eject: the device is idle");
	wait_frames(4);
	@(frame_done);
	dump_ppm($sformatf("%s_C.ppm", frames_prefix));
	$display("check C (frame %0d, ejected):", frame_no);
	if (!gg) begin
		expect_px(24*8+4, 5*8+4, C_DKGREEN, "status row 5 (no picture)");
		expect_px(50, 131, C_DKGREEN, "text (no picture)");
	end
`endif
	$display("RESULT: %0d checks, %0d errors: %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
	$finish;
end

endmodule
