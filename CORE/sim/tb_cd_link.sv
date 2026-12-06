// tb_cd_link.sv: unit bench of vhdl/pce_cd_link.vhd (PC Engine for MEGA65, CD1 S2)
//
// The QNICE side is driven like the Shell does (pce_cd.asm: CD_SERVICE, CD_WAITIDLE, CD_SENDST,
// CD_SENDDATA): an access is set up at a rising edge of the QNICE clock and lasts one clock, the
// device takes writes at the falling edge, read data is taken at the next rising edge. The core
// side is a model of the CD unit: it gives the four events (CD_COMM_SEND, CD_DOUT_SEND and
// CD_DATA_END as pulses of one clk_sys, CD_RESET as a level) and logs what it gets (CD_STAT_GET
// with CD_STAT, CD_DOUT_REQ, every rising edge of CD_DATA_WR with CD_DATA and CD_DM, as SCSI.vhd
// takes them). The clocks are not related: QNICE 50 MHz (+qphase=<ns> moves it), clk_sys
// 42.954545 MHz; G_QNICE_HZ is 100 kHz here, so a "millisecond" is 100 QNICE clocks.
//
// Checks (phases A-K):
//   A  reset state: no event, not busy, ms counting, CTRL 0, cd_mode 0
//   B  each event alone, then all four at once: sticky, reading does not clear, ACK clears only
//      the bits written, an event at the clock of its ACK stays (swept over 40 offsets)
//   C  the command bytes: latched with the command event (CD_COMM changes after it), byte 12 = 0,
//      byte 13 = fast seek in bit 7
//   D  STATUS: one CD_STAT_GET with the value, BUSY until it is out, STATUS reads back
//   E  DREQ: one CD_DOUT_REQ
//   F  DATA: 2048 bytes of the buffer in order with DM 1, then 18 with DM 0, 0 bytes (no write,
//      BUSY clears), 4095 (clamped to 2048); a write pulse is one clk_sys with a low clk between
//   G  writes while BUSY are ignored (STATUS, DREQ, DATA)
//   H  the milliseconds: one per G_QNICE_HZ / 1000 clocks, stopped while paused, the 16-bit wrap
//   I  CTRL bit 0 -> cd_mode, and back
//   J  the buffer reads back through QNICE (every byte)
//   K  QNICE reset: events and CTRL cleared, a request on its way still finishes; core reset
//      during a stream: BUSY clears, no byte after it; a core reset swept across a STATUS write
//   L  the windows (2026-12-06): the 4064 words of the tables in window 1 (020-FFF) write and
//      read back; the registers in windows 1 and 2 as in window 0; the buffer only in window 0
//      (unchanged by the tables at 800-FFF of window 1); window 0 020-7FF and window 2 read 0
//   M  the CSR of the line CD-ROM (CD1 S3): window 0xFFFF has STATUS (bits 3-0, r/w) at 000 and
//      nothing else: the registers are not there (CTRL, STATUS, ACK writes do nothing, the reads
//      give 0, 000 gives the CSR with an event pending); window 0 at 000 still gives the events;
//      the QNICE reset clears the CSR
//
// Done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3.

