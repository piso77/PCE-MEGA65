// tb_keys.sv: xsim bench of the keys of pad 1 in main.vhd (PC Engine for MEGA65, P2B, Paolo's
// review of 2026-12-04)
//
// main.vhd with pce_bram_sd.vhd and vdrives.vhd, but a stub in place of pce_core (below): the stub
// hands the bench what main.vhd gives the core (joy_0, joy_1, six_button, turbotap, reset)
// through the package tb_keys_pkg, so the bench runs in seconds. A keyboard scan as m2m_keyb
// gives it (one key number per clk_main, the pressed state of that key) and the two joystick
// ports drive main.vhd; after every step all 12 bits of pad 1 (and pad 2) are compared with the
// table of the keys:
//
//   "6-button pad" off: X = I, Z = II, C A S D nothing (a 2-button pad: III-VI stay 0)
//   "6-button pad" on:  C = I, X = II, Z = III, A = IV, S = V, D = VI (the Avenue Pad 6)
//   both: Space = Select, Return = Run, the cursor keys = the D-pad (the MEGA65 keyboard also
//   presses the vertical / horizontal cursor key with cursor up / left), joystick port 1 = D-pad
//   and fire = I, joystick port 2 = pad 2 (D-pad, fire = I); the keys never reach pad 2
//
// T: the option switched while keys are held (X, C, Z, A S D, X and C, the joystick fire): pad 1
// must show the buttons of the new mode at once (2 clk_main after the switch: since P3B the
// buttons come through one register, pad_proc) and still after 3 keyboard scans; after the
// release nothing may stay pressed, in the mode of the release and after a switch back.
//
// P3B: main.vhd gets the keys and buttons of the Sticks and Keys menus as maps (pad_btn_map_i,
// pad_key_map_i) and the sticks as padkit pads (pad_1_i, pad_2_i); the bench gives it the
// defaults of the menus, so every check of P3 stands as it was: the defaults are the keys of P3.
// What the maps and the test screen do is the job of tb_m65pad.vhd (mega65.vhd).
//
//   ./run_keys.sh                       (MAIN_VHD=<file>: a mutant, see mutate_keys.sh)
//
// Done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3.

