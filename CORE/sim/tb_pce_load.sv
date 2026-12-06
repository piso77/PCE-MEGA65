// tb_pce_load.sv: unit bench of vhdl/pce_load.vhd (PC Engine for MEGA65, CD1 S3: three devices)
//
// The QNICE side is driven like the Shell does (crts-and-roms.asm, LI_COPY): an access is set up
// at a rising edge of the QNICE clock, the device takes a write at the falling edge, the CPU holds
// the access while qnice_wait_o is high. The core side is a model of the ioctl of pce_core: it
// logs download, index, extension, every write (address, byte) and every eject, and holds
// main_wait_i for two clocks after each write.
//
// Checks:
//   A  device 2 (the System Card): STATUS "loading" starts a download with index 0 and "PCE",
//      the bytes arrive in order (window * 4096 + offset), "OK" ends it, PARSEST becomes ready
//   B  a start of device 2 sets the STATUS and PARSEST of devices 0 and 1 to idle (the line
//      HuCard of the menu then shows no card), and a start of device 0 the ones of device 2
//   C  device 1 (SuperGrafx) still gives index 1 and "SGX"; device 0 index 0 and "PCE"
//   D  FS_LO and FS_HI per device (device 2 independent of device 0)
//   E  STATUS "idle" of the active device 2 ejects (one main_eject_o), PARSEST idle afterwards
//   F  a byte of device 0 while device 2 is the active download does not reach the core
//
// Done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3.

