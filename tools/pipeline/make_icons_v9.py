"""Brann's skill badges (same badge style as make_icons_v6.py): the hammer of judgment and the
dawn shield.
usage: python3 make_icons_v9.py assets/ui"""
import math
import os

src = open(os.path.join(os.path.dirname(__file__), "make_icons.py")).read()
exec(src.split("# coin")[0])
from PIL import ImageDraw  # noqa: E402

GOLD = (255, 206, 80, 255)
GOLD_HI = (255, 238, 160, 255)
STEEL = (206, 214, 226, 255)
STEEL_DK = (130, 140, 158, 255)


def badge_bg(d, ring, inner):
    circle(d, 64, 64, 54, ring, OUTL, 5)
    circle(d, 64, 64, 44, inner)


def sun(d, cx, cy, r0, r1, n, col):
    for k in range(n):
        a = k * math.tau / n - math.pi / 2
        w = math.tau / n * 0.28
        pts = [(cx + math.cos(a - w) * r0, cy + math.sin(a - w) * r0), (cx + math.cos(a) * r1, cy + math.sin(a) * r1),
               (cx + math.cos(a + w) * r0, cy + math.sin(a + w) * r0)]
        poly(d, pts, col, OUTL, 3)


def skill_hammer():
    img = canvas(); d = ImageDraw.Draw(img)
    badge_bg(d, (150, 104, 24, 255), (206, 150, 44, 255))
    # the ground breaking in light where the blow lands (lower left)
    for k in range(9):
        a = math.radians(-200 + k * 25)
        x0, y0 = 42 + math.cos(a) * 9, 88 + math.sin(a) * 6
        x1, y1 = 42 + math.cos(a) * 24, 88 + math.sin(a) * 16
        d.line([P(x0, y0), P(x1, y1)], fill=GOLD_HI, width=4 * S)
    circle(d, 42, 88, 8, GOLD_HI, None)
    # haft from the head down to the lower right
    hx, hy = 56, 52
    ex, ey = 92, 96
    d.line([P(hx, hy), P(ex, ey)], fill=OUTL, width=12 * S)
    d.line([P(hx, hy), P(ex, ey)], fill=(250, 246, 236, 255), width=6 * S)
    for t in (0.45, 0.8):
        x, y = hx + (ex - hx) * t, hy + (ey - hy) * t
        d.line([P(x - 3, y + 3), P(x + 3, y - 3)], fill=GOLD, width=5 * S)
    circle(d, ex, ey, 6, GOLD, OUTL, 3)
    # the head, across the haft
    vx, vy = (ex - hx), (ey - hy)
    ln = math.hypot(vx, vy); vx, vy = vx / ln, vy / ln
    ux, uy = -vy, vx
    def q(a, b):
        return (hx + ux * a + vx * b, hy + uy * a + vy * b)
    poly(d, [q(-26, -11), q(24, -11), q(24, 9), q(-26, 9)], STEEL, OUTL, 5)
    poly(d, [q(-22, -7), q(20, -7), q(20, -1), q(-22, -1)], (240, 244, 250, 255), None)
    poly(d, [q(-30, -13), q(-24, -13), q(-24, 11), q(-30, 11)], STEEL_DK, OUTL, 3)
    sun(d, hx, hy, 3, 8, 6, GOLD)
    save(img, "skill_hammer")


def skill_aegis():
    img = canvas(); d = ImageDraw.Draw(img)
    badge_bg(d, (40, 72, 140, 255), (72, 112, 190, 255))
    # rays of dawn behind the shield
    sun(d, 64, 60, 30, 48, 10, GOLD)
    shield = [(64, 22), (94, 32), (90, 70), (64, 102), (38, 70), (34, 32)]
    poly(d, shield, (246, 244, 236, 255), OUTL, 5)
    poly(d, [(64, 30), (86, 37), (83, 68), (64, 92)], (220, 224, 232, 255), None)
    d.line([P(*p) for p in shield + [shield[0]]], fill=OUTL, width=5 * S, joint="curve")
    sun(d, 64, 58, 7, 18, 8, GOLD)
    circle(d, 64, 58, 8, GOLD_HI, OUTL, 3)
    save(img, "skill_aegis")


skill_hammer()
skill_aegis()
