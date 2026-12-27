#!/usr/bin/env bash
# 상점 페이지와 Devlog 그림을 만듭니다: docs/itch/media의 GIF, 스크린샷, 커버, 짧은 영상.
#   DISPLAY=:77 tools/promo/make_media.sh <임시 폴더> [동시 실행 수, 기본 2]
# 이미 찍은 장면(임시 폴더에 끝까지 있는 것)은 건너뜁니다. 한 장면만 다시 찍으려면 그 폴더를 지웁니다.
# GPU가 없으면 장면 하나에 3분쯤 걸립니다. ffmpeg, gifsicle, Pillow가 필요합니다.
set -euo pipefail
cd "$(dirname "$0")/../.."
export TMP_REC=${1:?임시 폴더를 주세요}; J=${2:-2}
OUT=docs/itch/media
mkdir -p "$TMP_REC" "$OUT/screens"
one() {
  kind=$1 name=$2 level=$3; shift 3
  d=$TMP_REC/$name
  [ -f "$d/.done" ] && return 0
  case $kind in
    clip) tools/promo/record.sh "$d" "$level" 1280x720 rec_step=1 rec_len=5 "$@" ;;
    shot) tools/promo/record.sh "$d" "$level" 1920x1080 rec_hud=1 rec_step=5 rec_len=1.7 "$@" ;;
    menu) mkdir -p "$d"; timeout 600 "${GODOT:-godot}" --path . --rendering-driver opengl3 --resolution 1920x1080 --fixed-fps 10 \
            res://scenes/test_runner.tscn -- mode=menu progress=1 hq=1 lang=en skip3d=1 max_t=7.5 shots="$d" tag=f "$@" ;;
    cover) timeout 900 "${GODOT:-godot}" --path . --rendering-driver opengl3 --resolution 1260x1000 --fixed-fps 30 \
            res://scenes/test_runner.tscn -- mode=menu progress=1 hq=1 cover=1 cover_cam=13.3 max_t=60 rec="$d" "$@" ;;
  esac > "$TMP_REC/$name.log" 2>&1 || { echo "실패: $name ($TMP_REC/$name.log)"; return 1; }
  if grep -q "REC MISSED\|SCRIPT ERROR" "$TMP_REC/$name.log"; then echo "실패: $name"; return 1; fi
  touch "$d/.done"; echo "찍음: $name"
}
export -f one
{ grep -E '^(clip|shot|menu) ' tools/promo/scenes.txt; echo "cover cover - rec_at=12.5 rec_len=7.6 rec_step=2"; } |
  xargs -P "$J" -L 1 bash -c 'one "$@"' _
python3 tools/promo/media.py "$TMP_REC" "$OUT"
