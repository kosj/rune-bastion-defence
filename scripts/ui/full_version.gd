class_name FullVersion
## The demo's "full version" sheet: what the full game adds and the way to its store page. Opened
## from the title, a locked flag on the map, a locked mode and the last demo region's result.

const PICTURES := [3, 4, 7, 9]  # regions of the full game shown on the sheet

static func open(parent: Control, from: String) -> Control:
	Analytics.event("full_version", {"from": from})
	var shade := UI.sheet(parent, "정식판에서 이어집니다", {"width": 720, "on_close": func(s: Control): UI.dismiss(s)})
	var vb: VBoxContainer = shade.get_meta("body")
	var w := UI.sheet_w(shade)
	# four of the regions that wait (two by two upright)
	var grid := GridContainer.new()
	grid.columns = 2 if Game.tall else PICTURES.size()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var pw := floorf((w - 8.0 * (grid.columns - 1)) / grid.columns)
	for i in PICTURES:
		grid.add_child(_picture(i, pw))
	vb.add_child(grid)
	var regions := DB.LEVELS.size() - Edition.DEMO_LEVELS
	var heroes := DB.HEROES.size() - Edition.DEMO_HEROES.size()
	for row in [
			["ic_map", _t("지역 %d곳이 더 열립니다: 달빛 숲, 트롤왕의 협곡, 폭풍 항구, 왕도까지") % regions],
			["crown", "트롤 군주, 리치 군주, 오우거 왕, 그림자 왕과의 보스전"],
			["ic_hero", _t("새 영웅 %d명: 숲의 사수 렌, 새벽의 성기사 알드릭") % heroes],
			["ic_endless", "무한 모드와 매일 바뀌는 오늘의 도전"],
			["ic_play", "윈도우·리눅스용 다운로드. 설치도 인터넷 연결도 필요 없습니다"]]:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		var ic := UI.icon(Assets.tex(row[0]), 30)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(ic)
		var l := UI.ink(row[1], 18, UI.INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = w - 42.0
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(l)
		vb.add_child(hb)
	var url := Edition.store_url()
	var note := UI.ink("체험판 진행은 정식판으로 옮길 수 있습니다. 저장 코드를 복사해 정식판의 설정 → 가져오기에 붙여 넣으세요." if url != ""
		else "정식판은 itch.io에 윈도우·리눅스용으로 출시할 예정입니다. 저장 코드를 복사해 두었다가 정식판의 설정 → 가져오기에 붙여 넣으면 진행이 이어집니다.", UI.T_SMALL, UI.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = w
	vb.add_child(note)
	var btns: Array = []
	var cp := UI.button("저장 코드 복사", 18, false, Vector2(0, 56), "secondary")
	cp.icon = Assets.tex("ic_export")
	cp.pressed.connect(func():
		DisplayServer.clipboard_set(Game.export_code())
		Audio.play("click", -4.0)
		cp.text = "복사했습니다")
	btns.append(cp)
	if url != "":
		var go := UI.button("정식판 보기", 22, true, Vector2(0, 56), "primary")
		go.pressed.connect(func():
			Analytics.event("store_click", {"from": from})
			OS.shell_open(url))
		btns.append(go)
	UI.sheet_foot(shade, UI.action_row(btns))
	return shade

static func _picture(level: int, w: float) -> Control:
	var img := TextureRect.new()
	img.texture = Assets.tex("level_%d" % level)
	img.custom_minimum_size = Vector2(w, roundf(w * 9.0 / 16.0))
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var clip := PanelContainer.new()
	clip.add_theme_stylebox_override("panel", UI.flat(Color.BLACK, 10, Vector4.ZERO))
	clip.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	clip.add_child(img)
	return clip

static func _t(s: String) -> String:
	return TranslationServer.translate(s)
