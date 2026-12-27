# itch.io 판매 안내

무료 체험판(브라우저)과 유료 정식판(윈도우, 리눅스)을 itch.io에서 파는 데 필요한 것을 모았습니다.

| 무엇 | 어디 |
|---|---|
| 올릴 파일 | `build/itch/`(아래 명령으로 만듦. 저장소에는 넣지 않음) |
| 상점 페이지 글 | `page_en.md`, `page_ko.md` |
| Devlog 세 편 | `devlog/01_launch`, `02_regions`, `03_browser`(각각 `_en`, `_ko`) |
| 붙여 넣기 화면 | `preview.html`: 브라우저에서 열어 "HTML 복사"를 누르고 itch.io 편집기의 HTML 보기에 붙임. 그림 자리는 `[ 파일 이름 ]`으로 나오니 거기에 그림을 올림 |
| 그림 | `media/`: 커버, 스크린샷, GIF, 짧은 영상 |

## 1. 팔기 전에 정할 것

아래 넷은 대신 정할 수 없는 일입니다. 특히 첫째를 그대로 두면 유료판을 살 이유가 없습니다.

1. **공개된 전체 게임.** GitHub Pages는 체험판으로 바꿨지만, 저장소가 공개라 누구나 에셋과 소스를 받아 전체 게임을 빌드할 수 있습니다.
   - Pages: 기본이 체험판입니다. 다시 전체 게임을 올리려면 저장소 Settings → Secrets and variables → Actions → Variables에 `PAGES_EDITION` = `full`을 넣고 배포를 다시 돌립니다. 같은 곳에 `ITCH_TARGET` = `계정/게임주소`를 넣으면 Pages의 체험판에도 "정식판 보기" 버튼이 생깁니다.
   - 저장소: 비공개로 돌리면 소스가 닫힙니다. 비공개 저장소의 Pages는 GitHub 유료 요금제가 필요합니다. 이미 누가 받아 간 사본까지 막을 수는 없습니다.
