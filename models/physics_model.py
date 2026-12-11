"""Strike-Urbana v2 physics golden model (AI-assisted; cite per course policy).

Integer-exact reference for rtl/bowling_physics.sv. Every operation here maps to
one RTL micro-step, in the same order, with the same widths, shifts and rounding:
  * '>>' on Python ints is an arithmetic (floor) shift == SV '>>>' on signed values.
  * tdiv() truncates toward zero == the RTL sequential divider (magnitude + sign).
  * isqrt() is floor sqrt == the RTL bit-serial square root.

Units
  position  Q16 inches (1 in = 65536)          x: 0 = centre board, y: 0 = foul line
  velocity  Q16 inches per 240 Hz substep
  geometry  Q10 inches inside collision tests (position >> 6)
  unit vec  Q14 (1.0 = 16384)
Constants are read from rtl/bowling_pkg.sv so the RTL and this model cannot disagree.
"""
from dataclasses import dataclass, field
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
_PKG = (ROOT / "rtl" / "bowling_pkg.sv").read_text()
C = {n: int(v) for n, v in re.findall(r"localparam\s+(?:integer|int)\s+(\w+)\s*=\s*(-?\d+)\s*;", _PKG)}
SIN16 = [int(v) for v in re.search(r"SIN_TILT[^=]*=\s*'\{([^}]*)\}", _PKG).group(1).split(",")]

STANDING, WOBBLE, TOPPLING, DOWN, OFF = 0, 1, 2, 3, 4


def tdiv(a, b):
    q = abs(a) // abs(b)
    return -q if (a < 0) != (b < 0) else q


def isqrt(v):
    # bit-serial floor sqrt, identical result to math.isqrt for v >= 0
    r, bit = 0, 1 << 30
    while bit > v:
        bit >>= 2
    while bit:
        if v >= r + bit:
            v -= r + bit
            r = (r >> 1) + bit
        else:
            r >>= 1
        bit >>= 2
    return r


def lfsr_next(s):
    # 16-bit Galois LFSR, taps 0xB400 (maximal length)
    lsb = s & 1
    s >>= 1
    if lsb:
        s ^= 0xB400
    return s


def sat(v, bits):
    lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    return lo if v < lo else hi if v > hi else v


@dataclass
class Body:
    x: int = 0
    y: int = 0
    vx: int = 0
    vy: int = 0
    state: int = STANDING      # pins only
    tilt: int = 0              # 0..1023 = 0..90 degrees
    trate: int = 0
    ux: int = 0                # fall direction, Q14
    uy: int = 16384
    timer: int = 0             # wobble countdown
    chance: int = 0            # wobble fall chance 0..255


@dataclass
class Throw:
    x0: int                    # Q16 inches
    angle: int                 # -15..15 aim steps
    speed: int                 # Q16 in/substep
    spin: int                  # -127..127, + hooks toward -x (left)
    seed: int = 0xACE1


