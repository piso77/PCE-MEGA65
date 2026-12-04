// tb_bram_sd.sv: xsim bench of the backup RAM and its file, vhdl/pce_bram_sd.vhd with the
// framework's vdrives.vhd (PC Engine for MEGA65, P2B)
//
// The CPU side as pce_top drives it (BRM_A, BRM_DI, BRM_WE one clk_sys per write, at least 6
// clk_sys apart; BRM_DO one clk_sys after the address), the QNICE side as the Shell drives it:
// VD_STROBE_IM, HANDLE_IO with HANDLE_DRV_RD, HANDLE_DRV_WR and FLUSH_CACHE register by register
// (as tb_core.sv on the full path), the anti-thrashing delay set to 1 ms. Quiet time 2^10 QNICE
// clocks (20.48 us) instead of 2^24.
//
//   T1  power-up: the backup RAM is formatted (HUBM header, zeros), no request, LED off
//   T2  mount A: one sd_rd, the PC Engine held in reset and the LED green during the copy, then
//       released; the backup RAM holds A
//   T3  no write of the CPU: no save
//   T4  a burst of writes: one save, a quiet time after the last write; LED yellow from the
//       first write until the file is written, then off; the file holds the writes
//   T5  a write of the CPU while the Shell copies: a second save, the file holds both writes
//   T6  Space on the menu line (size 0): writes are not saved any more, the RAM keeps them
//   T7  a new file while a write waits for its quiet time: the write is not saved, the RAM is
//       the new file
//   T8  files of 2049, 4096 and 1024 bytes: not loaded, not mounted (nothing saved)
//   T9  the QNICE reset while a write waits: nothing saved; a mount works again
//   T10 a new file while sd_wr waits for the Shell: the request is withdrawn, no save
//   T11 a block move (64 writes 6 clk_sys apart): one save with all 64 bytes
//
// Done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3.

