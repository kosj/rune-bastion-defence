#!/usr/bin/env bash
# 전투 장면을 그림(jpg)으로 녹화합니다. AI가 실제 규칙대로 플레이하고, 고른 순간부터만 그립니다.
#   DISPLAY=:77 tools/promo/record.sh <폴더> <지역 0-10> <가로x세로> [rec_*= ...]   (옵션: scripts/tools/recorder.gd)
#   예: DISPLAY=:77 tools/promo/record.sh /tmp/r1 4 960x540 rec_when=boss:0.4 rec_cam=boss rec_zoom=16
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:?폴더}; level=${2:?지역}; res=${3:?크기}; shift 3
exec timeout 900 "${GODOT:-godot}" --path . --rendering-driver opengl3 --resolution "$res" --fixed-fps 30 \
  res://scenes/test_runner.tscn -- level="$level" mode=smart speed=5 seed=7 intro=0 hq=1 lang=en max_t=3000 rec="$out" "$@"
