"""itch.io HTML5 upload (ZIP) from the hosted web build: build/web_hosted, or a gh-pages checkout.

itch.io takes one ZIP with index.html at the top (at most 1000 files, 500 MB unpacked, 200 MB per
file) and serves it from its own CDN inside an iframe. That CDN gzips .wasm / .pck / .js / .html on
its own, and it serves any file whose bytes look like gzip with `Content-Encoding: gzip`, so the
browser would inflate our *.gz*.bin parts before the shell's DecompressionStream sees them. So:
- the engine and every pack go in as plain files under their own names, and their entries in the
  shell's file map become "plain" (fetched as they are, no inflating: web/shell.html);
- the gz / br parts and the service worker stay out (in an iframe the shell does not register it);
- the rest (engine JS, worklets, icons, loading art, manifest) is copied as is.
The build id (?v=) stays, so a new upload is never mixed with a cached old one.

Usage: itch_package.py <hosted_dir> <out.zip | -> [--dir <also write the unpacked files here>]
("-": only the unpacked files, no ZIP)
"""
import base64
import gzip
import json
import os
import re
import shutil
import sys
import zipfile

MAX_FILES, MAX_TOTAL, MAX_FILE, MAX_PATH = 1000, 500 * 1024 * 1024, 200 * 1024 * 1024, 240
PART = re.compile(r"\.(gz|br)\d+\.(bin|b64\.txt)$")
SKIP = {"sw.js"}


def read_part(path):
    data = open(path, "rb").read()
    return base64.b64decode(data) if path.endswith(".txt") else data


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    src, out_zip = sys.argv[1], sys.argv[2]
    out_dir = sys.argv[sys.argv.index("--dir") + 1] if "--dir" in sys.argv else out_zip + ".d"
    html = open(os.path.join(src, "index.html"), encoding="utf-8").read()
    m = re.search(r"const GZ = (\{.*?\});[ \t]*// file ->", html)
    if not m:
        sys.exit("index.html: no file map (const GZ = {...}) - is this the hosted build (tools/package_web.py)?")
    gz = json.loads(m.group(1))
    if os.path.exists(out_dir):
        shutil.rmtree(out_dir)
    os.makedirs(out_dir)
    plain = {}
    for name, e in gz.items():
        comp = b"".join(read_part(os.path.join(src, p)) for p in e["parts"])
        raw = gzip.decompress(comp)
        if len(raw) != e["size"]:
            sys.exit(f"{name}: {len(raw)} bytes after inflating, the map says {e['size']}")
        open(os.path.join(out_dir, name), "wb").write(raw)
        plain[name] = {"parts": [name], "size": e["size"], "gz": e["size"], "mime": e["mime"], "plain": True}
        print(f"{name}: {len(raw) / 1e6:.1f} MB")
    for name in sorted(os.listdir(src)):
        p = os.path.join(src, name)
        if name == "index.html" or name in SKIP or PART.search(name) or not os.path.isfile(p):
            continue
        shutil.copy(p, os.path.join(out_dir, name))
    html = html[:m.start(1)] + json.dumps(plain) + html[m.end(1):]
    open(os.path.join(out_dir, "index.html"), "w", encoding="utf-8").write(html)

    files = sorted(os.listdir(out_dir))
    sizes = {f: os.path.getsize(os.path.join(out_dir, f)) for f in files}
    total = sum(sizes.values())
    problems = []
    if len(files) > MAX_FILES:
        problems.append(f"{len(files)} files (itch.io: at most {MAX_FILES})")
    if total > MAX_TOTAL:
        problems.append(f"{total / 1e6:.0f} MB unpacked (itch.io: at most 500 MB)")
    problems += [f"{f}: {s / 1e6:.0f} MB (itch.io: at most 200 MB a file)" for f, s in sizes.items() if s > MAX_FILE]
    problems += [f"{f}: name longer than {MAX_PATH}" for f in files if len(f) > MAX_PATH]
    if problems:
        sys.exit("itch.io limits:\n  " + "\n  ".join(problems))
    if out_zip == "-":
        print(f"wrote {out_dir}: {len(files)} files, {total / 1e6:.0f} MB")
        return
    if os.path.exists(out_zip):
        os.remove(out_zip)
    with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for f in files:
            z.write(os.path.join(out_dir, f), f)
    print(f"wrote {out_zip}: {len(files)} files, {total / 1e6:.1f} MB unpacked, "
          f"{os.path.getsize(out_zip) / 1e6:.1f} MB zip")


if __name__ == "__main__":
    main()
