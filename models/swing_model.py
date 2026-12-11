"""Golden model of rtl/nunchuk_swing.sv (AI-assisted; cite per course policy).

Replays the team's recorded 60 Hz captures, resampled to the 200 Hz poll rate,
and prints every grip / throw / drop / cancel the detector produces. It also writes
sim/swing_trace.mem for the XSim testbench, with the expected throw results, so the
RTL and this model are checked against each other on real controller data.
"""
import csv
import sys
from pathlib import Path
from physics_model import C

ROOT = Path(__file__).resolve().parents[1]
ATAN = [512, 302, 160, 81, 41, 20, 10, 5, 3, 1]


def isqrt(v):
    r, bit = 0, 1 << 18
    while bit:
        if v >= r + bit:
            v -= r + bit
            r = (r >> 1) + bit
        else:
            r >>= 1
        bit >>= 2
    return r


def s8(v):
    v &= 0xFF
    return v - 256 if v & 0x80 else v


def cordic(x, z):
    if z < 0:
        cx, cy, ang = -z, -x, (-2048 if x < 0 else 2048)
    else:
        cx, cy, ang = z, x, 0
    for i in range(10):
        if cy > 0:
            cx, cy, ang = cx + (cy >> i), cy - (cx >> i), ang + ATAN[i]
        else:
            cx, cy, ang = cx - (cy >> i), cy + (cx >> i), ang - ATAN[i]
    return s8(ang >> 4)


def speed_of(r, sat):
    v = C["SPEED_MIN"]
    if r > C["SPEED_S_LO"]:
        v += (r - C["SPEED_S_LO"]) * C["SPEED_K"]
    v += min(sat, 10) * C["SAT_BONUS"]
    return min(v, C["SPEED_MAX"])


def power_of(s):
    return min(63, ((s - C["SPEED_MIN"]) * 21) >> 14)


class Swing:
    def __init__(self):
        self.state, self.g = 0, C["G_NOMINAL"]
        self.z_prev, self.first = False, True
        self.ex_prev = 0
        self.roll_live = 0

    def sample(self, ax, ay, az, z, jx=128, enable=True):
        cx, cy, cz = ax - 512, ay - 512, az - 512
        mag = min(1023, isqrt(cx * cx + cy * cy + cz * cz))
        ex = mag - self.g
        out = None
        if self.state != 0 and len(self.win) >= 2:
            roll = cordic(sum(w[0] for w in self.win), sum(w[1] for w in self.win))
        else:
            roll = cordic(cx, cz)
        self.roll_live = roll
        stick = max(-128, min(127, jx - 128))
        still = hasattr(self, "prev") and max(abs(a - b) for a, b in zip((cx, cy, cz), self.prev)) <= 6
        self.prev = (cx, cy, cz)
        if self.state == 0:
            if not z and still and abs(ex) < 20 and not self.first:
                g = self.g + (ex >> 3)
                self.g = max(C["G_NOMINAL"] - 30, min(C["G_NOMINAL"] + 30, g))
            self.first = False
            if z and not self.z_prev:
                self.state = 1
                self.g0 = (cx, cy, cz)
                self.moved, self.t, self.since, self.sat, self.fwd = False, 0, 0, 0, 0
                self.peak, self.win = 0, []
                self.bias = 0
        else:
            ch = sum((a - b) ** 2 for a, b in zip((cx, cy, cz), self.g0))
            self.t = min(255, self.t + 1)
            if ex > C["MOVE_EX"] or (ch > C["MOVE_CHORD2"] and abs(ex) < 62):
                self.moved = True
            if self.state == 1:
                if stick < -C["STICK_SPIN_ON"]:
                    self.bias = C["STICK_SPIN"]
                elif stick > C["STICK_SPIN_ON"]:
                    self.bias = -C["STICK_SPIN"]
            fwd_before = self.fwd
            self.fwd = min(3, self.fwd + 1) if ex >= C["FWD_ON"] else 0
            entered = False
            if self.state == 1 and ex >= C["FWD_ON"] and fwd_before >= C["FWD_SAMPLES"] - 1:
                self.state, self.roll_fwd, self.moved, entered = 2, roll, True, True
            was_fwd = self.state == 2 and not entered
            if was_fwd or ex >= C["FWD_ON"]:
                if ex > self.peak:
                    self.peak, self.since = ex, 0
                else:
                    self.since = min(255, self.since + 1)
                if max(abs(cx), abs(cy), abs(cz)) >= C["SAT_LEVEL"]:
                    self.sat = min(15, self.sat + 1)
            if ex >= C["ROLL_GATE"]:
                self.win = ([(cx, cz)] + self.win)[:8]
            if not z:
                if self.state == 2:
                    out = self._release(ex)
                else:
                    out = ("drop",) if self.moved and self.t >= C["DROP_MIN_T"] else ("cancel",)
                self.state = 0
            elif self.state == 2 and self.since >= C["LATE_LIMIT"]:
                self.state, self.fwd, self.peak, self.since, self.sat, self.win = 1, 0, 0, 0, 0, []
        self.ex_prev_saved = self.ex_prev
        self.ex_prev = ex
        self.z_prev = z
        return out

    def _release(self, ex):
        sx = sum(w[0] for w in self.win)
        sz = sum(w[1] for w in self.win)
        roll_rel = cordic(sx, sz)
        r = isqrt((self.peak << 8) if self.peak > 0 else 0)
        s = speed_of(r, self.sat)
        late = max(0, self.since - C["PERFECT_WIN"]) if self.since > C["PERFECT_WIN"] else 0
        late = min(late, 64)
        quality, pull = 0, 0
        if self.since == 0 and ex > self.ex_prev + 8:
            quality, s = 1, s - (s >> 4)
        elif late:
            quality = 2
            s = s - ((s >> 8) * late)
            pull = -min(late >> 3, C["PULL_MAX"])
        s = max(s, C["SPEED_MIN"])
        ang = (s8(roll_rel - C["ROLL_CENTER"]) >> C["ROLL_ABS_SHIFT"]) + s8(roll_rel - self.roll_fwd)
        if C["ROLL_SIGN"] < 0:
            ang = -ang
        m = abs(ang)
        sc = 0 if m <= C["ROLL_DEAD"] else min(127, ((m - C["ROLL_DEAD"]) * C["ROLL_SCALE"]) >> 5)
        spin = (-sc if ang < 0 else sc) + self.bias
        spin = max(-127, min(127, spin)) if self.win else self.bias
        return ("throw", s, spin, pull, quality, power_of(s), roll_rel, self.roll_fwd, self.peak, self.sat)


