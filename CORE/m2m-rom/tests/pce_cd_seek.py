#!/usr/bin/env python3
"""
The seek time of the PC Engine CD drive (CD1): Main_MiSTer support/pcecd/seektime.cpp
(get_cd_seek_ms, Dave Shadoff) and the latency in ticks that pcecdd.cpp takes from it:
(int)(get_cd_seek_ms(lba, new_lba) / 13.33).

c_ticks():   the C code with its float semantics (float32 where the C code stores a float,
             int division where it divides ints, double where it multiplies by a double
             constant): what MiSTer computes.
int_ticks(): the integer method of the Shell (pce_cd.asm, CD_SEEK): the same classes; the
             time in a fixed-point scale S per class and floor(time / 13.33) by subtraction.

main(): compares both for every reachable (target group, k, I) and for random pairs; writes
the tables of the Shell (R75 x 8000 and R50 x 19500 per group) when called with --tables.

done by Paolo Pisati in 2026 and licensed under GPL v3
"""
import random
import struct
import sys

GROUPS = [  # sec_per_revolution, sec_start, sec_end, rotation_ms
    (10, 0, 12572, 133.47), (11, 12573, 30244, 146.82), (12, 30245, 49523, 160.17),
    (13, 49524, 70408, 173.51), (14, 70409, 92900, 186.86), (15, 92901, 116998, 200.21),
    (16, 116999, 142703, 213.56), (17, 142704, 170014, 226.90), (18, 170015, 198932, 240.25),
    (19, 198933, 229456, 253.60), (20, 229457, 261587, 266.95), (21, 261588, 295324, 280.29),
    (22, 295325, 330668, 293.64), (23, 330669, 333012, 306.99)]


def f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def cdiv(a, b):
    """C int division (truncation toward zero)"""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b >= 0) else -q


def find_group(s):
    for i, g in enumerate(GROUPS):
        if g[1] <= s <= g[2]:
            return i
    return 0


def c_ms(s, t):
    if not (0 <= s <= 360000 and 0 <= t <= 360000):
        return f32(0.0)
    si, ti = find_group(s), find_group(t)
    S, T = GROUPS[si], GROUPS[ti]
    if ti == si:
        td = f32(float(cdiv(abs(t - s), T[0])))
    elif ti > si:
        td = f32(float(cdiv(S[2] - s, S[0])))
        td = f32(td + cdiv(t - T[1], T[0]))
        td = f32(td + 1606.48 * (ti - si - 1))
    else:
        td = f32(float(cdiv(s - S[1], S[0])))
        td = f32(td + cdiv(T[2] - t, T[0]))
        td = f32(td + 1606.48 * (si - ti - 1))
    rot = f32(T[3])
    d = abs(t - s)
    if d <= 3:
        ms = f32(33.0)
    elif d < 7:
        ms = f32(150 + f32(rot * 0.75))
    elif td <= 80:
        ms = f32(283 + f32(rot * 0.75))
    elif td <= 160:
        ms = f32(366 + f32(rot * 0.75))
    elif td <= 644:
        ms = f32(f32(366 + f32(rot * 0.75)) + f32((td - 161) * 16.66 / 80))
    else:
        ms = f32(f32(600 + f32(rot * 0.5)) + f32((td - 644) * 16.66 / 195))
    return ms


def c_ticks(s, t):
    return int(c_ms(s, t) / 13.33)


# --- the integer method of the Shell ---------------------------------------------------------
R75 = [round(f32(f32(g[3]) * 0.75) * 8000) for g in GROUPS]      # class 2-4: scale 8000
R50 = [round(f32(f32(g[3]) * 0.5) * 19500) for g in GROUPS]      # class 5: scale 19500
KF = [int(2676395.68 * k) for k in range(15)]                    # floor(1606.48 * 16.66 * 100 * k)
D8000, D19500 = 106640, 259935                                   # 13.33 x scale


def int_parts(s, t):
    """(class, target group, I, k) as the Shell computes them; class 0: no seek time"""
    if not (0 <= s <= 360000 and 0 <= t <= 360000):
        return 0, 0, 0, 0
    si, ti = find_group(s), find_group(t)
    S, T = GROUPS[si], GROUPS[ti]
    if ti == si:
        I, k = abs(t - s) // T[0], 0
    elif ti > si:
        I, k = cdiv(S[2] - s, S[0]) + cdiv(t - T[1], T[0]), ti - si - 1
    else:
        I, k = cdiv(s - S[1], S[0]) + cdiv(T[2] - t, T[0]), si - ti - 1
    d = abs(t - s)
    TT = 100 * I + 160648 * k                                    # 100 x track difference
    if d <= 3:
        c = 1
    elif d < 7:
        c = 2
    elif TT <= 8000:
        c = 3
    elif TT <= 16000:
        c = 4
    elif TT <= 64400:
        c = 5
    else:
        c = 6
    return c, ti, I, k


