"""Spec section 5.5 acceptance statistics for the physics golden model."""
import sys
from physics_model import Throw, simulate, mph, pins_down, World, C, IN, STANDING, WOBBLE, OFF


def hook_boards(spin, x0=10 * IN, speed=17, oil=None):
    w = World.rack(0, oil)
    w.launch(Throw(x0=x0, angle=0, speed=mph(speed), spin=spin))
    xs = []
    while w.active and w.ball.y < C["PIN_Y0"]:
        w.substep()
        xs.append(w.ball.x)
    total = (x0 - w.ball.x) / IN
    entry = (xs[-1] - xs[-41]) / 40 / (w.ball.vy / 1.0) if len(xs) > 41 else 0
    import math
    return total / 1.064, math.degrees(math.atan(-entry)), w.gutter


def solve_aim(target_x, spin, speed, x0):
    """Return the angle step that brings the ball closest to target_x at the head pin."""
    best = None
    for a in range(-40, 41):
        w = World.rack(0)
        w.launch(Throw(x0=x0, angle=a, speed=mph(speed), spin=spin))
        while w.active and w.ball.y < C["PIN_Y0"]:
            w.substep()
        if w.gutter:
            continue
        err = abs(w.ball.x - target_x)
        if best is None or err < best[0]:
            best = (err, a)
    return best[1] if best else 0


def run(label, throws):
    strikes, total, leaves, steps = 0, 0, {}, []
    for t in throws:
        w = simulate(t)
        m = w.standing_mask()
        d = pins_down(m)
        strikes += d == 10
        total += d
        leaves[m] = leaves.get(m, 0) + 1
        steps.append(w.steps)
    n = len(throws)
    common = sorted(leaves.items(), key=lambda kv: -kv[1])[:5]
    fmt = ", ".join("%s x%d" % (("X" if k == 0 else "+".join(str(i + 1) for i in range(10) if k >> i & 1)), v) for k, v in common)
    print("%-34s strike %3d%%  avg %.1f  settle %.1fs | %s" % (label, 100 * strikes // n, total / n, sum(steps) / n / 240, fmt))
    return strikes / n


if __name__ == "__main__":
    for s in (0, 64, 127):
        b, ang, g = hook_boards(s)
        print("spin %4d from board ~10: hook %.1f boards, entry %.1f deg%s" % (s, b, ang, " GUTTER" if g else ""))
    seeds = range(1, 41)
    # Straight ball dead on the head pin.
    run("straight head-on 17 mph", [Throw(0, 0, mph(17), 0, s * 977) for s in seeds])
    run("straight head-on 21 mph", [Throw(0, 0, mph(21), 0, s * 977) for s in seeds])
    # Pocket hit (1-3) with hook, aim solved per spin so the ball arrives at x = +2.5..3.5 in.
    for spin, speed in ((110, 17), (80, 17), (110, 20)):
        a = solve_aim(int(3.0 * IN), spin, speed, 10 * IN)
        run("pocket spin %d %d mph (aim %d)" % (spin, speed, a),
            [Throw(10 * IN + (s % 5 - 2) * IN // 4, a, mph(speed), spin, s * 977) for s in seeds])
    a = solve_aim(int(4.2 * IN), 100, 17, 10 * IN)
    run("light pocket x=4.2", [Throw(10 * IN + (s % 5 - 2) * IN // 4, a, mph(17), 100, s * 977) for s in seeds])
    a = solve_aim(int(-3.0 * IN), 110, 17, 12 * IN)
    run("brooklyn (1-2) x=-3", [Throw(12 * IN + (s % 5 - 2) * IN // 4, a, mph(17), 110, s * 977) for s in seeds])
    run("7-10 gap straight x=+15", [Throw(15 * IN, 0, mph(17), 0, s * 977) for s in seeds])
    run("gutter", [Throw(19 * IN, 6, mph(17), 0, s) for s in seeds])
    run("straight x=+3 (pocket, no hook)", [Throw(3 * IN, 0, mph(17), 0, s * 977) for s in seeds])
