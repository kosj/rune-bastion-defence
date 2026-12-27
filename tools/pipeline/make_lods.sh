#!/usr/bin/env bash
# Distance meshes (LODs) for the static models: assets/models/*.glb -> assets/lods/*.lods and
# mobile/models/*.glb -> mobile/lods/*.lods. Run it after changing a GLB (an old .lods file is
# ignored with a warning: it carries a hash of the triangle list).
#   GODOT=<binary>         Godot 4.7 editor binary (default: godot)
#   MESHOPT=<node_modules> folder with meshoptimizer 1.3+ (default: installed into a temp folder)
# Afterwards: godot --headless --path . --import
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
GODOT=${GODOT:-godot}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
if [ -z "${MESHOPT:-}" ]; then
  (cd "$T" && npm init -y >/dev/null && npm i --silent meshoptimizer@1.3)
  MESHOPT=$T/node_modules
fi
mkdir -p "$T/js" && cp tools/pipeline/make_lods.mjs "$T/js/" && ln -s "$(readlink -f "$MESHOPT")" "$T/js/node_modules"
one() {  # <name> <glb dir> <lods dir>
  # a bare project with only these models: the same import settings, none of the game's caches
  local p=$T/$1; mkdir -p "$p/assets/models" "$T/$1_dump"
  printf 'config_version=5\n[application]\nconfig/name="lods"\n' > "$p/project.godot"
  cp "$2"/*.glb "$p/assets/models/"
  $GODOT --headless --path "$p" --import >/dev/null 2>&1 || true
  $GODOT --headless --path "$p" -s "$ROOT/tools/pipeline/lod_dump.gd" -- "$T/$1_dump" >/dev/null 2>&1
  mkdir -p "$3"
  node "$T/js/make_lods.mjs" "$T/$1_dump" "$3"
}
echo "== desktop"; one desktop assets/models assets/lods & A=$!
one mobile mobile/models mobile/lods > "$T/mobile.txt" & B=$!
wait $A; wait $B; echo "== mobile"; cat "$T/mobile.txt"
touch assets/lods/.gdignore
