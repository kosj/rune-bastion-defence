"""Load the itch.io package the way itch.io serves it: inside an iframe from another origin, with the
CDN's own gzip (Content-Encoding: gzip on .wasm / .pck / .js / .html), in headless Chrome.
Checks that the engine starts, that every download chunk arrives through the "plain" entries, that no
service worker is registered and that nothing throws.

Usage: itch_frame_test.py <unpacked itch dir (tools/itch_package.py --dir)> <out_prefix> [w h]
Exit 1 on failure (CI). Screenshots: <out_prefix>_frame_title.png, <out_prefix>_frame_world.png
"""
import asyncio
import functools
import gzip
import http.server
import os
import sys
import threading
import time

from playwright.async_api import async_playwright

d, out = sys.argv[1], sys.argv[2]
W = int(sys.argv[3]) if len(sys.argv) > 3 else 1280
H = int(sys.argv[4]) if len(sys.argv) > 4 else 720
GAME, PORTAL = 8771, 8772  # 127.0.0.1 vs localhost: two origins, like itch.io and html.itch.zone
CDN_GZIP = (".wasm", ".pck", ".js", ".html")
_cache = {}


class Cdn(http.server.SimpleHTTPRequestHandler):
    """Static files, gzipped on the way out like the itch.io CDN."""

    def log_message(self, *a):
        pass

    def do_GET(self):
        path = self.translate_path(self.path.split("?")[0])
        if not path.endswith(CDN_GZIP) or not os.path.isfile(path) or "gzip" not in self.headers.get("Accept-Encoding", ""):
            return super().do_GET()
        if path not in _cache:
            _cache[path] = gzip.compress(open(path, "rb").read(), 6)
        body = _cache[path]
        self.send_response(200)
        self.send_header("Content-Type", self.guess_type(path))
        self.send_header("Content-Encoding", "gzip")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


PAGE = f"""<!doctype html><html><body style="margin:0;background:#222">
<iframe id="game" src="http://127.0.0.1:{GAME}/index.html" width="{W}" height="{H}" frameborder="0"
 allow="autoplay; fullscreen *; geolocation; microphone; camera; midi; monetization; xr-spatial-tracking; gamepad; gyroscope; accelerometer; xr; cross-origin-isolated"
 allowfullscreen scrolling="no"></iframe></body></html>"""


class Portal(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def serve(port, handler, host):
    http.server.ThreadingHTTPServer((host, port), handler).serve_forever()


threading.Thread(target=serve, args=(GAME, functools.partial(Cdn, directory=d), "127.0.0.1"), daemon=True).start()
threading.Thread(target=serve, args=(PORTAL, Portal, "127.0.0.1"), daemon=True).start()


async def main():
    fails = []
    async with async_playwright() as p:
        b = await p.chromium.launch(executable_path=os.environ.get("CHROME", "/usr/bin/google-chrome"), headless=True,
                                    args=["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader",
                                          "--ignore-gpu-blocklist", "--autoplay-policy=no-user-gesture-required"])
        ctx = await b.new_context(viewport={"width": W, "height": H}, locale="en-US")
        pg = await ctx.new_page()
        pg.set_default_timeout(120000)
        t0 = time.time()
        marks, errors, plain, encoded = {}, [], set(), set()

        def on_console(m):
            t = m.text
            if "RB_MARK" in t:
                marks.setdefault(t.split()[1], time.time() - t0)
            if "[RB] fetched" in t:
                print("T+%.1fs %s" % (time.time() - t0, t))
                if "(plain)" in t:
                    plain.add(t.split()[2])
            if "mounted" in t:
                print("T+%.1fs %s" % (time.time() - t0, t))
            if m.type == "error" or "SCRIPT ERROR" in t or "USER ERROR" in t:
                errors.append(t[:300])
        pg.on("console", on_console)
        pg.on("pageerror", lambda e: errors.append("pageerror: %s" % e))

        async def on_response(r):
            if r.url.split("?")[0].endswith((".wasm", ".pck")):
                if (await r.all_headers()).get("content-encoding") == "gzip":
                    encoded.add(r.url.split("/")[-1].split("?")[0])
        pg.on("response", lambda r: asyncio.ensure_future(on_response(r)))

        async def wait_mark(name, limit):
            for _ in range(limit * 10):
                if name in marks:
                    return True
                await pg.wait_for_timeout(100)
            return False

        await pg.goto(f"http://localhost:{PORTAL}/")
        fr = None
        for _ in range(100):
            fr = next((f for f in pg.frames if f.url.startswith(f"http://127.0.0.1:{GAME}/")), None)
            if fr:
                break
            await pg.wait_for_timeout(100)
        if not fr:
            sys.exit("the game frame did not load")
        if not await wait_mark("menu_first_frame", 180):
            fails.append("no title screen within 180 s")
        else:
            print("title after %.1fs" % marks["menu_first_frame"])
            await pg.wait_for_timeout(2500)
            await pg.screenshot(path=out + "_frame_title.png")
        if not await wait_mark("menu_world_built", 300):
            fails.append("the streamed chunks never finished (no menu_world_built)")
        else:
            await pg.wait_for_timeout(2500)
            await pg.screenshot(path=out + "_frame_world.png")
        info = await fr.evaluate("""async () => ({
            framed: typeof RB_FRAMED !== 'undefined' && RB_FRAMED,
            sw: navigator.serviceWorker ? (await navigator.serviceWorker.getRegistrations()).length : -1,
            chunks: window.rbChunks ? window.rbChunks() : '',
            pack: window.RB_PACK })""")
        print("frame:", info)
        print("plain fetches:", sorted(plain))
        print("served with Content-Encoding: gzip:", sorted(encoded))
        if not info["framed"]:
            fails.append("the page did not notice it runs in an iframe")
        if info["sw"] != 0:
            fails.append("a service worker was registered inside the iframe")
        not_ready = [c for c in info["chunks"].split(";") if c and c.split(":")[1] != "ready"]
        if info["chunks"] in ("", "none") or not_ready:
            fails.append("chunks not ready: %s" % (not_ready or info["chunks"]))
        if "index.wasm" not in plain or (info["pack"] + ".pck") not in plain:
            fails.append("the engine / core pack did not come through the plain entries")
        if errors:
            fails.append("errors:\n    " + "\n    ".join(errors[:10]))
        await b.close()
    print("SUMMARY", {k: round(v, 1) for k, v in marks.items()})
    if fails:
        print("ITCH FRAME FAIL\n  " + "\n  ".join(fails))
        sys.exit(1)
    print("ITCH FRAME OK")


asyncio.run(main())
