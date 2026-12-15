// tb_cd_sys.sv: the CD-ROM² system in xsim (PC Engine CD1 S2): the System Card, the CD unit of the
// core and cd_link, with the drive of the Shell as a model (cd_cosim.py: the reference drive that
// the emulator tests check pce_cd.asm against).
//
// The path of the MEGA65 build without the M2M framework, as tb_core.sv with FULLPATH: main.vhd
// (pce_core with the CD unit, cd_link, the backup RAM), pce_load.vhd for the HuCard, the SDRAM
// chip model behind a model of the R6 board. The bench is the QNICE side:
//   1. CTRL bit 0 of cd_link (CD mode), then the System Card (+bios=<file>) over the CRT/ROM
//      loader protocol, as CD_MOUNT / CD_BIOS do;
//   2. every millisecond the poll of CD_SERVICE: EVENTS, MS, the command bytes, ACK; the events
//      go to cd_cosim.py over a named pipe, its outputs come back (status, data request, data)
//      and the bench writes them as the Shell does: BUSY clear first, the sector into the buffer
//      (window 0), then DATA;
//   3. RUN (the Return key) for 100 ms at +run_first ms and then every +run_every ms (defaults
//      1000 and 1600) until the second READ6 (the boot records are the first);
//   4. checks: the marker of the test IPL program (+marker) in the CD RAM, or a time limit
//      (+ms=n). At the end the CD RAM (256 KB at SDRAM byte 600000h) goes to cdram.hex for
//      cd_sys_check.py, and the last frame to a PPM.
//   5. S3, +adpcm=1 (the disc of make_cd_disc.py ... adpcm): after the cd_read of the test
//      program, its ADPCM test (ad_trans, ad_play of the System Card); the audio of main every
//      62.5 us and the markers of the program go to adpcm.txt, the signals of the MSM5205 to
//      adpcm.vcd (cd_adpcm.tcl); the run ends 20 ms after the program marks the end of the
//      play (adpcm_check.py).
//
// Plusargs: +bios=<System Card> +to_py=<fifo> +from_py=<fifo> +work=<dir> +ms=<limit> +marker=1
//           +run_first=<ms> +run_every=<ms> +adpcm=1
//
// done by Paolo Pisati in 2026 and licensed under GPL v3