`timescale 1ns/1ps

package tb_keys_pkg;
	logic [11:0] joy_0 = 12'hxxx, joy_1 = 12'hxxx;
	logic        six_on = 1'bx, six_auto = 1'bx, turbotap = 1'bx, reset = 1'bx;
	logic        sf2 = 1'b0;             // P3: the bench's HuCard has 2.5 MB (the stub's rule of pce_core)
endpackage

// ---------------------------------------------------------------- the stub of pce_core
// The ports of rtl/pce_core.sv; what comes in goes into tb_keys_pkg, every output is quiet.
module pce_core #(
	parameter CD = 0,                    // V1.0: the parameters of rtl/pce_core.sv
	parameter ROM_SDRAM = 1
)
(
	input         clk_sys,
	input         clk_ram,
	input         clk_ram_dq,
	input         sdram_init,
	input         reset,
	input         pause,
	input         overscan,
	input         border_black,
	input         sprites_extra,
	input         raw_rgb,
	input   [1:0] audio_boost,
	input         rom_swap,
	input  [11:0] joy_0,
	input  [11:0] joy_1,
	input         six_on,
	input         six_auto,
	output        six_active,
	input         turbotap,
	output [10:0] bram_addr,
	output  [7:0] bram_data,
	output        bram_wr,
	input   [7:0] bram_q,
	input         mb128_ena,        // P3
	input         mb128_clk,
	input  [15:0] mb128_addr,
	input  [15:0] mb128_din,
	input         mb128_we,
	output [15:0] mb128_dout,
	output        mb128_written,
	input         cd_mode,          // CD1 (S2): the CD unit and its link, unused here
	output        cd_en,
	output [95:0] cd_comm,
	output        cd_comm_send,
	output        cd_dout_send,
	output        cd_data_end,
	output        cd_reset,
	input  [15:0] cd_stat,
	input         cd_stat_get,
	input         cd_dout_req,
	input   [7:0] cd_data,
	input         cd_data_wr,
	input         cd_dm,
	input         ioctl_download,
	input   [7:0] ioctl_index,
	input         ioctl_wr,
	input  [24:0] ioctl_addr,
	input   [7:0] ioctl_dout,
	output        ioctl_wait,
	input         eject,
	output        ce_pix,
	output  [7:0] vid_r,
	output  [7:0] vid_g,
	output  [7:0] vid_b,
	output        vid_hs,
	output        vid_vs,
	output        vid_hblank,
	output        vid_vblank,
	output [15:0] audio_l,
	output [15:0] audio_r,
	output        card_loaded,
	output [12:0] SDRAM_A,
	output  [1:0] SDRAM_BA,
	inout  [15:0] SDRAM_DQ,
	output        SDRAM_DQML,
	output        SDRAM_DQMH,
	output        SDRAM_nCS,
	output        SDRAM_nWE,
	output        SDRAM_nRAS,
	output        SDRAM_nCAS,
	output        SDRAM_CKE
);
	always @* begin
		tb_keys_pkg::joy_0      = joy_0;
		tb_keys_pkg::joy_1      = joy_1;
		tb_keys_pkg::six_on     = six_on;
		tb_keys_pkg::six_auto   = six_auto;
		tb_keys_pkg::turbotap   = turbotap;
		tb_keys_pkg::reset      = reset;
	end
	// P3: the rule of pce_core (On, or Auto with a 2.5 MB HuCard); the bench sets the card size
	assign six_active  = six_on | (six_auto & tb_keys_pkg::sf2);
	assign bram_addr   = 11'd0;
	assign bram_data   = 8'd0;
	assign bram_wr     = 1'b0;
	assign mb128_dout  = 16'h0000;
	assign mb128_written = 1'b0;
	assign cd_en        = 1'b0;
	assign cd_comm      = 96'd0;
	assign cd_comm_send = 1'b0;
	assign cd_dout_send = 1'b0;
	assign cd_data_end  = 1'b0;
	assign cd_reset     = 1'b0;
	assign ioctl_wait  = 1'b0;
	assign ce_pix      = 1'b0;
	assign vid_r       = 8'd0;
	assign vid_g       = 8'd0;
	assign vid_b       = 8'd0;
	assign vid_hs      = 1'b0;
	assign vid_vs      = 1'b0;
	assign vid_hblank  = 1'b1;
	assign vid_vblank  = 1'b1;
	assign audio_l     = 16'd0;
	assign audio_r     = 16'd0;
	assign card_loaded = 1'b0;
	assign SDRAM_A     = 13'd0;
	assign SDRAM_BA    = 2'd0;
	assign SDRAM_DQML  = 1'b1;
	assign SDRAM_DQMH  = 1'b1;
	assign SDRAM_nCS   = 1'b1;
	assign SDRAM_nWE   = 1'b1;
	assign SDRAM_nRAS  = 1'b1;
	assign SDRAM_nCAS  = 1'b1;
	assign SDRAM_CKE   = 1'b0;
endmodule

// ---------------------------------------------------------------- the bench
module tb_keys;

reg clk = 1'b0;
always #11.640 clk = ~clk;                 // 42.95 MHz
reg qclk = 1'b0;
always #10 qclk = ~qclk;                   // 50 MHz (pce_bram_sd's QNICE side, idle here)
reg rst = 1'b1, q_rst = 1'b1;

// M2M key numbers (M2M/vhdl/keyboard.vhd, as main.vhd)
localparam integer K_RETURN = 1, K_HORZ = 2, K_VERT = 7, K_A = 10, K_Z = 12, K_S = 13, K_D = 18,
                   K_C = 20, K_X = 23, K_SPACE = 60, K_UP = 73, K_LEFT = 74;
// pad bits (pce_core, active high): 0 right, 1 left, 2 down, 3 up, 4 I, 5 II, 6 Select, 7 Run,
// 8 III, 9 IV, 10 V, 11 VI
localparam [11:0] RIGHT = 12'h001, LEFT = 12'h002, DOWN = 12'h004, UP = 12'h008, B_I = 12'h010,
                  B_II = 12'h020, SEL = 12'h040, RUN = 12'h080, B_III = 12'h100, B_IV = 12'h200,
                  B_V = 12'h400, B_VI = 12'h800;

reg  [79:0] kb_held = 80'd0;               // the keys held (bit = M2M key number)
integer     kb_num = 0;
always @(posedge clk) kb_num <= (kb_num == 79) ? 0 : kb_num + 1;
wire        kb_pressed_n = !kb_held[kb_num];
reg   [4:0] joy1 = 5'd0, joy2 = 5'd0;      // 0 right, 1 left, 2 down, 3 up, 4 fire (1 = pressed)
reg         six = 1'b0, tap = 1'b0;          // six: "6-button pad: On"
reg         auto_ = 1'b0;                     // P3: "6-button pad: Auto"
integer     checks = 0, errors = 0;
integer     volume = 20;

wire [15:0] q_rdata;
wire        led;
wire [23:0] led_col;
wire [15:0] sd_dq;

main #(.G_BRAM_QUIET_BITS(12)) dut
(
	.clk_main_i(clk), .rst_main_i(rst),
	.clk_sdram_i(clk), .clk_sdram_dq_i(clk), .rst_sdram_i(rst),
	.reset_soft_i(1'b0), .reset_hard_i(1'b0), .pause_i(1'b0),
	.video_retro15khz_i(1'b0), .overscan_i(1'b0), .border_black_i(1'b0), .sprites_extra_i(1'b0),
	.raw_rgb_i(1'b0), .audio_boost_i(2'b00), .rom_swap_i(1'b0),
	.six_on_i(six), .six_auto_i(auto_), .turbotap_i(tap), .mb128_i(1'b0),
	.kb_key_num_i(kb_num), .kb_key_pressed_n_i(kb_pressed_n),
	// P3B: the sticks come as the pads of padkit (pad_pkg: 0 up, 1 down, 2 left, 3 right, 4 Fire;
	// a 1-button joystick), with the defaults of the Sticks and Keys menus (mega65.vhd: Fire = I,
	// B2 = II, B3 = Run, Select = Select, Start = Run; I and II follow the 6-button protocol,
	// III Z, IV A, V S, VI D, Select Space, Run Return) and the stick test screen closed
	.pad_1_i({4'b0, joy1[4], joy1[0], joy1[1], joy1[2], joy1[3]}),
	.pad_2_i({4'b0, joy2[4], joy2[0], joy2[1], joy2[2], joy2[3]}),
	.pad_btn_map_i(20'h76710), .pad_key_map_i(32'hCB6540DD), .pad_test_on_i(1'b0),
	.pad_keys_o(), .six_active_o(),
	.joy_1_up_n_o(), .joy_1_down_n_o(), .joy_1_left_n_o(), .joy_1_right_n_o(), .joy_1_fire_n_o(),
	.joy_2_up_n_o(), .joy_2_down_n_o(), .joy_2_left_n_o(), .joy_2_right_n_o(), .joy_2_fire_n_o(),
	.video_ce_o(), .video_ce_ovl_o(), .video_red_o(), .video_green_o(), .video_blue_o(),
	.video_vs_o(), .video_hs_o(), .video_hblank_o(), .video_vblank_o(),
	.audio_left_o(), .audio_right_o(), .audio_volume_i(volume), .audio_stereo_mix_i(2'b00),
	.ioctl_download_i(1'b0), .ioctl_index_i(8'd0), .ioctl_wr_i(1'b0), .ioctl_addr_i(25'd0),
	.ioctl_dout_i(8'd0), .ioctl_wait_o(), .eject_i(1'b0),
	.clk_qnice_i(qclk), .rst_qnice_i(q_rst), .qnice_bram_addr_i(28'd0), .qnice_bram_data_i(16'd0),
	.qnice_bram_data_o(q_rdata), .qnice_bram_ce_i(1'b0), .qnice_bram_we_i(1'b0),
	.qnice_cdl_addr_i(28'd0), .qnice_cdl_data_i(16'd0), .qnice_cdl_data_o(), .qnice_cdl_ce_i(1'b0),
	.qnice_cdl_we_i(1'b0), .cd_fast_seek_i(1'b0),
	.drive_led_o(led), .drive_led_col_o(led_col),
	.sdram_cke_o(), .sdram_cs_n_o(), .sdram_ras_n_o(), .sdram_cas_n_o(), .sdram_we_n_o(),
	.sdram_ba_o(), .sdram_a_o(), .sdram_dqml_o(), .sdram_dqmh_o(), .sdram_dq_io(sd_dq)
);

function automatic string bnames(input [11:0] b);
	string n [0:11];
	string s;
	n[0] = "right"; n[1] = "left"; n[2] = "down"; n[3] = "up"; n[4] = "I"; n[5] = "II";
	n[6] = "Select"; n[7] = "Run"; n[8] = "III"; n[9] = "IV"; n[10] = "V"; n[11] = "VI";
	s = "";
	for (int k = 0; k < 12; k++)
		if (b[k] === 1'b1) begin
			if (s != "") s = {s, " "};
			s = {s, n[k]};
		end
	if (^b === 1'bx) s = $sformatf("%03x", b);
	else if (s == "") s = "nothing";
	bnames = s;
endfunction

function automatic string onoff(input logic b);
	if (b === 1'b1) onoff = "on";
	else if (b === 1'b0) onoff = "off";
	else onoff = "unknown";
endfunction

function automatic [79:0] keyset(input integer a, input integer b = -1, input integer c = -1,
                                 input integer d = -1, input integer e = -1, input integer f = -1);
	keyset = 80'd0;
	if (a >= 0) keyset[a] = 1'b1;
	if (b >= 0) keyset[b] = 1'b1;
	if (c >= 0) keyset[c] = 1'b1;
	if (d >= 0) keyset[d] = 1'b1;
	if (e >= 0) keyset[e] = 1'b1;
	if (f >= 0) keyset[f] = 1'b1;
endfunction

// P3: the menu setting (Off / Auto / On) and, for Auto, the size of the HuCard
function automatic string mode_name();
	if (six === 1'b1 && auto_ === 1'b0) mode_name = "on";
	else if (six === 1'b0 && auto_ === 1'b0) mode_name = "off";
	else if (six === 1'b0 && auto_ === 1'b1) mode_name = tb_keys_pkg::sf2 ? "auto, 2.5 MB HuCard" : "auto, smaller HuCard";
	else mode_name = $sformatf("on %b auto %b", six, auto_);
endfunction

// pad 1 must be e, pad 2 e2; the core gets the options and no reset
task automatic expect_pad(input [11:0] e, input string what, input [11:0] e2 = 12'h000);
	checks++;
	if (tb_keys_pkg::joy_0 !== e || tb_keys_pkg::joy_1 !== e2 || tb_keys_pkg::six_on !== six ||
	    tb_keys_pkg::six_auto !== auto_ || tb_keys_pkg::turbotap !== tap || tb_keys_pkg::reset !== 1'b0) begin
		errors++;
		$display("ERROR: %s (6-button %s): pad 1 %s, expected %s; pad 2 %s, expected %s; six_on %b six_auto %b turbotap %b reset %b",
		         what, mode_name(), bnames(tb_keys_pkg::joy_0), bnames(e), bnames(tb_keys_pkg::joy_1),
		         bnames(e2), tb_keys_pkg::six_on, tb_keys_pkg::six_auto, tb_keys_pkg::turbotap, tb_keys_pkg::reset);
	end else
		$display("  ok: %s (6-button %s): pad 1 %s%s", what, mode_name(), bnames(e),
		         e2 != 0 ? {", pad 2 ", bnames(e2)} : "");
endtask

// 3 keyboard scans (80 keys each)
task automatic settle();
	repeat (240) @(posedge clk);
	#1;
endtask

task automatic hold(input [79:0] k, input [4:0] j1 = 5'd0, input [4:0] j2 = 5'd0);
	kb_held <= k;
	joy1 <= j1;
	joy2 <= j2;
	settle();
endtask

// keys (and joystick port 1) held: pad 1 must be e; then released: nothing
task automatic press(input [79:0] k, input [4:0] j1, input [11:0] e, input string what);
	hold(k, j1);
	expect_pad(e, what);
	hold(80'd0);
	expect_pad(12'h000, {what, ", released"});
endtask

// the option switched while keys are held: e at once (2 clk_main) and after 3 scans
task automatic switch_to(input on, input [11:0] e, input string what);
	six <= on;
	repeat (2) @(posedge clk);
	#1;
	expect_pad(e, {what, ", at once"});
	settle();
	expect_pad(e, what);
endtask

initial begin
	repeat (20) @(posedge clk);
	rst <= 1'b0;
	q_rst <= 1'b0;
	settle();

	// ---- every key alone, in both modes
	for (int m = 0; m < 2; m++) begin
		six <= m[0];
		settle();
		$display("6-button pad %s:", onoff(m[0]));
		expect_pad(12'h000, "nothing held");
		press(keyset(K_X), 5'd0, m ? B_II : B_I, "X");
		press(keyset(K_Z), 5'd0, m ? B_III : B_II, "Z");
		press(keyset(K_C), 5'd0, m ? B_I : 12'h000, "C");
		press(keyset(K_A), 5'd0, m ? B_IV : 12'h000, "A");
		press(keyset(K_S), 5'd0, m ? B_V : 12'h000, "S");
		press(keyset(K_D), 5'd0, m ? B_VI : 12'h000, "D");
		press(keyset(K_C, K_A, K_S, K_D), 5'd0, m ? (B_I | B_IV | B_V | B_VI) : 12'h000, "C A S D together");
		press(keyset(K_Z, K_X, K_C, K_A, K_S, K_D), 5'd0,
		      m ? (B_I | B_II | B_III | B_IV | B_V | B_VI) : (B_I | B_II), "Z X C A S D together");
		press(keyset(K_SPACE), 5'd0, SEL, "Space");
		press(keyset(K_RETURN), 5'd0, RUN, "Return");
		press(keyset(K_UP, K_VERT), 5'd0, UP, "cursor up (with the vertical cursor key)");
		press(keyset(K_VERT), 5'd0, DOWN, "cursor down");
		press(keyset(K_LEFT, K_HORZ), 5'd0, LEFT, "cursor left (with the horizontal cursor key)");
		press(keyset(K_HORZ), 5'd0, RIGHT, "cursor right");
		press(80'd0, 5'h10, B_I, "joystick port 1 fire");
		press(80'd0, 5'h08, UP, "joystick port 1 up");
		press(80'd0, 5'h04, DOWN, "joystick port 1 down");
		press(80'd0, 5'h02, LEFT, "joystick port 1 left");
		press(80'd0, 5'h01, RIGHT, "joystick port 1 right");
		press(keyset(K_C), 5'h10, B_I, "C and joystick port 1 fire");
	end

	// ---- pad 2: joystick port 2 only (the keys stay on pad 1)
	tap <= 1'b1;
	six <= 1'b0;
	settle();
	hold(keyset(K_X, K_Z), 5'd0, 5'h1F);
	expect_pad(B_I | B_II, "pad 2: joystick port 2, all five, and X Z on pad 1", UP | DOWN | LEFT | RIGHT | B_I);
	hold(80'd0, 5'd0, 5'h10);
	expect_pad(12'h000, "pad 2: joystick port 2 fire", B_I);
	hold(80'd0, 5'd0, 5'h08);
	expect_pad(12'h000, "pad 2: joystick port 2 up", UP);
	hold(80'd0, 5'd0, 5'h04);
	expect_pad(12'h000, "pad 2: joystick port 2 down", DOWN);
	hold(80'd0, 5'd0, 5'h02);
	expect_pad(12'h000, "pad 2: joystick port 2 left", LEFT);
	hold(80'd0, 5'd0, 5'h01);
	expect_pad(12'h000, "pad 2: joystick port 2 right", RIGHT);
	hold(80'd0);
	expect_pad(12'h000, "pad 2: released");
	tap <= 1'b0;
	settle();

	// ---- T: the option switched while keys are held
	$display("T: the option switched while keys are held:");
	six <= 1'b0;
	hold(keyset(K_X));
	expect_pad(B_I, "T1: X held");
	switch_to(1'b1, B_II, "T1: X held, option on");
	switch_to(1'b0, B_I, "T1: X held, option off");
	switch_to(1'b1, B_II, "T1: X held, option on");
	hold(80'd0);
	expect_pad(12'h000, "T1: X released");
	switch_to(1'b0, 12'h000, "T1: then option off");

	hold(keyset(K_C));
	expect_pad(12'h000, "T2: C held");
	switch_to(1'b1, B_I, "T2: C held, option on");
	switch_to(1'b0, 12'h000, "T2: C held, option off");
	switch_to(1'b1, B_I, "T2: C held, option on");
	switch_to(1'b0, 12'h000, "T2: C held, option off");
	hold(80'd0);
	expect_pad(12'h000, "T2: C released");
	switch_to(1'b1, 12'h000, "T2: then option on");

	hold(keyset(K_Z));
	expect_pad(B_III, "T3: Z held");
	switch_to(1'b0, B_II, "T3: Z held, option off");
	switch_to(1'b1, B_III, "T3: Z held, option on");
	hold(80'd0);
	expect_pad(12'h000, "T3: Z released");
	switch_to(1'b0, 12'h000, "T3: then option off");

	hold(keyset(K_A, K_S, K_D));
	expect_pad(12'h000, "T4: A S D held");
	switch_to(1'b1, B_IV | B_V | B_VI, "T4: A S D held, option on");
	switch_to(1'b0, 12'h000, "T4: A S D held, option off");
	switch_to(1'b1, B_IV | B_V | B_VI, "T4: A S D held, option on");
	hold(80'd0);
	expect_pad(12'h000, "T4: A S D released");
	switch_to(1'b0, 12'h000, "T4: then option off");

	hold(keyset(K_X, K_C));
	expect_pad(B_I, "T5: X and C held");
	switch_to(1'b1, B_I | B_II, "T5: X and C held, option on");
	hold(keyset(K_X));
	expect_pad(B_II, "T5: C released");
	switch_to(1'b0, B_I, "T5: X held, option off");
	hold(80'd0);
	expect_pad(12'h000, "T5: X released");
	switch_to(1'b1, 12'h000, "T5: then option on");

	hold(80'd0, 5'h10);
	expect_pad(B_I, "T6: joystick fire held");
	switch_to(1'b0, B_I, "T6: joystick fire held, option off");
	switch_to(1'b1, B_I, "T6: joystick fire held, option on");
	hold(80'd0);
	expect_pad(12'h000, "T6: joystick fire released");

	// released in one mode, then the other: nothing comes back
	hold(keyset(K_C, K_Z));
	expect_pad(B_I | B_III, "T7: C and Z held");
	switch_to(1'b0, B_II, "T7: C and Z held, option off");
	hold(80'd0);
	expect_pad(12'h000, "T7: released with the option off");
	switch_to(1'b1, 12'h000, "T7: then option on");

	// ---- P3: "6-button pad: Auto": the keys follow the protocol of the core (six_active: on only
	// with a HuCard of 2.5 MB), also when the card changes while keys are held
	$display("A: 6-button pad Auto:");
	six <= 1'b0;
	auto_ <= 1'b1;
	tb_keys_pkg::sf2 = 1'b0;
	settle();
	expect_pad(12'h000, "A1: nothing held");
	press(keyset(K_X), 5'd0, B_I, "A1: X");
	press(keyset(K_Z), 5'd0, B_II, "A1: Z");
	press(keyset(K_C, K_A, K_S, K_D), 5'd0, 12'h000, "A1: C A S D together");
	press(80'd0, 5'h10, B_I, "A1: joystick port 1 fire");
	tb_keys_pkg::sf2 = 1'b1;
	settle();
	press(keyset(K_X), 5'd0, B_II, "A2: X");
	press(keyset(K_Z), 5'd0, B_III, "A2: Z");
	press(keyset(K_C), 5'd0, B_I, "A2: C");
	press(keyset(K_A, K_S, K_D), 5'd0, B_IV | B_V | B_VI, "A2: A S D together");
	press(80'd0, 5'h10, B_I, "A2: joystick port 1 fire");
	// the card changes while Z and C are held (a 2.5 MB card ejected, another one loaded)
	hold(keyset(K_Z, K_C));
	expect_pad(B_III | B_I, "A3: Z and C held, 2.5 MB HuCard");
	tb_keys_pkg::sf2 = 1'b0;
	repeat (2) @(posedge clk);
	#1;
	expect_pad(B_II, "A3: Z and C held, then a smaller HuCard, at once");
	settle();
	expect_pad(B_II, "A3: Z and C held, then a smaller HuCard");
	tb_keys_pkg::sf2 = 1'b1;
	settle();
	expect_pad(B_III | B_I, "A3: Z and C held, a 2.5 MB HuCard again");
	hold(80'd0);
	expect_pad(12'h000, "A3: released");
	// Off and On do not look at the card
	auto_ <= 1'b0;
	six <= 1'b0;
	settle();
	press(keyset(K_X, K_Z, K_C, K_A), 5'd0, B_I | B_II, "A4: off with a 2.5 MB HuCard: X Z C A");
	six <= 1'b1;
	tb_keys_pkg::sf2 = 1'b0;
	settle();
	press(keyset(K_X, K_Z, K_C, K_A), 5'd0, B_I | B_II | B_III | B_IV, "A5: on with a smaller HuCard: X Z C A");
	six <= 1'b0;
	settle();

	$display("RESULT: %0d checks, %0d errors: %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
	$finish;
end

endmodule