`timescale 1ns/1ps

module tb_bram_sd;

localparam integer QUIET_BITS = 10;
localparam real    T_QUIET    = (1 << QUIET_BITS) * 20.0;     // ns

reg         clk = 1'b0;
always #11.640 clk = ~clk;                 // clk_sys 42.95 MHz
reg         qclk = 1'b0;
always #10 qclk = ~qclk;                   // QNICE 50 MHz
reg         q_rst = 1'b1;

reg  [10:0] b_addr = 11'd0;
reg   [7:0] b_data = 8'd0;
reg         b_wr = 1'b0;
wire  [7:0] b_q;
wire        hold, led, led_y;

reg  [27:0] q_addr = 28'd0;
reg  [15:0] q_wdata = 16'd0;
reg         q_ce = 1'b0, q_we = 1'b0;
wire [15:0] q_rdata;
reg         q_busy = 1'b0;

integer     errors = 0, checks = 0;

pce_bram_sd #(.G_QUIET_BITS(QUIET_BITS)) dut
(
	.clk_sys_i(clk), .bram_addr_i(b_addr), .bram_data_i(b_data), .bram_wr_i(b_wr), .bram_q_o(b_q),
	.hold_o(hold), .led_o(led), .led_yellow_o(led_y),
	.clk_qnice_i(qclk), .rst_qnice_i(q_rst), .qnice_addr_i(q_addr), .qnice_data_i(q_wdata),
	.qnice_data_o(q_rdata), .qnice_ce_i(q_ce), .qnice_we_i(q_we)
);

task automatic check(input bit ok, input string what);
	checks = checks + 1;
	if (!ok) begin
		errors = errors + 1;
		$display("%0t ns: ERROR: %s", $time, what);
	end else
		$display("  ok: %s", what);
endtask

// ---------------------------------------------------------------- QNICE bus (the device is selected)
task automatic qwrite(input [27:0] a, input [15:0] d);
	@(posedge qclk);
	while (q_busy) @(posedge qclk);
	q_busy = 1'b1;
	q_addr <= a; q_wdata <= d; q_ce <= 1'b1; q_we <= 1'b1;
	@(posedge qclk);
	q_ce <= 1'b0; q_we <= 1'b0;
	q_busy = 1'b0;
endtask

task automatic qread(input [27:0] a, output [15:0] d);
	@(posedge qclk);
	while (q_busy) @(posedge qclk);
	q_busy = 1'b1;
	q_addr <= a; q_ce <= 1'b1; q_we <= 1'b0;
	@(posedge qclk);
	d = q_rdata;
	q_ce <= 1'b0;
	q_busy = 1'b0;
endtask

// ---------------------------------------------------------------- the CPU (pce_top BRM_*)
realtime    t_cpu_wr = 0.0;                // the clk_sys edge of the last write

task automatic cpu_write(input [10:0] a, input [7:0] d);
	@(posedge clk);
	b_addr <= a; b_data <= d; b_wr <= 1'b1;
	@(posedge clk);
	t_cpu_wr = $realtime;
	b_wr <= 1'b0;
	repeat (5) @(posedge clk);
endtask

task automatic cpu_read(input [10:0] a, output [7:0] d);
	@(posedge clk);
	b_addr <= a;
	@(posedge clk);
	#1 d = b_q;
endtask

// ---------------------------------------------------------------- the Shell (as tb_core.sv)
localparam [27:0] VD_W1 = {16'h0001, 12'h000};
reg   [7:0] sh_mbuf [0:2047];
reg   [7:0] sh_file [0:2047];
integer     sh_loads = 0, sh_saves = 0, sh_flushes = 0, sh_bad = 0;
reg         sh_on = 1'b0;
realtime    t_wr_seen = 0.0, t_flush = 0.0;
integer     mid_addr = -1;                 // T5: a write of the CPU in the middle of the copy
reg   [7:0] mid_data = 8'h00;
reg         ld_hold = 1'b0, ld_led = 1'b0, ld_y = 1'b1;   // T2: in the middle of the load

task automatic vd_strobe(input [31:0] size);
	reg [15:0] v;
	qwrite(28'h0000002, size[15:0]);
	qwrite(28'h0000003, size[31:16]);
	qwrite(28'h0000001, 16'h0000);
	qwrite(28'h0000004, 16'h0000);
	qread(28'h0000000, v);
	qwrite(28'h0000000, v | 16'h0001);
	qwrite(28'h0000000, v & 16'hFFFE);
endtask

function automatic [15:0] known(input [15:0] v);
	for (int i = 0; i < 16; i++) known[i] = (v[i] === 1'b1);
endfunction

task automatic sh_request(input string what, output integer n);
	reg [15:0] r, bh, bl, win, offs;
	qread(VD_W1 | 28'h4, bh);
	qread(VD_W1 | 28'h3, bl);
	qread(VD_W1 | 28'h5, r);
	qread(VD_W1 | 28'h6, win);
	qread(VD_W1 | 28'h7, offs);
	// vdrives.vhd leaves bits 31-15 of the byte count (VD_SIZEB) without a driver: 0 in the FPGA,
	// X in xsim; the Shell reads them as 0 like the FPGA gives them
	bh = known(bh); bl = known(bl); r = known(r); win = known(win); offs = known(offs);
	n = r;
	if (bh != 0 || bl != 0 || r != 2048 || win != 0 || offs != 0) begin
		sh_bad = sh_bad + 1;
		$display("%0t ns: ERROR: Shell: %s request: byte %04x%04x, %0d bytes, window %0d offset %0d",
		         $time, what, bh, bl, r, win, offs);
		n = 0;
	end
endtask

task automatic sh_drv_rd();
	integer n;
	sh_request("sd_rd", n);
	qwrite(VD_W1 | 28'hA, 16'h0001);
	for (int k = 0; k < n; k++) begin
		qwrite(28'h0000005, k[15:0]);
		qwrite(28'h0000006, {8'h00, sh_mbuf[k]});
		qwrite(28'h0000007, 16'h0001);
		qwrite(28'h0000007, 16'h0000);
		if (k == 1024) begin ld_hold = hold; ld_led = led; ld_y = led_y; end
	end
	qwrite(VD_W1 | 28'hA, 16'h0000);
	sh_loads = sh_loads + 1;
endtask

task automatic sh_drv_wr();
	integer n;
	reg [15:0] d;
	t_wr_seen = $realtime;
	sh_request("sd_wr", n);
	for (int k = 0; k < n; k++) begin
		qwrite(28'h0000005, k[15:0]);
		qread(VD_W1 | 28'hB, d);
		sh_mbuf[k] = d[7:0];
		if (k == 1000 && mid_addr >= 0) begin
			cpu_write(mid_addr, mid_data);
			mid_addr = -1;
		end
	end
	qwrite(VD_W1 | 28'hA, 16'h0001);
	qwrite(VD_W1 | 28'hA, 16'h0000);
	sh_saves = sh_saves + 1;
endtask

task automatic sh_flush();
	qwrite(VD_W1 | 28'hD, 16'h0001);
	for (int k = 0; k < 2048; k++) sh_file[k] = sh_mbuf[k];
	qwrite(VD_W1 | 28'hC, 16'h0000);
	sh_flushes = sh_flushes + 1;
	t_flush = $realtime;
endtask

initial begin : shell_loop
	reg [15:0] r;
	forever begin
		if (!sh_on) wait (sh_on);
		qread(VD_W1 | 28'h8, r);
		if (r[0]) sh_drv_rd();
		qread(VD_W1 | 28'h9, r);
		if (r[0]) sh_drv_wr();
		qread(VD_W1 | 28'hC, r);
		if (r[0]) begin
			qread(VD_W1 | 28'hE, r);
			if (r[0]) sh_flush();
		end
		repeat (50) @(posedge qclk);
	end
end

// ---------------------------------------------------------------- helpers
reg   [7:0] exp_ram [0:2047];              // what the backup RAM must hold

function automatic [7:0] pat_a(input integer k); pat_a = (k * 7 + 3) ^ (k >> 3); endfunction
function automatic [7:0] pat_b(input integer k); pat_b = (k * 13 + 101) ^ (k >> 5) ^ 8'h5A; endfunction

// LOAD_IMAGE of a 2048-byte file (which = 0: A, 1: B), then wait until loaded
task automatic mount(input integer which, input string what);
	integer n0, t;
	reg [7:0] p;
	n0 = sh_loads;
	for (int k = 0; k < 2048; k++) begin
		if (which == 0) p = pat_a(k); else p = pat_b(k);
		sh_mbuf[k] = p;
		exp_ram[k] = p;
	end
	vd_strobe(32'd2048);
	for (t = 0; t < 2000 && sh_loads == n0; t = t + 1) #1000;
	repeat (10) @(posedge clk);
	check(sh_loads == n0 + 1, $sformatf("%s: loaded once (%0d loads)", what, sh_loads - n0));
endtask

task automatic check_ram(input string what);
	integer n_bad, first;
	reg [7:0] d;
	n_bad = 0;
	first = -1;
	for (int k = 0; k < 2048; k++) begin
		cpu_read(k, d);
		if (d !== exp_ram[k]) begin
			if (first < 0) first = k;
			n_bad = n_bad + 1;
		end
	end
	check(n_bad == 0, $sformatf("%s: the backup RAM holds what it must (%0d bytes wrong, first %0d)", what, n_bad, first));
endtask

task automatic check_file(input string what);
	integer n_bad, first;
	n_bad = 0;
	first = -1;
	for (int k = 0; k < 2048; k++)
		if (sh_file[k] !== exp_ram[k]) begin
			if (first < 0) first = k;
			n_bad = n_bad + 1;
		end
	check(n_bad == 0, $sformatf("%s: the file holds the backup RAM (%0d bytes wrong, first %0d)", what, n_bad, first));
endtask

task automatic wait_us(input integer n);
	for (int t = 0; t < n; t++) #1000;
endtask

// wait (at most 3 ms) until the file was written after the last save
task automatic wait_flushed();
	for (int t = 0; t < 3000 && (sh_saves == 0 || t_flush < t_wr_seen); t++) #1000;
	wait_us(2);
endtask

// ---------------------------------------------------------------- the run
initial begin
	reg [7:0] d;
	integer s0, f0, l0, n_bad;
	realtime t_last, t_save;
	bit led_ok;

	repeat (20) @(posedge qclk);
	q_rst <= 1'b0;
	repeat (20) @(posedge qclk);
	qwrite(VD_W1 | 28'hF, 16'd1);                              // anti-thrashing delay 1 ms
	sh_on = 1'b1;

	// T1
	$display("T1: power-up");
	for (int k = 0; k < 2048; k++) exp_ram[k] = 8'h00;
	exp_ram[0] = 8'h48; exp_ram[1] = 8'h55; exp_ram[2] = 8'h42; exp_ram[3] = 8'h4D;
	exp_ram[4] = 8'h00; exp_ram[5] = 8'h88; exp_ram[6] = 8'h10; exp_ram[7] = 8'h80;
	check_ram("T1 formatted at power-up");
	wait_us(5);
	check(hold === 1'b0 && led === 1'b0 && sh_loads == 0 && sh_saves == 0, "T1 no request, not held, LED off");
	cpu_write(11'h7F0, 8'h11);                                 // no file: not saved
	wait_us(3 * T_QUIET / 1000);
	check(sh_saves == 0 && led === 1'b0, "T1 a write without a file: no save, LED off");

	// T2
	$display("T2: mount file A");
	mount(0, "T2 mount A");
	check(ld_hold === 1'b1 && ld_led === 1'b1 && ld_y === 1'b0, $sformatf("T2 during the copy: held %b, LED %b, yellow %b (expected 1 1 0)", ld_hold, ld_led, ld_y));
	check(hold === 1'b0 && led === 1'b0, "T2 after the copy: released, LED off");
	check_ram("T2 after the load");

	// T3
	$display("T3: no writes");
	wait_us(4 * T_QUIET / 1000);
	check(sh_saves == 0, "T3 no write of the CPU: no save");

	// T4
	$display("T4: a burst of writes");
	for (int k = 0; k < 10; k++) begin
		cpu_write(11'h100 + k * 37, 8'hC0 + k);
		exp_ram[11'h100 + k * 37] = 8'hC0 + k;
		t_last = t_cpu_wr;
		if (k == 0) begin
			wait_us(1);
			check(led === 1'b1 && led_y === 1'b1, "T4 LED yellow after the first write");
		end
		if (k < 9) wait_us(2);
	end
	wait_us(T_QUIET / 1000 / 2);
	check(sh_saves == 0 && led === 1'b1 && led_y === 1'b1, "T4 half the quiet time after the last write: not saved yet, LED yellow");
	for (int t = 0; t < 200 && sh_saves == 0; t++) #1000;
	t_save = t_wr_seen;
	check(sh_saves == 1 && t_save - t_last >= T_QUIET && t_save - t_last <= T_QUIET + 3000.0,
	      $sformatf("T4 one save, %.2f us after the last write (quiet time %.2f us)", (t_save - t_last) / 1000.0, T_QUIET / 1000.0));
	wait_us(100);
	check(led === 1'b1 && led_y === 1'b1 && sh_flushes == 0, "T4 copied, not yet in the file (anti-thrashing delay): LED yellow");
	for (int t = 0; t < 2000 && sh_flushes == 0; t++) #1000;
	wait_us(2);
	check(sh_flushes == 1 && led === 1'b0, $sformatf("T4 written into the file %.2f ms after the save, LED off", (t_flush - t_save) / 1e6));
	check_file("T4");
	wait_us(3 * T_QUIET / 1000);
	check(sh_saves == 1, "T4 exactly one save");

	// T5
	$display("T5: a write during the copy");
	mid_addr = 10;
	mid_data = 8'hE5;
	cpu_write(11'h7FF, 8'h3C);
	exp_ram[11'h7FF] = 8'h3C;
	exp_ram[10] = 8'hE5;
	for (int t = 0; t < 3000 && sh_saves < 3; t++) #1000;
	wait_flushed();
	wait_us(3 * T_QUIET / 1000);
	check(sh_saves == 3 && mid_addr == -1, $sformatf("T5 the write during the copy made another save (%0d saves in T5, expected 2)", sh_saves - 1));
	check_file("T5");
	check_ram("T5");

	// T6
	$display("T6: Space on the menu line (size 0)");
	s0 = sh_saves; l0 = sh_loads;
	vd_strobe(32'd0);
	wait_us(5);
	cpu_write(11'h200, 8'h77);
	exp_ram[11'h200] = 8'h77;
	wait_us(4 * T_QUIET / 1000);
	check(sh_saves == s0 && sh_loads == l0 && led === 1'b0, "T6 no file: the write is not saved, LED off");
	check_ram("T6 the RAM keeps the write");

	// T7
	$display("T7: a new file while a write waits");
	mount(0, "T7 mount A");
	s0 = sh_saves;
	cpu_write(11'h300, 8'h99);
	wait_us(5);
	mount(1, "T7 mount B");
	wait_us(4 * T_QUIET / 1000);
	check(sh_saves == s0, "T7 the waiting write of the old file is not saved");
	check_ram("T7 the RAM is file B");

	// T8
	$display("T8: files of other sizes");
	s0 = sh_saves; l0 = sh_loads;
	vd_strobe(32'd2049);
	wait_us(50);
	check(sh_loads == l0 && hold === 1'b0, "T8 2049 bytes: not loaded, not held");
	cpu_write(11'h400, 8'h42);
	exp_ram[11'h400] = 8'h42;
	wait_us(4 * T_QUIET / 1000);
	check(sh_saves == s0, "T8 2049 bytes: not mounted, the write is not saved");
	vd_strobe(32'd4096);
	wait_us(50);
	vd_strobe(32'd1024);
	wait_us(50);
	check(sh_loads == l0 && hold === 1'b0 && sh_saves == s0, "T8 4096 and 1024 bytes: not loaded");
	check_ram("T8 the RAM is unchanged");

	// T9
	$display("T9: the QNICE reset");
	mount(1, "T9 mount B");
	s0 = sh_saves;
	cpu_write(11'h500, 8'h24);
	exp_ram[11'h500] = 8'h24;
	wait_us(2);
	sh_on = 1'b0;
	q_rst <= 1'b1;
	wait_us(1);
	q_rst <= 1'b0;
	wait_us(1);
	qwrite(VD_W1 | 28'hF, 16'd1);
	sh_on = 1'b1;
	wait_us(4 * T_QUIET / 1000);
	check(sh_saves == s0 && hold === 1'b0, "T9 after the reset: no save, not held");
	mount(0, "T9 mount A after the reset");
	check_ram("T9 file A after the reset");

	// T10
	$display("T10: a new file while sd_wr waits for the Shell");
	sh_on = 1'b0;
	wait_us(5);
	s0 = sh_saves;
	cpu_write(11'h600, 8'h66);
	wait_us(2 * T_QUIET / 1000);
	begin
		reg [15:0] r0;
		qread(VD_W1 | 28'h9, r0);
		check(r0[0] === 1'b1, "T10 sd_wr waits for the Shell");
	end
	for (int k = 0; k < 2048; k++) begin sh_mbuf[k] = pat_b(k); exp_ram[k] = pat_b(k); end
	vd_strobe(32'd2048);
	wait_us(1);
	begin
		reg [15:0] r1, r2;
		qread(VD_W1 | 28'h9, r1);
		qread(VD_W1 | 28'h8, r2);
		check(r1[0] === 1'b0 && r2[0] === 1'b1, $sformatf("T10 after the strobe: sd_wr %b (expected 0), sd_rd %b (expected 1)", r1[0], r2[0]));
	end
	l0 = sh_loads;
	sh_on = 1'b1;
	for (int t = 0; t < 2000 && sh_loads == l0; t++) #1000;
	wait_us(4 * T_QUIET / 1000);
	check(sh_loads == l0 + 1 && sh_saves == s0, $sformatf("T10 loaded once, no save (%0d loads, %0d saves)", sh_loads - l0, sh_saves - s0));
	check_ram("T10 file B");

	// T11
	$display("T11: a block move");
	wait_flushed();
	s0 = sh_saves; f0 = sh_flushes;
	for (int k = 0; k < 64; k++) begin
		@(posedge clk);
		b_addr <= 11'h700 + k; b_data <= k ^ 8'h96; b_wr <= 1'b1;
		@(posedge clk);
		b_wr <= 1'b0;
		repeat (4) @(posedge clk);
		exp_ram[11'h700 + k] = k ^ 8'h96;
	end
	for (int t = 0; t < 3000 && sh_flushes == f0; t++) #1000;
	wait_us(4 * T_QUIET / 1000);
	check(sh_saves == s0 + 1 && sh_flushes == f0 + 1, $sformatf("T11 one save (%0d)", sh_saves - s0));
	check_file("T11");

	check(sh_bad == 0, "the Shell saw only requests for the whole file");
	$display("tb_bram_sd: %0d loads, %0d saves, %0d writes into the file", sh_loads, sh_saves, sh_flushes);
	$display("RESULT: %0d checks, %0d errors: %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
	$finish;
end

initial begin
	#200_000_000;
	$display("ERROR: timeout");
	$display("RESULT: %0d checks, %0d errors: FAIL", checks, errors + 1);
	$finish;
end

endmodule
