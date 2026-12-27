#!/usr/bin/env python3
"""녹화한 장면(tools/promo/make_media.sh)을 GIF, 스크린샷, 커버, 짧은 영상으로 만듭니다.
사용: media.py <녹화 폴더> <docs/itch/media>"""
import glob
import os
import shutil
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SRC, OUT = sys.argv[1], sys.argv[2]
ONLY = sys.argv[3].split(",") if len(sys.argv) > 3 else ["gif", "screens", "cover", "trailer"]
LOGO = "tools/fonts/DelaGothicOne-Regular.ttf"
UI = "assets/fonts/ui_black.ttf"
COVER = (14, 74)  # 커버에 쓰는 프레임(초당 15장): 고블린이 달려들어 쓰러질 때까지
COVER_STILL = 30  # 커버의 첫 프레임: 카엘이 고블린을 베는 순간
GIF_MAX = 3_000_000  # itch.io가 권하는 커버 크기. 본문 GIF도 같은 기준으로 둡니다
CREAM, GOLD, DARK = (250, 244, 232, 255), (255, 214, 120, 255), (30, 20, 14, 255)


def scenes(kind):
    rows = [ln.split() for ln in open("tools/promo/scenes.txt", encoding="utf-8") if ln.startswith(kind + " ")]
    return [r[1] for r in rows]


def option(name, key, default):
    """scenes.txt의 그 장면 줄에 적힌 key=값"""
    for ln in open("tools/promo/scenes.txt", encoding="utf-8"):
        w = ln.split()
        if len(w) > 2 and w[1] == name:
            for o in w[3:]:
                if o.startswith(key + "="):
                    return o[len(key) + 1:]
    return default


def frames(name):
    return sorted(glob.glob(f"{SRC}/{name}/f*.jpg"))


def ff(*a, **k):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *a], check=True, **k)


