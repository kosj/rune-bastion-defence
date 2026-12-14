# Usage (README "itch.io 배포"):
#   1. record the title without its UI, hero centred, camera held still (2x the cover size):
#      printf '[display]\n\nwindow/size/viewport_width=1260\nwindow/size/viewport_height=1000\n' > override.cfg
#      record.sh /tmp/cov 15 -- --path . --resolution 1260x1000 res://scenes/test_runner.tscn -- \
#        mode=menu progress=1 hq=1 cover=1 cover_cam=13.3 max_t=21     (then delete override.cfg)
#   2. python3 tools/promo/cover_logo.py
#   3. python3 tools/promo/make_cover_gif.py /tmp/cov 188 302 222 15 cover_630x500.gif 1 256 bayer:bayer_scale=4
#      args: frames, first..last, the still shown before hover, fps, out, frame step, colours, dither
# A still camera matters: with the orbit on, every pixel changes each frame and the GIF was 13 MB.
# itch cover GIF (630x500): frames a..b of the cover recording, logo on top, the loop closed with a
# short cross-fade, a chosen still as the first frame (itch shows the first frame until hover).
import sys, glob, os, subprocess, shutil
from PIL import Image
src, a, b, still, fps, out = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), float(sys.argv[5]), sys.argv[6]
step = float(sys.argv[7]) if len(sys.argv) > 7 else 1.0
colors = sys.argv[8] if len(sys.argv) > 8 else '256'
dither = sys.argv[9] if len(sys.argv) > 9 else 'sierra2_4a'
fs = sorted(glob.glob(src + '/f*.png'))
logo = Image.open('/tmp/cover_logo.png')  # from tools/promo/cover_logo.py.resize((630, 500), Image.LANCZOS)
def load(i):
    im = Image.open(fs[i]).convert('RGBA').resize((630, 500), Image.LANCZOS)
    im.alpha_composite(logo)
    return im.convert('RGB')
n_f = int((b - a) / step)
idx = [a + int(round(k * step)) for k in range(n_f)]
frames = [load(i) for i in idx]
# close the loop: the last X frames fade into the frames just before the start
X = 6
pre = [load(max(a - int(round((X - k) * step)), 0)) for k in range(X)]
for k in range(X):
    t = (k + 1) / (X + 1)
    frames[-X + k] = Image.blend(frames[-X + k], pre[k], t)
# the still first (itch shows it until hover), then the loop from the frames after the pre-roll
first = load(still)
seq = [first] + frames
tmp = '/tmp/cover_seq'
shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
for n, im in enumerate(seq):
    im.save(f'{tmp}/c{n:04d}.png')
first.save(out.replace('.gif', '_still.png'))
pal = '/tmp/cover_pal.png'
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-framerate', str(fps), '-i', f'{tmp}/c%04d.png', '-vf', 'palettegen=max_colors=' + colors + ':stats_mode=full', pal], check=True)
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-framerate', str(fps), '-i', f'{tmp}/c%04d.png', '-i', pal, '-lavfi',
    'paletteuse=dither=' + dither + ':diff_mode=rectangle', '-loop', '0', out], check=True)
print(out, len(seq), 'frames', round(os.path.getsize(out) / 1e6, 2), 'MB')
