#!/usr/bin/env bash
# PC 정식판 빌드(윈도우·리눅스 x86_64)와 itch.io에 올릴 ZIP.
#   GODOT=<binary>    Godot 4.7.2 편집기(내보내기 템플릿 windows_release_x86_64.exe, linux_release.x86_64 필요)
#   SKIP_IMPORT=1     이미 임포트했으면 건너뜀
# 사용: tools/build_desktop.sh [windows] [linux]     (기본: 둘 다)
# 결과: build/desktop/<os>/ (butler로 올릴 폴더), build/itch/rune-bastion-<os>.zip (손으로 올릴 파일)
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
[ $# -gt 0 ] || set -- windows linux
python3 tools/edition_presets.py --check
if [ "${SKIP_IMPORT:-0}" != 1 ]; then GODOT=$GODOT bash tools/import_assets.sh; fi
mkdir -p build/itch
GODOT=$GODOT bash tools/make_licenses.sh build/desktop/LICENSES.txt
for os in "$@"; do
  case $os in
    windows) preset=Windows; exe=RuneBastion.exe ;;
    linux) preset=Linux; exe=RuneBastion.x86_64 ;;
    *) echo "windows 또는 linux"; exit 1 ;;
  esac
  dir=build/desktop/$os
  echo "== $preset"
  rm -rf "$dir" && mkdir -p "$dir"
  timeout 1800 $GODOT --headless --path . --export-release "$preset" "$dir/$exe" > "build/desktop/$os.log" 2>&1 || true
  grep -iE "error|warning" "build/desktop/$os.log" | grep -vE "ALSA|audio" | head -5 || true
  test -s "$dir/$exe" && test -s "$dir/RuneBastion.pck" || { tail -20 "build/desktop/$os.log"; exit 1; }
  # 팩에 정식판 에셋이 다 있는지(체험판 프리셋으로 잘못 내보내면 여기서 걸림)
  python3 tools/package_desktop.py "$os" "$dir" "build/itch/rune-bastion-$os.zip"
done
