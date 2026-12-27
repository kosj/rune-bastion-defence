#!/usr/bin/env bash
# 체험판 검사: 체험판에 없는 에셋(scripts/data/edition.gd "full_only")을 부르는 화면이 없는지 봅니다.
# 편집기 빌드를 demo=1로 돌리면 Content.allows()가 그 에셋을 거절하고 "CHUNK MISS"를 찍습니다.
#   메뉴 화면 전부     새 저장 / 정식판 저장(끝까지 깬 상태)을 가져온 경우
#   전투               체험판 지역마다 AI가 끝까지 플레이, 정예 도전
#   팝업               닫기 버튼·바깥 탭·Esc(정식판 안내 포함)
#   화면 이동          2지역 승리는 다음 지역, 3지역 승리는 정식판 안내로 이어지는지
# 사용: tools/check_demo.sh [동시 실행 수, 기본 3]   (GODOT=<binary>)
set -uo pipefail
cd "$(dirname "$0")/.."
export GODOT=${GODOT:-godot}
J=${1:-3}
export LOG=$(mktemp -d)
python3 tools/edition_presets.py --check || exit 1
ALL=3,3,3,3,3,3,3,3,3,3,3
run() {  # name|expected regex|args
  local name=${1%%|*} rest=${1#*|}
  local expect=${rest%%|*} args=${rest#*|}
  timeout 900 $GODOT --headless --path . --fixed-fps 20 res://scenes/test_runner.tscn -- demo=1 $args > "$LOG/$name.log" 2>&1
  if grep -qE "CHUNK MISS|SCRIPT ERROR|missing model|FAIL" "$LOG/$name.log" || ! grep -qE "$expect" "$LOG/$name.log"; then
    echo "FAIL $name"; grep -E "CHUNK MISS|SCRIPT ERROR|missing model|FAIL" "$LOG/$name.log" | sort | uniq -c | head -12; tail -2 "$LOG/$name.log"
    return 1
  fi
  echo "ok   $name"
}
export -f run
{
  for o in _open_select _open_heroes _open_bestiary _open_achievements _open_upgrades _open_full; do
    echo "menu$o|menu_first_frame|mode=menu open=$o max_t=6"
    echo "import$o|menu_first_frame|mode=menu progress=1 stars_csv=$ALL hero=ren open=$o max_t=6"
  done
  for l in 0 1 2; do echo "level$l|RESULT won|level=$l hero=$([ $l = 2 ] && echo sera || echo kael) mode=smart speed=5 max_t=1500"; done
  echo "elite2|RESULT (won|lost)|level=2 elite=1 mode=smart speed=5 max_t=1500"
  echo "sheets_wide|CLOSETEST DONE fails=0|win=1280x720 mode=menu progress=1 stars_csv=3,3,3 closetest=1 max_t=900 lang=en"
  echo "sheets_tall|CLOSETEST DONE fails=0|win=430x932 mode=menu progress=1 stars_csv=3,3,3 closetest=1 max_t=900 lang=ko"
  echo "next1|DEMOEND next=다음 지역|level=1 mode=shots intro=0 nowave=1 ui=victory ui_at=3 demoend=1 lang=ko max_t=12 end_wait=20"
  echo "next2|DEMOEND next=정식판 보기 sheet=true|level=2 mode=shots intro=0 nowave=1 ui=victory ui_at=3 demoend=1 lang=ko max_t=12 end_wait=20"
} | xargs -P "$J" -d '\n' -I{} bash -c 'run "$1"' _ {}
rc=$?
rm -rf "$LOG"
[ $rc = 0 ] && echo "체험판 검사 통과" || echo "체험판 검사 실패"
exit $rc
