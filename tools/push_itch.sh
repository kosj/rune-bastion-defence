#!/usr/bin/env bash
# tools/build_itch.sh가 만든 폴더를 butler로 itch.io에 올립니다. 채널 이름의 windows / linux가 플랫폼 표시가 됩니다.
#   ITCH_TARGET=<계정>/<게임>, BUTLER_API_KEY(또는 butler login)
# 처음 올린 뒤 itch.io 편집 화면에서: demo-html5 = "브라우저에서 실행"과 "체험판" 표시, windows·linux = 유료(기본)
set -euo pipefail
cd "$(dirname "$0")/.."
TARGET=${ITCH_TARGET:-}; TARGET=${TARGET%%:*}
[ -n "$TARGET" ] || { echo "ITCH_TARGET이 없습니다(예: my-name/rune-bastion)"; exit 1; }
command -v butler >/dev/null || { echo "butler가 없습니다: https://itch.io/docs/butler"; exit 1; }
V=$(python3 -c "import re; print(re.search(r'config/version=\"([^\"]+)', open('project.godot', encoding='utf-8').read()).group(1))")
for c in "build/desktop/windows windows" "build/desktop/linux linux" "build/demo/web_itch demo-html5"; do
  [ -d "${c% *}" ] || { echo "${c% *}가 없습니다. 먼저 tools/build_itch.sh를 돌리세요"; exit 1; }
done
for c in "build/desktop/windows windows" "build/desktop/linux linux" "build/demo/web_itch demo-html5"; do
  butler push "${c% *}" "$TARGET:${c#* }" --userversion "$V"
done