2. **음악과 음성의 라이선스(ElevenLabs).** 유료 요금제에서 만든 결과물은 상업적으로 쓸 수 있다고 안내되지만, 음악에는 게임 조건이 따로 있습니다. 검색으로 확인한 내용은 "인디 게임"(그 게임의 누적 매출 50만 달러 미만, 개발사의 직전 회계연도 게임 매출 100만 달러 미만)까지 허용한다는 것입니다. 약관 원문은 이 작업 환경에서 열리지 않았습니다. 팔기 전에 [Music Terms](https://elevenlabs.io/music-terms)의 게임 항목을 직접 확인하세요.
3. **3D 모델과 지도 그림의 라이선스(VARCO).** 연결된 계정의 등급이 `NC_MEMBER`입니다. 회사 계정이라면 개인 판매에 쓸 수 있는지 회사 규정을 확인해야 합니다.
4. **게임물 등급분류(한국).** 게임산업법은 유통 전에 등급을 받도록 하고, 비영리 게임에 예외를 둡니다. 유료 판매는 그 예외가 아닐 수 있으니 [게임물관리위원회](https://www.grac.or.kr)에 문의하세요. 법률 자문이 아닙니다.

## 2. 파일 만들기

명령 하나로 셋을 만듭니다. `ITCH_TARGET`은 `계정/게임주소`이고, 체험판의 "정식판 보기" 버튼이 여는 페이지가 됩니다.

```bash
ITCH_TARGET=계정/rune-bastion tools/build_itch.sh
```

| 파일 | 내용 | 크기 | 가격 |
|---|---|---|---|
| `rune-bastion-demo-html5.zip` | 체험판. 지역 3곳, 영웅 2명. 정식판 에셋은 들어 있지 않음 | 약 136MB | 무료 |
| `rune-bastion-windows.zip` | 정식판 exe + pck, 안내문, 라이선스 | 약 133MB | 유료 |
| `rune-bastion-linux.zip` | 정식판 x86_64 + pck, 안내문, 라이선스 | 약 123MB | 유료 |

체험판 범위는 `scripts/data/edition.gd` 한 곳에서 정합니다. 바꾼 뒤에는 `python3 tools/edition_presets.py`와 `tools/check_demo.sh`를 돌립니다.

버전은 `project.godot`의 `config/version`입니다.

## 3. 페이지 만들기

itch.io → Upload new project에서 다음처럼 채웁니다.

| 칸 | 값 |
|---|---|
| Title | Rune Bastion |
| Project URL | `rune-bastion`(위 `ITCH_TARGET`과 같게) |
| Short description | A 3D fantasy tower defense where the land fights too. Free browser demo. |
| Classification | Games |
| Kind of project | **HTML** |
| Release status | Released |
| Pricing | **Paid**, 최소 가격 $4.99(제안) |
| Genre / Tags | Strategy / tower-defense, 3d, fantasy, godot, singleplayer, medieval, tactical, cute(10개까지) |
| Languages | English, Korean, Japanese |
| Inputs | Mouse, Keyboard, Touchscreen |
| Generative AI disclosure | **Yes**: Graphics, Sound, Text & Dialog, Code 모두 |
| Cover image | `media/cover_630x500.gif` 또는 `.png` |
| Screenshots | `media/screens/` 01부터 순서대로 |

파일 설정:

1. `rune-bastion-demo-html5.zip`: **This file will be played in the browser**와 **This file is a demo and can be downloaded for free**를 켭니다.
2. `rune-bastion-windows.zip`: Windows만 켭니다.
3. `rune-bastion-linux.zip`: Linux만 켭니다.
4. 윈도우·리눅스 파일에는 "Set a different price for this file"을 쓰지 않습니다. 프로젝트의 최소 가격이 그대로 적용됩니다.

Embed options: Embed in page, 1280×720, Mobile friendly 켬(Orientation: Default), Fullscreen button 켬, SharedArrayBuffer 끔.

### 가격 칸에 Paid가 나오지 않으면

HTML 게임에 가격과 "Play in browser"가 함께 붙은 상품이 itch.io에 있는 것은 검색으로 확인했습니다. 다만 오래된 안내에는 HTML 프로젝트는 기부만 받을 수 있다고 적힌 것도 있어, 실제 화면은 확인하지 못했습니다. 유료를 고를 수 없으면 이렇게 나눕니다.

- `rune-bastion`: Kind = **Downloadable**, 유료. 윈도우·리눅스 파일만.
- `rune-bastion-demo`: Kind = **HTML**, 무료. 체험판만. 페이지 맨 위에 정식판 링크.

이때 `ITCH_TARGET`은 유료 페이지(`계정/rune-bastion`) 그대로 두면 체험판의 버튼이 정식판으로 갑니다.

### 공개 전 확인

- [ ] 비공개(Draft) 상태에서 체험판이 페이지 안에서 실행됨
- [ ] 체험판의 "정식판 보기" → 이 페이지가 열림
- [ ] 로그아웃한 창에서 윈도우·리눅스 파일이 결제 없이는 받아지지 않음
- [ ] 실제 윈도우 PC에서 exe 실행, 창 전환(F11), 소리 확인
- [ ] 체험판 저장 코드를 정식판에서 가져오기
- [ ] 1절의 네 가지를 정함

## 4. 자동으로 올리기(선택)

두 번째부터는 butler가 바뀐 부분만 올립니다. 저장소 Settings → Secrets and variables → Actions에 넣습니다.

- Secrets: `BUTLER_API_KEY`(itch.io 계정 설정 → API keys). 채팅이나 커밋에 적지 마세요.
- Variables: `ITCH_TARGET` = `계정/rune-bastion`

Actions → **itch.io release** → Run workflow에서 push를 켜면 채널 셋(`demo-html5`, `windows`, `linux`)에 올라갑니다. push를 끄면 파일만 만듭니다. 저장소가 공개인 동안에는 유료 파일을 실행 결과물로 남기지 않습니다. 공개 저장소의 결과물은 로그인한 누구나 받을 수 있기 때문입니다.

내 컴퓨터에서 올리려면 [butler](https://itch.io/docs/butler/)로 로그인한 뒤 실행합니다.

```bash
ITCH_TARGET=계정/rune-bastion tools/push_itch.sh
```

## 5. Devlog

| 때 | 글 | 종류 | 그림 |
|---|---|---|---|
| 출시일 | `01_launch` | Major Update or Launch | `boss_troll.gif`, `harbor.gif` |
| 1~2주 뒤 | `02_regions` | Game Design | `lava.gif` |
| 3~4주 뒤 | `03_browser` | Tech Discussion | `moonwood.gif` |

- itch.io의 이용자는 대부분 영어로 읽으므로 영어 글을 올리고, 한국어 글은 아래에 덧붙이거나 한국 커뮤니티에 씁니다.
- 그 뒤의 업데이트 글은 고친 것 목록보다 하나를 깊게 다루는 쪽이 읽힙니다. 후보: 보스 하나를 만든 과정, 처음 하는 사람을 흉내 내는 시험 플레이어, 받은 의견으로 바꾼 지역.
- `media/trailer.mp4`는 유튜브에 올린 뒤 그 주소를 페이지의 Gameplay video 칸에 넣습니다.

## 6. 그림을 다시 만들 때

화면이나 모델이 바뀌면 다시 찍습니다. AI가 실제 규칙대로 플레이하는 장면입니다(장면 목록은 `tools/promo/scenes.txt`).

```bash
DISPLAY=:77 tools/promo/make_media.sh <새 임시 폴더>
```

```bash
python3 tools/promo/itch_preview.py
```

## 참고한 곳

이 작업 환경에서는 itch.io와 elevenlabs.io가 열리지 않아, 아래 문서는 검색 결과에 나온 내용으로 확인했습니다. 올리기 전에 원문을 한 번 보세요.

- [itch.io 가격](https://itch.io/docs/creators/pricing), [HTML5 업로드](https://itch.io/docs/creators/html5), [페이지 품질 안내](https://itch.io/docs/creators/quality-guidelines), [생성형 AI 표시](https://itch.io/t/4309690/generative-ai-disclosure-tagging), [파일별 가격](https://itch.io/updates/sell-files-at-different-price-points), [butler 채널](https://itch.io/docs/butler/pushing.html)
- [ElevenLabs Music Terms](https://elevenlabs.io/music-terms)
- [게임산업진흥에 관한 법률](https://www.law.go.kr/법령/게임산업진흥에관한법률)
