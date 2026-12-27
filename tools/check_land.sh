#!/usr/bin/env bash
# 지형 검사: 레벨마다 건설 부지가 길 옆의 평평한 마른땅인지, 소품이 부지·길을 막지 않는지, 길이
# 끊기지 않는지, 영웅이 물과 절벽을 돌아가는지 봅니다(test_runner `landcheck=1`).
# 지형은 scripts/data/land_data.gd, 부지는 scripts/data/db.gd의 "plots"입니다.
#   tools/check_land.sh [레벨 수=11]
cd "$(dirname "$0")/.."
export G=${GODOT:-godot}
N=${1:-11}
one() {
  out=$(timeout 300 $G --headless --path . res://scenes/test_runner.tscn -- level=$1 mode=shots intro=0 nowave=1 landcheck=1 max_t=60 2>&1)
  r=$(echo "$out" | grep "^LANDCHECK")
  echo "${r:-LANDCHECK level $1: 결과 없음}"
  err=$(echo "$out" | grep "SCRIPT ERROR" | head -3)
  [ -n "$err" ] && echo "$err"
  echo "$r" | head -1 | grep -q " ok$" && [ -z "$err" ]
}
export -f one
seq 0 $((N - 1)) | xargs -P "${JOBS:-4}" -I{} bash -c 'one {}'