`timescale 1ns/1ps

module tb_cd_link;

localparam integer QHZ = 100000;          // G_QNICE_HZ of the bench: 100 clocks per "ms"

reg  qclk = 1'b0, clk = 1'b0;
real qphase = 3.3;
initial begin
	if ($value$plusargs("qphase=%f", qphase)) ;
	#(qphase);
	forever #10 qclk = ~qclk;
end
always #11.640 clk = ~clk;

reg         q_rst = 1'b1, s_rst = 1'b1;
reg  [27:0] q_addr = 28'd0;
reg  [15:0] q_win = 16'd0;                // M2M$RAMROM_4KWIN of the accesses
reg  [15:0] q_wdata = 16'd0;
reg         q_ce = 1'b0, q_we = 1'b0;
wire [15:0] q_rdata;
reg         pause = 1'b0, fast_seek = 1'b0;
wire        cd_mode;
reg  [95:0] cd_comm = 96'd0;
reg         cd_comm_send = 1'b0, cd_dout_send = 1'b0, cd_data_end = 1'b0, cd_reset = 1'b0;
wire [15:0] cd_stat;
wire        cd_stat_get, cd_dout_req, cd_data_wr, cd_dm;
wire  [7:0] cd_data;

pce_cd_link #(.G_QNICE_HZ(QHZ)) dut (
	.clk_qnice_i(qclk), .rst_qnice_i(q_rst), .qnice_addr_i(q_addr), .qnice_data_i(q_wdata),
	.qnice_data_o(q_rdata), .qnice_ce_i(q_ce), .qnice_we_i(q_we),
	.clk_sys_i(clk), .rst_sys_i(s_rst), .pause_i(pause), .fast_seek_i(fast_seek), .cd_mode_o(cd_mode),
	.cd_comm_i(cd_comm), .cd_comm_send_i(cd_comm_send), .cd_dout_send_i(cd_dout_send),
	.cd_data_end_i(cd_data_end), .cd_reset_i(cd_reset), .cd_stat_o(cd_stat), .cd_stat_get_o(cd_stat_get),
	.cd_dout_req_o(cd_dout_req), .cd_data_o(cd_data), .cd_data_wr_o(cd_data_wr), .cd_dm_o(cd_dm)
);

integer errors = 0, checks = 0;
task automatic check(input bit ok, input string what);
	checks++;
	if (!ok) begin
		errors++;
		if (errors <= 30) $display("%0t ns: ERROR: %s", $time / 1000, what);
	end
endtask

// ------------------------------------------------------------------ the QNICE bus
task automatic qwrite(input [11:0] a, input [15:0] d);
	@(posedge qclk);
	q_addr <= {q_win, a}; q_wdata <= d; q_ce <= 1'b1; q_we <= 1'b1;
	@(posedge qclk);
	q_ce <= 1'b0; q_we <= 1'b0;
endtask

task automatic qread(input [11:0] a, output [15:0] d);
	@(posedge qclk);
	q_addr <= {q_win, a}; q_ce <= 1'b1; q_we <= 1'b0;
	@(posedge qclk);
	d = q_rdata;
	q_ce <= 1'b0;
endtask

// CD_WAITIDLE: BUSY polled, at most n reads; returns the reads it took
task automatic qwait_idle(input integer n, output integer k);
	reg [15:0] v;
	v = 16'h0100;
	for (k = 0; k < n && v[8]; k++) qread(12'h000, v);
	check(!v[8], $sformatf("BUSY still set after %0d reads", k));
endtask

// ------------------------------------------------------------------ the CD unit model (clk_sys)
integer n_stat = 0, n_dreq = 0, n_bytes = 0, n_bad_pulse = 0;
integer n_dreq_m = 0;                      // M: n_dreq before the writes to window 0xFFFF
reg  [15:0] last_stat;
reg   [7:0] got [0:4095];
reg         got_dm [0:4095];
reg         wr_d = 1'b0;
integer     wr_len = 0;                     // clk_sys of the write pulse now
always @(posedge clk) begin
	if (cd_stat_get === 1'b1) begin n_stat++; last_stat = cd_stat; end
	if (cd_dout_req === 1'b1) n_dreq++;
	if (cd_data_wr === 1'b1 && !wr_d) begin
		if (n_bytes < 4096) begin got[n_bytes] = cd_data; got_dm[n_bytes] = cd_dm; end
		n_bytes++;
	end
	wr_len = (cd_data_wr === 1'b1) ? wr_len + 1 : 0;
	if (wr_len > 1) n_bad_pulse++;
	if (cd_stat_get === 1'bx || cd_dout_req === 1'bx || cd_data_wr === 1'bx) n_bad_pulse++;
	wr_d <= (cd_data_wr === 1'b1);
end

// when the event of CD_DATA_END is set (the third falling QNICE edge after the clk_sys edge that
// toggles it) and when the last ACK was written
realtime t_tog = -1.0, t_set = -1.0, t_ack = -1.0;
integer  n_neg = 0;
always @(posedge clk) if (cd_data_end === 1'b1) begin t_tog = $realtime; n_neg = 0; t_set = -1.0; end
always @(negedge qclk) begin
	if (t_tog >= 0.0 && t_set < 0.0) begin
		n_neg++;
		if (n_neg == 3) t_set = $realtime;
	end
	if (q_ce && q_we && q_addr[11:0] == 12'h001) t_ack = $realtime;
end

task automatic pulse(input integer which);    // 0 command, 1 data-out, 2 data end
	@(posedge clk);
	case (which)
		0: cd_comm_send <= 1'b1;
		1: cd_dout_send <= 1'b1;
		default: cd_data_end <= 1'b1;
	endcase
	@(posedge clk);
	cd_comm_send <= 1'b0; cd_dout_send <= 1'b0; cd_data_end <= 1'b0;
endtask

task automatic wait_q(input integer n);
	repeat (n) @(posedge qclk);
endtask

// ------------------------------------------------------------------ the phases
reg  [15:0] v, v2, v3;
integer     k, i, t0, t1, ms0, ms1, n0;
reg   [7:0] pat [0:2047];

initial begin
	$display("tb_cd_link: QNICE clock phase %.2f ns", qphase);
	repeat (5) @(posedge qclk);
	q_rst <= 1'b0;
	s_rst <= 1'b0;
	wait_q(20);

	// A: reset state
	qread(12'h000, v);
	check(v == 16'h0000, $sformatf("A: EVENTS %04x after reset", v));
	qread(12'h003, v);
	check(v == 16'h0000, $sformatf("A: CTRL %04x after reset", v));
	check(cd_mode === 1'b0, "A: cd_mode not 0");
	qread(12'h002, v); wait_q(250); qread(12'h002, v2);
	check(16'(v2 - v) == 2 || 16'(v2 - v) == 3, $sformatf("A: ms %0d -> %0d in 251 clocks", v, v2));

	// B: the events, one by one, then all at once
	for (i = 0; i < 4; i++) begin
		if (i < 3) pulse(i); else begin
			@(posedge clk) cd_reset <= 1'b1;
		end
		wait_q(8);
		qread(12'h000, v);
		check(v == (16'h1 << i), $sformatf("B: event %0d: EVENTS %04x", i, v));
		qread(12'h000, v);
		check(v == (16'h1 << i), $sformatf("B: event %0d: a read cleared it (%04x)", i, v));
		qwrite(12'h001, 16'h000F & ~(16'h1 << i));      // ACK of the others: stays
		qread(12'h000, v);
		check(v == (16'h1 << i), $sformatf("B: event %0d: ACK of the other bits cleared it (%04x)", i, v));
		qwrite(12'h001, 16'h1 << i);
		qread(12'h000, v);
		check(v == 16'h0000, $sformatf("B: event %0d: ACK left %04x", i, v));
	end
	wait_q(8);
	qread(12'h000, v);
	check(v == 16'h0000, $sformatf("B: the reset level made a second event (%04x)", v));
	@(posedge clk) cd_reset <= 1'b0;                  // the falling edge: no event
	wait_q(8);
	qread(12'h000, v);
	check(v == 16'h0000, $sformatf("B: the end of the reset made an event (%04x)", v));
	fork pulse(0); pulse(1); pulse(2); join
	@(posedge clk) cd_reset <= 1'b1;
	wait_q(8);
	qread(12'h000, v);
	check(v == 16'h000F, $sformatf("B: four events at once: %04x", v));
	qwrite(12'h001, 16'h0005);
	qread(12'h000, v);
	check(v == 16'h000A, $sformatf("B: ACK 0005 left %04x", v));
	qwrite(12'h001, 16'h000A);
	@(posedge clk) cd_reset <= 1'b0;
	// an event that comes at the clock of the ACK of the same bit stays: the ACK is swept over 60
	// times after the event (3 ns steps); the bench knows the falling edge where the event is set
	// (the third after the clk_sys edge that toggles it) and the one of the ACK: set before the ACK
	// = cleared, set at the ACK or later = stays
	k = 0;
	for (i = 0; i < 60; i++) begin
		fork
			pulse(2);
			begin
				#(i * 3.0);
				qwrite(12'h001, 16'h0004);
			end
		join
		wait_q(8);
		qread(12'h000, v);
		if (t_set == t_ack) k++;
		check(v[2] === (t_set >= t_ack), $sformatf("B: ACK %0d ns after the event: bit %b (set %.1f, ACK %.1f)",
		      i * 3, v[2], t_set, t_ack));
		qwrite(12'h001, 16'h0004);
	end
	check(k > 0, "B: the event never came at the clock of its ACK");
	$display("  B: the event at the clock of its ACK in %0d of 60 cases", k);

	// C: the command bytes and fast seek
	for (i = 0; i < 2; i++) begin
		for (k = 0; k < 12; k++) cd_comm[8 * k +: 8] = 8'h10 * i + 8'h11 * k + 8'h5;
		fast_seek <= i[0];
		pulse(0);
		@(posedge clk) cd_comm <= ~cd_comm;           // the SCSI starts the next one: the latch keeps
		wait_q(8);
		qread(12'h000, v);
		check(v[0] === 1'b1, "C: no command event");
		for (k = 0; k < 14; k++) begin
			qread(12'h010 + k, v);
			if (k < 12)
				check(v == {8'h00, 8'h10 * i[7:0] + 8'h11 * k[7:0] + 8'h5}, $sformatf("C: command %0d byte %0d: %04x", i, k, v));
			else if (k == 12)
				check(v == 16'h0000, $sformatf("C: byte 12: %04x", v));
			else
				check(v == (i[0] ? 16'h0080 : 16'h0000), $sformatf("C: byte 13 (fast seek %0d): %04x", i, v));
		end
		qwrite(12'h001, 16'h0001);
	end

	// D: STATUS
	n_stat = 0;
	qwrite(12'h004, 16'h5A01);
	qread(12'h000, v);
	check(v[8] === 1'b1, "D: BUSY not set right after STATUS");
	qwait_idle(100, k);
	check(n_stat == 1 && last_stat == 16'h5A01, $sformatf("D: %0d statuses, last %04x", n_stat, last_stat));
	qread(12'h004, v);
	check(v == 16'h5A01, $sformatf("D: STATUS reads %04x", v));
	qwrite(12'h004, 16'h0000);
	qwait_idle(100, k);
	check(n_stat == 2 && last_stat == 16'h0000, $sformatf("D: %0d statuses, last %04x", n_stat, last_stat));

	// E: DREQ
	n_dreq = 0;
	qwrite(12'h005, 16'h0001);
	qwait_idle(100, k);
	check(n_dreq == 1 && n_stat == 2, $sformatf("E: %0d data requests, %0d statuses", n_dreq, n_stat));

	// F: DATA
	for (i = 0; i < 2048; i++) begin
		pat[i] = (i * 37 + (i >> 8) * 11 + 3) & 8'hFF;
		qwrite(12'h800 + i, {8'hA5, pat[i]});
	end
	n_bytes = 0;
	qwrite(12'h006, 16'h8800);                        // 2048, DM 1
	qwait_idle(10000, k);
	check(n_bytes == 2048, $sformatf("F: 2048: %0d bytes", n_bytes));
	t0 = 0;
	for (i = 0; i < 2048 && i < n_bytes; i++) if (got[i] !== pat[i] || got_dm[i] !== 1'b1) t0++;
	check(t0 == 0, $sformatf("F: 2048: %0d bytes wrong", t0));
	check(cd_dm === 1'b1, "F: DM not 1");
	n_bytes = 0;
	qwrite(12'h006, 16'h0012);                        // 18, DM 0
	qwait_idle(200, k);
	t0 = 0;
	for (i = 0; i < 18; i++) if (got[i] !== pat[i] || got_dm[i] !== 1'b0) t0++;
	check(n_bytes == 18 && t0 == 0, $sformatf("F: 18: %0d bytes, %0d wrong", n_bytes, t0));
	n_bytes = 0;
	qwrite(12'h006, 16'h8000);                        // 0 bytes
	qwait_idle(100, k);
	check(n_bytes == 0, $sformatf("F: 0: %0d bytes", n_bytes));
	qwrite(12'h006, 16'h8FFF);                        // 4095: 2048
	qwait_idle(10000, k);
	check(n_bytes == 2048 && got[2047] === pat[2047], $sformatf("F: 4095: %0d bytes", n_bytes));
	check(n_bad_pulse == 0, $sformatf("F: %0d write pulses longer than a clock or X", n_bad_pulse));

	// G: writes while BUSY are ignored
	n_bytes = 0; n_stat = 0; n_dreq = 0;
	qwrite(12'h006, 16'h8800);
	qwrite(12'h004, 16'h0101);
	qwrite(12'h005, 16'h0001);
	qwrite(12'h006, 16'h8010);
	qwait_idle(10000, k);
	wait_q(20);
	check(n_bytes == 2048 && n_stat == 0 && n_dreq == 0, $sformatf("G: %0d bytes, %0d statuses, %0d requests", n_bytes, n_stat, n_dreq));
	qread(12'h004, v);
	check(v == 16'h0000, $sformatf("G: STATUS changed while busy: %04x", v));

	// H: the milliseconds
	qread(12'h002, v); wait_q(1000); qread(12'h002, v2);
	check(16'(v2 - v) == 10 || 16'(v2 - v) == 11, $sformatf("H: %0d ms in 1001 clocks", 16'(v2 - v)));
	@(posedge clk) pause <= 1'b1;
	wait_q(10);
	qread(12'h002, v); wait_q(2000); qread(12'h002, v2);
	check(v2 == v, $sformatf("H: paused: %0d -> %0d", v, v2));
	@(posedge clk) pause <= 1'b0;
	wait_q(10);
	qread(12'h002, v); wait_q(500); qread(12'h002, v2);
	check(16'(v2 - v) == 5 || 16'(v2 - v) == 6, $sformatf("H: after the pause: %0d ms in 501 clocks", 16'(v2 - v)));
	// the wrap: wait until the counter passes FFFF
	qread(12'h002, v);
	wait_q((16'hFFFF - v) * 100 + 50);
	qread(12'h002, v);
	wait_q(300);
	qread(12'h002, v2);
	check(v2 < 16'h0010 && 16'(v2 - v) == 3, $sformatf("H: wrap: %04x -> %04x", v, v2));

	// I: CTRL
	qwrite(12'h003, 16'hFFFF);
	qread(12'h003, v);
	check(v == 16'h0001, $sformatf("I: CTRL reads %04x", v));
	repeat (4) @(posedge clk);
	check(cd_mode === 1'b1, "I: cd_mode not 1");
	qwrite(12'h003, 16'h0000);
	repeat (4) @(posedge clk);
	check(cd_mode === 1'b0, "I: cd_mode not 0");

	// J: the buffer reads back
	t0 = 0;
	for (i = 0; i < 2048; i++) begin
		qread(12'h800 + i, v);
		if (v !== {8'h00, pat[i]}) t0++;
	end
	check(t0 == 0, $sformatf("J: %0d bytes of the buffer read back wrong", t0));

	// K: QNICE reset with a request on its way; core reset during a stream
	qwrite(12'h003, 16'h0001);
	pulse(2);
	wait_q(8);
	n_bytes = 0;
	qwrite(12'h006, 16'h8800);
	@(posedge qclk) q_rst <= 1'b1;
	@(posedge qclk) q_rst <= 1'b0;
	qread(12'h000, v);
	check(v[3:0] == 4'h0, $sformatf("K: events after the QNICE reset: %04x", v));
	qread(12'h003, v);
	check(v == 16'h0000, $sformatf("K: CTRL after the QNICE reset: %04x", v));
	qwait_idle(10000, k);
	check(n_bytes == 2048, $sformatf("K: the stream after the QNICE reset: %0d bytes", n_bytes));
	n_bytes = 0;
	qwrite(12'h006, 16'h8800);
	repeat (300) @(posedge clk);
	@(posedge clk) s_rst <= 1'b1;
	@(posedge clk) s_rst <= 1'b0;
	t1 = n_bytes;
	qwait_idle(100, k);
	repeat (50) @(posedge clk);
	check(n_bytes > 0 && n_bytes < 2048 && n_bytes <= t1 + 1, $sformatf("K: core reset during the stream: %0d bytes (%0d at the reset)", n_bytes, t1));
	qwrite(12'h004, 16'h0077);                        // and the next request works
	qwait_idle(100, k);
	check(last_stat == 16'h0077, $sformatf("K: status after the core reset: %04x", last_stat));

	// a core reset of one clk_sys swept over 80 times (1.17 ns steps) across a STATUS write: the
	// request is taken or dropped, BUSY always clears and the next status gets through
	t0 = 0;
	for (i = 0; i < 80; i++) begin
		n_stat = 0;
		fork
			qwrite(12'h004, 16'h0100 + i);
			begin
				#(40.0 + i * 1.17);
				@(posedge clk) s_rst <= 1'b1;
				@(posedge clk) s_rst <= 1'b0;
			end
		join
		qwait_idle(100, k);
		if (n_stat == 1) t0++;
		qwrite(12'h004, 16'h0200 + i);
		qwait_idle(100, k);
		check(last_stat == 16'h0200 + i, $sformatf("K: reset sweep %0d: status %04x after it", i, last_stat));
	end
	$display("  K: reset sweep: the status got through in %0d of 80 cases", t0);

	// L: the windows
	q_win = 16'd1;
	for (i = 12'h020; i < 4096; i++) qwrite(i, 16'(i * 16'h9E37) ^ 16'h5A5A);
	t0 = 0;
	for (i = 12'h020; i < 4096; i++) begin
		qread(i, v);
		if (v !== (16'(i * 16'h9E37) ^ 16'h5A5A)) t0++;
	end
	check(t0 == 0, $sformatf("L: %0d of the 4064 words of window 1 read back wrong", t0));
	qread(12'h002, v); wait_q(300); qread(12'h002, v2);
	check(16'(v2 - v) == 3 || 16'(v2 - v) == 2, $sformatf("L: window 1: ms %0d -> %0d in 301 clocks", v, v2));
	qwrite(12'h003, 16'h0000);
	repeat (4) @(posedge clk);
	check(cd_mode === 1'b0, "L: window 1: CTRL 0 did not reach cd_mode");
	pulse(1);
	wait_q(8);
	qread(12'h000, v);
	check(v[1] === 1'b1, $sformatf("L: window 1: EVENTS %04x after a data-out", v));
	qwrite(12'h001, 16'h0002);
	qread(12'h000, v);
	check(v[1] === 1'b0, $sformatf("L: window 1: ACK left %04x", v));
	qwrite(12'h004, 16'h0A0B);
	qwait_idle(100, k);
	check(last_stat == 16'h0A0B, $sformatf("L: window 1: STATUS gave %04x", last_stat));
	q_win = 16'd2;
	qwrite(12'h003, 16'h0001);
	repeat (4) @(posedge clk);
	check(cd_mode === 1'b1, "L: window 2: CTRL 1 did not reach cd_mode");
	qwrite(12'h100, 16'hFFFF);
	qwrite(12'h900, 16'hFFFF);
	qread(12'h100, v);
	qread(12'h900, v2);
	check(v == 16'h0000 && v2 == 16'h0000, $sformatf("L: window 2 at 100, 900: %04x %04x (expected 0)", v, v2));
	q_win = 16'd0;
	qwrite(12'h100, 16'hFFFF);
	qread(12'h100, v);
	check(v == 16'h0000, $sformatf("L: window 0 at 100: %04x (expected 0)", v));
	t0 = 0;
	for (i = 0; i < 2048; i++) begin
		qread(12'h800 + i, v);
		if (v !== {8'h00, pat[i]}) t0++;
	end
	check(t0 == 0, $sformatf("L: %0d bytes of the buffer changed by the windows 1 and 2", t0));
	q_win = 16'd1;
	qread(12'h100, v);
	qread(12'h900, v2);
	check(v == (16'(12'h100 * 16'h9E37) ^ 16'h5A5A) && v2 == (16'(12'h900 * 16'h9E37) ^ 16'h5A5A),
	      $sformatf("L: window 1 at 100, 900: %04x %04x after the writes to windows 0 and 2", v, v2));
	q_win = 16'd0;

	// M: the CSR of the line CD-ROM (window 0xFFFF)
	q_win = 16'hFFFF;
	qread(12'h000, v);
	check(v == 16'h0000, $sformatf("M: CSR STATUS %04x at the start (expected 0)", v));
	qwrite(12'h000, 16'h0003);
	qread(12'h000, v);
	check(v == 16'h0003, $sformatf("M: CSR STATUS %04x after 0003", v));
	qwrite(12'h000, 16'hFFF1);
	qread(12'h000, v);
	check(v == 16'h0001, $sformatf("M: CSR STATUS %04x after FFF1 (bits 3-0 only: 0001)", v));
	qwrite(12'h000, 16'h0003);
	n0 = n_stat;
	n_dreq_m = n_dreq;
	qwrite(12'h003, 16'h0000);                 // CTRL: cd_mode is 1 since L
	qwrite(12'h004, 16'h0C0D);                 // STATUS: no request
	qwrite(12'h005, 16'h0001);                 // DREQ: none
	repeat (12) @(posedge clk);
	check(cd_mode === 1'b1, "M: window FFFF: a write to 003 changed CTRL");
	check(n_stat == n0 && n_dreq_m == n_dreq, $sformatf("M: window FFFF: %0d statuses, %0d data requests sent",
	      n_stat - n0, n_dreq - n_dreq_m));
	qread(12'h002, v); qread(12'h004, v2); qread(12'h010, v3);
	check(v == 16'h0000 && v2 == 16'h0000 && v3 == 16'h0000,
	      $sformatf("M: window FFFF at 002, 004, 010: %04x %04x %04x (expected 0)", v, v2, v3));
	qread(12'h001, v); qread(12'h800, v2); qread(12'hFFF, v3);
	check(v == 16'h0000 && v2 == 16'h0000 && v3 == 16'h0000,
	      $sformatf("M: window FFFF at 001, 800, FFF: %04x %04x %04x (expected 0)", v, v2, v3));
	pulse(1);                                  // a data-out event pending
	wait_q(8);
	qread(12'h000, v);
	check(v == 16'h0003, $sformatf("M: window FFFF at 000 with an event pending: %04x (expected the CSR 0003)", v));
	qwrite(12'h001, 16'h000F);                 // not the ACK of the events
	q_win = 16'd0;
	qread(12'h000, v);
	check(v[3:0] == 4'h2, $sformatf("M: window 0 at 000: EVENTS %04x (the data-out, not cleared from FFFF)", v));
	qwrite(12'h001, 16'h0002);
	qread(12'h004, v);
	check(v == 16'h0A0B, $sformatf("M: window 0: STATUS %04x (still the one of L)", v));
	q_win = 16'd1;
	qread(12'h000, v);
	check(v[3:0] == 4'h0, $sformatf("M: window 1 at 000: EVENTS %04x (not the CSR)", v));
	@(posedge qclk) q_rst <= 1'b1;
	@(posedge qclk) q_rst <= 1'b0;
	q_win = 16'hFFFF;
	qread(12'h000, v);
	check(v == 16'h0000, $sformatf("M: CSR STATUS %04x after the QNICE reset", v));
	q_win = 16'd0;

	$display("tb_cd_link: %0d checks, %0d errors: %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
	$finish;
end

initial begin
	#200ms;
	$display("tb_cd_link: TIMEOUT, %0d checks, %0d errors: FAIL", checks, errors + 1);
	$finish;
end

endmodule
