// tb_sdram.sv: unit test of the PC Engine core's SDRAM controller (TurboGrafx16_MiSTer rtl/sdram.v,
// MEGA65 version) against sdr_sdram_model.sv (IS42S16320F-6, with its own protocol and pin timing
// checks; copied from MSX-MEGA65 CORE/sim).
//
// Clocks as in the core: clk 85.909 MHz (T = 11.640 ns, the core's clk_ram), clk_sys = clk / 2
// (rising edges aligned), clk_dq = clk 270 degrees later (the read data pad registers, DQ_CLK = 1).
// The chip gets clk delayed by the phase (the MEGA65 forwards CLKOUT2 through an ODDR) plus the
// clock output path; commands and write data reach it after the output path, read data comes
// back after the input path:
//   +phase=<deg>     clock phase (default 200.455, as clk.vhd)
//   +t_out=<ns>      IOB flop -> chip pin: commands, address, DQM, write data (default 3.5)
//   +t_clk_out=<ns>  ODDR -> chip pin: the clock (default 3.5)
//   +t_in=<ns>       chip pin -> IOB input flop: read data (default 1.0)
//   +t_su_in=<ns> +t_h_in=<ns>  read data must be stable that long around the capture edge
//                    (default 0.3 / 0.3)
// The CPU: the bus timing of the HuC6280 (HUC6280.vhd: CPU_CLK_CNT, CPU_CE, CPU_RDY, WAIT_N =
// ROM_RDY and not CPU_PAUSE_EN; pce_top.vhd: clkref = CPU_CLKEN, the CE of the cycle one clk_sys
// later): a cycle every 6 (7.16 MHz) or 24 (1.79 MHz) clk_sys, speed changes, VDC stalls (CPU_RDY
// low: the cycles go on inside, but without CE and clkref), pauses (WAIT_N low), resets. A cycle
// is a ROM read (rd = ROM_RD and clkref), a byte write as the CD RAM does (we), or has no SDRAM
// access. The CPU takes the read data at the start of its next cycle from rom_do: dout taken into
// clk_sys on every edge, as HUC6280.vhd does with its CPU_DI register (pce_core.sv gives dout to
// ROM_DO directly, as upstream: one more clk_sys register there gives the CPU the data of the read
// before, which the whole-core bench caught).
// Downloads (the CPU in reset, as in the core): words with the we_req / we_ack toggle, back to
// back (the next word on the clk_sys edge that sees the ack) or with gaps.
// Checks: every read against a reference memory and never X; the chip model (protocol, timing,
// power-up); the read data stable at the pad register's capture edge; no DQ contention; every
// refresh gap below 7.8125 us (the model allows 9 times that); the CPU never waits for its own
// read (rd_rdy low at a WAIT_N check during a CPU slot); an own slot (after the hold) starts only
// when the CPU has made no cycle for 64 clk or is in reset; no clkref edge lost (ref_lost); every
// download word acknowledged within 2000 clk.
// Directed: the address lines (walking 1 / walking 0 over the 24 word address bits, both bytes),
// and the race of a CPU cycle with the start of an own slot: the CPU, paused, is released so that
// it takes WAIT_N on the clk edge t0 + off (off = -4 .. +2), t0 = the edge where the hold for an
// overdue refresh starts.
//   +run_us=<n> (default 3000: the random traffic, in 3 rounds)  +seed=<n> (run_sdram.sh passes it
//   to xsim --sv_seed)  +race_n=<n> (default 6 per offset)  +debug_us=<n> (every command and CPU
//   access for n us after the controller is ready)
// xsim traps avoided here: no wait on a queue method (it never wakes up), no fork from an always
// block or a forever loop (the threads are never freed), no $urandom(seed), no variable with an
// initializer declared in an always block (it would be automatic).
//
// done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3