`timescale 1ns/1ps

module tb_pce_load;

reg  qclk = 1'b0, clk = 1'b0;
always #10 qclk = ~qclk;                   // QNICE 50 MHz
always #11.640 clk = ~clk;                 // clk_sys 42.954545 MHz

reg         q_rst = 1'b1, m_rst = 1'b1;
integer     q_dev = 0;
reg  [27:0] q_addr = 28'd0;
reg  [15:0] q_wdata = 16'd0;
reg         q_ce = 1'b0, q_we = 1'b0;
wire [15:0] q_rdata;
wire        q_wait;

wire        m_download, m_wr, m_eject;
wire  [7:0] m_index, m_dout;
wire [31:0] m_ext;
wire [24:0] m_addr;
reg         m_wait = 1'b0;

pce_load dut
(
	.qnice_clk_i(qclk), .qnice_rst_i(q_rst), .qnice_dev_i(q_dev), .qnice_addr_i(q_addr),
	.qnice_data_i(q_wdata), .qnice_ce_i(q_ce), .qnice_we_i(q_we), .qnice_data_o(q_rdata),
	.qnice_wait_o(q_wait),
	.main_clk_i(clk), .main_rst_i(m_rst), .main_download_o(m_download), .main_index_o(m_index),
	.main_file_ext_o(m_ext), .main_wr_o(m_wr), .main_addr_o(m_addr), .main_dout_o(m_dout),
	.main_wait_i(m_wait), .main_eject_o(m_eject)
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
task automatic qwrite(input integer dev, input [15:0] win, input [11:0] a, input [15:0] d);
	@(posedge qclk);
	q_dev <= dev; q_addr <= {win, a}; q_wdata <= d; q_ce <= 1'b1; q_we <= 1'b1;
	@(posedge qclk);
	while (q_wait) @(posedge qclk);
	q_ce <= 1'b0; q_we <= 1'b0;
endtask

task automatic qread(input integer dev, input [15:0] win, input [11:0] a, output [15:0] d);
	@(posedge qclk);
	q_dev <= dev; q_addr <= {win, a}; q_ce <= 1'b1; q_we <= 1'b0;
	@(posedge qclk);
	d = q_rdata;
	q_ce <= 1'b0;
endtask

localparam [11:0] STATUS = 12'h000, FS_LO = 12'h001, FS_HI = 12'h002, PARSEST = 12'h010;
localparam [15:0] CSR = 16'hFFFF;

// ------------------------------------------------------------------ the core model
integer     n_wr = 0, n_eject = 0, n_starts = 0;
reg   [7:0] got [0:8191];
reg  [24:0] got_a [0:8191];
reg   [7:0] st_index;
reg  [31:0] st_ext;
reg         dl_d = 1'b0;
integer     hold = 0;
always @(posedge clk) begin
	dl_d <= m_download;
	if (m_download && !dl_d) begin
		n_starts <= n_starts + 1;
		st_index <= m_index;
		st_ext   <= m_ext;
	end
	if (m_wr) begin
		if (n_wr < 8192) begin
			got[n_wr]   <= m_dout;
			got_a[n_wr] <= m_addr;
		end
		n_wr <= n_wr + 1;
		hold <= 2;
	end else if (hold > 0)
		hold <= hold - 1;
	m_wait <= m_wr || hold > 1;
	if (m_eject) n_eject <= n_eject + 1;
end

function automatic [7:0] pat(input integer i);
	pat = 8'(i * 37 + (i >> 8) * 11 + 5);
endfunction

// a file of n bytes into device dev, as LI_COPY does: window by window from window 0
task automatic load(input integer dev, input integer n, input integer seed);
	integer i;
	qwrite(dev, CSR, FS_LO, 16'(n));
	qwrite(dev, CSR, FS_HI, 16'(n >> 16));
	qwrite(dev, CSR, STATUS, 16'h0001);
	for (i = 0; i < n; i++) qwrite(dev, 16'(i >> 12), 12'(i), {8'h00, pat(i + seed)});
endtask

reg  [15:0] v, v2;
integer     i, t0, w0, s0, e0;

initial begin
	repeat (4) @(posedge qclk);
	q_rst <= 1'b0;
	@(posedge clk) m_rst <= 1'b0;
	repeat (4) @(posedge qclk);

	// A: device 2, the System Card: 6000 bytes (two windows)
	w0 = n_wr; s0 = n_starts;
	load(2, 6000, 0);
	qread(2, CSR, PARSEST, v);
	check(v == 16'h0001, $sformatf("A: PARSEST of device 2 while loading: %04x (expected 1)", v));
	qwrite(2, CSR, STATUS, 16'h0003);
	repeat (60) @(posedge clk);
	check(n_starts == s0 + 1 && st_index == 8'h00 && st_ext == 32'h50434500,
	      $sformatf("A: device 2: %0d starts, index %02x, extension %08x (expected 1, 00, PCE)",
	                n_starts - s0, st_index, st_ext));
	check(n_wr - w0 == 6000, $sformatf("A: device 2: %0d bytes reached the core (expected 6000)", n_wr - w0));
	t0 = 0;
	for (i = 0; i < 6000; i++) if (got[w0 + i] !== pat(i) || got_a[w0 + i] !== 25'(i)) t0++;
	check(t0 == 0, $sformatf("A: device 2: %0d bytes wrong or at the wrong address", t0));
	check(m_download === 1'b0, "A: the download did not end at STATUS OK");
	qread(2, CSR, PARSEST, v);
	qread(2, CSR, STATUS, v2);
	check(v == 16'h0002 && v2 == 16'h0003, $sformatf("A: device 2 after OK: PARSEST %04x, STATUS %04x (expected 2, 3)", v, v2));

	// B: a start of device 2 idles devices 0 and 1, a start of device 0 idles device 2
	load(0, 100, 7);
	qwrite(0, CSR, STATUS, 16'h0003);
	repeat (60) @(posedge clk);
	qread(2, CSR, STATUS, v); qread(2, CSR, PARSEST, v2);
	check(v == 16'h0000 && v2 == 16'h0000, $sformatf("B: device 2 after a start of device 0: STATUS %04x PARSEST %04x", v, v2));
	qread(0, CSR, STATUS, v); qread(0, CSR, PARSEST, v2);
	check(v == 16'h0003 && v2 == 16'h0002, $sformatf("B: device 0 loaded: STATUS %04x PARSEST %04x", v, v2));
	load(1, 50, 9);
	qwrite(1, CSR, STATUS, 16'h0003);
	repeat (60) @(posedge clk);
	qread(0, CSR, STATUS, v);
	check(v == 16'h0000, $sformatf("B: device 0 after a start of device 1: STATUS %04x", v));
	s0 = n_starts;
	qwrite(2, CSR, STATUS, 16'h0001);
	repeat (60) @(posedge clk);
	qread(1, CSR, STATUS, v); qread(1, CSR, PARSEST, v2);
	check(v == 16'h0000 && v2 == 16'h0000, $sformatf("B: device 1 after a start of device 2: STATUS %04x PARSEST %04x", v, v2));
	qread(0, CSR, STATUS, v);
	check(v == 16'h0000, $sformatf("B: device 0 after a start of device 2: STATUS %04x", v));

	// F: a byte of device 0 while device 2 downloads does not reach the core
	w0 = n_wr;
	qwrite(0, 16'h0000, 12'h123, 16'h00AA);
	repeat (60) @(posedge clk);
	check(n_wr == w0, $sformatf("F: a byte of device 0 reached the download of device 2 (%0d writes)", n_wr - w0));
	qwrite(2, 16'h0000, 12'h124, 16'h0055);
	repeat (60) @(posedge clk);
	check(n_wr == w0 + 1 && got[w0] == 8'h55 && got_a[w0] == 25'h124,
	      $sformatf("F: the byte of device 2: %0d writes, %02x at %07x", n_wr - w0, got[w0], got_a[w0]));

	// E: STATUS idle of the active device 2 ejects
	e0 = n_eject;
	qwrite(2, CSR, STATUS, 16'h0000);
	repeat (60) @(posedge clk);
	check(n_eject == e0 + 1 && m_download === 1'b0, $sformatf("E: %0d ejects, download %b", n_eject - e0, m_download));
	qread(2, CSR, PARSEST, v);
	check(v == 16'h0000, $sformatf("E: PARSEST of device 2 after the eject: %04x", v));

	// C: device 1 gives index 1 "SGX", device 0 index 0 "PCE"
	load(1, 10, 3);
	repeat (60) @(posedge clk);
	check(st_index == 8'h01 && st_ext == 32'h53475800, $sformatf("C: device 1: index %02x, extension %08x", st_index, st_ext));
	qwrite(1, CSR, STATUS, 16'h0003);           // the Shell ends every download before the next
	repeat (60) @(posedge clk);
	load(0, 10, 4);
	repeat (60) @(posedge clk);
	check(st_index == 8'h00 && st_ext == 32'h50434500, $sformatf("C: device 0: index %02x, extension %08x", st_index, st_ext));
	qwrite(0, CSR, STATUS, 16'h0003);

	// D: the file size per device
	qwrite(2, CSR, FS_LO, 16'h0200);
	qwrite(2, CSR, FS_HI, 16'h0004);
	qwrite(0, CSR, FS_LO, 16'h1111);
	qwrite(0, CSR, FS_HI, 16'h0022);
	qread(2, CSR, FS_LO, v); qread(2, CSR, FS_HI, v2);
	check(v == 16'h0200 && v2 == 16'h0004, $sformatf("D: device 2: FS %04x %04x", v2, v));
	qread(0, CSR, FS_LO, v); qread(0, CSR, FS_HI, v2);
	check(v == 16'h1111 && v2 == 16'h0022, $sformatf("D: device 0: FS %04x %04x", v2, v));

	$display("tb_pce_load: %0d checks, %0d errors: %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
	$finish;
end

initial begin
	#20ms;
	$display("tb_pce_load: TIMEOUT, %0d checks, %0d errors: FAIL", checks, errors + 1);
	$finish;
end

endmodule