`timescale 1ns/1ps

module tb_cd_sys;

localparam W = 600, H = 300;

reg clk = 1'b0;
always #11.640 clk = ~clk;                 // 42.95 MHz
reg clk_ram = 1'b1, clk_ram_dq = 1'b0;
always #5.820 clk_ram = ~clk_ram;
always @(clk_ram) clk_ram_dq <= #8.730 clk_ram;
reg sdram_init = 1'b1;
initial begin
	repeat (100) @(posedge clk_ram);
	sdram_init <= 1'b0;
end

reg         reset = 1'b1;
reg         run_key = 1'b0;
wire        ce_pix;
wire  [7:0] vid_r, vid_g, vid_b;
wire        vid_hs, vid_vs, vid_hblank, vid_vblank;
integer     errors = 0, checks = 0;

wire [12:0] sd_a;
wire  [1:0] sd_ba;
wire [15:0] sd_dq_fpga;
wire        sd_dqml, sd_dqmh, sd_ncs, sd_nwe, sd_nras, sd_ncas, sd_cke;

// ---------------------------------------------------------------- QNICE side
reg         qclk = 1'b0;
always #10 qclk = ~qclk;                   // 50 MHz
reg         q_rst = 1'b1;
integer     q_dev = 0;                     // 0: pce_load (HuCard), DEV_CDL: cd_link
localparam integer DEV_CDL = 3;
reg  [27:0] q_addr = 28'd0;
reg  [15:0] q_wdata = 16'd0;
reg         q_ce = 1'b0, q_we = 1'b0;
reg         q_busy = 1'b0;
wire [15:0] ld_rdata, cdl_rdata, q_rdata;
wire        ld_wait, q_wait;
wire        ld_sel = (q_dev == 0);
integer     ld_dev;
always @(*) ld_dev = 0;
assign q_rdata = ld_sel ? ld_rdata : cdl_rdata;
assign q_wait  = ld_sel ? ld_wait : 1'b0;
wire        m_download, m_wr, m_wait, m_eject;
wire  [7:0] m_index, m_dout;
wire [31:0] m_ext;
wire [24:0] m_addr;

pce_load load
(
	.qnice_clk_i(qclk), .qnice_rst_i(q_rst), .qnice_dev_i(ld_dev), .qnice_addr_i(q_addr),
	.qnice_data_i(q_wdata), .qnice_ce_i(q_ce && ld_sel), .qnice_we_i(q_we && ld_sel),
	.qnice_data_o(ld_rdata), .qnice_wait_o(ld_wait),
	.main_clk_i(clk), .main_rst_i(reset), .main_download_o(m_download), .main_index_o(m_index),
	.main_file_ext_o(m_ext), .main_wr_o(m_wr), .main_addr_o(m_addr), .main_dout_o(m_dout),
	.main_wait_i(m_wait), .main_eject_o(m_eject)
);

// keyboard scan as m2m_keyb: Run is the Return key
localparam integer K_RETURN = 1;
integer     kb_num = 0;
always @(posedge clk) kb_num <= (kb_num == 79) ? 0 : kb_num + 1;
wire        kb_pressed_n = !(kb_num == K_RETURN && run_key);
wire signed [15:0] a_left, a_right;
integer     a_volume = 20;                 // 100% (an integer port: no expression)

main #(.G_BRAM_QUIET_BITS(12), .G_CD(1)) dut      // V1.0: the CD is built only with G_CD
(
	.clk_main_i(clk), .rst_main_i(reset),
	.clk_sdram_i(clk_ram), .clk_sdram_dq_i(clk_ram_dq), .rst_sdram_i(sdram_init),
	.reset_soft_i(1'b0), .reset_hard_i(1'b0), .pause_i(1'b0),
	.video_retro15khz_i(1'b0), .overscan_i(1'b0), .border_black_i(1'b0), .sprites_extra_i(1'b0),
	.raw_rgb_i(1'b0), .audio_boost_i(2'b00), .rom_swap_i(1'b0),
	.six_on_i(1'b0), .six_auto_i(1'b0), .turbotap_i(1'b0), .mb128_i(1'b0),
	.kb_key_num_i(kb_num), .kb_key_pressed_n_i(kb_pressed_n),
	.pad_1_i(9'd0), .pad_2_i(9'd0),                   // P3B: the sticks (padkit pads), none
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
	.qnice_bram_data_o(), .qnice_bram_ce_i(1'b0), .qnice_bram_we_i(1'b0),
	.drive_led_o(), .drive_led_col_o(),
	.qnice_cdl_addr_i(q_addr), .qnice_cdl_data_i(q_wdata), .qnice_cdl_data_o(cdl_rdata),
	.qnice_cdl_ce_i(q_ce && q_dev == DEV_CDL), .qnice_cdl_we_i(q_we && q_dev == DEV_CDL),
	.cd_fast_seek_i(1'b0),
	.sdram_cke_o(sd_cke), .sdram_cs_n_o(sd_ncs), .sdram_ras_n_o(sd_nras), .sdram_cas_n_o(sd_ncas),
	.sdram_we_n_o(sd_nwe), .sdram_ba_o(sd_ba), .sdram_a_o(sd_a), .sdram_dqml_o(sd_dqml),
	.sdram_dqmh_o(sd_dqmh), .sdram_dq_io(sd_dq_fpga)
);

localparam [15:0] CSR = 16'hFFFF;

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

// ---------------------------------------------------------------- the SDRAM chip behind the board
localparam real T_SD = 11.640;
real sd_phase = 200.455, sd_t_out = 3.5, sd_t_clk_out = 3.5, sd_t_in = 1.0;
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
always @(u_chip.dq_drv) sd_chip_at_fpga <= #(sd_t_in) u_chip.dq_drv;
assign sd_dq_chip = sd_fpga_at_chip;
assign sd_dq_fpga = sd_chip_at_fpga;

sdr_sdram_model u_chip (
	.clk(sd_clk_chip), .cke(sd_pins_chip[21]), .cs_n(sd_pins_chip[20]), .ras_n(sd_pins_chip[19]),
	.cas_n(sd_pins_chip[18]), .we_n(sd_pins_chip[17]), .ba(sd_pins_chip[16:15]), .a(sd_pins_chip[14:2]),
	.dqml(sd_pins_chip[1]), .dqmh(sd_pins_chip[0]), .dq(sd_dq_chip)
);

// a byte of the SDRAM (byte address o as the controller maps it, see tb_core.sv
// check_sdram_image; the even byte is bits 7-0 of the word); never written: 00
function automatic [7:0] sd_byte(input integer a);
	int          w;
	logic [15:0] d;
	logic [24:0] o;
	o = a;
	w = {o[24:23], o[21:9], 1'b0, o[22], o[8:1]};
	d = u_chip.mem.exists(w) ? u_chip.mem[w] : 16'h0000;
	sd_byte = o[0] ? d[15:8] : d[7:0];
endfunction

// ---------------------------------------------------------------- frames
reg  [23:0] fb [0:W*H-1];
integer     cx = 0, cy = 0, last_w = 0, last_h = 0, frame_no = 0;
reg         prev_hb = 1'b1, prev_vb = 1'b1;
always @(posedge clk) begin
	if (ce_pix) begin
		if (!vid_hblank && !vid_vblank) begin
			if (cx < W && cy < H) fb[cy*W+cx] <= {vid_r, vid_g, vid_b};
			cx <= cx + 1;
		end
		if (vid_hblank && !prev_hb) begin
			if (cx > 0) begin last_w <= cx; cy <= cy + 1; end
			cx <= 0;
		end
		if (vid_vblank && !prev_vb) begin
			if (cy > 0) begin last_h <= cy; frame_no <= frame_no + 1; end
			cy <= 0;
			cx <= 0;
		end
		prev_hb <= vid_hblank;
		prev_vb <= vid_vblank;
	end
end

task automatic dump_ppm(input string name);
	integer f, i, j;
	reg [23:0] p;
	if (last_w <= 0 || last_h <= 0) return;
	f = $fopen(name, "w");
	$fwrite(f, "P3\n%0d %0d\n255\n", last_w, last_h);
	for (j = 0; j < last_h; j = j + 1)
		for (i = 0; i < last_w; i = i + 1) begin
			p = fb[j*W+i];
			$fwrite(f, "%0d %0d %0d\n", p[23:16], p[15:8], p[7:0]);
		end
	$fclose(f);
endtask

// ---------------------------------------------------------------- the System Card
reg  [7:0] bios [0:262655];
integer    bios_size = 0;
string     bios_name, to_py_name, from_py_name, work;
integer    ms_limit = 3000, marker = 0;

task automatic download_bios();
	integer i, fd, k;
	reg [15:0] v;
	fd = $fopen(bios_name, "rb");
	if (fd == 0) begin $display("ERROR: cannot open %s", bios_name); $finish; end
	bios_size = $fread(bios, fd);
	$fclose(fd);
	$display("System Card %s: %0d bytes", bios_name, bios_size);
	// CD_BIOS: the CD mode of cd_link, then the load as LOAD_IMAGE does
	qwrite(DEV_CDL, 28'h0000003, 16'h0001);
	qwrite(0, {CSR, 12'h000}, 16'h0001);
	for (i = 0; i < bios_size; i = i + 1)
		qwrite(0, {i[27:12], i[11:0]}, {8'h00, bios[i]});
	qwrite(0, {CSR, 12'h001}, bios_size[15:0]);
	qwrite(0, {CSR, 12'h002}, bios_size[31:16]);
	qwrite(0, {CSR, 12'h000}, 16'h0003);
	v = 16'hFFFF;
	for (k = 0; k < 1000 && v != 16'h0002; k = k + 1) qread(0, {CSR, 12'h010}, v);
	checks++;
	if (v != 16'h0002) begin errors++; $display("ERROR: the core did not take the System Card (%0d)", v); end
	else $display("  ok: the core took the System Card at %0t", $time);
endtask

// ---------------------------------------------------------------- the drive (CD_SERVICE)
integer    to_py, from_py, n_polls = 0, n_sectors = 0, n_cmds = 0, n_read6 = 0;
reg  [7:0] secbuf [0:2047];
reg  [7:0] comm [0:13];
reg        drive_on = 1'b0;
reg        done = 1'b0;
integer    max_busy = 0;

task automatic wait_idle();
	reg [15:0] v;
	integer k;
	k = 0;
	qread(DEV_CDL, 28'h0000000, v);
	while (v[8]) begin
		k++;
		qread(DEV_CDL, 28'h0000000, v);
	end
	if (k > max_busy) max_busy = k;
endtask

task automatic poll();
	reg [15:0] ev, ms, v, lw;
	string     line, tag;
	integer    k, fd, n, r;
	qread(DEV_CDL, 28'h0000000, ev);
	qread(DEV_CDL, 28'h0000002, ms);
	for (k = 0; k < 14; k++) comm[k] = 8'h00;
	if (ev[0]) begin
		for (k = 0; k < 14; k++) begin
			qread(DEV_CDL, 28'h0000010 + k, v);
			comm[k] = v[7:0];
		end
		n_cmds++;
		if (comm[0] == 8'h08) n_read6++;
	end
	if (ev[3:0] != 4'h0) qwrite(DEV_CDL, 28'h0000001, {12'h000, ev[3:0]});
	$fdisplay(to_py, "P %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h", ms, ev[3:0],
	          comm[0], comm[1], comm[2], comm[3], comm[4], comm[5], comm[6], comm[7], comm[8],
	          comm[9], comm[10], comm[11], comm[12], comm[13]);
	$fflush(to_py);
	n_polls++;
	forever begin
		r = $fgets(line, from_py);
		if (r == 0) begin $display("ERROR: cd_cosim.py ended"); errors++; done = 1'b1; return; end
		tag = line.substr(0, 0);
		if (tag == "E") break;
		wait_idle();
		if (tag == "S") begin
			r = $sscanf(line, "S %h", v);
			qwrite(DEV_CDL, 28'h0000004, v);
		end else if (tag == "Q") begin
			qwrite(DEV_CDL, 28'h0000005, 16'h0000);
		end else if (tag == "D") begin
			r = $sscanf(line, "D %h", lw);
			fd = $fopen({work, "/cosim_sec.bin"}, "rb");
			n = $fread(secbuf, fd);
			$fclose(fd);
			for (k = 0; k < lw[11:0] && k < 2048; k++)
				qwrite(DEV_CDL, {16'h0000, 12'h800 + k[11:0]}, {8'h00, secbuf[k]});
			qwrite(DEV_CDL, 28'h0000006, lw);
			if (lw[11:0] == 12'd2048) n_sectors++;
			$fdisplay(to_py, "K");
			$fflush(to_py);
		end
	end
endtask

// ---------------------------------------------------------------- ADPCM (S3, +adpcm=1)
// The samples of the MSM5205 come from the simulator: run_cd_sys.sh runs xsim with cd_adpcm.tcl,
// which logs the signals of the CD unit into adpcm.vcd (xelab cannot take a hierarchical name
// from here into the CD unit: main.vhd, pce_core.sv and pce_top.vhd change the language twice,
// and xsim 2025.2 crashes or refuses; a bind into a VHDL entity is ignored). The bench logs
// the audio of main and the markers into adpcm.txt.
integer    adpcm = 0, ad_log = 0, ad_end = 0;
initial begin : ad_audio                   // the audio of main every 62.5 us
	forever begin
		#62500;
		if (ad_log != 0) $fdisplay(ad_log, "S %0d %0d %0d", $time / 1000, a_left, a_right);
	end
end

// ---------------------------------------------------------------- the run
integer next_run = 0, run_off = 0, t_ms = 0, mk_seen = 0, v, run_first = 1000, run_every = 1600;
integer ad_marker = 0;
initial begin
	if (!$value$plusargs("bios=%s", bios_name)) begin $display("ERROR: +bios=<file>"); $finish; end
	if (!$value$plusargs("to_py=%s", to_py_name)) to_py_name = "to_py";
	if (!$value$plusargs("from_py=%s", from_py_name)) from_py_name = "from_py";
	if (!$value$plusargs("work=%s", work)) work = ".";
	v = $value$plusargs("ms=%d", ms_limit);
	v = $value$plusargs("marker=%d", marker);
	v = $value$plusargs("run_first=%d", run_first);
	v = $value$plusargs("run_every=%d", run_every);
	v = $value$plusargs("adpcm=%d", adpcm);
	to_py = $fopen(to_py_name, "w");
	from_py = $fopen(from_py_name, "r");
	repeat (100) @(posedge clk);
	reset <= 1'b0;
	repeat (100) @(posedge clk);
	repeat (20) @(posedge qclk);
	q_rst <= 1'b0;
	repeat (20) @(posedge qclk);
	download_bios();
	drive_on = 1'b1;
	next_run = run_first;
	while (!done && t_ms < ms_limit) begin
		#1ms;
		t_ms++;
		poll();
		// RUN for 100 ms every 1.6 s until the System Card reads beyond its 2 boot records (the
		// polls go on meanwhile)
		if (n_read6 < 2 && t_ms >= next_run && !run_key) begin
			$fdisplay(to_py, "L RUN pressed (frame %0d)", frame_no);
			$fflush(to_py);
			run_key <= 1'b1;
			run_off = t_ms + 100;
		end
		if (run_key && t_ms >= run_off) begin
			run_key <= 1'b0;
			next_run = t_ms + run_every - 100;
		end
		// the marker of the test IPL program: A5 5A at CD RAM 7FF0h (bank 83h, BFF0h)
		if (marker && mk_seen == 0 && sd_byte(32'h607FF0) == 8'hA5 && sd_byte(32'h607FF1) == 8'h5A) begin
			mk_seen = t_ms;
			$display("the IPL program runs: its marker at %0d ms (frame %0d)", t_ms, frame_no);
			$fdisplay(to_py, "L marker 1");
			$fflush(to_py);
		end
		if (marker && mk_seen && sd_byte(32'h607FF2) == 8'hC3 && ad_log == 0 && ad_end == 0) begin
			$display("the IPL program read its sectors with cd_read: marker 2 at %0d ms", t_ms);
			$fdisplay(to_py, "L marker 2");
			$fflush(to_py);
			if (adpcm) begin
				ad_log = $fopen({work, "/adpcm.txt"}, "w");
				$fdisplay(ad_log, "# tb_cd_sys ADPCM log: S <us> <audio L> <audio R> (every 62.5 us), M <us> <marker of the program at BFF4h>");
			end else
				done = 1'b1;
		end
		// the ADPCM test of the program: A1 (ad_trans), A2 (ad_play), AD (the end) or E1 / E2
		if (adpcm && ad_log != 0 && sd_byte(32'h607FF4) != ad_marker) begin
			ad_marker = sd_byte(32'h607FF4);
			$display("ADPCM: marker %h at %0d ms", ad_marker[7:0], t_ms);
			$fdisplay(ad_log, "M %0d %h", $time / 1000, ad_marker[7:0]);
			$fdisplay(to_py, "L ADPCM marker %h", ad_marker[7:0]);
			$fflush(to_py);
			if (ad_marker == 8'hAD || ad_marker == 8'hE1 || ad_marker == 8'hE2) ad_end = t_ms;
		end
		if (ad_end != 0 && t_ms >= ad_end + 20) done = 1'b1;
		if (t_ms % 500 == 0) dump_ppm($sformatf("%s/cd_sys_%05d.ppm", work, t_ms));
		if (t_ms % 250 == 0)
			$display("%0d ms: frame %0d, %0d polls, %0d commands, %0d READ6, %0d sectors, BUSY at most %0d reads",
			         t_ms, frame_no, n_polls, n_cmds, n_read6, n_sectors, max_busy);
	end
	$fdisplay(to_py, "X");
	$fflush(to_py);
	// the CD RAM for cd_sys_check.py
	begin : dump
		integer f, a;
		f = $fopen({work, "/cdram.hex"}, "w");
		for (a = 32'h600000; a < 32'h640000; a++)
			$fwrite(f, "%02x%s", sd_byte(a), (a % 32 == 31) ? "\n" : "");
		$fclose(f);
	end
	dump_ppm({work, "/cd_sys_last.ppm"});
	if (marker) begin
		checks++;
		if (mk_seen == 0) begin errors++; $display("ERROR: no marker of the IPL program"); end
	end
	if (adpcm) begin
		checks++;
		if (ad_marker != 8'hAD) begin errors++; $display("ERROR: the ADPCM test did not end (marker %h)", ad_marker[7:0]); end
		if (ad_log != 0) $fclose(ad_log);
	end
	$display("tb_cd_sys: %0d ms, %0d frames, %0d polls, %0d commands, %0d READ6, %0d sectors, BUSY at most %0d reads",
	         t_ms, frame_no, n_polls, n_cmds, n_read6, n_sectors, max_busy);
	$display("tb_cd_sys: %0d checks, %0d errors: %s", checks, errors, errors ? "FAIL" : "PASS");
	$finish;
end

endmodule
