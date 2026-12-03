"""M0 fixed-point model foundation. Pin impulse/wobble integration is still M1 work."""
from dataclasses import dataclass
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = (ROOT / "rtl" / "bowling_pkg.sv").read_text()
CONSTANTS = {
    name: int(value)
    for name, value in re.findall(r"localparam integer (\w+) = (\d+);", PACKAGE)
}
C = CONSTANTS


def pin_centers():
    half = C["PIN_HALF_SPACING"]
    columns = (0, -1, 1, -2, 0, 2, -3, -1, 1, 3)
    rows = (0, 1, 1, 2, 2, 2, 3, 3, 3, 3)
    offsets = (0, C["PIN_ROW_1"], C["PIN_ROW_2"], C["PIN_ROW_3"])
    return [(column * half, C["HEAD_PIN_Y"] + offsets[row])
            for column, row in zip(columns, rows)]


def ball_pin_overlap(x, y, index):
    px, py = pin_centers()[index]
    radius = C["BALL_RADIUS"] + C["PIN_RADIUS"]
    return (x - px) ** 2 + (y - py) ** 2 <= radius ** 2


@dataclass
class Ball:
    x: int = 0
    y: int = 0
    vx: int = 0
    vy: int = 320
    gutter: bool = False
    pit: bool = False


def step_ball(ball):
    """Basic geometry/gutter scaffold; full skid/hook and impulse response follow in M1."""
    if ball.pit:
        return
    ball.y += ball.vy
    if not ball.gutter:
        ball.x += ball.vx
        if abs(ball.x) >= C["LANE_HALF"]:
            ball.gutter = True
            ball.x = -C["LANE_HALF"] if ball.x < 0 else C["LANE_HALF"]
            ball.vx = 0
    ball.pit = ball.y > C["DECK_END"]


def self_check():
    pins = pin_centers()
    assert len(set(pins)) == 10
    assert pins[0] == (0, 720 * 256)
    assert pins[6][0] == -18 * 256 and pins[9][0] == 18 * 256
    assert C["LANE_HALF"] * 2 == round(41.5 * 256)
    assert C["BALL_RADIUS"] + C["PIN_RADIUS"] < 12 * 256
    assert sum(ball_pin_overlap(0, C["HEAD_PIN_Y"], i) for i in range(10)) == 1
    ball = Ball(x=C["LANE_HALF"]-1, vx=2)
    step_ball(ball)
    assert ball.gutter and ball.vx == 0
    for _ in range(10):
        step_ball(ball)
    assert ball.gutter
    ball = Ball()
    for _ in range(1000):
        step_ball(ball)
    assert ball.pit
    print("PASS shared geometry, head-pin isolation, irreversible gutter, and pit scaffold")
    print("Pin collision impulses, wobble, lane friction and statistics are not yet implemented.")


if __name__ == "__main__":
    self_check()
