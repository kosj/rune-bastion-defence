"""Check that every imported texture was made with the settings its .import file asks for.

  python3 tools/check_imports.py [--fix]

Godot decides what to import again from time stamps and hashes; after tools/patch_imports.py rewrites
the settings, a fresh checkout (CI) sometimes kept the first, lossless import of some textures. The
game looks the same, but the download chunks grow past their budgets. The .ctex holds the picture as
WebP: a VP8L chunk is lossless, VP8 is lossy. Prints the stale ones and exits with 1; --fix also
deletes them, so the next import makes them again."""
import glob
import os
import re
import sys

fix = "--fix" in sys.argv
stale, seen = [], 0
for f in sorted(glob.glob("assets/**/*.import", recursive=True)):
    s = open(f, encoding="utf-8").read()
    m = re.search(r"^compress/mode=(\d)", s, re.M)
    p = re.search(r'^path="res://([^"]+\.ctex)"', s, re.M)
    if not m or not p or m.group(1) not in "01":
        continue
    seen += 1
    want = "VP8L" if m.group(1) == "0" else "VP8 "
    ctex = p.group(1)
    if not os.path.exists(ctex):
        stale.append((f, ctex, "missing"))
        continue
    d = open(ctex, "rb").read(4096)
    i = d.find(b"RIFF")
    if i < 0:
        continue  # (stored another way: PNG or raw)
    # the first picture chunk after RIFF....WEBP; a lossy picture with alpha starts with VP8X
    j = i + 12
    kind = d[j:j + 4].decode("latin1")
    if kind == "VP8X":
        whole = open(ctex, "rb").read()
        kind = "VP8L" if b"VP8L" in whole[i:i + 200] else "VP8 "
    if kind in ("VP8L", "VP8 ") and kind != want:
        stale.append((f, ctex, "%s, asked for %s" % (kind.strip(), want.strip())))
for f, ctex, why in stale:
    print("STALE", f[:-7], why)
    if fix:
        base = re.sub(r"\.ctex$", "", ctex)
        for x in glob.glob(glob.escape(base) + "*"):
            os.remove(x)
        md5 = re.sub(r"\.ctex$", ".md5", ctex)
        if os.path.exists(md5):
            os.remove(md5)
print("%d textures checked, %d stale" % (seen, len(stale)))
sys.exit(1 if stale else 0)
