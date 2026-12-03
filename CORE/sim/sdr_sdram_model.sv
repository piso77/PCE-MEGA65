// sdr_sdram_model.sv: behavioural model and protocol checker of the MEGA65's SDR SDRAM
// (ISSI IS42S16320F-6: 32M x 16, 4 banks, 8192 rows, 1024 columns), for xsim only.
//
// Written for MSX-MEGA65 P2 from the ISSI datasheet IS42/45R86400F/16320F,
// IS42/45S86400F/16320F Rev. B (11/13/2015), page 17 (AC characteristics, -6 grade).
// It knows nothing about the controller it checks.
//
// Storage: the full 64 MB, sparse (associative array). A read of a word that was never written
// returns a fixed pattern of its address (like the random content of a real chip, but
// repeatable), or X with +sdram_x_uninit.
//
// Pin timing, in ns of simulation time: the inputs are checked against the chip's clock pin
// (setup tCMS / tAS / tDS, hold tCMH / tAH / tDH), and read data is driven like the chip does:
// X from tLZ (0) after the edge CL-1 until tAC, the word from tAC until tOH after the edge CL,
// then X until tHZ, then Z. So a controller that samples outside the window reads X.
//
// Protocol checks (each violation is an error, counted in `errors`): the power-up sequence
// (100 us, PRECHARGE ALL, 2 AUTO REFRESH, LOAD MODE), tMRD, tRCD, tRAS (also for an auto
// precharge, which starts "at the earliest valid stage": for a read one clk before the last
// data, for a write tDPL after the data), tRP, tRC, tRRD, tDPL, commands to banks in the wrong
// state, refresh with an open bank, and the refresh rate (8192 per 64 ms: no gap longer than
// 9 x 7.8125 us, JEDEC allows postponing 8).
//
// done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3

