// tb_bram_sd.sv: xsim bench of the backup RAM and its file, vhdl/pce_bram_sd.vhd with the
// framework's vdrives.vhd (PC Engine for MEGA65, P2B), and of the MB128 with its file (P3: drive 1,
// the real rtl/mb128.sv of upstream with xilinx/dpram_difclk_xil.sv, driven like a game drives it)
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
// P3, the MB128 (drive 1, 131,072 bytes in 8 requests of 16 KB):
//   T12 power-up: the MB128 answers its ident, holds zeros, bk_address parked at 0800h; a write
//       without a file: no save
//   T13 mount M1 together with a backup RAM file: 8 sd_rd in order (block 0, 32, .. 224), the
//       PC Engine held and the LED green during the copy; the RAM holds M1 (all 131,072 bytes,
//       and through the protocol: bit 8k + j = bit j of byte k), the backup RAM its file; then
//       a backup RAM file alone (B, then A again): the RAM of the MB128 unchanged
//   T14 no write of the MB128: no save
//   T15 writes through the protocol (units 1023 and 5): one save of 8 requests a quiet time after
//       the last bit; LED yellow until the file is written; the file holds the writes
//   T16 a write of the MB128 while the Shell copies request 4: a second save, the file holds both
//   T17 files of 131,071, 131,073, 2048 and 0 bytes: not loaded, not mounted, nothing saved
//   T18 power cycle: the RAM cleared, the saved file mounted again: the protocol reads the writes
//   T19 a write of the CPU and one of the MB128 at once: both files saved
//   T20 the QNICE reset while a write of the MB128 waits: nothing saved; a mount works again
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
	.qnice_data_o(q_rdata), .qnice_ce_i(q_ce), .qnice_we_i(q_we),
	.mb_written_i(mb_written), .mb_addr_o(mb_a), .mb_din_o(mb_d), .mb_we_o(mb_we), .mb_dout_i(mb_q)
);

// P3: the MB128 of the core, held in reset with the PC Engine (main.vhd: core_reset has the hold)
reg         mb_clr = 1'b0, mb_sel = 1'b0;   // the pad port: CLR clocks the MB128, SEL is its data
wire        mb_act, mb_written, mb_we;
wire  [3:0] mb_out;
wire [15:0] mb_a, mb_d, mb_q;

MB128 mb
(
	.reset(hold), .clk_sys(clk), .i_Clk(mb_clr), .i_Data(mb_sel), .o_Active(mb_act), .o_Data(mb_out),
	.bk_clk(qclk), .bk_address(mb_a), .bk_din(mb_d), .bk_dout(mb_q), .bk_we(mb_we), .bk_written(mb_written)
);

// the RAM of the MB128 seen from the bench: word peek_addr of the 16 banks; and its loss at power-off
reg  [15:0] peek_addr = 16'd0;
wire [15:0] peek_word;
event       mb_power_off;
genvar gi;
generate
	for (gi = 0; gi < 16; gi = gi + 1) begin : peek
		assign peek_word[gi] = mb.back128_l.bank[gi].mem[peek_addr];
		always @(mb_power_off) for (int k = 0; k < 65536; k++) mb.back128_l.bank[gi].mem[k] = 1'b0;
	end
endgenerate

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

// ---------------------------------------------------------------- P3: the Shell for drive 1 (window 2)
localparam [27:0] VD_W2 = {16'h0002, 12'h000};
localparam integer MB_SIZE = 131072;
reg   [7:0] sh_mbuf1 [0:MB_SIZE-1];
reg   [7:0] sh_file1 [0:MB_SIZE-1];
integer     sh_loads1 = 0, sh_saves1 = 0, sh_flushes1 = 0, sh_bad1 = 0, sh_next1 = 0;
realtime    t_wr_seen1 = 0.0, t_flush1 = 0.0, t_wr_first1 = 0.0;
reg         ld1_hold = 1'b0, ld1_led = 1'b0, ld1_y = 1'b1;   // T13: in the middle of the load

