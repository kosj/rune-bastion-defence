#!/usr/bin/env bash
# itch.io에 올릴 파일을 모두 만듭니다: 체험판(브라우저), 윈도우, 리눅스.
#   ITCH_TARGET=<계정>/<게임>   체험판의 "정식판 보기" 버튼이 여는 주소(https://<계정>.itch.io/<게임>)와 butler 대상
#   RB_WEB_TEMPLATE=<zip>       체험판에 쓸 경량 엔진 템플릿(tools/engine). 없으면 공식 템플릿
#   GODOT=<binary>
# 사용: tools/build_itch.sh   결과는 build/itch/*.zip. 손으로 올리거나 tools/push_itch.sh로 올립니다.
set -euo pipefail
cd "$(dirname "$0")/.."
TARGET=${ITCH_TARGET:-}
TARGET=${TARGET%%:*}
if [ -n "$TARGET" ]; then
  [[ "$TARGET" =~ ^[a-z0-9_-]+/[a-z0-9_-]+$ ]] || { echo "ITCH_TARGET은 계정/게임 꼴입니다(예: my-name/rune-bastion)"; exit 1; }
  export RB_STORE_URL="https://${TARGET%%/*}.itch.io/${TARGET##*/}"
  echo "정식판 주소: $RB_STORE_URL"
else
  echo "ITCH_TARGET이 없어 체험판의 정식판 버튼은 itch.io 페이지 안내로 나옵니다"
fi
bash tools/import_assets.sh
export SKIP_IMPORT=1
rm -rf build/itch
bash tools/build_desktop.sh windows linux
EDITION=demo bash tools/build_web.sh
echo "== itch.io에 올릴 파일"
(cd build/itch && sha256sum *.zip | tee SHA256SUMS.txt && ls -la *.zip)
