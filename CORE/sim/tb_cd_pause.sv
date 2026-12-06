// tb_cd_pause.sv: the pause of the CD unit (TurboGrafx16_MiSTer rtl/cd/cd.vhd, MEGA65 port PAUSE;
// PC Engine for MEGA65, CD1 S2). The CD unit alone, its CPU side driven like the HuC6280 does
// (CPU_CE one clk_sys in 6, none while paused: WAIT_N low stops the CPU), clk_sys 42.954545 MHz.
//
// What depends on time must stop while the core is paused and go on where it stopped:
//   T1  SCSI: the selection (write 1800h) gives REQ of the command phase after the delay of
//       SCSI.vhd (1700 clk); a pause of 10000 clk in the delay makes it exactly 10000 clk later
//   T2  ADPCM: 64 bytes (7Fh: +7, -7, the output moves at every sample) played at 32 kHz with
//       auto stop: the MSM5205 output (AD_S) does not move while paused, the gap between two
//       samples across the pause is the pause plus one sample (1339 clk; one ADPCM clock of
//       tolerance: CEGen goes on), and the end (180Ch bit 0, PLAY off) comes about as much later
//       (one sample of tolerance: the sample clock of the MSM5205 is not reset with the unit)
//   T3  subcode: the subcode flag (1803h bit 4, cleared by reading 1807h) comes every 6 CD-DA
//       samples (5844 clk); never while paused, and the interval with the pause is longer by the
//       pause (less up to one CD-DA sample: CEGen goes on)
// Each test runs without and with the pause, from a reset of the unit.
//
// Done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3.

