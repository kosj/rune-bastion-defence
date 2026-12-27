"""Medallion icons of the regions' phenomena (DB.PHENOMENA), in the outlined flat style of the others.

python3 tools/pipeline/make_icons_phenomena.py assets/ui
"""
import math
import os

# canvas / save / poly / line / circle / rot and the outline colour of the other icon scripts
exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "make_icons_ui2.py")).read().split("# sword (damage)")[0])

WHITE = (248, 250, 255, 255)


def disc(rim, face):
    img = canvas()
    d = ImageDraw.Draw(img)
    circle(d, 64, 64, 56, rim)
    circle(d, 64, 64, 47, face, None)
    return img, d


def inside(img, draw):
    """draw(d) on a layer of its own, cut to the disc's face."""
    lay = canvas()
    draw(ImageDraw.Draw(lay))
    m = Image.new("L", img.size, 0)
    ImageDraw.Draw(m).ellipse([P(17, 17), P(111, 111)], fill=255)
    a = lay.split()[3]
    from PIL import ImageChops
    lay.putalpha(ImageChops.multiply(a, m))
    img.alpha_composite(lay)


def wave(y, amp, n=24, ph=0.0):
    return [(10 + i * 108 / n, y + amp * math.sin(ph + i * TAU / 8)) for i in range(n + 1)]


TAU = math.tau

# river in flood: a bridge half under water
img, d = disc((30, 92, 160, 255), (120, 196, 236, 255))
def f(d):
    poly(d, [(18, 50), (64, 38), (110, 50), (110, 60), (64, 48), (18, 60)], (176, 116, 62, 255), w=4)
    for x in (34, 64, 94):
        poly(d, [(x - 4, 50), (x + 4, 50), (x + 4, 92), (x - 4, 92)], (140, 86, 44, 255), w=3)
    for y, c in ((74, (52, 136, 210, 255)), (90, (34, 104, 182, 255))):
        d.polygon([P(*p) for p in wave(y, 5, ph=y) + [(118, 120), (10, 120)]], fill=c)
        line(d, wave(y, 5, ph=y), WHITE, 4)
inside(img, f)
save(img, "ph_flood")

# blizzard: a snowflake in the wind
img, d = disc((70, 120, 190, 255), (150, 204, 242, 255))
for k in range(3):
    a = math.radians(60 * k + 12)
    c, s = math.cos(a), math.sin(a)
    line(d, [(70 - 27 * c, 56 - 27 * s), (70 + 27 * c, 56 + 27 * s)], WHITE, 7)
    for sg in (-1, 1):
        for b in (-0.7, 0.7):
            x, y = 70 + sg * 17 * c, 56 + sg * 17 * s
            line(d, [(x, y), (x + sg * 11 * math.cos(a + b), y + sg * 11 * math.sin(a + b))], WHITE, 5)
for y, x0, x1 in ((88, 26, 74), (98, 40, 92), (32, 24, 44)):
    line(d, [(x0, y), (x1, y - 3)], (232, 244, 255, 230), 5)
save(img, "ph_blizzard")

# full moon
img, d = disc((46, 52, 120, 255), (32, 38, 92, 255))
circle(d, 64, 62, 29, (250, 240, 200, 255), OUTL, 4)
for x, y, r in ((54, 54, 6), (74, 66, 8), (60, 77, 4), (75, 48, 3)):
    circle(d, x, y, r, (222, 206, 158, 255), None)
for x, y, r in ((28, 44, 3), (100, 46, 3), (96, 88, 3.5), (32, 86, 2.5)):
    circle(d, x, y, r, WHITE, None)
save(img, "ph_moon")

# rockslide
img, d = disc((150, 92, 44, 255), (236, 178, 104, 255))
def f(d):
    poly(d, [(8, 34), (40, 48), (62, 82), (100, 100), (120, 124), (8, 124)], (134, 96, 74, 255), w=4)
    line(d, [(18, 60), (44, 78), (56, 98)], (166, 126, 100, 255), 5)
inside(img, f)
for x, y, r, t in ((76, 44, 17, 10), (96, 74, 11, 40), (48, 34, 8, 0)):
    pts = [(x + r * math.cos(i * TAU / 7 + t) * (1.0 if i % 2 else 0.88), y + r * math.sin(i * TAU / 7 + t)) for i in range(7)]
    poly(d, pts, (150, 150, 162, 255), w=4)
    line(d, [(x - r * 0.4, y - r * 0.35), (x + r * 0.15, y - r * 0.5)], (206, 208, 218, 255), 4)
