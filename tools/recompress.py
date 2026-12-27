"""Re-encodes the lossless textures of an exported pack smaller, pixel for pixel the same
(called by tools/split_pck.py; needs Pillow).

Godot writes lossless textures as WebP with its encoder's default effort. The same pixels at
"method 5" take about 6% less (ORM maps, UI pictures). Normal maps lose another few percent with
their blue channel set to a constant: Godot's shaders work out Z from X and Y and never read it
(scene.glsl: "always ignore Z"), but it was stored, mipmap by mipmap. It has to happen here, after
the import: the importer needs Z to build the mipmaps.

Every result is decoded again and compared with the original; anything that is not smaller, not
identical or not lossless WebP stays as it was."""
import hashlib
import io
import os
import re
import struct
from concurrent.futures import ProcessPoolExecutor

NORMAL = re.compile(r"_normal\.png-[0-9a-f]{32}\.ctex$")


def _encode(raw, normal):
    from PIL import Image, ImageChops
    if raw[:4] != b"RIFF" or raw[8:12] != b"WEBP" or b"VP8L" not in raw[12:64]:
        return raw  # lossy: leave it alone
    im = Image.open(io.BytesIO(raw))
    im.load()
    if im.mode not in ("RGB", "RGBA"):
        return raw
    want = im
    if normal and im.mode == "RGB":
        r, g, _ = im.split()
        want = Image.merge("RGB", (r, g, Image.new("L", im.size, 255)))
    out = io.BytesIO()
    want.save(out, "WEBP", lossless=True, quality=75, method=5, exact=True)
    new = out.getvalue()
    if len(new) >= len(raw):
        return raw
    back = Image.open(io.BytesIO(new)).convert(want.mode)
    if back.size != want.size or ImageChops.difference(back, want).getbbox(alpha_only=False):
        return raw
    return new


def _texture(job):
    """One .ctex: header, then a size and a WebP file per mipmap."""
    path, d = job
    if d[:4] != b"GST2" or len(d) < 52:
        return None
    fmt, _, _, mips, _ = struct.unpack_from("<IHHII", d, 36)
    if fmt != 2:  # WebP
        return None
    o = 52
    out = bytearray(d[:52])
    for _ in range(mips + 1):
        n, = struct.unpack_from("<I", d, o)
        new = _encode(d[o + 4:o + 4 + n], bool(NORMAL.search(path)))
        o += 4 + n
        out += struct.pack("<I", len(new)) + new
    if o != len(d) or len(out) >= len(d):
        return None
    return bytes(out)


def shrink(entries):
    """Rewrites the textures among the pack entries (split_pck.read_pack) in place."""
    try:
        import PIL  # noqa: F401
    except ImportError:
        print("recompress: Pillow is missing (pip install pillow), textures stay as exported")
        return
    todo = [e for e in entries if e["path"].endswith(".ctex")]
    before = sum(len(e["data"]) for e in todo)
    with ProcessPoolExecutor(os.cpu_count() or 2) as ex:
        for e, new in zip(todo, ex.map(_texture, [(e["path"], e["data"]) for e in todo], chunksize=2)):
            if new:
                e["data"] = new
                e["md5"] = hashlib.md5(new).digest()
    after = sum(len(e["data"]) for e in todo)
    print("recompress: %d textures %.2f -> %.2f MB" % (len(todo), before / 1e6, after / 1e6))
