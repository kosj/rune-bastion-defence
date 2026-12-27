#!/usr/bin/env bash
# 배포판에 넣을 라이선스 고지 한 파일: 엔진과 외부 라이브러리(dump_licenses.gd), 글꼴(OFL), 에셋 출처.
# 사용: tools/make_licenses.sh <출력 파일>
set -euo pipefail
out=$(realpath -m "$1")
cd "$(dirname "$0")/.."
mkdir -p "$(dirname "$out")"
${GODOT:-godot} --headless --path . -s tools/dump_licenses.gd -- "$out" >/dev/null 2>&1
{
  printf '\n\n==== Fonts ====\n'
  for f in tools/fonts/OFL_*.txt; do printf '\n---- %s ----\n\n' "$(basename "$f" .txt | sed 's/OFL_//')"; cat "$f"; done
  printf '\n\n==== Game assets ====\n\n'
  cat packaging/ASSETS.txt
} >> "$out"
grep -q "Permission is hereby granted" "$out" && grep -q "SIL OPEN FONT LICENSE" "$out" || { echo "make_licenses: 고지가 비어 있습니다"; exit 1; }
