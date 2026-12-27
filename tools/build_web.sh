#!/usr/bin/env bash
# Build pipeline: import -> role-aware texture settings -> Web export (desktop pack) ->
# mobile pack (ETC2 textures, built in a throw-away copy of the project) -> download chunks of each
# pack (tools/split_pck.py, scripts/data/pack_chunks.gd) -> gzip/Brotli parts for hosting ->
# plain-file copy for itch.io's CDN (build/web_itch, tools/itch_package.py).
#   EDITION=demo     the free demo (scripts/data/edition.gd): presets WebDemo / WebDemoMobile, output in
#                    build/demo, and the ZIP to upload on itch.io (build/itch/rune-bastion-demo-html5.zip)
#   RB_STORE_URL=<url>  the full game's store page, for the demo's "Get the Full Game" button
#   SKIP_IMPORT=1    the project is imported already (tools/build_itch.sh runs several builds)
#   GODOT=<binary>   Godot 4.7 editor binary (default: godot)
#   MOBILE_PACK=0    skip the mobile pack
#   BUILD_ID=<id>    cache-busting id for the part URLs (default: timestamp + git hash)
#   RB_WEB_TEMPLATE=<zip>  export with this engine template (the size-optimized one from
#                    tools/engine/build_template.sh) instead of the official one
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
GODOT=${GODOT:-godot}
EDITION=${EDITION:-full}
case "$EDITION" in
  full) OUT=build; PRESET=Web; PRESET_MOBILE=WebMobile ;;
  demo) OUT=build/demo; PRESET=WebDemo; PRESET_MOBILE=WebDemoMobile
        python3 tools/edition_presets.py --check ;;
  *) echo "EDITION=full|demo"; exit 1 ;;
esac
BUILD_ID=${BUILD_ID:-$(date +%Y%m%d%H%M)-$(git rev-parse --short HEAD 2>/dev/null || echo local)}

if [ "${SKIP_IMPORT:-0}" != 1 ]; then GODOT=$GODOT bash tools/import_assets.sh; fi

echo "== export (desktop pack)"
rm -rf $OUT/web && mkdir -p $OUT/web
if [ -n "${RB_WEB_TEMPLATE:-}" ] && [ -f "$RB_WEB_TEMPLATE" ]; then
  # size-optimized engine (tools/engine/web_template.env): point the preset at it for this
  # export only; tools/engine/check_classes.py has made sure the game uses nothing it leaves out
  echo "   engine template: $RB_WEB_TEMPLATE"
  cp export_presets.cfg "$ROOT/build/export_presets.cfg.orig"
  trap 'cp "$ROOT/build/export_presets.cfg.orig" "$ROOT/export_presets.cfg"' EXIT
  python3 - "$(readlink -f "$RB_WEB_TEMPLATE")" "$PRESET" <<'PY'
import re, sys
s = open("export_presets.cfg").read()
a = s.index(".options]", s.index('name="%s"\n' % sys.argv[2]))
b = s.index("[preset.", a + 1) if "[preset." in s[a + 1:] else len(s)
sec = re.sub(r'custom_template/release="[^"]*"', 'custom_template/release="%s"' % sys.argv[1], s[a:b], count=1)
open("export_presets.cfg", "w").write(s[:a] + sec + s[b:])
PY
fi
timeout 1800 $GODOT --headless --path . --export-release "$PRESET" $OUT/web/index.html 2>&1 | grep -vE "ALSA|audio" | tail -5 || true
if [ -f "$ROOT/build/export_presets.cfg.orig" ]; then
  cp "$ROOT/build/export_presets.cfg.orig" export_presets.cfg
  rm -f "$ROOT/build/export_presets.cfg.orig"
  trap - EXIT
fi
ls -la $OUT/web/index.wasm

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
  timeout 1800 $GODOT --headless --path "$MP" --export-pack "$PRESET_MOBILE" "$ROOT/$OUT/web/index_mobile.pck" 2>&1 | grep -vE "ALSA|audio" | tail -3 || true
  rm -rf "$TMP"
fi
echo "== split into download chunks: core (title) / menu / stage1 / towers / world"
if [ -f $OUT/web/index_mobile.pck ]; then
  python3 tools/split_pck.py --texture-gaps $OUT/web/index.pck $OUT/web/index_mobile.pck
fi
# (both packs at the same time: re-encoding the textures takes most of a minute each)
python3 tools/split_pck.py $OUT/web/index.pck & P1=$!
P2=""
if [ -f $OUT/web/index_mobile.pck ]; then python3 tools/split_pck.py $OUT/web/index_mobile.pck & P2=$!; fi
wait $P1
if [ -n "$P2" ]; then wait $P2; fi
if [ "$EDITION" = demo ]; then python3 tools/edition_presets.py --pack $OUT/web/*.pck; fi
ls -la $OUT/web

echo "== package for static hosting (build $BUILD_ID)"
rm -rf $OUT/web_hosted $OUT/web_artifact
GODOT=$GODOT bash tools/make_licenses.sh $OUT/web/licenses.txt
python3 tools/package_web.py $OUT/web $OUT/web_hosted --build-id "$BUILD_ID"
if [ "$EDITION" = full ]; then python3 tools/package_web.py $OUT/web $OUT/web_artifact --b64 --no-mobile; fi
ls -la $OUT/web_hosted

echo "== itch.io files (plain files, see tools/itch_package.py)"
if [ "$EDITION" = demo ]; then
  mkdir -p build/itch
  python3 tools/itch_package.py $OUT/web_hosted build/itch/rune-bastion-demo-html5.zip --dir $OUT/web_itch
else
  # no ZIP: the full game is sold as a download, what goes on itch.io's page is the demo
  python3 tools/itch_package.py $OUT/web_hosted - --dir $OUT/web_itch
fi