task automatic vd_strobe1(input [31:0] size);
	reg [15:0] v;
	qwrite(28'h0000002, size[15:0]);
	qwrite(28'h0000003, size[31:16]);
	qwrite(28'h0000001, 16'h0000);
	qwrite(28'h0000004, 16'h0000);
	qread(28'h0000000, v);
	qwrite(28'h0000000, v | 16'h0002);
	qwrite(28'h0000000, v & 16'hFFFD);
	sh_next1 = 0;
endtask

// a request of drive 1: 16 KB at block 32 r, the requests r = 0 .. 7 in this order
task automatic sh_request1(input string what, output integer base, output integer n);
	reg [15:0] r, bh, bl, win, offs, lba;
	qread(VD_W2 | 28'h0, lba);
	qread(VD_W2 | 28'h4, bh);
	qread(VD_W2 | 28'h3, bl);
	qread(VD_W2 | 28'h5, r);
	qread(VD_W2 | 28'h6, win);
	qread(VD_W2 | 28'h7, offs);
	bh = known(bh); bl = known(bl); r = known(r); win = known(win); offs = known(offs); lba = known(lba);
	base = {bh, bl};
	n = r;
	if (r != 16384 || base != sh_next1 * 16384 || win != base / 4096 || offs != 0 || lba != base / 512) begin
		sh_bad1 = sh_bad1 + 1;
		$display("%0t ns: ERROR: Shell, drive 1: %s request: byte %0d (expected %0d), %0d bytes, window %0d offset %0d, block %0d",
		         $time, what, base, sh_next1 * 16384, r, win, offs, lba);
		n = 0;
		base = 0;
	end
	sh_next1 = (sh_next1 + 1) % 8;
endtask

task automatic sh_drv_rd1();
	integer n, base;
	sh_request1("sd_rd", base, n);
	qwrite(VD_W2 | 28'hA, 16'h0001);
	for (int k = 0; k < n; k++) begin
		qwrite(28'h0000005, k[15:0]);
		qwrite(28'h0000006, {8'h00, sh_mbuf1[base + k]});
		qwrite(28'h0000007, 16'h0001);
		qwrite(28'h0000007, 16'h0000);
		if (base + k == 65536) begin ld1_hold = hold; ld1_led = led; ld1_y = led_y; end
	end
	qwrite(VD_W2 | 28'hA, 16'h0000);
	sh_loads1 = sh_loads1 + 1;
endtask

task automatic sh_drv_wr1();
	integer n, base;
	reg [15:0] d;
	t_wr_seen1 = $realtime;
	if (sh_next1 == 0) t_wr_first1 = $realtime;
	sh_request1("sd_wr", base, n);
	for (int k = 0; k < n; k++) begin
		qwrite(28'h0000005, k[15:0]);
		qread(VD_W2 | 28'hB, d);
		sh_mbuf1[base + k] = d[7:0];
	end
	qwrite(VD_W2 | 28'hA, 16'h0001);
	qwrite(VD_W2 | 28'hA, 16'h0000);
	sh_saves1 = sh_saves1 + 1;
endtask

task automatic sh_flush1();
	qwrite(VD_W2 | 28'hD, 16'h0001);
	for (int k = 0; k < MB_SIZE; k++) sh_file1[k] = sh_mbuf1[k];
	qwrite(VD_W2 | 28'hC, 16'h0000);
	sh_flushes1 = sh_flushes1 + 1;
	t_flush1 = $realtime;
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
		qread(VD_W2 | 28'h8, r);
		if (r[0]) sh_drv_rd1();
		qread(VD_W2 | 28'h9, r);
		if (r[0]) sh_drv_wr1();
		qread(VD_W2 | 28'hC, r);
		if (r[0]) begin
			qread(VD_W2 | 28'hE, r);
			if (r[0]) sh_flush1();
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

// ---------------------------------------------------------------- P3: the MB128 like a game drives it
reg   [7:0] exp_mb [0:MB_SIZE-1];           // what the MB128 must hold
reg   [7:0] mb_rbuf [0:1023];               // the bytes of the last mb_read
realtime    t_mb_bit = 0.0;                 // the end of the last bit of the last mb_write

function automatic [7:0] pat_m(input integer seed, input integer k);
	pat_m = (k * 29 + seed * 71 + 17) ^ (k >> 7) ^ (k >> 13) ^ seed;
endfunction

// one clock of the MB128: SEL = d, CLR low, then CLR high (mb128.sv takes SEL at the rising edge
// of CLR); 6 + 6 clk_sys (a game needs two writes to the pad port, at least 1.4 us)
task automatic mb_clock(input bit d, output [3:0] q);
	@(posedge clk);
	mb_sel <= d;
	mb_clr <= 1'b0;
	repeat (6) @(posedge clk);
	mb_clr <= 1'b1;
	repeat (6) @(posedge clk);
	q = mb_out;
endtask

// A8h, the ident (the MB128 answers with SEL in bit 2), the command, 10 bits of the address
// (units of 128 bytes) and 20 bits of the length in bits, every field LSB first
task automatic mb_cmd(input bit rd, input [9:0] unit, input [19:0] nbits, output bit ok);
	reg [3:0] q;
	for (int i = 0; i < 8; i++) mb_clock((8'hA8 >> i) & 1, q);
	mb_clock(1'b0, q);
	mb_clock(1'b1, q);
	ok = (q === 4'b0100) && (mb_act === 1'b1);
	mb_clock(rd, q);
	for (int i = 0; i < 10; i++) mb_clock(unit[i], q);
	for (int i = 0; i < 20; i++) mb_clock(nbits[i], q);
endtask

// write n bytes pat_m(seed, k) at unit u (bit j of byte k first for j = 0), exp_mb follows
task automatic mb_write(input [9:0] u, input integer n, input integer seed, input string what);
	reg [3:0] q;
	reg [7:0] b;
	bit ok;
	mb_cmd(1'b0, u, n * 8, ok);
	for (int k = 0; k < n; k++) begin
		b = pat_m(seed, k);
		for (int j = 0; j < 8; j++) mb_clock(b[j], q);
		exp_mb[u * 128 + k] = b;
	end
	t_mb_bit = $realtime;                      // about 6 clk_sys after the pulse of the last bit
	for (int i = 0; i < 5; i++) mb_clock(1'b0, q);
	check(ok && mb_act === 1'b0, $sformatf("%s: the MB128 took %0d bytes at unit %0d (ident, then idle again)", what, n, u));
endtask

// read n bytes at unit u into mb_rbuf and compare them with exp_mb
task automatic mb_read(input [9:0] u, input integer n, input string what);
	reg [3:0] q;
	reg [7:0] b;
	bit ok;
	integer n_bad;
	mb_cmd(1'b1, u, n * 8, ok);
	n_bad = 0;
	for (int k = 0; k < n; k++) begin
		for (int j = 0; j < 8; j++) begin
			mb_clock(1'b0, q);
			b[j] = q[0];
		end
		mb_rbuf[k] = b;
		if (b !== exp_mb[u * 128 + k]) n_bad = n_bad + 1;
	end
	for (int i = 0; i < 3; i++) mb_clock(1'b0, q);
	check(ok && mb_act === 1'b0 && n_bad == 0,
	      $sformatf("%s: the protocol reads %0d bytes at unit %0d as expected (%0d wrong)", what, n, u, n_bad));
endtask

// LOAD_IMAGE of a 131,072-byte file pat_m(seed), then wait until loaded (8 requests)
task automatic mount1(input integer seed, input string what);
	integer n0, t;
	n0 = sh_loads1;
	for (int k = 0; k < MB_SIZE; k++) begin
		sh_mbuf1[k] = pat_m(seed, k);
		exp_mb[k] = pat_m(seed, k);
	end
	vd_strobe1(MB_SIZE);
	for (t = 0; t < 100000 && sh_loads1 < n0 + 8; t = t + 1) #1000;
	wait_us(5);
	check(sh_loads1 == n0 + 8, $sformatf("%s: loaded in 8 requests (%0d)", what, sh_loads1 - n0));
endtask

// the RAM of the MB128 against exp_mb, all 131,072 bytes (byte 2w low, 2w + 1 high in word w)
task automatic check_mb_ram(input string what);
	integer n_bad, first;
	n_bad = 0;
	first = -1;
	for (int w = 0; w < 65536; w++) begin
		peek_addr = w;
		#0.001;
		if (peek_word !== {exp_mb[2 * w + 1], exp_mb[2 * w]}) begin
			if (first < 0) first = 2 * w;
			n_bad = n_bad + 1;
		end
	end
	check(n_bad == 0, $sformatf("%s: the RAM of the MB128 holds what it must (%0d words wrong, first byte %0d)", what, n_bad, first));
endtask

task automatic check_file1(input string what);
	integer n_bad, first;
	n_bad = 0;
	first = -1;
	for (int k = 0; k < MB_SIZE; k++)
		if (sh_file1[k] !== exp_mb[k]) begin
			if (first < 0) first = k;
			n_bad = n_bad + 1;
		end
	check(n_bad == 0, $sformatf("%s: the MB128 file holds the MB128 (%0d bytes wrong, first %0d)", what, n_bad, first));
endtask

// wait (at most 60 ms) until the MB128 file was written after the last save
task automatic wait_flushed1();
	for (int t = 0; t < 60000 && (sh_saves1 == 0 || t_flush1 < t_wr_seen1 || sh_saves1 % 8 != 0); t++) #1000;
	wait_us(2);
endtask

// ---------------------------------------------------------------- the run
initial begin
	reg [7:0] d;
	integer s0, f0, l0, n_bad;
	integer s1, f1, l1;
	realtime t_last1;
	int bad_sizes [4] = '{131071, 131073, 2048, 0};
	realtime t_last, t_save;
	bit led_ok;

	repeat (20) @(posedge qclk);
	q_rst <= 1'b0;
	repeat (20) @(posedge qclk);
	qwrite(VD_W1 | 28'hF, 16'd1);                              // anti-thrashing delay 1 ms
	qwrite(VD_W2 | 28'hF, 16'd1);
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
	qwrite(VD_W2 | 28'hF, 16'd1);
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

	// ---------------------------------------------------------------- P3: the MB128 (drive 1)
	$display("T12: the MB128 at power-up");
	for (int k = 0; k < MB_SIZE; k++) exp_mb[k] = 8'h00;
	check(mb_a === 16'h0800 && mb_we === 1'b0, "T12 bk_address parked at 0800h, no write");
	check_mb_ram("T12 zeros at power-up");
	mb_read(10'd0, 16, "T12 unit 0");
	mb_read(10'd1023, 16, "T12 unit 1023");
	mb_write(10'd1023, 8, 1, "T12 a write without a file");
	wait_us(3 * T_QUIET / 1000);
	check(sh_saves1 == 0 && sh_loads1 == 0 && led === 1'b0, "T12 a write without a file: no request, LED off");

	$display("T13: an MB128 file and a backup RAM file mounted at once");
	wait_flushed();
	for (int k = 0; k < MB_SIZE; k++) begin
		sh_mbuf1[k] = pat_m(2, k);
		exp_mb[k] = pat_m(2, k);
	end
	l1 = sh_loads1;
	vd_strobe1(MB_SIZE);
	wait (sh_loads1 == l1 + 1);                                 // then the backup RAM file A
	l0 = sh_loads;
	for (int k = 0; k < 2048; k++) begin
		sh_mbuf[k] = pat_a(k);
		exp_ram[k] = pat_a(k);
	end
	vd_strobe(32'd2048);
	for (int t = 0; t < 100000 && (sh_loads1 < l1 + 8 || sh_loads == l0); t++) #1000;
	wait_us(5);
	check(sh_loads1 == l1 + 8 && sh_loads == l0 + 1,
	      $sformatf("T13 the MB128 file in 8 requests (%0d), the backup RAM file once (%0d)", sh_loads1 - l1, sh_loads - l0));
	check(ld1_hold === 1'b1 && ld1_led === 1'b1 && ld1_y === 1'b0, "T13 during the load: held, LED green");
	check(hold === 1'b0 && led === 1'b0, "T13 after the load: released, LED off");
	check(mb_a === 16'h0800, "T13 bk_address parked again");
	check_mb_ram("T13 M2");
	check_ram("T13 A");
	mb_read(10'd0, 32, "T13 unit 0");
	mb_read(10'd512, 32, "T13 unit 512");
	mb_read(10'd1023, 128, "T13 unit 1023");
	mount(1, "T13 backup RAM file B while the MB128 holds M2");     // drive 0 alone: the MB128 untouched
	check_mb_ram("T13 M2 after a load of the backup RAM alone");
	check_ram("T13 B");
	mount(0, "T13 backup RAM file A again");

	$display("T14: no write of the MB128");
	s1 = sh_saves1;
	wait_us(3 * T_QUIET / 1000);
	check(sh_saves1 == s1 && led === 1'b0, "T14 reads only: no save, LED off");

	$display("T15: writes of the MB128");
	s1 = sh_saves1; f1 = sh_flushes1;
	mb_write(10'd1023, 128, 3, "T15 unit 1023");
	check(led === 1'b1 && led_y === 1'b1 && sh_saves1 == s1, "T15 after the first write: LED yellow, no save yet");
	mb_write(10'd5, 16, 4, "T15 unit 5");
	t_last1 = t_mb_bit;
	for (int t = 0; t < 100000 && sh_flushes1 == f1; t++) #1000;
	wait_us(2);
	check(sh_saves1 == s1 + 8 && sh_flushes1 == f1 + 1,
	      $sformatf("T15 one save of 8 requests (%0d), the file written once (%0d)", sh_saves1 - s1, sh_flushes1 - f1));
	check(t_wr_first1 - t_last1 >= T_QUIET - 300.0 && t_wr_first1 - t_last1 < T_QUIET + 30000.0,
	      $sformatf("T15 the save starts a quiet time after the last write (%.1f us)", (t_wr_first1 - t_last1) / 1000.0));
	check(led === 1'b0, "T15 LED off after the file is written");
	check_file1("T15");

	$display("T16: a write of the MB128 while the Shell copies");
	s1 = sh_saves1;
	mb_write(10'd200, 4, 5, "T16 unit 200");
	wait (sh_saves1 == s1 + 3);
	mb_write(10'd600, 8, 6, "T16 unit 600, while request 4 is copied");
	for (int t = 0; t < 100000 && sh_saves1 < s1 + 16; t++) #1000;
	wait_flushed1();
	check(sh_saves1 == s1 + 16, $sformatf("T16 two saves (%0d requests)", sh_saves1 - s1));
	check_file1("T16");

	$display("T17: MB128 files of the wrong size");
	foreach (bad_sizes[i]) begin
		l1 = sh_loads1;
		vd_strobe1(bad_sizes[i]);
		wait_us(100);
		check(sh_loads1 == l1 && hold === 1'b0, $sformatf("T17 %0d bytes: not loaded, not held", bad_sizes[i]));
	end
	s1 = sh_saves1;
	mb_write(10'd7, 4, 7, "T17 a write after the wrong sizes");
	wait_us(3 * T_QUIET / 1000);
	check(sh_saves1 == s1 && led === 1'b0, "T17 no file mounted: the write is not saved");

	$display("T18: power cycle");
	-> mb_power_off;
	#1;
	for (int k = 0; k < MB_SIZE; k++) exp_mb[k] = 8'h00;
	check_mb_ram("T18 the RAM is lost at power-off");
	for (int k = 0; k < MB_SIZE; k++) begin
		sh_mbuf1[k] = sh_file1[k];
		exp_mb[k] = sh_file1[k];
	end
	l1 = sh_loads1;
	vd_strobe1(MB_SIZE);
	for (int t = 0; t < 100000 && sh_loads1 < l1 + 8; t++) #1000;
	wait_us(5);
	check(sh_loads1 == l1 + 8, "T18 the saved file loaded in 8 requests");
	check_mb_ram("T18 restored from the file");
	mb_read(10'd1023, 128, "T18 unit 1023 (written in T15)");
	mb_read(10'd5, 16, "T18 unit 5 (T15)");
	mb_read(10'd200, 4, "T18 unit 200 (T16)");
	mb_read(10'd600, 8, "T18 unit 600 (T16)");

	$display("T19: a write of the CPU and one of the MB128 at once");
	s0 = sh_saves; f0 = sh_flushes; s1 = sh_saves1; f1 = sh_flushes1;
	cpu_write(11'h123, 8'hC3);
	exp_ram[11'h123] = 8'hC3;
	mb_write(10'd9, 4, 8, "T19 unit 9");
	for (int t = 0; t < 100000 && (sh_flushes == f0 || sh_flushes1 == f1); t++) #1000;
	wait_us(2);
	check(sh_saves == s0 + 1 && sh_saves1 == s1 + 8 && sh_flushes == f0 + 1 && sh_flushes1 == f1 + 1,
	      $sformatf("T19 both saved: backup RAM %0d, MB128 %0d requests", sh_saves - s0, sh_saves1 - s1));
	check_file("T19");
	check_file1("T19");
	check(led === 1'b0, "T19 LED off after both files are written");

	$display("T20: the QNICE reset while a write of the MB128 waits");
	s1 = sh_saves1;
	mb_write(10'd11, 4, 9, "T20 unit 11");
	q_rst <= 1'b1;
	repeat (5) @(posedge qclk);
	q_rst <= 1'b0;
	repeat (5) @(posedge qclk);
	qwrite(VD_W1 | 28'hF, 16'd1);
	qwrite(VD_W2 | 28'hF, 16'd1);
	wait_us(3 * T_QUIET / 1000);
	check(sh_saves1 == s1 && led === 1'b0, "T20 nothing saved after the QNICE reset, LED off");
	mount1(10, "T20 a mount after the reset");
	check_mb_ram("T20 M10");

	check(sh_bad == 0, "the Shell saw only requests for the whole file");
	check(sh_bad1 == 0, "the Shell saw only requests of 16 KB in order for the MB128");
	$display("tb_bram_sd: %0d loads, %0d saves, %0d writes into the file", sh_loads, sh_saves, sh_flushes);
	$display("tb_bram_sd, MB128: %0d requests to load, %0d to save, %0d writes into the file", sh_loads1, sh_saves1, sh_flushes1);
	$display("RESULT: %0d checks, %0d errors: %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
	$finish;
end

initial begin
	#900_000_000;
	$display("ERROR: timeout");
	$display("RESULT: %0d checks, %0d errors: FAIL", checks, errors + 1);
	$finish;
end

endmodule
