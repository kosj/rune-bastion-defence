#!/usr/bin/env bash
# Build pipeline: import -> role-aware texture settings -> Web export (desktop pack) ->
# mobile pack (ETC2 textures, built in a throw-away copy of the project) -> download chunks of each
# pack (tools/split_pck.py, scripts/data/pack_chunks.gd) -> gzip/Brotli parts for hosting ->
# itch.io ZIP (build/rune-bastion-itch.zip, tools/itch_package.py).
#   GODOT=<binary>   Godot 4.7 editor binary (default: godot)
#   MOBILE_PACK=0    skip the mobile pack
#   BUILD_ID=<id>    cache-busting id for the part URLs (default: timestamp + git hash)
#   RB_WEB_TEMPLATE=<zip>  export with this engine template (the size-optimized one from
#                    tools/engine/build_template.sh) instead of the official one
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
GODOT=${GODOT:-godot}
BUILD_ID=${BUILD_ID:-$(date +%Y%m%d%H%M)-$(git rev-parse --short HEAD 2>/dev/null || echo local)}

# the output folder is not part of the project: without this, the pictures of the previous build were
# imported as assets by the next one and packed into the game
mkdir -p build && touch build/.gdignore

echo "== import"
timeout 1800 $GODOT --headless --path . --import >/dev/null 2>&1 || true

echo "== texture import settings (role-aware: lossy albedo, lossless normal/ORM; no VRAM compression)"
python3 tools/patch_imports.py
# The second import does not always redo every texture (CI, 2026-12-14: some stayed lossless, the
# stage1 chunk went over its budget and the deploy stopped). check_imports.py compares each imported
# texture with its settings; stale ones are dropped and imported again
ok=0
for pass in 1 2 3; do
  timeout 1800 $GODOT --headless --path . --import >/dev/null 2>&1 || true
  if python3 tools/check_imports.py --fix; then ok=1; break; fi
done
if [ "$ok" != 1 ]; then echo "build_web: textures still imported with the wrong settings after 3 passes"; exit 1; fi

echo "== export (desktop pack)"
rm -rf build/web && mkdir -p build/web
if [ -n "${RB_WEB_TEMPLATE:-}" ] && [ -f "$RB_WEB_TEMPLATE" ]; then
  # size-optimized engine (tools/engine/web_template.env): point the Web preset at it for this
  # export only; tools/engine/check_classes.py has made sure the game uses nothing it leaves out
  echo "   engine template: $RB_WEB_TEMPLATE"
  cp export_presets.cfg "$ROOT/build/export_presets.cfg.orig"
  trap 'cp "$ROOT/build/export_presets.cfg.orig" "$ROOT/export_presets.cfg"' EXIT
  python3 - "$(readlink -f "$RB_WEB_TEMPLATE")" <<'PY'
import re, sys
s = open("export_presets.cfg").read()
a = s.index("[preset.0.options]")
b = s.index("[preset.", a + 1) if "[preset." in s[a + 1:] else len(s)
sec = re.sub(r'custom_template/release="[^"]*"', 'custom_template/release="%s"' % sys.argv[1], s[a:b], count=1)
open("export_presets.cfg", "w").write(s[:a] + sec + s[b:])
PY
fi
timeout 1800 $GODOT --headless --path . --export-release "Web" build/web/index.html 2>&1 | grep -vE "ALSA|audio" | tail -5 || true
if [ -f "$ROOT/build/export_presets.cfg.orig" ]; then
  cp "$ROOT/build/export_presets.cfg.orig" export_presets.cfg
  rm -f "$ROOT/build/export_presets.cfg.orig"
  trap - EXIT
fi
ls -la build/web/index.wasm

if [ "${MOBILE_PACK:-1}" = "1" ]; then
  echo "== mobile pack (ETC2 / EAC textures, size caps for phones)"
  TMP=$(mktemp -d)
  MP="$TMP/rb_mobile"
  mkdir -p "$MP"
  tar --exclude=./build --exclude=./.git -cf - . | (cd "$MP" && tar -xf -)
  (
    cd "$MP"
    # lighter towers / castle / portal for phones; drop the textures extracted from the desktop
    # meshes so the re-baked maps of the phone meshes are extracted instead
    for g in mobile/models/*.glb; do
      n=$(basename "$g" .glb)
      cp "$g" "assets/models/$n.glb"
      rm -f assets/models/${n}_albedo.png* assets/models/${n}_normal.png* assets/models/${n}_orm.png*
      # a GLB identical to the desktop one keeps its import hash: drop the cached import too, or its
      # maps are never extracted again and the model ships untextured
      rm -f .godot/imported/$n.glb-*
      # distance meshes of the phone mesh (tools/pipeline/make_lods.sh)
      if [ -f "mobile/lods/$n.lods" ]; then cp "mobile/lods/$n.lods" assets/lods/; fi
    done
    timeout 1800 $GODOT --headless --path . --import >/dev/null 2>&1 || true
    python3 tools/patch_imports.py --mobile
    # only the mobile (ETC2/ASTC) variants are needed in this pack
    grep -q "import_s3tc_bptc" project.godot || \
      sed -i 's#^textures/vram_compression/import_etc2_astc=true#textures/vram_compression/import_etc2_astc=true\ntextures/vram_compression/import_s3tc_bptc=false#' project.godot
    timeout 1800 $GODOT --headless --path . --import >/dev/null 2>&1 || true
  )
  timeout 1800 $GODOT --headless --path "$MP" --export-pack "WebMobile" "$ROOT/build/web/index_mobile.pck" 2>&1 | grep -vE "ALSA|audio" | tail -3 || true
  rm -rf "$TMP"
fi
echo "== split into download chunks: core (title) / menu / stage1 / towers / world"
if [ -f build/web/index_mobile.pck ]; then
  python3 tools/split_pck.py --texture-gaps build/web/index.pck build/web/index_mobile.pck
fi
for pk in build/web/index.pck build/web/index_mobile.pck; do
  if [ -f "$pk" ]; then python3 tools/split_pck.py "$pk"; fi
done
ls -la build/web

echo "== package for static hosting (build $BUILD_ID)"
rm -rf build/web_hosted build/web_artifact
python3 tools/package_web.py build/web build/web_hosted --build-id "$BUILD_ID"
python3 tools/package_web.py build/web build/web_artifact --b64 --no-mobile
ls -la build/web_hosted

echo "== itch.io upload (one ZIP of plain files, see tools/itch_package.py)"
python3 tools/itch_package.py build/web_hosted build/rune-bastion-itch.zip --dir build/web_itch