def resample(rows):
    """60 Hz capture rows -> 200 Hz samples (linear), skipping all-ones packets."""
    good = [r for r in rows if not (r[0] == r[1] == r[2] == 1023)]
    out = []
    t, step = 0.0, 60.0 / 200.0
    while t < len(good) - 1:
        i = int(t)
        f = t - i
        a, b = good[i], good[i + 1]
        out.append(tuple(int(round(a[k] + (b[k] - a[k]) * f)) for k in range(3)) + (a[3],))
        t += step
    return out


def load(path):
    rows = list(csv.DictReader(open(path, encoding="utf-8-sig")))
    return [(int(r["ax"]), int(r["ay"]), int(r["az"]), int(r["z"])) for r in rows]


if __name__ == "__main__":
    files = sys.argv[1:] or [str(p) for p in sorted(ROOT.glob("swing-*.csv"))]
    mem, expect = [], []
    for f in files:
        sw = Swing()
        samples = resample(load(f))
        print(Path(f).name, len(samples), "samples @200 Hz")
        for n, (ax, ay, az, z) in enumerate(samples):
            r = sw.sample(ax, ay, az, z)
            mem.append("%03x%03x%03x%x" % (ax, ay, az, z))
            if r:
                expect.append((len(mem) - 1,) + r)
                if r[0] == "throw":
                    _, s, spin, pull, q, p, rr, rf, pk, sat = r
                    print("  %6.2fs THROW %4.1f mph spin %+4d pull %+d %s power %2d  (roll rel %+d fwd %+d, peak %.2fg, sat %d)" % (
                        n / 200, s * 240 / 65536 / 17.6, spin, pull, ("perfect", "early", "late")[q], p, rr, rf, pk / sw.g, sat))
                else:
                    print("  %6.2fs %s" % (n / 200, r[0].upper()))
        mem.append("ffffffffff")   # file separator: testbench resets the DUT
    (ROOT / "sim" / "swing_trace.mem").write_text("\n".join(mem) + "\n")
    with open(ROOT / "sim" / "swing_expect.txt", "w") as fh:
        for e in expect:
            if e[1] == "throw":
                fh.write("%d T %d %d %d %d\n" % (e[0], e[2], e[3], e[4], e[5]))
            else:
                fh.write("%d %s\n" % (e[0], "D" if e[1] == "drop" else "C"))
    print("throws %d, drops %d, cancels %d" % tuple(sum(1 for e in expect if e[1] == k) for k in ("throw", "drop", "cancel")))
