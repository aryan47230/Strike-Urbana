"""Random throws + expected final state for sim/physics_xcheck_tb.sv (bit-exact check)."""
import random, sys
from pathlib import Path
from physics_model import Throw, simulate, C, IN, mph, STANDING, WOBBLE, OFF

ROOT = Path(__file__).resolve().parents[1]
N = int(sys.argv[1]) if len(sys.argv) > 1 else 200
rng = random.Random(385)
lines = []
for k in range(N):
    standing = 0x3FF if k % 4 else rng.randrange(1, 0x400)        # some second balls
    t = Throw(x0=rng.randrange(-17 * IN, 17 * IN), angle=rng.randrange(-40, 41),
              speed=rng.randrange(C["SPEED_MIN"], C["SPEED_MAX"] + 1), spin=rng.randrange(-127, 128),
              seed=rng.randrange(0, 65536))
    if k % 3 == 0:   # bias a third toward the pocket so plenty of pin action is exercised
        t.x0, t.angle, t.spin = rng.randrange(6 * IN, 12 * IN), rng.randrange(-6, 4), rng.randrange(40, 128)
    oil = (C["OIL_END_HOUSE"], C["OIL_END_MEDIUM"], C["OIL_END_SPORT"])[k % 3]
    w = simulate(t, standing, oil)
    m = w.standing_mask()
    fields = [t.x0 & 0xFFFFFFFF, t.angle & 0x7F, t.speed, t.spin & 0xFF, t.seed, standing, oil,
              m, w.steps, w.ball.x & 0xFFFFFFFF, w.ball.y & 0xFFFFFFFF]
    for p in w.pins:
        fields += [p.x & 0xFFFFFFFF, p.y & 0xFFFFFFFF, p.state]
    lines.append(" ".join(str(f) for f in fields))
(ROOT / "sim" / "physics_vectors.txt").write_text("\n".join(lines) + "\n")
strikes = sum(1 for l in lines if l.split()[7] == "0")
print("wrote", N, "vectors;", strikes, "end with every pin down")