def gif(seq, out, w, h, step, fps):
    """팔레트 하나로 GIF를 만들고, 상한을 넘으면 색과 압축 손실(gifsicle)을, 그래도 넘으면 프레임을 줄입니다."""
    tmp = f"{SRC}/_gif_{os.path.basename(out)}"
    made = 0
    for colors, lossy, st in [(256, 0, step), (224, 25, step), (192, 45, step), (160, 65, step), (128, 90, step), (128, 90, (step * 3 + 1) // 2)]:
        if st != made:
            shutil.rmtree(tmp, ignore_errors=True)
            os.makedirs(tmp)
            for n, im in enumerate(seq(st)):
                im.convert("RGB").resize((w, h), Image.LANCZOS).save(f"{tmp}/{n:04d}.png", compress_level=1)
            made = st
        rate = fps * step / st
        ff("-framerate", str(rate), "-i", f"{tmp}/%04d.png", "-lavfi",
           f"split[a][b];[a]palettegen=max_colors={colors}:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle",
           "-loop", "0", out)
        if lossy:
            subprocess.run(["gifsicle", "-O3", f"--lossy={lossy}", "-b", out], check=True, stderr=subprocess.DEVNULL)
        if os.path.getsize(out) <= GIF_MAX:
            break
    shutil.rmtree(tmp)
    mb = os.path.getsize(out) / 1e6
    print(f"{out}: {mb:.2f} MB, {colors} colours, lossy {lossy}, {rate:.0f} fps" + ("" if mb <= GIF_MAX / 1e6 else "  ** 상한을 넘음: 장면을 줄이세요"), flush=True)


def text(d, xy, s, font, fill, stroke, anchor="la"):
    d.text(xy, s, font=font, fill=fill, stroke_width=stroke, stroke_fill=DARK, anchor=anchor)


def logo(w, h, tag):
    """커버와 영상 첫 화면에 얹는 제목(투명 배경). 2배로 그려 줄입니다."""
    W, H = w * 2, h * 2
    lay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    band = H * 36 // 100
    for y in range(band):
        d.line([(0, y), (W, y)], fill=(20, 14, 10, int(150 * (1 - y / band) ** 1.6)))
    for y in range(H - H * 15 // 100, H):
        k = (y - (H - H * 15 // 100)) / (H * 15 / 100)
        d.line([(0, y), (W, y)], fill=(20, 14, 10, int(150 * k ** 1.4)))
    size = 10
    while ImageFont.truetype(LOGO, size + 2).getlength("RUNE BASTION") < min(W * 0.86, H * 1.25):
        size += 2
    f = ImageFont.truetype(LOGO, size)
    x, y = W // 2, int(H * 0.05)
    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(sh).text((x + 6, y + 10), "RUNE BASTION", font=f, fill=(0, 0, 0, 200), stroke_width=12, stroke_fill=(0, 0, 0, 200), anchor="ma")
    lay.alpha_composite(sh.filter(ImageFilter.GaussianBlur(8)))
    d = ImageDraw.Draw(lay)
    d.text((x, y), "RUNE BASTION", font=f, fill=CREAM, stroke_width=max(size // 10, 6), stroke_fill=(38, 26, 20, 255), anchor="ma")
    ft = ImageFont.truetype(UI, int(H * 0.044))
    text(d, (W // 2, H - int(H * 0.045)), tag, ft, GOLD, 5, "ms")
    return lay.resize((w, h), Image.LANCZOS)


def clip_gif(name):
    a, b = map(int, option(name, "gif", "0:150").split(":"))
    fs = frames(name)[a:b]
    gif(lambda st: (Image.open(f) for f in fs[::st]), f"{OUT}/{name}.gif", 540, 304, 2, 15)


def make_gifs():
    with ProcessPoolExecutor(3) as ex:
        list(ex.map(clip_gif, [n for n in scenes("clip") if option(n, "gif", "") != "no"]))


def make_screens():
    for name in scenes("shot") + scenes("menu"):
        fs = sorted(glob.glob(f"{SRC}/{name}/f*.jpg") + glob.glob(f"{SRC}/{name}/f*.png"))
        im = Image.open(fs[min(int(option(name, "pick", len(fs) * 3 // 5)), len(fs) - 1)]).convert("RGB")
        im.save(f"{OUT}/screens/{name}.jpg", quality=88, optimize=True)
        print(f"{OUT}/screens/{name}.jpg {im.size} {os.path.getsize(f'{OUT}/screens/{name}.jpg') // 1024} KB")


def make_cover():
    lay = logo(630, 500, "TOWER DEFENSE  ·  FREE BROWSER DEMO")
    fs = frames("cover")[COVER[0]:COVER[1]]

    def one(f):
        im = Image.open(f).convert("RGBA").resize((630, 500), Image.LANCZOS)
        im.alpha_composite(lay)
        return im

    # 마우스를 올리기 전에는 첫 프레임만 보이므로 싸움이 한창인 장면에서 시작합니다
    still = COVER_STILL - COVER[0]
    order = fs[still:] + fs[:still]

    def seq(st):
        ims = [one(f) for f in order[::st]]
        cut = len(fs[still:]) // st  # 녹화의 끝과 처음이 만나는 곳을 여섯 프레임으로 잇습니다
        for k in range(6):
            i = cut - 6 + k
            if 0 <= i < len(ims) and cut < len(ims):
                ims[i] = Image.blend(ims[i], ims[cut], (k + 1) / 7)
        return ims

    one(fs[still]).convert("RGB").save(f"{OUT}/cover_630x500.png", optimize=True)
    gif(seq, f"{OUT}/cover_630x500.gif", 630, 500, 1, 15)


CAPTIONS = {
    "siege": "Hold the road",
    "harbor": "Events change the battlefield",
    "lava": "The land fights too",
    "moonwood": "Lead a hero in the field",
    "boss_troll": "Four bosses",
    "lich": "Eleven regions",
}


def make_trailer():
    """1280x720, 30fps: 제목, 전투 장면 여섯, 끝 화면. 음악은 게임의 전투 음악입니다."""
    W, H, FPS = 1280, 720, 30
    tmp = f"{SRC}/_trailer"
    shutil.rmtree(tmp, ignore_errors=True)
    os.makedirs(tmp)
    n = 0

    def put(im):
        nonlocal n
        im.convert("RGB").save(f"{tmp}/{n:05d}.jpg", quality=94)
        n += 1

    cov = [Image.open(f).convert("RGBA") for f in frames("cover")]

    def wide(im):  # 1260x1000 -> 16:9, 가운데 아래쪽
        w, h = im.size
        ch = w * 9 // 16
        top = (h - ch) * 2 // 3
        return im.crop((0, top, w, top + ch)).resize((W, H), Image.LANCZOS)

    head = logo(W, H, "A FANTASY TOWER DEFENSE")
    for i in range(int(3.0 * FPS)):
        im = wide(cov[min(i // 2, len(cov) - 1)])
        lay = head.copy()
        a = min(i / 12, 1.0)
        lay.putalpha(lay.getchannel("A").point(lambda v, a=a: int(v * a)))
        im.alpha_composite(lay)
        put(im)
    f = ImageFont.truetype(UI, 46)
    for name in ["siege", "harbor", "moonwood", "lava", "boss_troll", "lich"]:
        cap = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        text(ImageDraw.Draw(cap), (56, H - 58), CAPTIONS[name], f, CREAM, 6, "ls")
        for i, p in enumerate(frames(name)[3:141]):
            im = Image.open(p).convert("RGBA")
            a = min(max((i - 6) / 10, 0.0), 1.0)
            c = cap.copy()
            c.putalpha(c.getchannel("A").point(lambda v, a=a: int(v * a)))
            im.alpha_composite(c)
            put(im)
    tail = logo(W, H, "FREE DEMO IN YOUR BROWSER  ·  FULL GAME FOR WINDOWS & LINUX")
    for i in range(int(4.0 * FPS)):
        im = wide(cov[min(len(cov) // 2 + i // 2, len(cov) - 1)])
        im.alpha_composite(tail)
        put(im)
    secs = n / FPS
    ff("-framerate", str(FPS), "-i", f"{tmp}/%05d.jpg", "-i", "assets/audio/music/battle.ogg", "-t", f"{secs:.2f}",
       "-af", f"afade=t=in:d=0.4,afade=t=out:st={secs - 2.5:.2f}:d=2.5", "-c:v", "libx264", "-preset", "slow", "-crf", "26",
       "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", f"{OUT}/trailer.mp4")
    shutil.rmtree(tmp)
    print(f"{OUT}/trailer.mp4: {secs:.0f}s, {os.path.getsize(f'{OUT}/trailer.mp4') / 1e6:.1f} MB")


for k, fn in {"gif": make_gifs, "screens": make_screens, "cover": make_cover, "trailer": make_trailer}.items():
    if k in ONLY:
        fn()