`timescale 1ns / 1ps

module sdr_sdram_model #(
    parameter real tAC  = 6.0,      // CL2 (tAC3 = 5.4)
    parameter real tOH  = 2.5,
    parameter real tHZ  = 6.0,      // CL2
    parameter real tCMS = 1.5,      // command, address, CKE, DQM, data setup
    parameter real tCMH = 0.8,      // ... hold
    parameter real tRCD = 18.0,
    parameter real tRP  = 18.0,
    parameter real tRAS = 42.0,
    parameter real tRC  = 60.0,
    parameter real tRRD = 12.0,
    parameter real tDPL = 12.0,
    parameter real tMRD = 12.0,
    parameter real tCK2 = 10.0,     // minimum clock period with CL2
    parameter real tINIT = 100000.0,  // 100 us after power-up before the first command
    parameter real tREFI = 7812.5,    // 64 ms / 8192
    parameter      NAME  = "sdram"
) (
    input              clk,
    input              cke,
    input              cs_n,
    input              ras_n,
    input              cas_n,
    input              we_n,
    input        [1:0] ba,
    input       [12:0] a,
    input              dqml,
    input              dqmh,
    inout       [15:0] dq
);

int errors = 0;
int n_act = 0, n_read = 0, n_write = 0, n_pre = 0, n_ref = 0;
bit quiet_ok = 0;                         // +sdram_quiet: no report per command class at the end
bit x_uninit = 0;

initial begin
    quiet_ok = $test$plusargs("sdram_quiet");
    x_uninit = $test$plusargs("sdram_x_uninit");
end

task automatic err(input string msg);
    errors++;
    if (errors <= 30) $display("%0.3f ns: %s: ERROR %s", $realtime, NAME, msg);
    if (errors == 30) $display("%0t ns: %s: (further errors are counted only)", $realtime, NAME);
endtask

// ------------------------------------------------------------------ storage
logic [15:0] mem [int];

function automatic logic [15:0] fill(input int w);
    return x_uninit ? 16'hxxxx : 16'(w * 32'h9E37 + (w >> 11) * 32'h85EB + 32'h5A3C);
endfunction

// ------------------------------------------------------------------ pin timing
realtime t_clk = -1.0e9, t_cmd_chg = -1.0e9, t_dq_chg = -1.0e9;
realtime t_clk_prev = -1.0e9;
logic [21:0] cmd_pins;                    // {cke, cs, ras, cas, we, ba[1:0], a[12:0], dqml, dqmh}
assign cmd_pins = {cke, cs_n, ras_n, cas_n, we_n, ba, a, dqml, dqmh};

always @(cmd_pins) begin
    t_cmd_chg = $realtime;
    if ($realtime - t_clk < tCMH && $realtime > tCMH && t_clk > 0)
        err($sformatf("command / address / DQM hold: change %.3f ns after the clock edge (tCMH %.1f)",
                      $realtime - t_clk, tCMH));
end

// data hold matters only while the controller drives the bus for a WRITE (checked at the edge)
logic [15:0] dq_in;
assign dq_in = dq;
logic        wr_edge_hold = 0;            // the last edge was a WRITE: dq must hold tDH
always @(dq_in) begin
    t_dq_chg = $realtime;
    if (wr_edge_hold && $realtime - t_clk < tCMH)
        err($sformatf("write data hold: DQ changed %.3f ns after the WRITE edge (tDH %.1f)",
                      $realtime - t_clk, tCMH));
end

// ------------------------------------------------------------------ state
typedef enum {B_IDLE, B_ACTIVE} bank_st_t;
bank_st_t    bank_st [4] = '{B_IDLE, B_IDLE, B_IDLE, B_IDLE};
logic [12:0] bank_row[4];
realtime     t_act [4] = '{-1.0e9, -1.0e9, -1.0e9, -1.0e9};  // last ACTIVE per bank
realtime     t_pre [4] = '{-1.0e9, -1.0e9, -1.0e9, -1.0e9};  // start of the last precharge per bank
realtime     t_wr  [4] = '{-1.0e9, -1.0e9, -1.0e9, -1.0e9};  // last write data per bank
realtime     t_act_any = -1.0e9, t_ref = -1.0e9, t_mrd = -1.0e9;
realtime     t_ref_first = -1.0e9, t_gap_max = 0.0;
// auto precharge pending: start time per bank (the bank stays "active" until then)
realtime     t_ap  [4] = '{-1.0, -1.0, -1.0, -1.0};
bit          ap_pending[4] = '{0, 0, 0, 0};

int          init_pre = 0, init_ref = 0;
bit          ref_late = 0;
bit          mode_set = 0;
int          cl = 2, bl = 1;
bit          wb_single = 1;
realtime     tck = 0.0;

// read pipeline: the word and its DQM for the edge CL after the READ
typedef struct { bit valid; int due; logic [15:0] d; logic [1:0] dqm; } rd_t;
rd_t         rd_q [$];
int          edge_n = 0;

// ------------------------------------------------------------------ data out
logic [15:0] dq_drv = 16'hzzzz;
assign dq = dq_drv;

// The bus in the clk period that starts at edge k (all delays are shorter than the period):
// the word due at edge k (cur) is held until tOH; the word due at edge k+1 (nxt) is unknown
// from tLZ = 0 (or from tOH after cur) and valid from tAC; without nxt the bus is unknown
// until tHZ, then Z. Bytes masked by DQM (read latency 2) stay Z.
function automatic logic [15:0] masked(input logic [15:0] d, input logic [1:0] m);
    return {m[1] ? 8'hzz : d[15:8], m[0] ? 8'hzz : d[7:0]};
endfunction


// ------------------------------------------------------------------ the clock edge
wire [3:0] cmd = {cs_n, ras_n, cas_n, we_n};
localparam [3:0] C_NOP = 4'b0111, C_ACT = 4'b0011, C_RD = 4'b0101, C_WR = 4'b0100,
                 C_BST = 4'b0110, C_PRE = 4'b0010, C_REF = 4'b0001, C_LMR = 4'b0000;

always @(posedge clk) begin
    realtime now;
    int      w;
    now = $realtime;
    edge_n++;
    if (t_clk > 0) tck = now - t_clk;
    t_clk_prev = t_clk;
    t_clk = now;
    wr_edge_hold = 0;

    // pin setup of what the chip samples now
    if (now - t_cmd_chg < tCMS && now > tCMS)
        err($sformatf("command / address / DQM setup: last change %.3f ns before the edge (tCMS %.1f)",
                      now - t_cmd_chg, tCMS));
    if (cl == 2 && tck > 0 && tck < tCK2 - 0.001 && mode_set)
        err($sformatf("clock period %.3f ns below tCK2 %.1f with CL2", tck, tCK2));

    // refresh: at most 9 x tREFI without one (8 postponed, JEDEC), checked every edge
    if (mode_set && !ref_late && now - t_ref > 9.0 * tREFI) begin   // t_ref: init refreshes too
        ref_late = 1;
        err($sformatf("no AUTO REFRESH for %.1f us (at most 9 x %.4f us)", (now - t_ref) / 1000.0, tREFI / 1000.0));
    end

    // auto precharges whose time has come
    for (int b = 0; b < 4; b++)
        if (ap_pending[b] && now >= t_ap[b] - 0.001) begin
            ap_pending[b] = 0;
            if (t_ap[b] - t_act[b] < tRAS - 0.001)
                err($sformatf("tRAS: auto precharge of bank %0d starts %.3f ns after ACTIVE (tRAS %.1f)",
                              b, t_ap[b] - t_act[b], tRAS));
            t_pre[b]   = t_ap[b];
            bank_st[b] = B_IDLE;
        end

    // the read pipeline: the word due at this edge and the one due at the next edge
    begin
        automatic bit          cur_v = 0, nxt_v = 0;
        automatic logic [15:0] cur_d = '0, nxt_d = '0;
        automatic logic  [1:0] cur_m = '0, nxt_m = '0;
        if (rd_q.size() > 0 && rd_q[0].due == edge_n) begin
            cur_v = 1; cur_d = rd_q[0].d; cur_m = rd_q[0].dqm;
            void'(rd_q.pop_front());
        end
        if (rd_q.size() > 0 && rd_q[0].due < edge_n) begin
            err("read pipeline out of order");
            void'(rd_q.pop_front());
        end
        if (rd_q.size() > 0 && rd_q[0].due == edge_n + 1) begin
            nxt_v = 1; nxt_d = rd_q[0].d; nxt_m = rd_q[0].dqm;
        end
        // delayed nonblocking assignments (transport): no thread per edge
        if (cur_v) begin
            if (nxt_v) begin
                dq_drv <= #(tOH) masked(16'hxxxx, nxt_m);
                dq_drv <= #(tAC) masked(nxt_d, nxt_m);
            end else begin
                dq_drv <= #(tOH) masked(16'hxxxx, cur_m);
                dq_drv <= #(tHZ) 16'hzzzz;
            end
        end else if (nxt_v) begin
            dq_drv <= masked(16'hxxxx, nxt_m);
            dq_drv <= #(tAC) masked(nxt_d, nxt_m);
        end
    end

    if (cke && !cs_n) begin
        case (cmd)
            C_NOP: ;
            C_ACT: begin
                n_act++;
                if (!mode_set) err("ACTIVE before the power-up sequence was complete");
                if (bank_st[ba] != B_IDLE) err($sformatf("ACTIVE to bank %0d, which is active", ba));
                if (now - t_pre[ba] < tRP - 0.001)
                    err($sformatf("tRP: ACTIVE to bank %0d %.3f ns after its precharge (tRP %.1f)", ba, now - t_pre[ba], tRP));
                if (now - t_act[ba] < tRC - 0.001)
                    err($sformatf("tRC: ACTIVE to bank %0d %.3f ns after its last ACTIVE (tRC %.1f)", ba, now - t_act[ba], tRC));
                if (now - t_act_any < tRRD - 0.001)
                    err($sformatf("tRRD: ACTIVE %.3f ns after the last ACTIVE (tRRD %.1f)", now - t_act_any, tRRD));
                if (now - t_ref < tRC - 0.001)
                    err($sformatf("tRC: ACTIVE %.3f ns after AUTO REFRESH (tRC %.1f)", now - t_ref, tRC));
                if (now - t_mrd < tMRD - 0.001)
                    err($sformatf("tMRD: ACTIVE %.3f ns after LOAD MODE", now - t_mrd));
                bank_st[ba]  = B_ACTIVE;
                bank_row[ba] = a;
                t_act[ba]    = now;
                t_act_any    = now;
            end
            C_RD, C_WR: begin
                bit is_wr;
                is_wr = (cmd == C_WR);
                if (bank_st[ba] != B_ACTIVE || ap_pending[ba])
                    err($sformatf("%s to bank %0d, which has no open row", is_wr ? "WRITE" : "READ", ba));
                if (now - t_act[ba] < tRCD - 0.001)
                    err($sformatf("tRCD: %s %.3f ns after ACTIVE (tRCD %.1f)", is_wr ? "WRITE" : "READ", now - t_act[ba], tRCD));
                w = {ba, bank_row[ba], a[9:0]};
                if (is_wr) begin
                    logic [15:0] old;
                    n_write++;
                    if (bl != 1 && !wb_single) err("write bursts are not modelled");
                    if (now - t_dq_chg < tCMS && now > tCMS)
                        err($sformatf("write data setup: DQ changed %.3f ns before the WRITE edge (tDS %.1f)", now - t_dq_chg, tCMS));
                    old = mem.exists(w) ? mem[w] : fill(w);
                    if (!dqmh) old[15:8] = dq_in[15:8];
                    if (!dqml) old[7:0]  = dq_in[7:0];
                    if ((!dqmh && $isunknown(dq_in[15:8])) || (!dqml && $isunknown(dq_in[7:0])))
                        err($sformatf("WRITE of X / Z data %04x (DQM %b%b)", dq_in, dqmh, dqml));
                    mem[w] = old;
                    t_wr[ba] = now;
                    wr_edge_hold = 1;
                    if (a[10]) begin              // auto precharge: tDPL after the data
                        ap_pending[ba] = 1;
                        t_ap[ba] = now + tDPL;
                    end
                end else begin
                    rd_t r;
                    n_read++;
                    if (bl != 1) err("read bursts other than 1 are not modelled");
                    r.valid = 1;
                    r.due  = edge_n + cl;
                    r.d     = mem.exists(w) ? mem[w] : fill(w);
                    r.dqm   = {dqmh, dqml};       // DQM read latency 2 = CL2: sampled with READ
                    rd_q.push_back(r);
                    if (a[10]) begin              // auto precharge one clk before the last data (tPQL -1, CL2)
                        ap_pending[ba] = 1;
                        t_ap[ba] = now + (cl - 1) * (tck > 0 ? tck : 11.64);
                    end
                end
            end
            C_PRE: begin
                n_pre++;
                for (int b = 0; b < 4; b++)
                    if (a[10] || b == ba) begin
                        if (bank_st[b] == B_ACTIVE) begin
                            if (now - t_act[b] < tRAS - 0.001)
                                err($sformatf("tRAS: PRECHARGE of bank %0d %.3f ns after ACTIVE (tRAS %.1f)", b, now - t_act[b], tRAS));
                            if (now - t_wr[b] < tDPL - 0.001)
                                err($sformatf("tDPL: PRECHARGE of bank %0d %.3f ns after write data (tDPL %.1f)", b, now - t_wr[b], tDPL));
                            if (ap_pending[b]) err($sformatf("PRECHARGE of bank %0d during its auto precharge", b));
                            bank_st[b] = B_IDLE;
                            t_pre[b]   = now;
                        end
                    end
                if (!mode_set && a[10]) init_pre++;
            end
            C_REF: begin
                n_ref++;
                for (int b = 0; b < 4; b++) begin
                    if (bank_st[b] != B_IDLE || ap_pending[b])
                        err($sformatf("AUTO REFRESH with bank %0d open", b));
                    if (now - t_pre[b] < tRP - 0.001)
                        err($sformatf("tRP: AUTO REFRESH %.3f ns after the precharge of bank %0d", now - t_pre[b], b));
                    if (now - t_act[b] < tRC - 0.001)
                        err($sformatf("tRC: AUTO REFRESH %.3f ns after ACTIVE of bank %0d", now - t_act[b], b));
                end
                if (now - t_ref < tRC - 0.001)
                    err($sformatf("tRC: AUTO REFRESH %.3f ns after the last one (tRC %.1f)", now - t_ref, tRC));
                if (mode_set) begin
                    if (t_ref > 0 && now - t_ref > t_gap_max) t_gap_max = now - t_ref;
                    if (t_ref_first < 0) t_ref_first = now;
                end else init_ref++;
                t_ref = now;
                ref_late = 0;
            end
            C_LMR: begin
                for (int b = 0; b < 4; b++)
                    if (bank_st[b] != B_IDLE) err("LOAD MODE with a bank open");
                if (now < tINIT) err($sformatf("LOAD MODE %.1f us after power-up (100 us)", now / 1000.0));
                if (!mode_set && (init_pre < 1 || init_ref < 2))
                    err($sformatf("LOAD MODE before PRECHARGE ALL + 2 AUTO REFRESH (%0d, %0d)", init_pre, init_ref));
                if (a[12:10] != 3'b000) err("LOAD MODE with A12..A10 set");
                case (a[2:0])
                    3'b000: bl = 1;  3'b001: bl = 2;  3'b010: bl = 4;  3'b011: bl = 8;
                    default: err($sformatf("LOAD MODE: burst length code %b", a[2:0]));
                endcase
                if (a[3]) err("LOAD MODE: interleaved bursts are not modelled");
                case (a[6:4])
                    3'd2: cl = 2;  3'd3: cl = 3;
                    default: err($sformatf("LOAD MODE: CAS latency code %0d", a[6:4]));
                endcase
                if (a[8:7] != 2'b00) err("LOAD MODE: operating mode not standard");
                wb_single = a[9];
                mode_set  = 1;
                t_mrd     = now;
            end
            C_BST: err("BURST TERMINATE is not modelled");
        endcase
        if (cmd != C_NOP && cmd != C_LMR && !mode_set && now < tINIT)
            err($sformatf("command %b %.1f us after power-up (100 us)", cmd, now / 1000.0));
    end
end

// end of the test: summary (the test bench calls report())
task automatic report();
    realtime span;
    span = t_ref - t_ref_first;
    $display("%s: %0d ACTIVE, %0d READ, %0d WRITE, %0d PRECHARGE, %0d AUTO REFRESH (CL%0d, BL%0d), %0d words used",
             NAME, n_act, n_read, n_write, n_pre, n_ref, cl, bl, mem.size());
    if (span > 0)
        $display("%s: refresh: longest gap %.2f us, average %.3f us (at most %.4f)", NAME, t_gap_max / 1000.0,
                 span / 1000.0 / (n_ref - init_ref - 1), tREFI / 1000.0);
    $display("%s: %0d protocol / timing errors", NAME, errors);
endtask

endmodule