save(img, "ph_rocks")

# eruption
img, d = disc((120, 34, 24, 255), (70, 30, 36, 255))
def f(d):
    poly(d, [(14, 114), (48, 58), (80, 58), (114, 114)], (92, 66, 74, 255), w=4)
    poly(d, [(48, 58), (80, 58), (86, 68), (76, 78), (70, 70), (62, 90), (55, 72), (44, 74)], (255, 122, 30, 255), w=3)
inside(img, f)
for a, l in ((-62, 30), (-90, 36), (-118, 30)):
    r = math.radians(a)
    x, y = 64 + l * math.cos(r), 56 + l * math.sin(r)
    line(d, [(64 + 6 * math.cos(r), 54 + 6 * math.sin(r)), (x, y)], (255, 170, 50, 255), 5)
    circle(d, x, y, 7, (255, 206, 84, 255), OUTL, 3)
save(img, "ph_lava")

# healing spray
img, d = disc((44, 130, 132, 255), (140, 218, 206, 255))
poly(d, [(64, 22), (76, 42), (88, 60), (90, 76), (82, 92), (64, 99), (46, 92), (38, 76), (40, 60), (52, 42)], (70, 158, 226, 255), w=5)
for pts in (((64, 58), (64, 86)), ((50, 72), (78, 72))):
    line(d, pts, WHITE, 8)
for x, y, r in ((28, 62, 4), (99, 56, 5), (32, 84, 3), (96, 84, 3.5)):
    circle(d, x, y, r, WHITE, None)
save(img, "ph_spray")

# haunting: a ghost
img, d = disc((38, 84, 66, 255), (24, 52, 46, 255))
g = [(64 + 27 * math.cos(math.radians(a)), 56 + 29 * math.sin(math.radians(a))) for a in range(180, 361, 12)]
poly(d, g + [(92, 92), (82, 84), (73, 95), (64, 85), (55, 95), (46, 84), (36, 92)], (190, 246, 214, 255), w=5)
for x in (54, 74):
    d.ellipse([P(x - 5, 47), P(x + 5, 62)], fill=(22, 50, 44, 255))
d.ellipse([P(59, 67), P(69, 78)], fill=(22, 50, 44, 255))
save(img, "ph_haunt")

# raiders' ships
img, d = disc((30, 98, 150, 255), (150, 212, 238, 255))
def f(d):
    line(d, [(64, 24), (64, 80)], (110, 68, 36, 255), 6)
    poly(d, [(38, 32), (90, 32), (96, 66), (32, 66)], (246, 236, 214, 255), w=4)
    for x in (45, 72):
        d.polygon([P(x, 34), P(x + 12, 34), P(x + 13, 64), P(x, 64)], fill=(196, 48, 40, 255))
    poly(d, [(22, 72), (106, 72), (92, 94), (36, 94)], (140, 86, 46, 255), w=4)
    d.polygon([P(*p) for p in wave(93, 4) + [(118, 120), (10, 120)]], fill=(40, 116, 192, 255))
    line(d, wave(93, 4), WHITE, 4)
inside(img, f)
save(img, "ph_ships")

# the capital's bell
img, d = disc((168, 56, 48, 255), (222, 92, 70, 255))
circle(d, 64, 94, 8, (184, 122, 34, 255), OUTL, 4)
poly(d, [(64, 26), (76, 32), (84, 48), (86, 72), (96, 86), (32, 86), (42, 72), (44, 48), (52, 32)], (250, 196, 66, 255), w=5)
line(d, [(54, 42), (52, 70)], (255, 236, 160, 255), 5)
line(d, [(42, 76), (86, 76)], (196, 134, 36, 255), 4)
for sg in (-1, 1):
    line(d, [(64 + sg * 36, 44), (64 + sg * 41, 56), (64 + sg * 38, 68)], WHITE, 4)
save(img, "ph_bell")

# darkness: an eye in the abyss
img, d = disc((64, 34, 110, 255), (22, 14, 44, 255))
up = [(22 + i * 84 / 16, 64 - 25 * math.sin(i * math.pi / 16)) for i in range(17)]
lo = [(106 - i * 84 / 16, 64 + 25 * math.sin(i * math.pi / 16)) for i in range(1, 16)]
poly(d, up + lo, (168, 108, 240, 255), w=5)
circle(d, 64, 64, 17, (34, 16, 62, 255), None)
poly(d, [(64, 46), (69, 64), (64, 82), (59, 64)], (238, 214, 255, 255), None)
save(img, "ph_dark")