def int_ticks_parts(c, ti, I, k):
    if c == 0:
        return 0
    if c == 1:
        return 2
    if c <= 5:
        v = {2: 150, 3: 283, 4: 366, 5: 366}[c] * 8000 + R75[ti]
        if c == 5:
            v += (I - 161) * 1666 + KF[k]
        return v // D8000
    if (ti, k, I) == (1, 9, 771):                                # the one case where the float32
        return 144                                               # rounding of C reaches 144
    v = 600 * 19500 + R50[ti] + (I - 644) * 1666 + KF[k]
    return v // D19500


def int_ticks(s, t):
    return int_ticks_parts(*int_parts(s, t))


def c_ticks_parts(ti, k, I):
    """C ticks for a distance of 7 or more, from the target group, k (-1: same group) and I"""
    td = f32(float(I)) if k < 0 else f32(I + 1606.48 * k)
    rot = f32(GROUPS[ti][3])
    if td <= 80:
        ms = f32(283 + f32(rot * 0.75))
    elif td <= 160:
        ms = f32(366 + f32(rot * 0.75))
    elif td <= 644:
        ms = f32(f32(366 + f32(rot * 0.75)) + f32((td - 161) * 16.66 / 80))
    else:
        ms = f32(f32(600 + f32(rot * 0.5)) + f32((td - 644) * 16.66 / 195))
    return int(ms / 13.33)


def combos():
    """every reachable (target group, k, I): k = -1 for the same group"""
    out = set()
    span = [(g[2] - g[1]) // g[0] for g in GROUPS]
    for si in range(14):
        for ti in range(14):
            if si == ti:
                for I in range(0, span[ti] + 1):
                    out.add((ti, -1, I))
            else:
                for I in range(0, span[si] + span[ti] + 2):
                    out.add((ti, abs(ti - si) - 1, I))
    # the quirk: a sector beyond 333012 counts as group 0 (12572 - s < 0)
    for ti in range(14):
        k = ti - 1
        if ti == 0:
            for I in range(0, 36001):
                out.add((0, -1, I))
            continue
        for I in range(-34743, -32043 + span[ti] + 2):
            out.add((ti, k, I))
    for si in range(1, 14):                     # target beyond 333012: group 0 as target
        for I in range(-34743, -32043 + span[si] + 2):
            out.add((0, si - 1, I))
    return out


def exceptions():
    """the combinations where the integer method differs from C: (ti, k, I, C ticks)"""
    ex = []
    for ti, k, I in sorted(combos()):
        TT = 100 * I + 160648 * max(k, 0)
        c = 3 if TT <= 8000 else 4 if TT <= 16000 else 5 if TT <= 64400 else 6
        a = c_ticks_parts(ti, k, I)
        b = int_ticks_parts(c, ti, I, max(k, 0))
        if a != b:
            ex.append((ti, k, I, a, b))
    return ex


def main():
    if "--exceptions" in sys.argv:
        ex = exceptions()
        print(len(ex), "exceptions")
        for e in ex:
            print(e)
        return
    if "--tables" in sys.argv:
        print("R75:", R75)
        print("R50:", R50)
        print("KF:", KF)
        return
    bad = 0
    n = 0
    # every reachable combination of target group, k and I (the class follows from them, with
    # a distance of 7 or more), through sector pairs that give exactly these numbers
    rnd = random.Random(5)
    pairs = []
    for si in range(14):
        for ti in range(14):
            S, T = GROUPS[si], GROUPS[ti]
            for s in (S[1], S[1] + 1, S[2], S[2] - 1, (S[1] + S[2]) // 2):
                step = 1 if si == ti else T[0]
                for t in range(T[1], T[2] + 1, step):
                    pairs.append((s, t))
    for _ in range(300000):
        pairs.append((rnd.randint(0, 340000), rnd.randint(0, 340000)))
    for _ in range(20000):                                       # the quirk beyond 333012 and 360000
        pairs.append((rnd.randint(330000, 370000), rnd.randint(0, 370000)))
        pairs.append((rnd.randint(0, 370000), rnd.randint(330000, 370000)))
    for s in range(0, 40):
        for t in range(0, 40):
            pairs.append((s, t))
    for s, t in pairs:
        n += 1
        a, b = c_ticks(s, t), int_ticks(s, t)
        if a != b:
            bad += 1
            if bad <= 20:
                print("MISMATCH", s, t, "C", a, "int", b, int_parts(s, t), c_ms(s, t))
    print(f"{n} pairs, {bad} mismatches: " + ("PASS" if bad == 0 else "FAIL"))
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
