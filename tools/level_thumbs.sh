#!/bin/bash
# 지역 그림(assets/ui/level_<i>.png, 640x360)을 지금 게임 화면으로 다시 찍습니다.
# 맵 색감·성·타워 모델을 바꾸면 다시 돌립니다. 화면이 필요합니다(Xvfb).
#   DISPLAY=:77 tools/level_thumbs.sh <새 임시 폴더> [지역 번호 목록]
#   예: DISPLAY=:77 tools/level_thumbs.sh /tmp/thumbs1 "0 3 10"
# GPU가 없으면 지역 하나에 2~3분 걸립니다. 어두운 지역은 작은 그림에서도 보이게 감마로 조금 올립니다.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?새 임시 폴더를 주세요}; levels=${2:-"0 1 2 3 4 5 6 7 8 9 10"}
mkdir -p "$out"
for i in $levels; do
  # 그 지역을 알아볼 곳이 그림에 들어오게: 큰 폭포(7번째 지역), 바다와 습격선(9번째 지역)
  look=""; case $i in 6) look="focus=xy:-5:-8";; 8) look="focus=xy:4:9";; esac
  timeout 900 "${GODOT:-godot}" --path . --rendering-driver opengl3 --resolution 1280x720 --fixed-fps 5 \
    res://scenes/test_runner.tscn -- mode=shots level=$i intro=0 hud=0 nowave=1 upgrade=2 overview=1 zoom=31 \
    shot_times=4.2 max_t=5.2 shots="$out" tag=l$i $look > "$out/l$i.log" 2>&1 || true
  python3 - "$out/l${i}_00.png" "assets/ui/level_$i.png" <<'PY'
import math, sys
from PIL import Image, ImageStat
im = Image.open(sys.argv[1]).convert("RGB").resize((640, 360), Image.LANCZOS)
lum = ImageStat.Stat(im.convert("L")).mean[0] / 255.0
if lum < 0.36:
    g = max(math.log(0.36) / math.log(lum), 0.5)
    im = im.point([round(255 * (v / 255.0) ** g) for v in range(256)] * 3)
im.save(sys.argv[2])
print(sys.argv[2], "luminance %.2f" % lum)
PY
done