`timescale 1ns / 1ps

module tb_sdram;

localparam real T = 11.640;            // clk

// ------------------------------------------------------------------ options
real phase_deg = 200.455, t_out = 3.5, t_clk_out = 3.5, t_in = 1.0, t_su_in = 0.3, t_h_in = 0.3;
int  run_us = 3000, seed = 1, race_n = 6;
real debug_us = 0.0;
bit  cfg_done = 0, ready_seen = 0;
realtime t_rdy = 0.0;

int errors = 0;
function automatic void fail(input string msg);
    errors++;
    if (errors <= 40) $display("%0.3f ns: tb_sdram: ERROR %s", $realtime, msg);
    if (errors == 40) $display("tb_sdram: (further errors are only counted)");
endfunction

// ------------------------------------------------------------------ clocks
logic clk = 1'b0, clk_sys = 1'b0, clk_dq = 1'b0;
initial forever #(T / 2.0) clk = ~clk;
initial begin
    #(T / 2.0);
    forever begin
        clk_sys = ~clk_sys;
        #(T);
    end
end
always @(clk) clk_dq <= #(0.75 * T) clk;
// the number of the clk edge (read on an edge: that edge; even: a clk_sys edge too)
longint n_clk = 0;
always @(posedge clk) n_clk <= n_clk + 1;

logic init = 1'b1;
initial begin
    repeat (8) @(posedge clk);
    init <= 1'b0;
end

// ------------------------------------------------------------------ controller
wire  [15:0] dq_fpga, dq_chip;
wire  [12:0] A;
wire   [1:0] BA;
wire         nCS, nRAS, nCAS, nWE, DQML, DQMH, CKE;
wire         rd, we, rd_rdy, we_ack;
wire  [24:0] raddr, waddr;
wire  [15:0] din;
wire   [7:0] dout;
logic        clkref = 1'b0, we_req = 1'b0;

sdram #(.CLK_DDIO(0), .DQ_CLK(1)) u_ctrl (
    .SDRAM_DQ(dq_fpga), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
    .SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CLK(),
    .SDRAM_CKE(CKE),
    .init(init), .clk(clk), .clk_dq(clk_dq), .clkref(clkref),
    .raddr(raddr), .rd(rd), .rd_rdy(rd_rdy), .dout(dout),
    .waddr(waddr), .din(din), .we(we), .we_req(we_req), .we_ack(we_ack)
);

// ------------------------------------------------------------------ board: delays, the chip
logic clk_chip = 1'b0;
always @(clk) clk_chip <= #(phase_deg / 360.0 * T + t_clk_out) clk;

logic [21:0] pins_chip;
always @(CKE, nCS, nRAS, nCAS, nWE, BA, A, DQML, DQMH)
    pins_chip <= #(t_out) {CKE, nCS, nRAS, nCAS, nWE, BA, A, DQML, DQMH};

wire [15:0] fpga_drv;
for (genvar i = 0; i < 16; i++) begin : g_drv
    assign fpga_drv[i] = u_ctrl.dq_oe[i] ? u_ctrl.dq_out[i] : 1'bz;
end
logic [15:0] fpga_at_chip = 16'hzzzz, chip_at_fpga = 16'hzzzz;
always @(fpga_drv) fpga_at_chip <= #(t_out) fpga_drv;
always @(u_chip.dq_drv) chip_at_fpga <= #(t_in) u_chip.dq_drv;
assign dq_chip = fpga_at_chip;
assign dq_fpga = chip_at_fpga;

sdr_sdram_model u_chip (
    .clk(clk_chip), .cke(pins_chip[21]), .cs_n(pins_chip[20]), .ras_n(pins_chip[19]),
    .cas_n(pins_chip[18]), .we_n(pins_chip[17]), .ba(pins_chip[16:15]), .a(pins_chip[14:2]),
    .dqml(pins_chip[1]), .dqmh(pins_chip[0]), .dq(dq_chip)
);

// bus contention: the FPGA and the chip drive a DQ pin at the same time
int n_contention = 0;
always @(fpga_at_chip, u_chip.dq_drv)
    for (int i = 0; i < 16; i++)
        if (fpga_at_chip[i] !== 1'bz && u_chip.dq_drv[i] !== 1'bz) begin
            n_contention++;
            if (n_contention <= 5) fail($sformatf("DQ%0d driven by the FPGA and the chip at once", i));
            break;
        end

// read data at the FPGA: stable and known around the capture edge, the clk_dq edge before the 3rd
// clk edge after the READ edge (no fork: threads forked from an always block are never freed in
// xsim)
realtime dq_fpga_chg = 0.0, hold_until = -1.0;
int      n_capture = 0;
bit [3:0] rd_launch = 4'b0;
always @(dq_fpga) begin
    if ($realtime < hold_until)
        fail($sformatf("read data at the FPGA changed %.3f ns after the capture edge (hold %.1f)",
                       $realtime - (hold_until - t_h_in), t_h_in));
    dq_fpga_chg = $realtime;
end
always @(posedge clk) begin
    #0.1;
    rd_launch = {rd_launch[2:0], nCS === 1'b0 && {nRAS, nCAS, nWE} === 3'b101};
end
always @(posedge clk_dq) if (rd_launch[2]) begin
    realtime te;
    te = $realtime;
    n_capture++;
    hold_until = te + t_h_in;
    if (dq_fpga_chg > te - t_su_in || $isunknown(dq_fpga))
        fail($sformatf("read data at the FPGA not stable %.1f ns before the capture edge %.3f (%04x, last change %.3f)",
                       t_su_in, te, dq_fpga, dq_fpga_chg));
end

// refresh: every gap below 7.8125 us (the controller: at most 612 clk = 7.12 us)
realtime last_ref = -1.0, max_ref_gap = 0.0;
int      n_ref = 0;
always @(posedge clk) begin
    #0.1;
    if (nCS === 1'b0 && {nRAS, nCAS, nWE} === 3'b001) begin
        if (ready_seen && last_ref >= 0.0) begin
            if ($realtime - last_ref > max_ref_gap) max_ref_gap = $realtime - last_ref;
            if ($realtime - last_ref > 7812.5)
                fail($sformatf("refresh gap %.1f ns (8192 in 64 ms: at most 7812.5)", $realtime - last_ref));
        end
        last_ref = $realtime;
        n_ref++;
    end
    if (ready_seen && $realtime < t_rdy + debug_us * 1000.0 && nCS === 1'b0 && {nRAS, nCAS, nWE} !== 3'b111)
        $display("%0.3f ns: cmd %b%b%b ba %0d a %04x dqm %b%b oe %04x q %0d", $realtime - 0.1, nRAS, nCAS,
                 nWE, BA, A, DQMH, DQML, u_ctrl.dq_oe, u_ctrl.q);
end

// ------------------------------------------------------------------ reference memory
logic [7:0] ref_mem [int];
int         rom_list [$];            // byte addresses of downloaded words (both bytes)

function automatic logic [7:0] expect_byte(input logic [24:0] a);
    return ref_mem.exists(int'(a)) ? ref_mem[int'(a)] : 8'hxx;
endfunction

// RAM area of the byte writes: the CD RAM and the Super CD RAM as pce_core.sv maps them (CD1:
// {001, cd_ram_a}, 600000h-63FFFFh, bank 0 with the HuCard; P2: an area at 16 MB); 64 hot
// addresses, the other byte of their word
localparam logic [24:0] RAM_LO = 25'h0600000, RAM_SZ = 25'h0040000;
logic [24:0] ram_pool [64];
function automatic logic [24:0] pick_ram();
    int r, i;
    r = $urandom_range(0, 99);
    i = $urandom_range(0, 63);
    if (r < 8) ram_pool[i] = RAM_LO + 25'($urandom % RAM_SZ);
    if (r < 85) return ram_pool[i];
    return ram_pool[i] ^ 25'd1;
endfunction

// ------------------------------------------------------------------ the CPU (clk_sys)
typedef struct { bit rd; bit wr; logic [24:0] a; logic [7:0] d; } acc_t;
acc_t        cpu_q [$];              // directed accesses (one per cycle, before random ones)
bit          cpu_random = 0;         // random accesses when cpu_q is empty (else idle cycles)
bit          stall_on = 0;           // VDC stalls
bit          speed_on = 0;           // speed changes
logic        rst_n = 1'b0;           // the core's reset (also during a download)
logic        pause = 1'b0;           // CPU_PAUSE_EN
logic        cs = 1'b0;              // CPU_CS: 1 = 7.16 MHz (6 clk_sys per cycle), 0 = 1.79 MHz (24)
bit          cs_req = 0;             // the speed the program switches to (CSH / CSL: taken at S1)
logic  [4:0] cnt = '0;               // CPU_CLK_CNT (5 bits, as HUC6280.vhd)
logic        cpu_ce = 1'b0, cpu_rdy = 1'b1;
logic        rom_rd = 1'b0, ram_wr = 1'b0;
logic [24:0] cpu_a = '0;
logic  [7:0] cpu_d = '0;
logic  [7:0] rom_do = 8'hFF;         // HUC6280.vhd CPU_DI: dout taken into clk_sys
// the download (pce_core.sv: romwr_a / romwr_d / rom_wr)
bit          dl_on = 0;
logic [24:0] dl_a = '0;
logic [15:0] dl_d = '0;

assign rd    = rom_rd & clkref;
assign we    = ram_wr & clkref;
assign raddr = cpu_a;
assign waddr = dl_on ? dl_a : cpu_a;
assign din   = dl_on ? dl_d : {cpu_d, cpu_d};

// the cycle in progress
bit          cur_rd = 0;
logic [24:0] cur_a;
logic  [7:0] cur_e;
longint      last_s1 = -100000;      // clk edge of the last CPU cycle start (S1)
int          n_cyc = 0, n_rd = 0, n_rd_chk = 0, n_wr = 0, n_speed = 0, n_dir = 0;
int          n_wait_pause = 0, n_wait_rd = 0, wait_run = 0, wait_max = 0;
int          stall_left = 0, n_stall = 0, n_stall_long = 0;
bit          s1, chk, wait_n;
acc_t        x;

function automatic logic next_rdy();
    if (stall_left > 0) begin
        stall_left--;
        return 1'b0;
    end
    if (stall_on && $urandom_range(0, 999) < 30) begin
        n_stall++;
        stall_left = ($urandom_range(0, 99) < 75) ? $urandom_range(0, 2) : $urandom_range(3, 60);
        if (stall_left >= 9) n_stall_long++;
        return 1'b0;
    end
    return 1'b1;
endfunction

function automatic acc_t next_access();
    acc_t y;
    int   r;
    y = '{0, 0, '0, '0};
    if (cpu_q.size() > 0) begin
        y = cpu_q.pop_front();
        n_dir++;
        return y;
    end
    if (!cpu_random) return y;
    r = $urandom_range(0, 99);
    if (r < 55 && rom_list.size() > 0) begin
        y.rd = 1;
        y.a  = 25'(rom_list[$urandom_range(0, rom_list.size() - 1)]);
    end else if (r < 60) begin
        y.rd = 1;
        y.a  = 25'($urandom % 25'h0400000);
    end else if (r < 68) begin
        y.wr = 1;
        y.a  = pick_ram();
        y.d  = 8'($urandom);
    end else if (r < 80) begin
        y.rd = 1;
        y.a  = pick_ram();
    end
    return y;
endfunction

always @(posedge clk_sys) begin
    // the values before this edge
    s1     = cpu_ce && cpu_rdy && rst_n;       // CE: the CPU takes DI and starts the next cycle
    chk    = (cnt == 5 && cs) || (cnt == 23 && !cs);
    wait_n = rd_rdy && !pause;
    clkref <= cpu_ce && cpu_rdy;              // CPU_CLKEN <= CPU_CE (the HuC6280's CE output)
    rom_do <= dout;
    if (!rst_n) begin
        cnt     <= 0;
        cpu_ce  <= 1'b0;
        cpu_rdy <= 1'b1;
        cs      <= 1'b0;
        rom_rd  <= 1'b0;
        ram_wr  <= 1'b0;
        cur_rd  = 0;
        wait_run = 0;
    end else begin
        cpu_ce <= 1'b0;
        if (chk) begin
            if (wait_n) begin
                cnt    <= 0;
                cpu_ce <= 1'b1;
                wait_run = 0;
            end else if (pause) n_wait_pause++;
            else begin
                n_wait_rd++;
                wait_run++;
                if (wait_run > wait_max) wait_max = wait_run;
                if (u_ctrl.cpu_slot && u_ctrl.hold == 3'd0)
                    fail($sformatf("the CPU waits for its own read (rd_rdy low in a CPU slot, q %0d)", u_ctrl.q));
            end
        end else cnt <= cnt + 1;
        if (cpu_ce) cpu_rdy <= next_rdy();      // CPU_RDY <= RDY (the VDC) at CPU_CE
        if (s1) begin
            n_cyc++;
            last_s1 = n_clk;
            if (cur_rd) begin
                n_rd_chk++;
                if ($isunknown(rom_do))
                    fail($sformatf("CPU read %07x: %02x", cur_a, rom_do));
                else if (!$isunknown(cur_e) && rom_do !== cur_e)
                    fail($sformatf("CPU read %07x: %02x, expected %02x", cur_a, rom_do, cur_e));
            end
            x = next_access();
            cur_rd = x.rd;
            cur_a  = x.a;
            cur_e  = x.rd ? expect_byte(x.a) : 8'hxx;
            if (x.rd) n_rd++;
            if (x.wr) begin
                n_wr++;
                ref_mem[int'(x.a)] = x.d;
            end
            rom_rd <= x.rd;
            ram_wr <= x.wr;
            if (x.rd || x.wr) cpu_a <= x.a;
            cpu_d  <= x.d;
            // mostly 7.16 MHz, as the games run (1.79 MHz for 50 cycles on average)
            if (speed_on && $urandom_range(0, 999) < (cs_req ? 2 : 20)) cs_req = ~cs_req;
            if (cs != cs_req) begin
                cs <= cs_req;
                n_speed++;
            end
            if (ready_seen && $realtime < t_rdy + debug_us * 1000.0)
                $display("%0.3f ns: CPU cycle: %s %07x", $realtime, x.rd ? "read" : (x.wr ? "write" : "idle"), x.a);
        end
    end
end

// pauses (CPU_PAUSE_EN) while the random traffic runs
bit pause_on = 0;
int n_pause = 0;
initial begin
    wait (cfg_done);
    forever begin
        #(real'($urandom_range(100, 400)) * 1000.0);
        if (pause_on) begin
            @(posedge clk_sys);
            if (!pause_on) continue;
            pause <= 1'b1;
            n_pause++;
            #(real'($urandom_range(2, 30)) * 1000.0);
            @(posedge clk_sys);
            if (pause_on) pause <= 1'b0;
        end
    end
end

// ------------------------------------------------------------------ the controller's slots
// (white box: hold, slot start; the names of rtl/sdram.v)
int     n_own = 0, n_race = 0;
int     race_at [1:4] = '{0, 0, 0, 0};
longint t0_seen = -1;                // the edge where the last hold started
always @(posedge clk) if (u_ctrl.ready && !init) begin
    if (u_ctrl.hold == 3'd0 && u_ctrl.q == 4'd15 && !(u_ctrl.ref_edge && u_ctrl.slot_open) &&
        (u_ctrl.wr_pend || u_ctrl.rfsh_cnt >= 10'd600))
        t0_seen = n_clk;
    if (u_ctrl.hold != 3'd0 && u_ctrl.ref_edge && u_ctrl.slot_open) begin
        n_race++;
        race_at[u_ctrl.hold]++;
    end
    if (u_ctrl.hold == 3'd4 && !(u_ctrl.ref_edge && u_ctrl.slot_open)) begin
        n_own++;
        if (rst_n && n_clk - last_s1 < 64)
            fail($sformatf("own slot while the CPU runs (its last cycle %0d clk ago)", n_clk - last_s1));
    end
end

// ------------------------------------------------------------------ downloads (clk_sys)
int     n_dl = 0, dl_lat_max = 0;
longint dl_lat_sum = 0;

task automatic dl_word(input logic [24:0] a, input logic [15:0] d, input int gap);
    int lat;
    repeat (gap) @(posedge clk_sys);
    dl_a   <= {a[24:1], 1'b0};
    dl_d   <= d;
    we_req <= ~we_req;
    ref_mem[int'({a[24:1], 1'b0})] = d[7:0];
    ref_mem[int'({a[24:1], 1'b1})] = d[15:8];
    lat = 0;
    do begin
        @(posedge clk_sys);
        lat++;
    end while (we_ack !== we_req && lat < 1000);
    if (lat >= 1000) fail($sformatf("download word %07x: no we_ack in 2000 clk", a));
    n_dl++;
    dl_lat_sum += lat;
    if (lat > dl_lat_max) dl_lat_max = lat;
endtask

task automatic core_reset(input bit on);
    @(posedge clk_sys);
    rst_n <= !on;
    if (on) repeat (40) @(posedge clk_sys);   // the CPU stopped for 64 clk and more
endtask

// an image of n_words random words at base (bytes), gap: 0 = back to back, else random 0 .. gap
task automatic dl_image(input logic [24:0] base, input int n_words, input int gap, output real clk_per_word);
    longint e0;
    dl_on = 1;
    @(posedge clk_sys);
    e0 = n_clk;
    for (int i = 0; i < n_words; i++) begin
        logic [24:0] a;
        a = base + 25'(2 * i);
        dl_word(a, 16'($urandom), gap ? $urandom_range(0, gap) : 0);
        rom_list.push_back(int'(a));
        rom_list.push_back(int'(a) + 1);
    end
    clk_per_word = real'(n_clk - e0) / n_words;
    @(posedge clk_sys);
    dl_on = 0;
endtask

// ------------------------------------------------------------------ the race test
// The CPU waits (paused) at its WAIT_N check with no SDRAM traffic: the refresh becomes overdue
// at the edge t0 = (edge of the post-edge rfsh_cnt c) + 601 - c. The CPU is released (pause low
// on the clk_sys edge X - 2) to take WAIT_N on the clk_sys edge X = t0 + off, then reads a known
// ROM byte. off -4: its clkref edge before the hold; -3: at t0; -2 .. 0: in the hold (aborts
// it); +1, +2: the CPU sees rd_rdy low and waits for the own slot.
int race_done [-4:2];
task automatic race_test();
    for (int off = -4; off <= 2; off++) begin
        race_done[off] = 0;
        for (int rep = 0; rep < race_n; rep++) begin
            longint t0, xe;
            int     c, tries;
            @(posedge clk_sys);
            pause <= 1'b1;
            repeat (60) @(posedge clk_sys);
            tries = 0;
            t0 = -1;
            while (t0 < 0 && tries < 4000) begin
                @(posedge clk_sys);
                #0.1;
                c = int'(u_ctrl.rfsh_cnt);
                if (c < 560 && u_ctrl.q == 4'd15 && u_ctrl.hold == 3'd0) begin
                    t0 = n_clk + 600 - c;              // n_clk now: the edge just passed + 1
                    if (((t0 + off) % 2) != 0) begin   // X must be a clk_sys edge: the next overdue
                        t0 = -1;                       // refresh has the other parity (613 clk)
                        repeat (40) @(posedge clk_sys);
                        while (u_ctrl.rfsh_cnt >= 10'd40) @(posedge clk_sys);
                    end
                end
                tries++;
            end
            if (t0 < 0) begin
                fail($sformatf("race test %0d: no overdue refresh found", off));
                continue;
            end
            xe = t0 + off;
            cpu_q.push_back('{1, 0, 25'(rom_list[$urandom_range(0, rom_list.size() - 1)]), 8'h00});
            do @(posedge clk_sys); while (n_clk < xe - 2);
            if (n_clk != xe - 2) fail($sformatf("race test %0d: missed the release edge", off));
            pause <= 1'b0;
            repeat (30) @(posedge clk_sys);
            if (t0_seen != t0 && off > -3)
                fail($sformatf("race test %0d: the hold started at edge %0d, expected %0d", off, t0_seen, t0));
            if (cpu_q.size() != 0) fail($sformatf("race test %0d: the CPU did not run (t0 %0d, release %0d, now %0d, pause %b cnt %0d cs %b cpu_ce %b cpu_rdy %b rst_n %b rd_rdy %b hold %0d q %0d)",
                                                  off, t0, xe - 2, n_clk, pause, cnt, cs, cpu_ce, cpu_rdy, rst_n, rd_rdy, u_ctrl.hold, u_ctrl.q));
            race_done[off]++;
        end
    end
endtask

// a fault that stops the test (no ready, a CPU that never runs): FAIL after run_us + 10 ms
initial begin
    wait (cfg_done);
    #((real'(run_us) + 10000.0) * 1000.0);
    fail("timeout");
    $display("tb_sdram: %0d errors, %0d chip model errors", errors, u_chip.errors);
    $display("tb_sdram: FAIL");
    $finish;
end

// ------------------------------------------------------------------ main
initial begin
    int     pa, e_dir, n_rounds;
    real    cpw;
    longint k;
    pa = $value$plusargs("phase=%f", phase_deg);
    pa = $value$plusargs("t_out=%f", t_out);
    pa = $value$plusargs("t_clk_out=%f", t_clk_out);
    pa = $value$plusargs("t_in=%f", t_in);
    pa = $value$plusargs("t_su_in=%f", t_su_in);
    pa = $value$plusargs("t_h_in=%f", t_h_in);
    pa = $value$plusargs("run_us=%d", run_us);
    pa = $value$plusargs("seed=%d", seed);
    pa = $value$plusargs("race_n=%d", race_n);
    pa = $value$plusargs("debug_us=%f", debug_us);
    for (int i = 0; i < 64; i++) ram_pool[i] = RAM_LO + 25'($urandom % RAM_SZ);
    $display("tb_sdram: clock phase %.1f deg, t_out %.2f, t_clk_out %.2f, t_in %.2f ns, seed %0d",
             phase_deg, t_out, t_clk_out, t_in, seed);
    cfg_done = 1;

    wait (init == 1'b0);
    while (u_ctrl.ready !== 1'b1) @(posedge clk);
    t_rdy = $realtime;
    ready_seen = 1;
    $display("tb_sdram: controller ready after %.1f us", t_rdy / 1000.0);

    // round 0, in reset: walking 1 / walking 0 over the word address bits 1 .. 24, an image of
    // 16 KB back to back; then the CPU reads the walking words (7.16 MHz, no stalls)
    dl_on = 1;
    @(posedge clk_sys);
    dl_word(25'h0000000, 16'hA55A, 0);
    dl_word(25'h1FFFFFE, 16'h5AA5, 0);
    for (int i = 1; i < 25; i++) begin
        dl_word(25'(1) << i, 16'({8'(8'h40 + i), 8'(8'hC0 + i)}), 0);
        dl_word(25'h1FFFFFE ^ (25'(1) << i), 16'({8'(8'h80 + i), 8'(8'h10 + i)}), 0);
    end
    dl_on = 0;
    dl_image(25'h0030000, 8192, 0, cpw);
    $display("tb_sdram: download back to back: %.2f clk per word (%.1f MB/s)", cpw, 2.0 / (cpw * T * 1.0e-3));
    core_reset(0);
    cpu_q.push_back('{1, 0, 25'h0000000, 8'h00});
    cpu_q.push_back('{1, 0, 25'h0000001, 8'h00});
    cpu_q.push_back('{1, 0, 25'h1FFFFFE, 8'h00});
    cpu_q.push_back('{1, 0, 25'h1FFFFFF, 8'h00});
    for (int i = 1; i < 25; i++)
        for (int b = 0; b < 2; b++) begin
            cpu_q.push_back('{1, 0, (25'(1) << i) | 25'(b), 8'h00});
            cpu_q.push_back('{1, 0, (25'h1FFFFFE ^ (25'(1) << i)) | 25'(b), 8'h00});
        end
    cs_req = 1;
    while (cpu_q.size() != 0) @(posedge clk_sys);   // xsim: no wait on queue methods
    repeat (60) @(posedge clk_sys);
    e_dir = errors;
    $display("tb_sdram: address lines (walking 1 / walking 0, 100 bytes): %0d errors", e_dir);

    // random traffic in 3 rounds; before rounds 1 and 2 a reset with a download (random gaps)
    n_rounds = 3;
    for (int r = 0; r < n_rounds; r++) begin
        if (r > 0) begin
            core_reset(1);
            dl_image(25'(2 * $urandom_range(0, 25'h1F0000)), 4096 * r, 6, cpw);
            core_reset(0);
        end
        @(posedge clk_sys);
        pause <= 1'b0;
        cs_req = 1;
        cpu_random = 1; stall_on = 1; speed_on = 1; pause_on = 1;
        #(real'(run_us) * 1000.0 / n_rounds);
        cpu_random = 0; stall_on = 0; speed_on = 0; pause_on = 0;
        @(posedge clk_sys);
        pause <= 1'b0;
        repeat (400) @(posedge clk_sys);   // stalls end, the last read is taken
        $display("tb_sdram: round %0d done: %0d CPU cycles so far (rst_n %b pause %b cs %b cnt %0d cpu_rdy %b stall_left %0d rd_rdy %b)",
                 r, n_cyc, rst_n, pause, cs, cnt, cpu_rdy, stall_left, rd_rdy);
    end

    // the race of a CPU cycle with the start of an own slot (7.16 MHz, no stalls)
    cs_req = 1;
    repeat (60) @(posedge clk_sys);
    race_test();
    @(posedge clk_sys);
    pause <= 1'b0;
    repeat (100) @(posedge clk_sys);

    $display("tb_sdram: CPU %0d cycles, %0d reads (%0d checked), %0d byte writes, %0d directed; %0d speed changes",
             n_cyc, n_rd, n_rd_chk, n_wr, n_dir, n_speed);
    $display("tb_sdram: CPU %0d VDC stalls (%0d of 9 cycles and more), %0d pauses; waits: %0d clk_sys paused, %0d clk_sys for rd_rdy (longest %0d)",
             n_stall, n_stall_long, n_pause, n_wait_pause, n_wait_rd, wait_max);
    $display("tb_sdram: downloads: %0d words, ack latency average %.1f clk_sys, longest %0d",
             n_dl, n_dl ? real'(dl_lat_sum) / n_dl : 0.0, dl_lat_max);
    $display("tb_sdram: %0d own slots; holds ended by a CPU cycle: %0d (at t0+1: %0d, +2: %0d, +3: %0d, +4: %0d); clkref edges lost: %0d",
             n_own, n_race, race_at[1], race_at[2], race_at[3], race_at[4], u_ctrl.ref_lost);
    $display("tb_sdram: race test runs per offset -4 .. +2: %0d %0d %0d %0d %0d %0d %0d", race_done[-4],
             race_done[-3], race_done[-2], race_done[-1], race_done[0], race_done[1], race_done[2]);
    $display("tb_sdram: %0d refreshes, longest gap %.1f ns; %0d reads captured, %0d DQ contentions",
             n_ref, max_ref_gap, n_capture, n_contention);
    if (u_ctrl.ref_lost != 0) fail($sformatf("%0d clkref edges lost", u_ctrl.ref_lost));
    if (race_at[1] == 0 || race_at[2] == 0 || race_at[3] == 0)
        fail("race test: a hold was not ended by a CPU cycle at each of t0+1 .. t0+3");
    u_chip.report();
    $display("tb_sdram: %0d errors, %0d chip model errors", errors, u_chip.errors);
    $display("tb_sdram: %s", (errors == 0 && u_chip.errors == 0) ? "PASS" : "FAIL");
    $finish;
end

endmodule
