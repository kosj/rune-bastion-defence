"""Elite challenge glyph (a violet shield with three gold rank chevrons), in the make_icons_ui2.py style.
usage: python3 make_icons_v8.py assets/ui"""
import os

src = open(os.path.join(os.path.dirname(__file__), "make_icons_ui2.py")).read()
exec(src.split("poly(d, [(18, 26)")[0].split("\nimg = canvas()")[0])
from PIL import ImageDraw  # noqa: E402

GOLD = (246, 190, 60, 255)
GOLD_HI = (255, 230, 140, 255)
VIOLET = (120, 64, 170, 255)
VIOLET_HI = (168, 112, 214, 255)

img = canvas(); d = ImageDraw.Draw(img)
shield = [(64, 10), (110, 24), (106, 72), (64, 118), (22, 72), (18, 24)]
poly(d, shield, VIOLET)
# lit left half
poly(d, [(64, 16), (64, 110), (28, 70), (25, 28)], VIOLET_HI, None)
d.line([P(*p) for p in shield + [shield[0]]], fill=OUTL, width=5 * S, joint="curve")
# three chevrons
for k, y in enumerate((38, 60, 82)):
    pts = [(34, y), (64, y + 14), (94, y), (94, y + 12), (64, y + 26), (34, y + 12)]
    poly(d, pts, GOLD, OUTL, 4)
    line(d, [(40, y + 5), (62, y + 15)], GOLD_HI, 3)
save(img, "ic_elite")