`timescale 1ns/1ps

module tb_cd_pause;

reg clk = 1'b0;
always #11.640 clk = ~clk;

reg         rst_n = 1'b0;
reg  [20:0] ext_a = 21'd0;
reg   [7:0] ext_di = 8'd0;
wire  [7:0] ext_do;
reg         wr_n = 1'b1, rd_n = 1'b1;
reg         cpu_ce = 1'b0, pause = 1'b0;
wire        sel_n, irq_n, ram_cs_n, bram_en;
wire [95:0] comm;
wire [79:0] dout;
wire        comm_send, dout_send, cd_reset, data_end;
wire signed [15:0] cd_sl, cd_sr, ad_s;

cd dut (
	.RST_N(rst_n), .CLK(clk), .EN(1'b1),
	.EXT_A(ext_a), .EXT_DI(ext_di), .EXT_DO(ext_do), .EXT_WR_N(wr_n), .EXT_RD_N(rd_n), .CPU_CE(cpu_ce),
	.SEL_N(sel_n), .IRQ_N(irq_n), .RAM_CS_N(ram_cs_n), .BRAM_EN(bram_en),
	.CD_STAT(8'd0), .CD_MSG(8'd0), .CD_STAT_GET(1'b0),
	.CD_COMM(comm), .CD_COMM_SEND(comm_send),
	.CD_DOUT_REQ(1'b0), .CD_DOUT(dout), .CD_DOUT_SEND(dout_send),
	.CD_REGION(1'b0), .CD_RESET(cd_reset),
	.CD_DATA(8'd0), .CD_DATA_WR(1'b0), .CD_AUDIO_WR(1'b0), .CD_SUBCD_WR(1'b0),
	.CD_DATA_END(data_end), .DM(1'b0),
	.CD_SL(cd_sl), .CD_SR(cd_sr), .AD_S(ad_s),
	.PAUSE(pause)
);

integer errors = 0, checks = 0;
task automatic check(input bit ok, input string what);
	checks++;
	if (!ok) begin
		errors++;
		$display("%0t ns: ERROR: %s", $time / 1000, what);
	end else
		$display("  ok: %s", what);
endtask

// the CPU: everything changes on the falling edge; CPU_CE one clk in 6, none while paused
longint clk_n = 0;
integer cediv = 0;
always @(posedge clk) clk_n++;
always @(negedge clk) begin
	cediv  <= (cediv == 5) ? 0 : cediv + 1;
	cpu_ce <= (cediv == 5) && !pause;
end

task automatic wr(input [7:0] r, input [7:0] d);
	@(negedge clk iff (cediv == 5 && !pause));
	ext_a <= {8'hFF, 5'b11000, r}; ext_di <= d; wr_n <= 1'b0;
	@(negedge clk);
	wr_n <= 1'b1;
endtask

// a read without side effects (no CPU_CE needed: EXT_DO follows the address)
task automatic peek(input [7:0] r, output [7:0] d);
	@(negedge clk);
	ext_a <= {8'hFF, 5'b11000, r}; rd_n <= 1'b0;
	@(negedge clk);
	d = ext_do;
	rd_n <= 1'b1;
endtask

// a read with its side effects (a CPU cycle)
task automatic rd(input [7:0] r, output [7:0] d);
	@(negedge clk iff (cediv == 5 && !pause));
	ext_a <= {8'hFF, 5'b11000, r}; rd_n <= 1'b0;
	@(negedge clk);
	d = ext_do;
	rd_n <= 1'b1;
endtask

task automatic unit_reset();
	@(negedge clk) rst_n <= 1'b0;
	repeat (20) @(negedge clk);
	rst_n <= 1'b1;
	repeat (100) @(negedge clk);
endtask

// a pause of len clk, from clk at (absolute clk_n); AD_S watched while paused
longint p_at = -1, p_len = 0;
integer ad_moves = 0;
reg signed [15:0] ad_hold, ad_prev = 16'sd0;
longint ad_t_last = -1, ad_gap_max = 0;
bit     ad_track = 0;
always @(negedge clk) if (ad_track && ad_s !== ad_prev) begin
	if (ad_t_last >= 0 && clk_n - ad_t_last > ad_gap_max) ad_gap_max = clk_n - ad_t_last;
	ad_t_last = clk_n;
	ad_prev   = ad_s;
end
always @(negedge clk) begin
	if (p_at >= 0 && clk_n == p_at) begin
		pause   <= 1'b1;
		ad_hold = ad_s;
	end
	if (p_at >= 0 && clk_n == p_at + p_len) begin
		pause <= 1'b0;
		p_at  = -1;
	end
	if (pause && ad_s !== ad_hold) ad_moves++;
end

// ------------------------------------------------------------------ T1: SCSI selection -> REQ
task automatic t1(input longint plen, output longint n);
	reg [7:0] v;
	longint t0;
	unit_reset();
	wr(8'h01, 8'h81);
	wr(8'h00, 8'h81);
	t0 = clk_n;
	if (plen > 0) begin p_len = plen; p_at = t0 + 500; end
	v = 8'h00;
	while (!v[6] && clk_n - t0 < 200000) peek(8'h00, v);
	n = clk_n - t0;
	$display("  T1: pause %0d clk: REQ %0d clk after the selection (status %02x)", plen, n, v);
endtask

// ------------------------------------------------------------------ T2: ADPCM playback
task automatic t2(input longint plen, output longint n, output longint gap);
	reg [7:0] v;
	longint t0;
	unit_reset();
	wr(8'h0E, 8'h0F);                              // 32 kHz
	for (int k = 0; k < 64; k++) begin
		wr(8'h0A, 8'h7F);                          // +7 -7: the output moves at every sample
		repeat (100) @(negedge clk);              // a byte takes both write slots: up to 72 clk
	end
	wr(8'h0D, 8'h60);                              // play, stop at the end
	t0 = clk_n;
	ad_moves = 0;
	ad_t_last = -1; ad_gap_max = 0; ad_prev = ad_s; ad_track = 1;
	if (plen > 0) begin p_len = plen; p_at = t0 + 43000; end
	v = 8'h08;
	while ((v[3] || !v[0]) && clk_n - t0 < 1000000) peek(8'h0C, v);
	n = clk_n - t0;
	ad_track = 0;
	gap = ad_gap_max;
	$display("  T2: pause %0d clk: the end %0d clk after play (180C %08b), the longest gap between samples %0d clk, AD_S moved %0d times while paused",
	         plen, n, v, gap, ad_moves);
endtask

// ------------------------------------------------------------------ T3: subcode flag
task automatic t3(input longint plen, output longint n_norm, output longint n_pause, output integer in_pause);
	reg [7:0] v;
	longint t_last;
	integer k;
	unit_reset();
	n_norm = 0; n_pause = 0; in_pause = 0;
	t_last = -1;
	k = 0;
	while (k < 12) begin
		peek(8'h03, v);
		if (pause && v[4]) in_pause++;
		if (v[4] && !pause) begin
			if (t_last >= 0) begin
				if (k == 8) n_pause = clk_n - t_last;
				else if (k == 4) n_norm = clk_n - t_last;
			end
			t_last = clk_n;
			rd(8'h07, v);                          // clears the flag
			k++;
			if (k == 8 && plen > 0) begin p_len = plen; p_at = clk_n + 2000; end
		end
	end
	$display("  T3: pause %0d clk: interval %0d clk without, %0d across the pause; the flag seen %0d times while paused",
	         plen, n_norm, n_pause, in_pause);
endtask

longint a, b, ga, gb;
integer ip;
initial begin
	repeat (10) @(negedge clk);

	t1(0, a);
	t1(10000, b);
	check(a > 1700 && a < 1800, $sformatf("T1: REQ %0d clk after the selection (SCSI.vhd: 1700)", a));
	check(b - a >= 10000 - 6 && b - a <= 10000 + 6, $sformatf("T1: a pause of 10000 clk: REQ %0d clk later", b - a));

	t2(0, a, ga);
	t2(40000, b, gb);
	check(a > 160000 && a < 190000, $sformatf("T2: 128 samples at 32 kHz in %0d clk (about 171800)", a));
	check(ga >= 1338 && ga <= 1340, $sformatf("T2: without a pause a sample every %0d clk at most (1338.7)", ga));
	check(gb >= 41339 - 30 && gb <= 41339 + 30, $sformatf("T2: a pause of 40000 clk: the gap across it %0d clk (41339)", gb));
	check(b - a >= 40000 - 1400 && b - a <= 40000 + 1400, $sformatf("T2: a pause of 40000 clk: the end %0d clk later", b - a));
	check(ad_moves == 0, $sformatf("T2: AD_S moved %0d times while paused", ad_moves));

	t3(20000, a, b, ip);
	check(a >= 5844 - 30 && a <= 5844 + 30, $sformatf("T3: the subcode interval %0d clk (6 samples: 5844)", a));
	check(b - a >= 20000 - 980 && b - a <= 20000 + 30, $sformatf("T3: a pause of 20000 clk: the interval %0d clk longer", b - a));
	check(ip == 0, $sformatf("T3: the flag came %0d times while paused", ip));

	$display("tb_cd_pause: %0d checks, %0d errors: %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
	$finish;
end

initial begin
	#100ms;
	$display("tb_cd_pause: TIMEOUT: FAIL");
	$finish;
end

endmodule