@dataclass
class World:
    pins: list = field(default_factory=list)
    ball: Body = field(default_factory=Body)
    spin: int = 0              # Q8 spin (spin << 8)
    active: bool = False
    gutter: bool = False
    lfsr: int = 0xACE1
    steps: int = 0
    quiet: int = 0
    done: bool = False
    oil_end: int = C["OIL_END_HOUSE"]
    events: dict = field(default_factory=lambda: {"ball_pin": 0, "pin_pin": 0, "wall": 0, "max_imp": 0})
    entry_x: int = None        # ball x when it reaches the head-pin row (for AI/adapt)
    j_fall: int = C["J_FALL"]     # fall / wobble thresholds for this throw (higher for slow balls)
    j_wobble: int = C["J_WOBBLE"]

    # ------------------------------------------------------------------ setup
    @staticmethod
    def rack(standing_mask=0x3FF, oil_end=None):
        w = World()
        if oil_end is not None:
            w.oil_end = oil_end
        for i in range(10):
            p = Body(x=C["PIN_X%d" % i], y=C["PIN_Y%d" % i])
            p.state = STANDING if (standing_mask >> i) & 1 else OFF
            w.pins.append(p)
        return w

    def launch(self, t: Throw):
        b = self.ball
        b.x, b.y = t.x0, C["RELEASE_Y"]
        b.vy = t.speed
        b.vx = (t.speed * t.angle * C["TAN_STEP"]) >> 16
        self.spin = t.spin << 8
        self.active, self.gutter, self.done = True, False, False
        self.lfsr = t.seed if t.seed else 0xACE1
        self.steps = self.quiet = 0
        self.entry_x = None
        slow = min(max(C["SPEED_REF"] - t.speed, 0), C["SPEED_REF"] - C["SPEED_MIN"])
        self.j_fall = C["J_FALL"] + ((slow * C["J_SLOW_K"]) >> 16)
        self.j_wobble = C["J_WOBBLE"] + ((slow * C["J_SLOW_K"]) >> 17)

    def standing_mask(self):
        return sum(1 << i for i, p in enumerate(self.pins) if p.state in (STANDING, WOBBLE))

    # --------------------------------------------------------------- substep
    def substep(self):
        if self.done:
            return
        self._ball()
        for p in self.pins:
            self._pin(p)
        if self.active and not self.gutter:
            for i in range(10):
                if self.pins[i].state != OFF:
                    self._pair(self.ball, True, self.pins[i], False)
        for i in range(10):
            for j in range(i + 1, 10):
                a, b = self.pins[i], self.pins[j]
                if a.state == OFF or b.state == OFF:
                    continue
                if a.state in (TOPPLING, DOWN) or b.state in (TOPPLING, DOWN):
                    self._pair(a, False, b, False)
        self._settle()

    def _ball(self):
        if not self.active:
            return
        b = self.ball
        y = b.y
        if y < self.oil_end:
            hook, drag, dec = C["HOOK_OIL"], C["DRAG_OIL"], 0
        elif y < self.oil_end + C["OIL_RAMP"]:
            hook, drag, dec = C["HOOK_MID"], C["DRAG_DRY"], C["SPIN_DECAY_MID"]
        else:
            hook, drag, dec = C["HOOK_DRY"], C["DRAG_DRY"], C["SPIN_DECAY_DRY"]
        if not self.gutter:
            # hook acceleration falls as the ball speeds up: scale by (2*VREF - vy)/VREF
            vfac = (2 * C["SPEED_REF"] - b.vy) >> 8                 # ~ 0..2*256 (9 bits)
            ax = (self.spin * hook * vfac) >> C["HOOK_SHIFT"]       # 15b*7b*9b < 2^31
            b.vx = b.vx - ax
            self.spin = self.spin - ((self.spin * dec) >> 12)
        b.vy = b.vy - ((b.vy * drag) >> 20)
        b.x += b.vx
        b.y += b.vy
        if not self.gutter and abs(b.x) > C["LANE_HALF"]:
            self.gutter = True
            b.vx = 0
            self.spin = 0
            b.x = -C["GUTTER_X"] if b.x < 0 else C["GUTTER_X"]
        if self.entry_x is None and b.y >= C["PIN_Y0"]:
            self.entry_x = b.x
        if b.y > C["DECK_END"]:
            self.active = False

    def _pin(self, p: Body):
        if p.state == WOBBLE:
            p.timer -= 1
            if p.timer <= 0:
                self.lfsr = lfsr_next(self.lfsr)
                if (self.lfsr & 0xFF) < p.chance:
                    p.state, p.tilt, p.trate = TOPPLING, 0, C["TILT_RATE0"]
                else:
                    p.state = STANDING
            return
        if p.state not in (TOPPLING, DOWN):
            return
        p.x += p.vx
        p.y += p.vy
        fs = C["FRIC_TOPPLE"] if p.state == TOPPLING else C["FRIC_DOWN"]
        p.vx -= p.vx >> fs
        p.vy -= p.vy >> fs
        if abs(p.vx) < C["V_STOP"]:
            p.vx = 0
        if abs(p.vy) < C["V_STOP"]:
            p.vy = 0
        if p.state == TOPPLING:
            p.trate += C["TILT_ACC"]
            p.tilt += p.trate
            if p.tilt >= 1023:
                p.tilt, p.state = 1023, DOWN
        # Kickback plates: reflect the slide and swing the lying pin's body back
        # across the deck (the classic 6-pin-off-the-wall takes out the 10).
        if p.x > C["WALL_X"]:
            p.x, p.vx = C["WALL_X"], -((p.vx * C["WALL_E"]) >> 8)
            if p.ux > 0:
                p.ux = -p.ux
            self.events["wall"] += 1
        elif p.x < -C["WALL_X"]:
            p.x, p.vx = -C["WALL_X"], -((p.vx * C["WALL_E"]) >> 8)
            if p.ux < 0:
                p.ux = -p.ux
            self.events["wall"] += 1
        if p.y > C["DECK_END"]:
            p.state, p.vx, p.vy = OFF, 0, 0

    # Geometry helpers ---------------------------------------------------------
    @staticmethod
    def _caps(p: Body):
        return p.state in (TOPPLING, DOWN)

    @staticmethod
    def _seglen(p: Body):
        return (C["PIN_SEG"] * SIN16[p.tilt >> 6]) >> 14     # Q10

    def _radius(self, body, is_ball):
        if is_ball:
            return C["BALL_R"]
        if self._caps(body) and body.tilt >= 512:
            return C["CAPS_R"]
        return C["PIN_R"]

    def _pair(self, A: Body, a_ball: bool, B: Body, b_ball: bool):
        # The capsule (if any) is the segment side 'S'; the other is the point side 'P'.
        if (not b_ball) and self._caps(B) and not (not a_ball and self._caps(A)):
            S, s_ball, P, p_ball, flip = B, b_ball, A, a_ball, True
        else:
            S, s_ball, P, p_ball, flip = A, a_ball, B, b_ball, False
        sx, sy = S.x >> 6, S.y >> 6
        px, py = P.x >> 6, P.y >> 6
        if not p_ball and self._caps(P):             # both capsules: P uses its midpoint
            half = self._seglen(P) >> 1
            px += (half * P.ux) >> 14
            py += (half * P.uy) >> 14
        qx, qy = sx, sy
        if not s_ball and self._caps(S):
            L = self._seglen(S)
            t = ((px - sx) * S.ux + (py - sy) * S.uy) >> 14
            t = 0 if t < 0 else L if t > L else t
            qx = sx + ((t * S.ux) >> 14)
            qy = sy + ((t * S.uy) >> 14)
        dx, dy = px - qx, py - qy
        if abs(dx) >= 16384 or abs(dy) >= 16384:
            return
        R = self._radius(S, s_ball) + self._radius(P, p_ball)
        d2 = dx * dx + dy * dy
        if d2 >= R * R:
            return
        dist = isqrt(d2)
        if dist == 0:
            nx, ny, dist = 0, 16384, 1
        else:
            nx, ny = tdiv(dx << 14, dist), tdiv(dy << 14, dist)
        dvx, dvy = P.vx - S.vx, P.vy - S.vy
        vn = ((dvx >> 4) * nx + (dvy >> 4) * ny) >> 14         # Q12, <0 = closing
        if a_ball or b_ball:
            self.events["ball_pin"] += 1
        else:
            self.events["pin_pin"] += 1
        if vn < 0:
            # impulse factors: what each side receives, based on the other side's mass
            fP = C["K_FROM_BALL"] if s_ball else (C["K_FROM_PIN_TO_BALL"] if p_ball else C["K_PIN_PIN"])
            fS = C["K_FROM_BALL"] if p_ball else (C["K_FROM_PIN_TO_BALL"] if s_ball else C["K_PIN_PIN"])
            iP = ((-vn) * fP) >> 8                                # Q12 magnitude
            iS = ((-vn) * fS) >> 8
            self.events["max_imp"] = max(self.events["max_imp"], iP, iS)
            self._kick(P, p_ball, iP, nx, ny)
            self._kick(S, s_ball, iS, -nx, -ny)
        # positional push-apart, moving pins only (the ball is treated as heavy)
        ov = R - dist
        p_mov = (not p_ball) and self._caps(P)
        s_mov = (not s_ball) and self._caps(S)
        if p_mov and s_mov:
            ov >>= 1
        if p_mov:
            P.x += (ov * nx) >> 8
            P.y += (ov * ny) >> 8
        if s_mov:
            S.x -= (ov * nx) >> 8
            S.y -= (ov * ny) >> 8

    def _kick(self, body: Body, is_ball, imp, nx, ny):
        dvx = (imp * nx) >> 10                                    # Q12*Q14 -> Q16
        dvy = (imp * ny) >> 10
        if is_ball or body.state in (TOPPLING, DOWN):
            body.vx = sat(body.vx + dvx, 24)
            body.vy = sat(body.vy + dvy, 24)
            return
        if body.state not in (STANDING, WOBBLE):
            return
        self.lfsr = lfsr_next(self.lfsr)
        jit = (((self.lfsr & 0xFF) - 128) * C["JITTER"]) >> 7     # Q14 small-angle
        ux = nx - ((ny * jit) >> 14)
        uy = ny + ((nx * jit) >> 14)
        if imp >= self.j_fall:
            body.state, body.tilt = TOPPLING, 0
            body.trate = C["TILT_RATE0"] + (imp >> C["TILT_IMP_SHIFT"])
            body.ux, body.uy = ux, uy
            body.vx, body.vy = sat(dvx, 24), sat(dvy, 24)
        elif imp >= self.j_wobble:
            body.ux, body.uy = ux, uy
            c = (imp * C["WOBBLE_K"]) >> 8
            if body.state == STANDING:
                body.state = WOBBLE
                body.timer = C["WOBBLE_T"] + ((self.lfsr >> 8) & 0x7F)
                body.chance = min(255, c)
            else:
                body.chance = min(255, body.chance + c)

    def _settle(self):
        self.steps += 1
        busy = self.active
        for p in self.pins:
            if p.state in (WOBBLE, TOPPLING):
                busy = True
            elif p.state == DOWN and (abs(p.vx) > C["V_QUIET"] or abs(p.vy) > C["V_QUIET"]):
                busy = True
        self.quiet = 0 if busy else self.quiet + 1
        if self.quiet >= C["SETTLE_STEPS"] or self.steps >= C["MAX_STEPS"]:
            self.done = True


def simulate(t: Throw, standing=0x3FF, oil_end=None, trace=None):
    w = World.rack(standing, oil_end)
    w.launch(t)
    while not w.done:
        w.substep()
        if trace is not None:
            trace.append(w)
    return w


# ----------------------------------------------------------------- helpers
IN = 65536


def mph(v):
    return int(v * 17.6 * IN / 240)      # mph -> Q16 in/substep


def pins_down(mask):
    return 10 - bin(mask).count("1")


if __name__ == "__main__":
    import sys
    w = simulate(Throw(x0=0, angle=0, speed=mph(17), spin=0))
    print("head-on straight 17mph: standing=%s down=%d steps=%d" % (bin(w.standing_mask()), pins_down(w.standing_mask()), w.steps))
