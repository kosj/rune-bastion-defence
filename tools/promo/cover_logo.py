# Logo layer for the 630x500 itch cover, drawn at 2x (1260x1000) and composited on every frame.
from PIL import Image, ImageDraw, ImageFont, ImageFilter
W, H = 1260, 1000
F = 'tools/fonts/DelaGothicOne-Regular.ttf'
SUB = 'assets/fonts/ui_black.ttf'
layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
# soft dark band behind the logo so it reads over any frame
band = Image.new('RGBA', (W, H), (0, 0, 0, 0))
bd = ImageDraw.Draw(band)
for y in range(0, 360):
    a = int(150 * (1 - y / 360) ** 1.6)
    bd.line([(0, y), (W, y)], fill=(20, 14, 10, a))
layer.alpha_composite(band)
title = 'RUNE BASTION'
f = ImageFont.truetype(F, 104)
d = ImageDraw.Draw(layer)
tw = d.textbbox((0, 0), title, font=f)[2]
x, y = (W - tw) // 2, 48
# shadow
sh = Image.new('RGBA', (W, H), (0, 0, 0, 0))
ImageDraw.Draw(sh).text((x + 6, y + 10), title, font=f, fill=(0, 0, 0, 200), stroke_width=12, stroke_fill=(0, 0, 0, 200))
layer.alpha_composite(sh.filter(ImageFilter.GaussianBlur(8)))
d.text((x, y), title, font=f, fill=(250, 244, 232, 255), stroke_width=10, stroke_fill=(38, 26, 20, 255))
# red ribbon with the subtitle
sub = 'Defender of the Realm'
fs = ImageFont.truetype(SUB, 56)
sw = d.textbbox((0, 0), sub, font=fs)[2]
rw, rh = sw + 90, 92
rx, ry = (W - rw) // 2, y + 158
d.polygon([(rx + 16, ry), (rx + rw, ry), (rx + rw - 16, ry + rh), (rx, ry + rh)], fill=(214, 64, 48, 255))
d.polygon([(rx + 16, ry), (rx + rw, ry), (rx + rw - 4, ry + 10), (rx + 13, ry + 10)], fill=(236, 98, 78, 255))
d.text(((W - sw) // 2, ry + 10), sub, font=fs, fill=(255, 246, 236, 255), stroke_width=3, stroke_fill=(120, 30, 24, 255))
# small tag at the bottom
tag = 'TOWER DEFENSE  ·  PLAY IN BROWSER'
ft = ImageFont.truetype(SUB, 34)
tgw = d.textbbox((0, 0), tag, font=ft)[2]
bot = Image.new('RGBA', (W, H), (0, 0, 0, 0))
bb = ImageDraw.Draw(bot)
for yy in range(H - 150, H):
    a = int(140 * ((yy - (H - 150)) / 150) ** 1.4)
    bb.line([(0, yy), (W, yy)], fill=(20, 14, 10, a))
layer.alpha_composite(bot)
d.text(((W - tgw) // 2, H - 70), tag, font=ft, fill=(255, 214, 120, 255), stroke_width=3, stroke_fill=(30, 20, 14, 255))
layer.save('/tmp/cover_logo.png')
print('ok', tw, sw, tgw)
