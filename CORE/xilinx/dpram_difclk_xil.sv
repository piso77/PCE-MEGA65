// dpram_difclk_xil.sv: Xilinx replacement of dpram_difclk (TurboGrafx16_MiSTer rtl/dpram.vhd,
// an altsyncram with two clocks and two widths) for rtl/mb128.sv, its only user in this core
// (P3): port A 1M x 1 (the MB128 protocol, clock0), port B 64K x 16 (its file, clock1).
//
// The two widths as data_width_b / data_width_a banks of 2^addr_width_b x data_width_a, each a
// plain true dual port RAM in the template of UG901 (rams_tdp_rf_rf: one always block per port,
// read-first, the data in an output register). Bank i holds the port A addresses whose low bits
// are i, so port A address a is bit a mod 16 of the port B word a / 16, as in altsyncram (the
// narrow port maps to the low bits first): bit 8k + j of the MB128 is bit j of byte k of its
// file, as in the .sav file of the MiSTer core. Port A reads through a 16:1 multiplexer after
// the banks, selected by the low address bits of the same clock. Vivado builds each bank of
// 64K x 1 of two RAMB36: 32 in all (128 KB).
//
// Kept from the altsyncram setup: the data one clock after the address. Read-first on a write to
// the same address (mb128.sv never reads and writes one port at once). The RAM starts with zeros
// (the FPGA and xsim alike): an MB128 without data and without a directory.
//
// Only the ports that mb128.sv connects (Vivado ignores the defaults of unconnected ports of a
// VHDL entity that Verilog instantiates, see dpram_xil.vhd; here there are none).
//
// PC Engine for MEGA65, done by Paolo Pisati <p.pisati@gmail.com> in 2026, GPL v3

module dpram_difclk #(
	parameter addr_width_a  = 8,
	parameter data_width_a  = 8,
	parameter addr_width_b  = 8,
	parameter data_width_b  = 8,
	parameter mem_init_file = " "    // not supported (mb128.sv gives none)
) (
	input                     clock0,
	input  [addr_width_a-1:0] address_a,
	input  [data_width_a-1:0] data_a,
	input                     wren_a,
	output [data_width_a-1:0] q_a,

	input                     clock1,
	input  [addr_width_b-1:0] address_b,
	input  [data_width_b-1:0] data_b,
	input                     wren_b,
	output [data_width_b-1:0] q_b
);

localparam BANKS = data_width_b / data_width_a;   // 16 for mb128.sv
localparam SEL   = addr_width_a - addr_width_b;   // log2(BANKS): 4

reg  [SEL-1:0]          sel_q;
wire [data_width_a-1:0] bank_q [0:BANKS-1];

always @(posedge clock0) sel_q <= address_a[SEL-1:0];
assign q_a = bank_q[sel_q];

genvar i;
generate
	for (i = 0; i < BANKS; i = i + 1) begin : bank
		(* ram_style = "block" *) reg [data_width_a-1:0] mem [0:(1 << addr_width_b) - 1];
		reg [data_width_a-1:0] qa, qb;
		integer k;
		initial for (k = 0; k < (1 << addr_width_b); k = k + 1) mem[k] = {data_width_a{1'b0}};
		always @(posedge clock0) begin
			if (wren_a && address_a[SEL-1:0] == i)
				mem[address_a[addr_width_a-1:SEL]] <= data_a;
			qa <= mem[address_a[addr_width_a-1:SEL]];
		end
		always @(posedge clock1) begin
			if (wren_b)
				mem[address_b] <= data_b[i*data_width_a +: data_width_a];
			qb <= mem[address_b];
		end
		assign bank_q[i] = qa;
		assign q_b[i*data_width_a +: data_width_a] = qb;
	end
endgenerate

endmodule
