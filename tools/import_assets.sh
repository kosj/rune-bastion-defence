#!/usr/bin/env bash
# 에셋 임포트 + 역할별 텍스처 설정. 웹·PC 빌드(build_web.sh, build_desktop.sh)가 함께 씁니다.
#   GODOT=<binary>   (기본 godot)
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}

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
if [ "$ok" != 1 ]; then echo "import_assets: textures still imported with the wrong settings after 3 passes"; exit 1; fi
