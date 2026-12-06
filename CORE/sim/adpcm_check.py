#!/usr/bin/env python3
"""adpcm_check.py: the verdict of the ADPCM test of tb_cd_sys.sv (PC Engine CD1 S3).

  adpcm_check.py <cue of the synthetic disc> <out dir>

The disc (make_cd_disc.py ... adpcm) holds 4-bit ADPCM data; its test program moved it with
ad_trans of the System Card from the disc through cd_link and the CD unit into the ADPCM RAM and
played it with ad_play. adpcm.vcd (cd_adpcm.tcl) holds the signals of the CD unit: every nibble
that its MSM5205 decoded (DEC_EXEC, DEC_DATA), its output SOUT (12 bits << 4), the ADPCM output
of the CD unit (AD_S), ADPCM_PLAY and ADPCM_FREQ; adpcm.txt (tb_cd_sys.sv) the audio of main
every 62.5 us and the markers of the program (their times in us). The checks:
  1. the play started and ended, at the programmed rate (ADPCM_FREQ);
  2. the nibbles played are the data of the disc, in order (the high nibble of a byte first),
     all of them (the programmed length, records x 2048 bytes);
  3. every output of the MSM5205 equals an independent OKI ADPCM decoder (written here from the
     algorithm: 49 steps 16-1552, the delta as the sum of step/8, step/4, step/2 and step, the
     index -1 -1 -1 -1 2 4 6 8, 12-bit clamps), sample by sample, from the reset at the start
     of the play; the same decoder on the data of the disc gives the same samples;
  4. the sample rate seen (the time between two decoded samples) is the programmed one,
     1540200 / 48 / (16 - rate) Hz;
  5. AD_S = SOUT x 1023 / 1024 (no fade, rounded down);
  6. the audio of main follows the ADPCM: silent before the play, and during the sine sweep
     correlated with AD_S (the low-pass filter and the mixer of pce_core in between):
     correlation at least 0.9.

ADPCM_REF=upstream: a control: the reference decoders take the clamp of upstream's MSM5205.vhd
(bits 12 and 11 of the sum only), which the fork fixed (S3, Paolo's decision): on the output of
the fixed HDL this variant must FAIL.

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import os
import sys

STEPS = [16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
         130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
         724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552]
ADJ = [-1, -1, -1, -1, 2, 4, 6, 8]


def decode(nibbles, clamp_12_11=False, trace=None):
    """the samples; clamp_12_11: the clamp of MSM5205.vhd (upstream), which looks only at bits 12
    and 11 of the sum and so sends a sum beyond +-4095 to the other rail (reported, not the
    reference); trace: a list that gets (previous sample, nibble, step, delta, sum) per sample"""
    x, idx, out = 0, 0, []
    for n in nibbles:
        st = STEPS[idx]
        d = st >> 3
        if n & 4:
            d += st
        if n & 2:
            d += st >> 1
        if n & 1:
            d += st >> 2
        s = x - d if n & 8 else x + d
        if trace is not None:
            trace.append((x, n, st, d, s))
        if clamp_12_11:
            b = ((s & 0xFFFF) >> 11) & 3
            x = 2047 if b == 1 else -2048 if b == 2 else s
        else:
            x = max(-2048, min(2047, s))
        idx = max(0, min(48, idx + ADJ[n & 7]))
        out.append(x)
    return out


def corr(a, b):
    n = len(a)
    if n < 2:
        return 0.0
    ma, mb = sum(a) / n, sum(b) / n
    va = sum((x - ma) ** 2 for x in a)
    vb = sum((y - mb) ** 2 for y in b)
    if va == 0 or vb == 0:
        return 0.0
    return sum((x - ma) * (y - mb) for x, y in zip(a, b)) / (va * vb) ** 0.5


def read_vcd(path):
    """{name: [(time in ns, value)]} of the signals in the VCD (vectors as unsigned)"""
    ids, ch, t = {}, {}, 0
    with open(path) as f:
        for line in f:
            w = line.split()
            if not w:
                continue
            if w[0] == "$var":
                ids[w[3]] = w[4]
                ch[w[4]] = []
            elif w[0][0] == "#":
                t = int(w[0][1:]) / 1000.0
            elif w[0][0] in "01xzXZ" and len(w) == 1 and w[0][1:] in ids:
                ch[ids[w[0][1:]]].append((t, 1 if w[0][0] == "1" else 0))
            elif w[0][0] == "b" and len(w) == 2 and w[1] in ids:
                v = w[0][1:]
                ch[ids[w[1]]].append((t, int(v, 2) if set(v) <= set("01") else 0))
    return ch


def value_at(changes, t):
    """the value of a signal at time t (the last change at or before t)"""
    lo, hi = 0, len(changes)
    while lo < hi:
        mid = (lo + hi) // 2
        if changes[mid][0] <= t:
            lo = mid + 1
        else:
            hi = mid
    return changes[lo - 1][1] if lo else 0


def s16(v):
    return v - 65536 if v >= 32768 else v


def main():
    cue, out = sys.argv[1], sys.argv[2]
    folder = os.path.dirname(os.path.abspath(cue))
    t2 = open(os.path.join(folder, "t2.bin"), "rb").read()

    def record(r):
        return t2[r * 2352 + 16:r * 2352 + 16 + 2048]

    cfg = record(2)[0x100:0x106]
    if cfg[0] != 1:
        print("adpcm_check: the disc has no ADPCM test (mode %d)" % cfg[0])
        return 1
    rec, nrec, rate = int.from_bytes(cfg[1:4], "big"), cfg[4], cfg[5]
    data = b"".join(record(rec + k) for k in range(nrec))
    disc_nib = [n for b in data for n in (b >> 4, b & 15)]
    errors = 0

    def check(ok, text):
        nonlocal errors
        print("%s: %s" % ("ok" if ok else "ERROR", text))
        errors += 0 if ok else 1

    vcd = read_vcd(os.path.join(out, "adpcm.vcd"))
    # D: (ns, nibble, SOUT, AD_S) at every decode: the nibble when DEC_EXEC rises, SOUT and AD_S
    # one clock (23.3 ns) later
    S, M = [], []
    for line in open(os.path.join(out, "adpcm.txt")):
        f = line.split()
        if f and f[0] == "S":                       # (the times of adpcm.txt in us, here in ns)
            S.append((int(f[1]) * 1000, int(f[2]), int(f[3])))
        elif f and f[0] == "M":
            M.append((int(f[1]) * 1000, f[2]))
    D = []
    for t, v in vcd["DEC_EXEC"]:
        if v == 1:
            D.append((t, value_at(vcd["DEC_DATA"], t), s16(value_at(vcd["SOUT"], t + 30)),
                      s16(value_at(vcd["AD_S"], t + 30))))
    P = [(t, v, value_at(vcd["ADPCM_FREQ"], t)) for t, v in vcd["ADPCM_PLAY"] if t > 0]
    print("adpcm.vcd: %d samples decoded, play changes %s; adpcm.txt: %d audio samples, markers %s" %
          (len(D), " ".join("%d at %.3f ms (freq %d)" % (p, t / 1e6, fr) for t, p, fr in P), len(S),
           " ".join("%s at %.3f ms" % (m, t / 1e6) for t, m in M)))

    # 1. the play: on, then off; ADPCM_FREQ = the programmed rate
    on = [t for t, p, fr in P if p == 1]
    off = [t for t, p, fr in P if p == 0 and on and t > on[0]]
    check(len(on) == 1 and len(off) == 1, "one play: started at %s ms, ended at %s ms" %
          ("%.3f" % (on[0] / 1e6) if on else "-", "%.3f" % (off[0] / 1e6) if off else "-"))
    freqs = sorted({fr for t, p, fr in P if p == 1})
    check(freqs == [rate], "ADPCM_FREQ at the start of the play %s, programmed %d" % (freqs, rate))
    if not on or not off or not D:
        print("adpcm_check: %d errors: FAIL" % (errors + 1))
        return 1
    play = [d for d in D if on[0] <= d[0] <= off[0]]

    # 2. the nibbles played: the data of the disc in order. The MSM5205 counts its clocks also
    # while it is held in reset, so its first VCK_F after the start of the play can come before
    # the first nibble is fetched (VCK_R): it then decodes the nibble left in M5205_D (stale);
    # that is the HDL of upstream and is reported, not counted as an error.
    got = [d[1] for d in play]
    stale = 1 if got[1:] == disc_nib and got[:len(disc_nib)] != disc_nib else 0
    k = 0
    while k + stale < len(got) and k < len(disc_nib) and got[k + stale] == disc_nib[k]:
        k += 1
    check(k == len(disc_nib) and len(got) - stale == len(disc_nib),
          "nibbles played %d, programmed %d (%d records x 2048 bytes x 2), %d equal to the disc in "
          "order (the high nibble of a byte first)%s%s" %
          (len(got), len(disc_nib), nrec, k,
           ", after 1 stale nibble (%X) at the start" % got[0] if stale else "",
           "" if k + stale == len(got) else ": then %s, the disc %s" % (got[k + stale:k + stale + 8],
                                                                         disc_nib[k:k + 8])))
    lo_first = [n for b in data for n in (b & 15, b >> 4)]
    k2 = 0
    while k2 < len(got) and k2 < len(lo_first) and got[k2] == lo_first[k2]:
        k2 += 1
    print("  (with the low nibble first, %d would be equal)" % k2)

    # 3. the decoder: the MSM5205 against the independent decoder, from the reset of the play
    trace = []
    upstream = os.environ.get("ADPCM_REF") == "upstream"
    if upstream:
        print("  (control ADPCM_REF=upstream: the reference has the clamp of upstream's MSM5205.vhd)")
    ref = decode(got, clamp_12_11=upstream, trace=trace)
    hdl = [d[2] for d in play]
    bad = [i for i in range(len(hdl)) if hdl[i] != ref[i] * 16]
    check(not bad, "MSM5205 output = the independent decoder x 16, %d samples%s" %
          (len(hdl), "" if not bad else ": %d differ, the first at %d: %d, expected %d" %
           (len(bad), bad[0], hdl[bad[0]], ref[bad[0]] * 16)))
    if bad:                                         # what differs: the clamp of MSM5205.vhd?
        x, n, st, d, s = trace[bad[0]]
        print("  sample %d: previous %d, nibble %X, step %d, delta %d, sum %d; the MSM5205 %d, a "
              "saturating decoder %d" % (bad[0], x, n, st, d, s, hdl[bad[0]] // 16, ref[bad[0]]))
        emu = decode(got, clamp_12_11=True)
        n12 = sum(1 for i in range(len(hdl)) if hdl[i] != emu[i] * 16)
        print("  with the clamp of MSM5205.vhd (bits 12 and 11 of the sum only: a sum beyond +-4095 "
              "goes to the other rail) %d samples differ; sums beyond +-4095: %d" %
              (n12, sum(1 for t in trace if abs(t[4]) > 4095)))
    exp = decode(got[:stale] + disc_nib, clamp_12_11=upstream)
    n = min(len(exp), len(hdl))
    bad2 = [i for i in range(n) if hdl[i] != exp[i] * 16]
    check(not bad2 and n == len(exp), "the decoder on the data of the disc: %d samples, %d differ" % (n, len(bad2)))
    print("  samples: min %d max %d, clamped at -2048 / 2047: %d / %d times" %
          (min(exp), max(exp), sum(1 for x in exp if x == -2048), sum(1 for x in exp if x == 2047)))

    # 4. the rate
    dts = sorted(play[i + 1][0] - play[i][0] for i in range(len(play) - 1))
    want = 1540200 / 48 / (16 - rate)
    seen = 1e9 / (sum(dts) / len(dts)) if dts else 0
    check(dts and abs(seen - want) / want < 0.001,
          "sample rate %.1f Hz (mean), %.1f-%.1f Hz, programmed %.1f Hz (rate %d)" %
          (seen, 1e9 / dts[-1], 1e9 / dts[0], want, rate))

    # 5. AD_S
    bad3 = [i for i, d in enumerate(play) if d[3] != (d[2] * 1023) >> 10]
    check(not bad3, "AD_S = SOUT x 1023 / 1024 for all %d samples%s" %
          (len(play), "" if not bad3 else " (%d differ, the first: SOUT %d AD_S %d)" %
           (len(bad3), play[bad3[0]][2], play[bad3[0]][3])))

    # 6. the audio of main (every 62.5 us) against AD_S at the same times
    before = [s[1] for s in S if s[0] < on[0]]
    quiet = (max(before) - min(before)) if before else None
    check(before and quiet <= 2, "audio before the play: %d samples, range %s" % (len(before), quiet))
    # (the sine sweep: the first 3/4 of the data; the pseudo-random nibbles after it have content
    # up to 8 kHz, which the low-pass of pce_core damps: reported only)
    sweep_end = on[0] + (off[0] - on[0]) * 3 / 4
    for name, lo, hi, need in (("the sweep", on[0], sweep_end, 0.9), ("all", on[0], off[0], None)):
        dur = [s for s in S if lo <= s[0] <= hi]
        during = [s[1] for s in dur]
        ad = [s16(value_at(vcd["AD_S"], s[0])) for s in dur]
        best = max((corr(during[lag:], ad[:len(ad) - lag]), lag) for lag in range(0, 16)) if dur else (0, 0)
        span = max(during) - min(during) if during else 0
        text = ("audio of main during the play (%s): %d samples, range %d, correlation with AD_S %.4f "
                "at a delay of %d x 62.5 us" % (name, len(dur), span, best[0], best[1]))
        if need is None:
            print("  " + text)
        else:
            check(dur and best[0] >= need, text)
    print("adpcm_check: %d errors: %s" % (errors, "PASS" if not errors else "FAIL"))
    return errors


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
