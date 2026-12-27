class_name LevelMain
extends Node3D
## Level controller: world building, waves, economy, selection/build UI flow, spells, win/lose.

static var I: LevelMain

var level_idx := 0
var def: Dictionary
var terrain: Terrain
var paths: Array = []
var world: Node3D
var fx: FX
var cam_rig: CameraRig
var hud: HUD
var overlay: Overlay
var hero: Hero
var enemies: Array = []
var soldiers: Array = []
var towers := {}
var plots: Array = []
var plot_runes: Array = []   # per plot: "" or a key of DB.RUNES
var gold := 0
var lives := 20
var wave_idx := -1
var waves: Array = []
var groups: Array = []
var wave_timer := 0.0
var wave_wait := 22.0
var state := "ready"
var selection := {}
var targeting := ""
var spell_cd := {"meteor": 0.0, "reinforce": 0.0}
var fast := false
var enemy_dmg_mult := 1.0
var enemy_speed_mult := 1.0   # daily challenge "swift"
var enemy_armor_add := 0.0    # daily challenge "armored"
var banned_towers: Array = []  # daily challenge "no_barracks" / "no_mage"
var _daily_reward := 0
var hp_mult := 1.0
var region: Phenomena          # the region's phenomenon, every third wave
var bridges: Array = []
var ambient_life: AmbientLife
var _vignette_houses: Array[Transform3D] = []
var range_ring: MeshInstance3D
var seen := {}
var tutorial_step := -1
var _time := 0.0
var _modal: Control
var _info_card: Control
var _sun: DirectionalLight3D
var max_lives := 20
var spell_defs := {}
var run_kills := 0
var run_gold := 0
var run_time := 0.0
var _enemy_info_t := 0.0
var cine: Cinematics
var _env: Environment
# playtest log for this run
var _lost_by_wave := {}
var _leaks := {}
var _spells_used := 0
var _logged := false

func _ready() -> void:
	I = self
	Game.mark("level_build_start")
	get_viewport().disable_3d = false
	level_idx = Game.current_level
	def = DB.LEVELS[level_idx]
	gold = def["gold"]
	lives = def["lives"]
	hp_mult = def["hp_mult"]
	waves = def["waves"]
	if Game.endless:
		waves = DB.endless_waves(120, def["paths"].size(), 7 + level_idx * 31)
		gold = int(def["gold"]) + 200
		lives = 20
		hp_mult = 1.0
	elif Game.challenge:
		# iron challenge: three lives, no spells, a little more gold to plan with
		lives = 3
		gold = int(gold * 1.4)
	elif Game.daily or Game.elite:
		if Game.elite:
			# elite challenge: the region's last waves, tougher enemies, the gold earned before
			# them, one life (DB.ELITE_*)
			waves = waves.slice(maxi(waves.size() - DB.ELITE_WAVES, 0))
			hp_mult *= DB.ELITE_HP * float(DB.ELITE_HP_ADJ.get(level_idx, 1.0))
			gold = DB.elite_gold(level_idx)
			lives = DB.ELITE_LIVES
		# today's challenge / the elite twist: normal difficulty with the twists
		if Game.daily_has("thrifty"):
			gold = int(gold * 0.7)
		if Game.daily_has("glass"):
			lives = 10
		if Game.daily_has("swift"):
			enemy_speed_mult = 1.25
		if Game.daily_has("armored"):
			enemy_armor_add = 0.2
		if Game.daily_has("horde"):
			waves = _scaled_waves(waves, 1.25)
		if Game.daily_has("no_barracks"):
			banned_towers.append("barracks")
		if Game.daily_has("no_mage"):
			banned_towers.append("mage")
	elif Game.difficulty == 1:
		# heroic (veteran): about Kingdom Rush veteran health, with half the lives
		hp_mult *= 1.3
		lives = 10
		enemy_dmg_mult = 1.1
	elif Game.difficulty == 2:
		# casual: softer enemies and a richer start for players still learning the towers
		hp_mult *= 0.72
		enemy_dmg_mult = 0.85
		gold = int(gold * 1.3)
	if DB.up("gold"):
		gold += 60
	if DB.up("lives") and not Game.challenge and not Game.elite and not Game.daily_has("glass"):
		lives += 2 if (Game.difficulty == 1 and not Game.endless) else 5
	max_lives = lives
	for p in def["paths"]:
		paths.append(LanePath.new(p))
	spell_defs = DB.SPELLS.duplicate(true)
	if DB.up("meteor"):
		spell_defs["meteor"]["dmg"] = int(spell_defs["meteor"]["dmg"] * 1.3)
		spell_defs["meteor"]["cd"] = spell_defs["meteor"]["cd"] - 10.0
	if DB.up("reinforce"):
		spell_defs["reinforce"]["count"] = 3
		spell_defs["reinforce"]["hp"] = int(spell_defs["reinforce"]["hp"] * 1.3)
	_setup_environment(def["theme"])
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	fx = FX.new()
	# particle sizes and scale curves as written, small sparks no smaller than the 1 m they were
	# tuned at (FX.size_floor)
	fx.keep_scale = true
	fx.size_floor = 1.0
	add_child(fx)
	var b: Array = def["bounds"]
	var bounds := Rect2(b[0], b[2], b[1] - b[0], b[3] - b[2])
	for pd: Array in def["plots"]:
		plots.append(Vector2(pd[0], pd[1]))
		plot_runes.append(pd[2] if pd.size() > 2 else "")
	var keep := []
	for lp in paths:
		var s: Vector2 = (lp as LanePath).pts[0]
		keep.append(Vector3(s.x + 3.0, s.y, 5.0))
	var endp: Vector2 = (paths[0] as LanePath).sample(paths[0].length - 4.0)
	keep.append(Vector3(endp.x, endp.y, 6.0))
	terrain = Terrain.new()
	add_child(terrain)
	var land := Land.of(def["id"])
	if land and land.d.has("road"):
		terrain.road_tex = "terrain_%s" % land.d["road"]
	terrain.setup(paths, plots, def["theme"], bounds, keep, land)
	region = Phenomena.new()
	add_child(region)
	region.setup(self)
	_place_landmarks()
	_place_plots()
	_theme_decor(def["theme"])
	Scenery.build(self)
	_place_vignette(bounds)
	_place_events(bounds)
	# the hero's spot is chosen after the plots and set pieces and kept clear of props
	_hero_at = _hero_spot(bounds)
	terrain.keepout.append(Vector3(_hero_at.x, _hero_at.y, HERO_CLEAR))
	_decorate(def["theme"])
	terrain.build_grass(2600 if Game.high_quality else 1100)
	_make_range_ring()
	cam_rig = CameraRig.new()
	add_child(cam_rig)
	cam_rig.set_bounds(bounds)
	cam_rig.tapped.connect(_on_tap)
	hud = HUD.new()
	add_child(hud)
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	hud.build(cam_rig.cam)
	Game.layout_changed.connect(_on_layout_changed)
	Game.backgrounded.connect(_auto_pause)
	overlay = hud.overlay
	hud.speed_toggled.connect(_toggle_speed)
	hud.pause_pressed.connect(_pause)
	hud.hero_pressed.connect(_select_hero)
	Game.achievement_unlocked.connect(_on_achievement)
	hud.skill_pressed.connect(func(): if hero: hero.cast_skill())
	hud.skill2_pressed.connect(func(): if hero: hero.cast_skill2())
	hud.spell_pressed.connect(_spell_pressed)
	hud.wave_called.connect(_call_wave)
	hud.phenomenon_pressed.connect(func():
		_deselect()
		hud.show_info(region.d["name"], region.d["desc"])
		Audio.play("click", -6.0, 0.05))
	hud.radial.chosen.connect(_on_radial_chosen)
	hud.radial.previewed.connect(_on_radial_preview)
	var wp := []
	for lp in paths:
		var s2: Vector2 = (lp as LanePath).sample(6.0)
		wp.append(Vector3(s2.x, 1.5, s2.y))
	hud.set_wave_buttons(wp)
	if not Game.daily_has("no_hero"):
		_spawn_hero()
	hud.set_gold(gold)
	hud.set_lives(lives)
	hud.set_wave(0, waves.size())
	_update_wave_preview()
	# intro: the first visit flies along the enemy road; later visits just zoom in
	cine = Cinematics.new()
	add_child(cine)
	cine.setup(self)
	Game.mark("level_built")
	get_tree().process_frame.connect(func(): Game.mark("level_first_frame"), CONNECT_ONE_SHOT)
	var intro_key := "intro_%d" % level_idx
	var first := not Game.testing and not Game.endless and int(Game.stats.get(intro_key, 0)) == 0
	if first:
		Game.stat(intro_key)
	var story: Array = DB.STORY.get(def["id"], [])
	if OS.get_environment("RB_NOSTORY") != "":
		story = []  # (test runs: the road fly-over and its chapter card without the dialogue)
	if first and not story.is_empty():
		# first visit: a short scene in front of the enemy portal, then the road fly-over
		var s0: Vector2 = (paths[0] as LanePath).sample(2.0)
		cam_rig.zoom = 21.0
		cam_rig.target = Vector3(s0.x, 0, s0.y)
		cine.portal_view(0.0)
		cam_rig._pos = cam_rig.target
		cine.story(story, func(): cine.level_intro(true), true)
	else:
		cine.level_intro(first)
	if Game.challenge:
		hud.show_banner(def["name"], "철인 도전 · 생명 3 · 주문 없음", Color(1.0, 0.55, 0.4))
		for sid in hud.spell_btns:
			((hud.spell_btns[sid] as Dictionary)["button"] as Control).visible = false
	if Game.daily or Game.elite:
		var names: Array = []
		for m in Game.daily_mods:
			names.append(tr(DB.DAILY_MODS[m]["name"]))
		if Game.elite:
			hud.show_banner(def["name"], tr("정예 도전") + " · " + tr("생명 %d") % DB.ELITE_LIVES + " · " + " · ".join(names), Color(0.95, 0.75, 1.0))
		else:
			hud.show_banner(def["name"], tr("오늘의 도전") + " · " + " · ".join(names), Color(0.55, 0.85, 1.0))
		if Game.daily_has("no_spells"):
			for sid in hud.spell_btns:
				((hud.spell_btns[sid] as Dictionary)["button"] as Control).visible = false
		if Game.daily_has("no_hero"):
			hud.hide_hero()
	Audio.play_music(battle_music())
	Audio.has_music("final")  # loaded now rather than when the last wave is called
	# first time a kind of map event shows up: say what the gold "!" does
	if not events.is_empty() and not Game.testing:
		for ev in events:
			var kind0: String = ev["kind"]
			if int(Game.stats.get("evt_hint_" + kind0, 0)) == 0:
				_evt_hint = kind0  # shown a few seconds into the first wave, never over a cut-scene
				break
	if level_idx == 0 and not Game.seen_tutorial:
		tutorial_step = 0
		get_tree().create_timer(2.5).timeout.connect(func(): if tutorial_step == 0: hud.show_hint("빈 건설 부지(돌 울타리)를 탭해서 타워를 지으세요.\n한 번 탭하면 미리보기, 한 번 더 탭하면 건설!"))

# ------------------------------------------------------------------ world

func _setup_environment(theme: String) -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	var sun_col := Color(1.0, 0.95, 0.86)
	var sun_rot := Vector3(-52, -38, 0)
	var sun_e := 1.15
	var fog_col := Color(0.72, 0.82, 0.95)
	match theme:
		"meadow":
			sm.sky_top_color = Color(0.28, 0.5, 0.86)
			sm.sky_horizon_color = Color(0.74, 0.84, 0.95)
			sm.ground_horizon_color = Color(0.6, 0.66, 0.55)
			sm.ground_bottom_color = Color(0.3, 0.34, 0.26)
		"river":
			sm.sky_top_color = Color(0.3, 0.52, 0.8)
			sm.sky_horizon_color = Color(0.8, 0.86, 0.92)
			sm.ground_horizon_color = Color(0.55, 0.62, 0.58)
			sm.ground_bottom_color = Color(0.25, 0.3, 0.3)
			sun_col = Color(1.0, 0.97, 0.92)
			sun_rot = Vector3(-58, 30, 0)
			fog_col = Color(0.78, 0.86, 0.92)
		"autumn":
			sm.sky_top_color = Color(0.32, 0.3, 0.55)
			sm.sky_horizon_color = Color(1.0, 0.68, 0.45)
			sm.ground_horizon_color = Color(0.7, 0.5, 0.38)
			sm.ground_bottom_color = Color(0.3, 0.22, 0.2)
			sun_col = Color(1.0, 0.84, 0.66)
			sun_rot = Vector3(-34, -55, 0)
			sun_e = 1.15
			fog_col = Color(0.95, 0.68, 0.5)
		"snow":
			sm.sky_top_color = Color(0.42, 0.55, 0.78)
			sm.sky_horizon_color = Color(0.86, 0.9, 0.97)
			sm.ground_horizon_color = Color(0.8, 0.85, 0.92)
			sm.ground_bottom_color = Color(0.5, 0.55, 0.62)
			sun_col = Color(0.92, 0.95, 1.0)
			sun_rot = Vector3(-46, 25, 0)
			sun_e = 0.9
			fog_col = Color(0.85, 0.9, 0.98)
		"night":
			sm.sky_top_color = Color(0.03, 0.05, 0.14)
			sm.sky_horizon_color = Color(0.16, 0.2, 0.38)
			sm.ground_horizon_color = Color(0.12, 0.14, 0.24)
			sm.ground_bottom_color = Color(0.04, 0.05, 0.08)
			sun_col = Color(0.55, 0.66, 1.0)
			sun_rot = Vector3(-60, 40, 0)
			sun_e = 0.62
			fog_col = Color(0.12, 0.16, 0.3)
		"ruins":
			# overcast, misty cliffs by the falls
			sm.sky_top_color = Color(0.42, 0.5, 0.6)
			sm.sky_horizon_color = Color(0.74, 0.78, 0.82)
			sm.ground_horizon_color = Color(0.55, 0.58, 0.6)
			sm.ground_bottom_color = Color(0.25, 0.28, 0.3)
			sun_col = Color(0.9, 0.93, 1.0)
			sun_rot = Vector3(-60, 40, 0)
			sun_e = 0.84
			fog_col = Color(0.58, 0.64, 0.7)
		"swamp":
			# ghost-lit temple marsh: moonlike green key light, dark sky
			sm.sky_top_color = Color(0.04, 0.07, 0.07)
			sm.sky_horizon_color = Color(0.18, 0.28, 0.22)
			sm.ground_horizon_color = Color(0.12, 0.17, 0.14)
			sm.ground_bottom_color = Color(0.03, 0.04, 0.04)
			sun_col = Color(0.62, 0.86, 0.72)
			sun_rot = Vector3(-62, -30, 0)
			sun_e = 0.66
			fog_col = Color(0.15, 0.24, 0.18)
		"necro":
			# ash and embers around the black citadel (neutral key light keeps materials readable)
			sm.sky_top_color = Color(0.08, 0.06, 0.1)
			sm.sky_horizon_color = Color(0.36, 0.17, 0.15)
			sm.ground_horizon_color = Color(0.2, 0.15, 0.15)
			sm.ground_bottom_color = Color(0.05, 0.04, 0.04)
			sun_col = Color(0.98, 0.9, 0.86)
			sun_rot = Vector3(-48, 30, 0)
			sun_e = 0.95
			fog_col = Color(0.32, 0.2, 0.2)
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = {"night": 0.75, "snow": 0.36, "swamp": 0.72, "necro": 0.5, "ruins": 0.55}.get(theme, 0.42)
	if DARK_FILL.has(theme):
		# a nearly black sky gives next to no fill light: shadows were pitch dark and the enemies
		# lost on the road. Most of the fill is a colour of its own instead
		env.ambient_light_color = DARK_FILL[theme][0]
		env.ambient_light_energy = DARK_FILL[theme][1]
		env.ambient_light_sky_contribution = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# white point 2.0: the cleaned (non-metallic, matte) materials are brighter in diffuse, so give
	# the filmic shoulder more headroom - painted stone keeps its brick detail instead of clipping
	env.tonemap_white = 2.0
	env.tonemap_exposure = {"night": 1.1, "snow": 0.88, "autumn": 0.94, "swamp": 1.1, "necro": 1.08, "ruins": 0.94}.get(theme, 0.98)
	env.glow_enabled = true
	env.glow_intensity = 0.8 if theme in ["night", "swamp", "necro"] else 0.45
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.35
	env.fog_enabled = true
	env.fog_light_color = fog_col
	env.fog_density = {"night": 0.004, "swamp": 0.0045, "necro": 0.0035, "ruins": 0.0036}.get(theme, 0.0022)
	env.fog_sky_affect = 1.0  # past the edge of the map: the haze, not the grey under the horizon
	env.adjustment_enabled = true
	# (daylight maps looked pale and hazy next to the painted world map: more colour, a little more
	# contrast on the bright ones; the dark regions keep their muted look)
	env.adjustment_saturation = {"necro": 0.9, "ruins": 1.02, "swamp": 0.88, "night": 1.06, "snow": 1.1, "autumn": 1.08}.get(theme, 1.18)
	env.adjustment_contrast = {"meadow": 1.12, "river": 1.12, "ruins": 1.1}.get(theme, 1.06)
	var we := WorldEnvironment.new()
	we.environment = env
	_env = env
	add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.light_color = sun_col
	_sun.light_energy = sun_e
	_sun.rotation_degrees = sun_rot
	_sun.shadow_enabled = true
	_sun.shadow_bias = 0.04
	_sun.shadow_normal_bias = 1.2
	_sun.directional_shadow_max_distance = 75.0
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if Game.high_quality else DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.shadow_blur = 1.5
	add_child(_sun)
	if DARK_FILL.has(theme):
		# and a light from the camera's side for the units alone (CharacterModel.UNIT_LAYER), so
		# they stand out from ground as dark as they are; the map keeps its mood
		var ul := DirectionalLight3D.new()
		ul.light_color = DARK_FILL[theme][2]
		ul.light_energy = DARK_FILL[theme][3]
		ul.light_cull_mask = CharacterModel.UNIT_LAYER
		ul.light_specular = 0.6
		ul.rotation_degrees = Vector3(-38, 12, 0)
		add_child(ul)

## Dark regions: fill light colour and energy, the units' own light colour and energy.
const DARK_FILL := {
	"night": [Color(0.5, 0.6, 0.95), 0.5, Color(0.8, 0.88, 1.0), 0.8],
	"swamp": [Color(0.55, 0.72, 0.68), 0.6, Color(0.92, 1.0, 0.92), 0.7],
	"necro": [Color(0.6, 0.6, 0.82), 0.62, Color(1.0, 0.94, 0.9), 0.45],
}

func rune_at(p: Vector2) -> String:
	for i in plots.size():
		if (plots[i] as Vector2).distance_squared_to(p) < 0.25:
			return plot_runes[i]
	return ""

func _place_landmarks() -> void:
	# castle at path end, facing incoming path
	var lp: LanePath = paths[0]
	var e2 := lp.sample(lp.length - 1.0)
	var t2 := lp.tangent(lp.length - 1.0)
	var castle := Assets.instance("castle")
	world.add_child(castle)
	castle.position = Vector3(e2.x, terrain.height_at(e2.x, e2.y) - 0.1, e2.y)
	castle.rotation.y = atan2(t2.x, t2.y) + PI
	_theme_overlay(castle)
	_landmark_light(castle, Vector3(0, 3.0, 3.5), Color(1.0, 0.75, 0.4), 1.6 if def["theme"] in ["night", "swamp", "necro"] else 0.0)
	for p in paths:
		var s2: Vector2 = (p as LanePath).sample(1.0)
		var st: Vector2 = (p as LanePath).tangent(1.0)
		var portal := Assets.instance("portal")
		world.add_child(portal)
		portal.position = Vector3(s2.x, terrain.height_at(s2.x, s2.y) - 0.15, s2.y)
		portal.rotation.y = atan2(st.x, st.y)
		_theme_overlay(portal)
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(3.1, 3.4)
		q.mesh = qm
		q.material_override = _portal_material()
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.position = PORTAL_HOLE
		portal.add_child(q)
		_landmark_light(portal, PORTAL_HOLE + Vector3(0, 0, 1.2), Color(0.7, 0.3, 1.0), 2.2 if def["theme"] in ["night", "swamp", "necro"] else 1.0)
	_place_bridges()

## A bridge (or several in a row) wherever a road crosses water.
func _place_bridges() -> void:
	if terrain.land == null:
		return
	var done: Array = []
	for lp: LanePath in paths:
		var from := -1.0
		for i in lp.pts.size():
			var q := lp.pts[i]
			var wet := terrain.shore_dist(q.x, q.y) < 0.35
			if wet and from < 0.0:
				from = i * LanePath.STEP
			if (not wet or i == lp.pts.size() - 1) and from >= 0.0:
				var to := i * LanePath.STEP
				var span := to - from + 1.6
				var n := maxi(1, ceili(span / 8.6))
				for k in n:
					var at := lerpf(from - 0.8, to + 0.8, (k + 0.5) / n)
					var c := lp.sample(at)
					if done.any(func(o: Vector2) -> bool: return o.distance_to(c) < 3.0):
						continue
					done.append(c)
					var tg := lp.sample(at + span / n * 0.5) - lp.sample(at - span / n * 0.5)
					var br := Assets.instance("bridge")
					world.add_child(br)
					br.position = Vector3(c.x, 0.0, c.y)
					bridges.append(br.position)
					br.rotation.y = atan2(tg.x, tg.y) - PI * 0.5
					br.scale = Vector3(clampf(span / n / 8.0, 0.9, 1.25), 1.15, 1.25)
					_theme_overlay(br)
				from = -1.0

const PORTAL_HOLE := Vector3(0.0, 2.25, 0.55)

# ------------------------------------------------------------------ map events
## Tappable set pieces beside the road: a boulder to roll onto the enemies, an altar whose
## pulse freezes the crowd around it, a hidden supply cache, a moon beacon that exposes shadow
## rogues, a mortar battery that shells the road, a holy crystal that burns the undead. Each
## region has its own mix. A gold "!" shows when one is ready.
const EVENTS := {"greenvale": ["cache"], "twinfords": ["cache", "mortar"], "frostwind": ["rockfall"],
	"moonwood": ["beacon", "altar"], "trollgorge": ["rockfall", "rockfall"], "citadel": ["altar", "mortar"],
	"falls": ["rockfall", "holy"], "temple": ["holy", "altar"], "harbor": ["cache", "mortar"],
	"capital": ["beacon", "mortar"], "hollow": ["beacon", "beacon"]}
const EVENT_CD := {"rockfall": 50.0, "altar": 40.0, "beacon": 45.0, "mortar": 45.0, "holy": 45.0}
const EVENT_HINT := {"cache": "길가의 금빛 ‘!’를 탭하면 숨은 보급품(골드)을 얻습니다",
	"rockfall": "금빛 ‘!’가 뜬 바위를 탭하면 길 위로 굴러 떨어져 적을 덮칩니다",
	"altar": "금빛 ‘!’가 뜬 제단을 탭하면 주변 적을 얼려 느리게 만듭니다",
	"beacon": "금빛 ‘!’가 뜬 달빛 등대를 탭하면 숨은 그림자 도적이 모두 드러나고 주변 적이 느려집니다",
	"mortar": "금빛 ‘!’가 뜬 포대를 탭하면 가까운 길에 포탄 세 발을 떨어뜨립니다",
	"holy": "금빛 ‘!’가 뜬 성스러운 수정을 탭하면 주변 적을 태웁니다. 망자에게는 세 배, 해골 기사는 다시 일어나지 못합니다"}
const UNDEAD := ["skeleton", "skeleton_knight", "lich"]
var events: Array = []

func _event_spot(lp: LanePath, along: float, bounds: Rect2, plot_r := 3.8) -> Vector2:
	var inner := bounds.grow(-2.5)
	for da in [0.0, 3.0, -3.0, 6.0, -6.0, 9.0, -9.0]:
		var at := clampf(along + da, 2.0, lp.length - 4.0)
		var q := lp.sample(at)
		var t := lp.tangent(at)
		var side := Vector2(-t.y, t.x)
		for dist in [4.0, 4.8, 5.6, 6.4]:
			for sg in [1.0, -1.0]:
				var p: Vector2 = q + side * dist * sg
				if not inner.has_point(p) or terrain.in_water(p.x, p.y) or terrain.path_dist(p.x, p.y) < 3.2:
					continue
				if terrain.height_at(p.x, p.y) > 2.5:
					continue
				var ok := true
				for pl in plots:
					if (pl as Vector2).distance_to(p) < plot_r:
						ok = false
						break
				for k in terrain.keepout:
					if ok and Vector2(k.x, k.y).distance_to(p) < k.z + 1.2:
						ok = false
				if ok:
					return p
	return Vector2.INF

func _place_events(bounds: Rect2) -> void:
	var kinds: Array = EVENTS.get(def["id"], [])
	for k in kinds.size():
		var lp: LanePath = paths[k % paths.size()]
		var along := lp.length * (0.32 if k % 2 == 0 else 0.6)
		var spot := _event_spot(lp, along, bounds)
		if spot == Vector2.INF:
			spot = _event_spot(lp, along, bounds, 3.0)
		if spot == Vector2.INF:
			continue
		terrain.keepout.append(Vector3(spot.x, spot.y, 2.4))
		var road := lp.sample(lp.closest(spot).y)
		var kind: String = kinds[k]
		var pos := Vector3(spot.x, terrain.height_at(spot.x, spot.y), spot.y)
		var ev := {"kind": kind, "pos": pos, "road": Vector3(road.x, terrain.walk_height(road.x, road.y), road.y), "cd": 0.0, "used": false,
			"lane": k % paths.size(), "along": lp.closest(spot).y}
		_event_visual(ev)
		var mk := Label3D.new()
		mk.text = "!"
		mk.font = Assets.font("ui_black")
		mk.font_size = 96
		mk.outline_size = 22
		mk.modulate = Color(1.0, 0.85, 0.3)
		mk.outline_modulate = Color(0.25, 0.12, 0.02)
		mk.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		mk.no_depth_test = true
		mk.pixel_size = 0.012
		world.add_child(mk)
		mk.global_position = pos + Vector3(0, 3.0, 0)
		var bob := mk.create_tween().set_loops()
		bob.tween_property(mk, "position:y", pos.y + 3.4, 0.6).set_trans(Tween.TRANS_SINE)
		bob.tween_property(mk, "position:y", pos.y + 3.0, 0.6).set_trans(Tween.TRANS_SINE)
		ev["marker"] = mk
		events.append(ev)

func _event_visual(ev: Dictionary) -> void:
	var pos: Vector3 = ev["pos"]
	var n: Node3D
	match String(ev["kind"]):
		"rockfall":
			n = Assets.instance("rocks_v")
			n.scale = Vector3(1.35, 1.2, 1.35)
		"altar":
			n = Assets.instance("crystals")
			n.scale = Vector3.ONE * 1.3
			if not ev.has("disc"):
				ev["disc"] = _event_disc(pos + Vector3(0, 0.07, 0))
		"beacon":
			n = Assets.instance("lamp")
			n.scale = Vector3.ONE * 1.8
			if not ev.has("disc"):
				ev["disc"] = _event_disc(pos + Vector3(0, 0.07, 0), Color(0.75, 0.85, 1.0, 0.8))
		"mortar":
			n = Assets.instance("mortar")
			n.scale = Vector3.ONE * 1.15
		"holy":
			n = Assets.instance_glow("shaman_crystal", 1.4, Color(1.0, 0.85, 0.45))
			n.scale = Vector3.ONE * 0.85
			if not ev.has("disc"):
				ev["disc"] = _event_disc(pos + Vector3(0, 0.07, 0), Color(1.0, 0.85, 0.45, 0.8))
		_:
			n = Assets.instance("barrels")
			n.scale = Vector3.ONE * 1.05
	world.add_child(n)
	n.global_position = pos
	n.rotation.y = randf() * TAU
	_theme_overlay(n)
	ev["node"] = n

func _event_disc(p: Vector3, c := Color(0.4, 0.95, 1.0, 0.8)) -> MeshInstance3D:
	_rune_disc(p, 3.2, c)
	return world.get_child(world.get_child_count() - 1) as MeshInstance3D

func _tap_event(sp: Vector2) -> bool:
	for ev in events:
		if ev["used"] or float(ev["cd"]) > 0.0:
			continue
		var p: Vector3 = ev["pos"] + Vector3(0, 1.4, 0)
		if cam_rig.cam.is_position_behind(p):
			continue
		if cam_rig.cam.unproject_position(p).distance_to(sp) < 54.0:
			_trigger_event(ev)
			return true
	return false

func _trigger_event(ev: Dictionary) -> void:
	var kind: String = ev["kind"]
	var pos: Vector3 = ev["pos"]
	(ev["marker"] as Node3D).visible = false
	Game.stat("events")
	match kind:
		"cache":
			ev["used"] = true
			var g := 50 + level_idx * 10
			add_gold(g, pos + Vector3(0, 1.0, 0))
			fx.coin_burst(pos + Vector3(0, 1.0, 0), 6)
			fx.magic_burst(pos + Vector3(0, 1.0, 0), Color(1.0, 0.85, 0.4), 1.0)
			overlay.float_text(pos + Vector3(0, 2.2, 0), tr("숨은 보급품 +%d") % g, UI.GOLD, 1.2)
			Audio.play("upgrade", -2.0)
			var nd: Node3D = ev["node"]
			var tw := nd.create_tween()
			tw.tween_property(nd, "scale", Vector3.ONE * 0.01, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
			tw.tween_callback(nd.queue_free)
		"rockfall":
			ev["cd"] = EVENT_CD["rockfall"]
			var rock: Node3D = ev["node"]
			var road: Vector3 = ev["road"]
			Audio.play("slam", -4.0, 0.1)
			var tw2 := rock.create_tween()
			tw2.set_parallel(true)
			tw2.tween_property(rock, "global_position", road + Vector3(0, 0.4, 0), 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw2.tween_property(rock, "rotation:x", rock.rotation.x + TAU * 1.2, 0.6)
			tw2.chain().tween_callback(func(): _rock_impact(road, rock))
		"altar":
			ev["cd"] = EVENT_CD["altar"]
			fx.frost_nova(pos, 6.5)
			fx.magic_burst(pos + Vector3(0, 1.2, 0), Color(0.5, 0.9, 1.0), 1.6)
			fx.shockwave(pos, 6.5, Color(0.5, 0.9, 1.0))
			Audio.play("frost", 0.0, 0.05)
			for e: Enemy in enemies:
				if e.alive and e.global_position.distance_to(pos) < 6.5:
					e.slow(0.45, 4.0)
			if ev.has("disc"):
				(ev["disc"] as MeshInstance3D).visible = false
		"beacon":
			# moonlight floods the map: every shadow rogue shows itself for a while
			ev["cd"] = EVENT_CD["beacon"]
			var mc := Color(0.75, 0.85, 1.0)
			fx.upgrade_beam(pos, mc)
			fx.shockwave(pos, 7.0, mc)
			fx.magic_burst(pos + Vector3(0, 2.2, 0), mc, 1.6)
			fx.light_flash(pos + Vector3(0, 2.5, 0), mc, 4.0, 10.0, 0.5)
			Audio.play("star", 0.0, 0.05)
			var shown := 0
			for e: Enemy in enemies:
				if not e.alive:
					continue
				if e.d.get("stealth", false):
					e.reveal_t = maxf(e.reveal_t, 15.0)
					shown += 1
				if e.global_position.distance_to(pos) < 7.0:
					e.slow(0.7, 4.0)
			if shown > 0:
				overlay.float_text(pos + Vector3(0, 3.0, 0), tr("그림자 도적 %d 발견!") % shown, Color(0.8, 0.9, 1.0), 1.2)
			if ev.has("disc"):
				(ev["disc"] as MeshInstance3D).visible = false
		"mortar":
			ev["cd"] = EVENT_CD["mortar"]
			var lp: LanePath = paths[int(ev["lane"])]
			var along: float = ev["along"]
			Audio.play("cannon", 0.0, 0.05)
			fx.muzzle_flash(pos + Vector3(0, 1.3, 0), Vector3.UP, Color(1.0, 0.7, 0.3))
			cam_rig.shake(0.25)
			for i in 3:
				var q := lp.sample(clampf(along + (i - 1) * 3.2, 0.5, lp.length - 0.5))
				var land := Vector3(q.x, terrain.walk_height(q.x, q.y), q.y)
				_mortar_shell(pos + Vector3(0, 1.4, 0), land, i * 0.3)
		"holy":
			ev["cd"] = EVENT_CD["holy"]
			var hc := Color(1.0, 0.85, 0.45)
			fx.upgrade_beam(pos, hc)
			fx.shockwave(pos, 7.0, hc)
			fx.magic_burst(pos + Vector3(0, 1.6, 0), hc, 1.8)
			fx.light_flash(pos + Vector3(0, 2.0, 0), hc, 4.0, 10.0, 0.5)
			Audio.play("upgrade", 0.0, 0.05)
			var base := 80.0 * hp_mult
			for e: Enemy in enemies.duplicate():
				if not e.alive or e.global_position.distance_to(pos) > 7.0:
					continue
				var undead: bool = e.type in UNDEAD
				if undead:
					e._revived = true  # holy light: a skeleton knight felled now stays down
					fx.soul(e.aim_point(), Color(1.0, 0.9, 0.6))
				e.damage(base * (3.0 if undead and not e.boss else (1.5 if undead else 1.0)), "magic")
			if ev.has("disc"):
				(ev["disc"] as MeshInstance3D).visible = false

## One mortar shell on an arc from the battery to a spot on the road.
func _mortar_shell(from: Vector3, land: Vector3, delay: float) -> void:
	var sh := Assets.instance("p_bomb")
	sh.scale = Vector3.ONE * 1.3
	world.add_child(sh)
	sh.global_position = from
	sh.visible = false
	var tr_p := fx.trail(sh, Color(0.5, 0.5, 0.5), 0.5, true)
	var h := 6.0 + from.distance_to(land) * 0.3
	var fly := func(t: float) -> void:
		sh.global_position = from.lerp(land, t) + Vector3(0, sin(t * PI) * h, 0)
	var hit := func() -> void:
		fx.detach_trail(tr_p)
		sh.queue_free()
		fx.explosion(land, 0.9)
		cam_rig.shake(0.35)
		Audio.play("boom", -2.0, 0.1, 2)
		var dmg := 110.0 * hp_mult
		for e: Enemy in enemies.duplicate():
			if e.alive and not e.flying and e.global_position.distance_to(land) < 2.4:
				e.damage(dmg, "physical", true, 0.3)
	var tw := sh.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(func(): sh.visible = true)
	tw.tween_method(fly, 0.0, 1.0, 0.9).set_trans(Tween.TRANS_LINEAR)
	tw.tween_callback(hit)

func _rock_impact(at: Vector3, rock: Node3D) -> void:
	fx.explosion(at, 1.1)
	fx.dust(at, 1.6)
	cam_rig.shake(0.6)
	Audio.play("boom", 0.0, 0.1, 2)
	var dmg := 160.0 * hp_mult
	for e: Enemy in enemies.duplicate():
		if e.alive and not e.flying and e.global_position.distance_to(at) < 2.8:
			e.damage(dmg, "physical", true, 0.5)
			if e.alive:
				e.stun(1.2)
	var tw := rock.create_tween()
	tw.tween_interval(0.8)
	tw.tween_property(rock, "scale", Vector3.ONE * 0.01, 0.5)
	tw.tween_callback(rock.queue_free)

var _evt_hint := ""
var _evt_hint_t := 0.0

## Recharge timers; a recharged boulder rises again on its ledge.
func _update_events(delta: float) -> void:
	if _evt_hint != "" and state == "playing" and cine.active == "":
		_evt_hint_t += delta
		if _evt_hint_t > 4.0:
			Game.stat("evt_hint_" + _evt_hint)
			var tip: String = EVENT_HINT[_evt_hint]
			hud.toast(tr("맵 장치"), tr(tip), "ic_map")
			_evt_hint = ""
	for ev in events:
		if ev["used"] or float(ev["cd"]) <= 0.0:
			continue
		ev["cd"] = float(ev["cd"]) - delta
		if float(ev["cd"]) <= 0.0:
			if ev["kind"] == "rockfall":
				_event_visual(ev)
				var nd: Node3D = ev["node"]
				var s := nd.scale
				nd.scale = s * 0.01
				nd.create_tween().tween_property(nd, "scale", s, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				fx.dust(ev["pos"], 0.8)
			elif ev.has("disc"):
				(ev["disc"] as MeshInstance3D).visible = true
			(ev["marker"] as Node3D).visible = true

# ------------------------------------------------------------------ set pieces
## Each region gets one composed scene in the clearest open ground beside the road, so maps
## read as places rather than random scatter (the scatter keeps clear of it).
const VIGNETTE := {"meadow": "farm", "river": "dock", "snow": "outpost", "night": "shrine",
	"autumn": "camp", "necro": "ritual", "ruins": "henge", "swamp": "bog"}

func _vignette_spot(bounds: Rect2, r: float) -> Vector2:
	var best := Vector2.INF
	var best_s := -1e9
	var hs: Array = def["hero_start"]
	var home := Vector2(hs[0], hs[1])
	var center := bounds.get_center()
	var gx := bounds.position.x + 3.0
	while gx <= bounds.end.x - 3.0:
		var gz := bounds.position.y + 3.0
		while gz <= bounds.end.y - 2.5:
			var p := Vector2(gx, gz)
			gz += 1.5
			var pd := terrain.path_dist(p.x, p.y)
			if pd < r + 1.6 or terrain.shore_dist(p.x, p.y) < r + 0.8 or p.distance_to(home) < r + 3.0:
				continue
			var pl_d := 99.0
			for pl in plots:
				pl_d = minf(pl_d, (pl as Vector2).distance_to(p))
			if pl_d < r + 2.0:
				continue
			var blocked := false
			for k in terrain.keepout:
				if Vector2(k.x, k.y).distance_to(p) < k.z + r:
					blocked = true
					break
			if blocked or terrain.height_at(p.x, p.y) > 2.5:
				continue
			var sc := -absf(pd - (r + 2.8)) * 0.9 - p.distance_to(center) * 0.07 + minf(pl_d - r, 6.0) * 0.15
			if sc > best_s:
				best_s = sc
				best = p
		gx += 1.5
	return best

func _place_vignette(bounds: Rect2) -> void:
	var kind: String = VIGNETTE.get(def["theme"], "")
	if kind == "":
		return
	var r := 4.4
	var c := _vignette_spot(bounds, r)
	if c == Vector2.INF:
		return
	terrain.keepout.append(Vector3(c.x, c.y, r + 0.8))
	# face the nearest stretch of road
	var to_road := Vector2(0, 1)
	var bd := 1e9
	for lp in paths:
		var cl: Vector2 = (lp as LanePath).closest(c)
		if cl.x < bd:
			bd = cl.x
			var q: Vector2 = (lp as LanePath).sample(cl.y)
			to_road = (q - c).normalized()
	var yaw := atan2(to_road.x, to_road.y)
	var basis := Basis(Vector3.UP, yaw)
	var put := func(model: String, lx: float, lz: float, rot_deg := 0.0, sc := Vector3.ONE) -> Node3D:
		var w := basis * Vector3(lx, 0, lz)
		var n := Assets.instance(model)
		world.add_child(n)
		n.position = Vector3(c.x + w.x, terrain.height_at(c.x + w.x, c.y + w.z) - 0.05, c.y + w.z)
		n.rotation.y = yaw + deg_to_rad(rot_deg)
		n.scale = sc
		_theme_overlay(n)
		if model == "house":
			_vignette_houses.append(n.transform)
		if not Game.high_quality and model != "house" and not model.begins_with("tree"):
			for g in n.find_children("*", "GeometryInstance3D", true, false):
				(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return n
	var at := func(lx: float, lz: float, y := 0.0) -> Vector3:
		var w := basis * Vector3(lx, 0, lz)
		return Vector3(c.x + w.x, terrain.height_at(c.x + w.x, c.y + w.z) + y, c.y + w.z)
	match kind:
		"farm":
			put.call("house", -3.3, -1.8, 8.0, Vector3.ONE * 0.85)
			put.call("house", 3.2, -2.3, -10.0, Vector3.ONE * 0.8)
			for f in [[-3.9, 2.2, 90.0], [-1.3, 3.0, 0.0], [1.3, 3.0, 0.0], [3.9, 2.2, -90.0]]:
				put.call("fence", f[0], f[1], f[2])
			put.call("barrels", 0.1, -0.9, 30.0)
			put.call("lamp", 0.2, 1.2)
			for fl in [[-0.8, 1.4], [1.5, 1.3], [-4.3, 0.2]]:
				put.call("flowers", fl[0], fl[1], randf() * 360.0, Vector3.ONE * 1.2)
			put.call("tree_round_v", 0.2, -4.6, 0.0, Vector3.ONE * 1.1)
		"dock":
			put.call("house", -0.4, -1.8, 0.0)
			put.call("barrels", 2.2, 0.5, 15.0)
			put.call("barrels", 3.0, -0.6, 70.0, Vector3.ONE * 0.8)
			put.call("fence", -2.6, 1.9, 0.0)
			put.call("fence", 0.0, 2.5, 6.0)
			put.call("lamp", -2.6, 0.1)
			put.call("bush", -3.6, -1.3, 0.0, Vector3.ONE * 1.1)
			put.call("flowers", 1.4, 1.7, 0.0, Vector3.ONE * 1.2)
		"outpost":
			put.call("crystals", 0.0, 0.0, 0.0, Vector3.ONE * 1.5)
			put.call("crystals", -1.7, 1.1, 40.0, Vector3.ONE * 0.9)
			put.call("crystals", 1.6, 1.0, -30.0, Vector3.ONE)
			put.call("lamp", -3.0, -0.6)
			put.call("lamp", 3.0, -0.6)
			put.call("barrels", 2.5, -2.2, 10.0)
			put.call("fence", -2.6, 2.7, 20.0)
			put.call("fence", 2.6, 2.7, -20.0)
			_set_light(at.call(0.0, 0.0, 1.6), Color(0.55, 0.8, 1.0), 1.6, 8.0)
		"shrine":
			put.call("crystals", 0.0, 0.0, 0.0, Vector3.ONE * 1.7)
			for i in 6:
				var a := i * TAU / 6.0
				put.call("crystals", cos(a) * 2.7, sin(a) * 2.7, i * 50.0, Vector3.ONE * (0.75 + 0.1 * (i % 3)))
			_rune_disc(at.call(0.0, 0.0, 0.06), 6.4, Color(0.35, 0.95, 1.0, 0.75))
			_set_light(at.call(0.0, 0.0, 1.8), Color(0.4, 0.9, 1.0), 2.2, 9.0)
		"camp":
			for i in 7:
				var a := i * TAU / 7.0 + 0.3
				put.call("rocks_v", cos(a) * 2.3, sin(a) * 2.3, i * 47.0, Vector3.ONE * (0.5 + 0.08 * (i % 3)))
			fx.campfire(at.call(0.0, 0.0, 0.15))
			put.call("barrels", 3.5, -1.3, 20.0)
			put.call("barrels", 4.1, -0.3, 80.0, Vector3.ONE * 0.8)
			put.call("fence", -3.7, 0.5, 70.0)
			put.call("bush", -3.1, -2.7, 0.0, Vector3.ONE * 1.1)
		"ritual":
			for i in 8:
				var a := i * TAU / 8.0
				put.call("crystals", cos(a) * 3.0, sin(a) * 3.0, i * 45.0, Vector3.ONE * 0.85)
			_rune_disc(at.call(0.0, 0.0, 0.06), 7.0, Color(1.0, 0.3, 0.18, 0.8))
			put.call("lamp", -4.0, 0.0)
			put.call("lamp", 4.0, 0.0)
			_set_light(at.call(0.0, 0.0, 1.5), Color(1.0, 0.35, 0.2), 2.4, 9.0)
		"henge":
			for i in 7:
				var a := i * TAU / 7.0
				var tall := 2.2 if i % 3 != 1 else 1.1  # a few have fallen to stumps
				put.call("rocks_v", cos(a) * 3.0, sin(a) * 3.0, i * 31.0, Vector3(0.55, tall, 0.55))
			put.call("crystals", 0.0, 0.0, 0.0, Vector3.ONE * 1.3)
			_rune_disc(at.call(0.0, 0.0, 0.06), 5.2, Color(0.5, 1.0, 0.8, 0.55))
			_set_light(at.call(0.0, 0.0, 1.6), Color(0.5, 1.0, 0.8), 1.8, 8.0)
		"bog":
			put.call("crystals", -1.6, 0.2, 10.0, Vector3.ONE * 1.1)
			put.call("crystals", 1.4, -0.8, 70.0, Vector3.ONE * 0.8)
			put.call("crystals", 0.2, 1.6, 140.0, Vector3.ONE * 0.7)
			put.call("lamp", -3.2, -1.4)
			put.call("lamp", 3.1, 1.2)
			for b2 in [[-3.4, 1.8], [2.9, -2.6], [0.4, -3.2]]:
				put.call("bush", b2[0], b2[1], randf() * 360.0, Vector3.ONE * 1.2)
			_rune_disc(at.call(0.0, 0.0, 0.06), 5.6, Color(0.5, 1.0, 0.35, 0.6))
			_set_light(at.call(0.0, 0.0, 1.4), Color(0.55, 1.0, 0.45), 2.4, 9.0)

func _set_light(p: Vector3, col: Color, energy: float, rng: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	world.add_child(l)
	l.global_position = p

## Slowly turning glowing rune circle on the ground.
func _rune_disc(p: Vector3, size: float, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.orientation = PlaneMesh.FACE_Y
	q.size = Vector2(size, size)
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = FX.tex("fx_rune")
	m.albedo_color = col
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	mi.global_position = p
	var tw := mi.create_tween().set_loops()
	tw.tween_property(mi, "rotation:y", TAU, 60.0).from(0.0)

func _theme_overlay(n: Node3D) -> void:
	if def["theme"] != "snow":
		return
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).material_overlay = Assets.snow_overlay()
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_overlay = Assets.snow_overlay()

func _landmark_light(parent: Node3D, at: Vector3, c: Color, energy: float) -> void:
	if energy <= 0.0:
		return
	var l := OmniLight3D.new()
	l.light_color = c
	l.light_energy = energy
	l.omni_range = 9.0
	l.omni_attenuation = 1.4
	l.position = at
	parent.add_child(l)

func _portal_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float swirl = sin(a * 3.0 + r * 9.0 - TIME * 3.5) * 0.5 + 0.5;
	float swirl2 = sin(a * 5.0 - r * 14.0 - TIME * 5.0) * 0.5 + 0.5;
	vec3 deep = vec3(0.05, 0.0, 0.1);
	vec3 mid = vec3(0.45, 0.08, 0.75);
	vec3 hot = vec3(0.95, 0.55, 1.0);
	vec3 c = mix(deep, mid, swirl * smoothstep(0.05, 0.9, r));
	c = mix(c, hot, pow(swirl2, 6.0) * 0.6 * r);
	c += hot * smoothstep(0.75, 1.0, r) * 0.8;
	ALBEDO = c * 1.6;
	ALPHA = smoothstep(1.0, 0.9, r);
}
"""
	m.shader = sh
	return m

var _plot_mmi: MultiMeshInstance3D
var _plot_xf: Array = []

func _place_plots() -> void:
	_plot_xf.clear()
	for p in plots:
		# signpost faces roughly toward the camera side for readability
		_plot_xf.append(Transform3D(Basis(Vector3.UP, randf_range(-0.6, 0.6)), Vector3(p.x, terrain.height_at(p.x, p.y), p.y)))
		var rune := rune_at(p)
		if rune != "":
			# the old rune glows in the ground around the plot, also when a tower stands on it
			var c: Color = DB.RUNES[rune]["color"]
			_rune_disc(Vector3(p.x, terrain.height_at(p.x, p.y) + 0.07, p.y), 5.6, Color(c.r, c.g, c.b, 0.85))
	_plot_mmi = Assets.multimesh("plot", _plot_xf, world, Game.high_quality)
	if _plot_mmi:
		_theme_overlay(_plot_mmi)

## Hide/show a build spot's marker (hidden while a tower stands on it).
func set_plot_visible(i: int, v: bool) -> void:
	if _plot_mmi == null or i < 0 or i >= _plot_xf.size():
		return
	var xf: Transform3D = _plot_xf[i]
	if not v:
		xf = xf.scaled_local(Vector3(0.001, 0.001, 0.001))
	_plot_mmi.multimesh.set_instance_transform(i, xf)

func _theme_decor(theme: String) -> void:
	match theme:
		"autumn":
			terrain.decor_colorize = Color(0.95, 0.45, 0.14, 0.75)
		"snow":
			terrain.decor_snow = 0.9
			terrain.decor_colorize = Color(0.55, 0.75, 0.7, 0.35)
		"night":
			terrain.decor_colorize = Color(0.35, 0.6, 0.75, 0.2)
		"ruins":
			terrain.decor_colorize = Color(0.4, 0.58, 0.52, 0.4)
		"swamp":
			terrain.decor_colorize = Color(0.3, 0.5, 0.38, 0.45)
		"necro":
			terrain.decor_colorize = Color(0.42, 0.3, 0.32, 0.85)

func _decorate(theme: String) -> void:
	var round_n := 26
	var pine_n := 26
	match theme:
		"river": pine_n = 34; round_n = 20
		"autumn": round_n = 40; pine_n = 12
		"snow": round_n = 0; pine_n = 52
		"night": round_n = 22; pine_n = 34
		"ruins": round_n = 18; pine_n = 16
		"swamp": round_n = 30; pine_n = 14
		"necro": round_n = 10; pine_n = 22
	var dark: bool = theme in ["night", "swamp", "necro"]
	var defs := []
	# [model, count, min spacing, region, scale min, scale max]
	if round_n > 0:
		defs.append(["tree_round_v", round_n, 3.2, "edge", 0.75, 1.25])
		defs.append(["tree_round_v", 3, 4.0, "inner", 0.65, 0.95])
	defs.append(["tree_pine_v", pine_n, 3.0, "edge", 0.7, 1.3])
	defs.append(["tree_pine_v", 3, 4.0, "inner", 0.6, 0.9])
	var rocky: bool = theme in ["ruins", "necro"]
	defs.append(["rocks_v", 22 if rocky else 14, 2.8, "near", 0.45, 0.9])
	defs.append(["rocks_v", 16 if rocky else 10, 3.5, "edge", 0.8, 1.5])
	if theme != "snow":
		defs.append(["bush", 10 if theme == "necro" else 18, 2.2, "near", 0.7, 1.15])
		defs.append(["flowers", 14 if dark else 30, 1.5, "inner", 0.8, 1.3])
	defs.append(["crystals", 12 if dark else (8 if theme == "ruins" else 5), 6.0, "near", 0.8, 1.3])
	defs.append(["lamp", 10 if dark else 6, 6.0, "inner", 1.0, 1.0])
	defs.append(["fence", 6, 5.0, "inner", 1.0, 1.0])
	defs.append(["barrels", 4, 6.0, "inner", 1.0, 1.0])
	defs.append(["house", 1 if theme in ["ruins", "necro", "swamp"] else 3, 9.0, "near", 0.9, 1.05])
	terrain.scatter_decor(defs, 99 + level_idx * 17)
	if dark:
		# lantern pools of light on the dark maps (warm, ghost-green in the marsh, ember-red at the citadel)
		var lc: Color = {"swamp": Color(0.6, 1.0, 0.5), "necro": Color(1.0, 0.45, 0.25)}.get(theme, Color(1.0, 0.72, 0.38))
		var n := 0
		for xf: Transform3D in terrain.decor_xf.get("lamp", []):
			if n >= (6 if Game.high_quality else 3):
				break
			var l := OmniLight3D.new()
			l.light_color = lc
			l.light_energy = 1.8
			l.omni_range = 7.0
			l.omni_attenuation = 1.6
			l.position = xf.origin + Vector3(0.6, 2.3, 0)
			world.add_child(l)
			n += 1
	var amb := {"snow": "snow", "autumn": "leaves", "night": "fireflies", "meadow": "motes", "river": "motes", "ruins": "motes", "swamp": "fireflies", "necro": "embers"}
	if amb.has(theme):
		fx.ambient(amb[theme])
	if theme in ["night", "swamp"]:
		fx.ambient("motes")
	# flocks over the map and smoke from the cottages
	var b: Array = def["bounds"]
	# the vignette's cottages first (they sit by the road, in view), then the scattered ones
	var houses: Array = _vignette_houses.duplicate()
	houses.append_array(terrain.decor_xf.get("house", []))
	ambient_life = AmbientLife.make(world, theme, Rect2(b[0], b[2], b[1] - b[0], b[3] - b[2]), houses, Game.high_quality)

## The flock kind of this level (AmbientLife), for the shader warm-up.
func ambient_kind() -> String:
	return AmbientLife.THEME_KIND.get(def.get("theme", ""), "bird")

func _make_range_ring() -> void:
	range_ring = MeshInstance3D.new()
	range_ring.mesh = _ring_mesh(Vector3.ZERO, 0.0)
	var m := ShaderMaterial.new()
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.85, 0.35, 1.0);
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float edge = smoothstep(0.93, 0.97, d) * (1.0 - smoothstep(0.99, 1.0, d));
	float fill = (1.0 - smoothstep(0.96, 1.0, d)) * 0.12;
	float dash = step(0.5, fract(atan(UV.y - 0.5, UV.x - 0.5) * 6.0 + TIME * 0.6));
	ALBEDO = col.rgb;
	ALPHA = edge * mix(0.6, 1.0, dash) + fill;
}
"""
	m.shader = s
	range_ring.material_override = m
	range_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	range_ring.visible = false
	add_child(range_ring)

var _ring_key := Vector3.INF
var _ring_flat: Mesh

## Disc of radius 1 around p that lies on the ground out to r metres (r = 0: flat).
func _ring_mesh(p: Vector3, r: float) -> ArrayMesh:
	var rings := [0.0, 0.3, 0.55, 0.75, 0.9, 0.95, 1.0]
	var segs := 72 if r > 0.0 else 24
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var y0 := terrain.walk_height(p.x, p.z)
	for k: float in rings:
		for i in segs + 1:
			var a := TAU * i / segs
			var o := Vector2(cos(a), sin(a)) * k
			var y := terrain.walk_height(p.x + o.x * r, p.z + o.y * r) - y0 if r > 0.0 else 0.0
			v.append(Vector3(o.x, y, o.y))
			uv.append(o * 0.5 + Vector2(0.5, 0.5))
	for j in rings.size() - 1:
		for i in segs:
			var q := j * (segs + 1) + i
			idx.append_array([q, q + 1, q + segs + 1, q + 1, q + segs + 2, q + segs + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _show_range(p: Vector3, r: float, c := Color(1.0, 0.85, 0.35)) -> void:
	range_ring.visible = true
	range_ring.global_position = Vector3(p.x, terrain.walk_height(p.x, p.z) + 0.25, p.z)
	range_ring.scale = Vector3(r, 1, r)
	if _ring_flat == null:
		_ring_flat = range_ring.mesh
	# a tower's range runs over hills, banks and cliffs; the small mark under an enemy stays flat
	var key := Vector3(p.x, p.z, r) if r > 2.0 else Vector3.ZERO
	if key != _ring_key:
		_ring_key = key
		range_ring.mesh = _ring_mesh(p, r) if r > 2.0 else _ring_flat
	(range_ring.material_override as ShaderMaterial).set_shader_parameter("col", c)

## Room the hero keeps around its spot: no prop is scattered inside it.
const HERO_CLEAR := 2.1
var _hero_at := Vector2.INF

## Where the hero appears: the level's `hero_start`, moved to the nearest spot that is clear of
## build plots (their stone rings are 1.8 m across the middle), set pieces, the river and steep
## ground, beside or on the road. The plots are placed with a random tie-break and the set pieces
## move with them, so a fixed point could land inside a ring or a prop; this runs after both.
func _hero_spot(bounds: Rect2) -> Vector2:
	var hs: Array = def["hero_start"]
	var want := Vector2(hs[0], hs[1])
	var inner := bounds.grow(-2.0)
	var best := want
	var best_cost := INF
	for ring in 13:
		var r := ring * 0.6
		var n := 1 if ring == 0 else 8 + ring * 4
		for i in n:
			var a := TAU * float(i) / float(n)
			var p := want + Vector2(cos(a), sin(a)) * r
			if not inner.has_point(p) or terrain.in_water(p.x, p.y):
				continue
			var ok := true
			for pl in plots:
				if (pl as Vector2).distance_to(p) < 1.8 + 1.0:
					ok = false
					break
			if not ok:
				continue
			for k in terrain.keepout:
				if Vector2(k.x, k.y).distance_to(p) < k.z + 0.8:
					ok = false
					break
			if not ok:
				continue
			# level ground under the feet
			var h0 := terrain.height_at(p.x, p.y)
			var steep := 0.0
			for d in [Vector2(0.7, 0), Vector2(-0.7, 0), Vector2(0, 0.7), Vector2(0, -0.7)]:
				steep = maxf(steep, absf(terrain.height_at(p.x + d.x, p.y + d.y) - h0))
			if steep > 0.3:
				continue
			# near the road, where the fighting is; close to the designed spot
			var pd := terrain.path_dist(p.x, p.y)
			var cost := r + maxf(pd - 2.5, 0.0) * 2.0
			if cost < best_cost:
				best_cost = cost
				best = p
		if best_cost <= r:
			break  # nothing further out can beat what was found
	return best

func _spawn_hero() -> void:
	var hs := _hero_at if _hero_at != Vector2.INF else Vector2(def["hero_start"][0], def["hero_start"][1])
	var p := Vector3(hs.x, terrain.walk_height(hs.x, hs.y), hs.y)
	hero = Hero.new()
	world.add_child(hero)
	hero.setup_hero(p)
	soldiers.append(hero)
	hero.leveled.connect(_on_hero_level)

## The hero's second skill opens partway through the battle: its button pops and a card says what
## it does.
func _on_hero_level(lv: int) -> void:
	if lv != DB.SKILL2_LEVEL or not is_inside_tree():
		return
	var s2: Dictionary = DB.hero_def()["skill2"]
	hud.set_skill2_open(true, true)
	hud.toast(tr("새 스킬: %s") % tr(s2["name"]), tr(s2["desc"]), s2["icon"])

# ------------------------------------------------------------------ main loop

func _process(delta: float) -> void:
	_time += delta
	if state == "playing":
		run_time += delta
	if selection.get("kind", "") == "enemy":
		_track_enemy_selection(delta)
	if state == "playing" or state == "ready":
		_update_spawns(delta)
		_update_waves(delta)
		for k in spell_cd:
			spell_cd[k] = maxf(spell_cd[k] - delta, 0.0)
		_update_events(delta)
	_update_hud()

func _update_spawns(delta: float) -> void:
	for g in groups:
		if g["left"] <= 0:
			continue
		g["delay"] -= delta
		if g["delay"] > 0.0:
			continue
		g["timer"] -= delta
		if g["timer"] <= 0.0:
			g["timer"] = g["interval"]
			g["left"] -= 1
			_spawn_enemy(g["type"], g["path"])

func _spawning_done() -> bool:
	for g in groups:
		if g["left"] > 0:
			return false
	return true

func _update_waves(delta: float) -> void:
	if state != "playing":
		return
	if _spawning_done():
		if wave_idx < waves.size() - 1:
			wave_timer -= delta
			if wave_timer <= 0.0:
				_call_wave()
		elif enemies.is_empty():
			_victory()

func spawn_enemy_at(type: String, lp: LanePath, at_dist: float) -> Enemy:
	var e := Enemy.new()
	world.add_child(e)
	e.setup(type, lp, hp_mult)
	e.dist = at_dist
	e._update_transform(0.0)
	e._prev = e.global_position
	enemies.append(e)
	fx.magic_burst(e.aim_point(), Color(0.6, 1.0, 0.4), 0.7)
	return e

func _spawn_enemy(type: String, path_i: int) -> void:
	var e := Enemy.new()
	world.add_child(e)
	var m := hp_mult * (DB.endless_hp_scale(wave_idx) if Game.endless else 1.0)
	e.setup(type, paths[mini(path_i, paths.size() - 1)], m)
	enemies.append(e)
	Game.mark_seen(type)
	if not seen.has(type):
		seen[type] = true
		_show_enemy_card(type)
	if e.boss:
		Audio.voice("ann_boss")
		Audio.play_music("boss", 1.0)
		if not cine.boss_intro(e):
			hud.show_banner("보스 출현!", DB.ENEMIES[type]["name"], Color(1.0, 0.4, 0.3))
			Audio.play("boss_intro", 0.0, 0.0)
			Audio.play("boss_roar", 2.0, 0.0)
			Game.vibrate(140)
			cam_rig.shake(0.6)
			if e.model.has("roar"):
				e.model.play("roar", 1.4, 0.1, true)
				e.stun_t = 2.0

func _call_wave() -> void:
	if state == "won" or state == "lost":
		return
	if wave_idx >= waves.size() - 1:
		return
	if state == "playing" and not _spawning_done():
		return
	var bonus := 0
	if state == "playing" and wave_timer > 1.0:
		bonus = int(wave_timer * 1.5)
		add_gold(bonus, hero.global_position if hero else Vector3.ZERO, false)
		for k in spell_cd:
			spell_cd[k] = maxf(spell_cd[k] - wave_timer * 0.5, 0.0)
		overlay.float_text(_wave_button_world(), tr("+%d 보너스!") % bonus, UI.GOLD, 1.3)
	state = "playing"
	wave_idx += 1
	if wave_idx == 0 and not Game.testing:
		Analytics.level_start(level_idx, hero.hid if hero else "")
	if Game.endless and wave_idx > 0:
		add_gold(20 + wave_idx * 3, _wave_button_world(), true)
	groups.clear()
	for g in waves[wave_idx]:
		groups.append({"type": g[0], "left": int(g[1]), "interval": float(g[2]), "delay": float(g[3]), "path": int(g[4]), "timer": 0.0})
	wave_timer = wave_wait
	hud.set_wave(wave_idx + 1, -1 if Game.endless else waves.size())
	region.on_wave(wave_idx + 1)
	_update_wave_preview()
	var last := wave_idx == waves.size() - 1 and not Game.endless
	if Game.endless:
		var boss_wave := (wave_idx + 1) % 10 == 0
		hud.show_banner(tr("웨이브 %d") % (wave_idx + 1), "보스 웨이브!" if boss_wave else tr("적이 점점 강해집니다 (체력 x%.1f)") % DB.endless_hp_scale(wave_idx))
		Game.stat("endless_wave", wave_idx + 1, "max")
	else:
		hud.show_banner("마지막 웨이브!" if last else tr("웨이브 %d") % (wave_idx + 1), "적이 몰려옵니다!" if not last else "끝까지 버텨내세요!")
	Audio.play("horn", 0.0, 0.0)
	Audio.voice("ann_final" if last else ("ann_wave_first" if wave_idx == 0 else "ann_wave"), 0.0, 1.0)
	if last and Audio.has_music("final"):
		# the last wave gets its own, louder piece (a boss in it still takes over when it appears)
		Audio.play_music("final", 2.0)
	if tutorial_step == 1:
		tutorial_step = 2
		hud.show_hint("영웅 초상화(왼쪽 아래)를 탭한 뒤 땅을 탭하면\n영웅 카엘이 그곳으로 이동해 싸웁니다.")
		get_tree().create_timer(9.0).timeout.connect(func():
			if tutorial_step == 2:
				tutorial_step = 3
				hud.show_hint("")
				Game.seen_tutorial = true
				Game.save())

func _update_wave_preview() -> void:
	var nxt := wave_idx + 1
	var per := []
	for i in paths.size():
		per.append({})
	if nxt < waves.size():
		for g in waves[nxt]:
			var pi := mini(int(g[4]), paths.size() - 1)
			var dct: Dictionary = per[pi]
			dct[g[0]] = int(dct.get(g[0], 0)) + int(g[1])
	hud.set_wave_preview(per)

func _wave_button_world() -> Vector3:
	var s2: Vector2 = (paths[0] as LanePath).sample(6.0)
	return Vector3(s2.x, 2.0, s2.y)

func _update_hud() -> void:
	if hud == null:
		return
	var show_call := state == "ready" or (state == "playing" and _spawning_done() and wave_idx < waves.size() - 1)
	var prog := 0.0 if state == "ready" else clampf(wave_timer / wave_wait, 0.0, 1.0)
	var label := "전투 시작!" if state == "ready" else "+%d" % int(wave_timer * 1.5)
	hud.update_wave_buttons(cam_rig.cam, show_call, 1.0 - prog if state != "ready" else 0.0, label, _time)
	if hero:
		hud.hero_hp.value = hero.hp / hero.max_hp if hero.alive else 0.0
		hud.hero_xp.value = hero.xp_progress()
		hud.hero_lv.text = str(hero.level)
		hud.hero_dead.text = "" if hero.alive else str(int(ceil(hero.respawn_t)))
		hud.hero_b.modulate = Color(1, 1, 1) if hero.alive else Color(0.45, 0.45, 0.5)
		hud.skill_cd.value = hero.skill_cd / hero.skill_cd_max()
		if hero.skill2_open():
			hud.skill2_cd.value = hero.skill2_cd / hero.skill2_cd_max()
	for id in spell_cd:
		var d: Dictionary = hud.spell_btns[id]
		var cdm: float = spell_defs[id]["cd"]
		(d["cd"] as TextureProgressBar).value = spell_cd[id] / cdm
		(d["label"] as Label).text = "" if spell_cd[id] <= 0.0 else str(int(ceil(spell_cd[id])))
		var btn: Button = d["button"]
		btn.modulate = Color(1.25, 1.15, 0.8) if targeting == id else Color.WHITE
	hud.set_phenomenon(region.d, region.phase, region.waves_ahead(), region.t, region.t / float(region.d.get("time", 1.0)))
	if hud.radial.visible:
		hud.radial.refresh_enabled(gold)
	var big: Enemy = null
	for e: Enemy in enemies:
		if e.alive and (e.boss or e.type == "ogre" or e.type == "warchief") and (big == null or e.max_hp > big.max_hp):
			big = e
	if big:
		hud.set_boss(DB.ENEMIES[big.type]["name"], big.hp / big.max_hp)
	else:
		hud.set_boss("", 0.0)

# ------------------------------------------------------------------ economy

func add_gold(n: int, at := Vector3.ZERO, popup := true) -> void:
	gold += n
	hud.set_gold(gold)
	if popup and at != Vector3.ZERO:
		overlay.gold_text(at + Vector3(0, 1.0, 0), n)

func on_enemy_killed(e: Enemy) -> void:
	enemies.erase(e)
	region.on_kill(e)
	run_kills += 1
	run_gold += int(e.d["gold"])  # (daily "horde" keeps the bounties as they are)
	add_gold(int(e.d["gold"]), e.global_position)
	Game.stat("kills")
	Game.stat("gold", int(e.d["gold"]))
	if not cam_rig.cam.is_position_behind(e.global_position):
		hud.fly_coins(cam_rig.cam.unproject_position(e.aim_point()), clampi(int(e.d["gold"]) / 8 + 1, 1, 3))
	if e.boss:
		Game.stat("boss_kills")
		if e.type == "lich":
			Game.stat("lich_kills")
		if e.type == "ogre_king":
			Game.stat("ogre_king_kills")
		if e.type == "shade":
			Game.stat("shade_kills")
		cine.boss_down(e)
		Audio.play_music(wave_music(), 2.5)
	Audio.play("coin", -10.0, 0.1)
	if hero:
		var xp := float(e.d["gold"]) * 2.0 * (1.3 if DB.up("hero_xp") else 1.0)
		hero.add_xp(xp)
		if Game.add_hero_xp(hero.hid, xp):
			hud.toast(tr("영웅 등급 상승! 등급 %d") % DB.hero_rank(hero.hid), "영웅 화면에서 재능 포인트를 사용하세요", DB.hero_def()["portrait"])
			Audio.play("levelup", -4.0)

func on_enemy_exit(e: Enemy) -> void:
	enemies.erase(e)
	if state == "won" or state == "lost":
		return
	lives = maxi(lives - int(e.d["lives"]), 0)
	var wk := str(wave_idx + 1)
	_lost_by_wave[wk] = int(_lost_by_wave.get(wk, 0)) + int(e.d["lives"])
	_leaks[e.type] = int(_leaks.get(e.type, 0)) + int(e.d["lives"])
	hud.set_lives(lives)
	Game.vibrate(45)
	hud.flash_damage(lives <= maxi(max_lives / 4, 3))
	Audio.play("life_lost", -2.0)
	if lives <= maxi(max_lives / 4, 3):
		Audio.voice("ann_danger", 0.0, 20.0)
	cam_rig.shake(0.3)
	if lives <= 0:
		_defeat()

# ------------------------------------------------------------------ input & selection

func _refine_ground(sp: Vector2) -> Vector3:
	var p := cam_rig.ground_point(sp, 0.0)
	for i in 3:
		var h := terrain.height_at(p.x, p.z)
		p = cam_rig.ground_point(sp, h)
	return p

func _on_tap(sp: Vector2) -> void:
	if _modal != null or state == "won" or state == "lost":
		return
	var gp := _refine_ground(sp)
	if targeting != "":
		_handle_targeting(gp)
		return
	if _tap_event(sp):
		return
	# hero pick (screen space)
	if hero and hero.alive and not cam_rig.cam.is_position_behind(hero.global_position):
		var hs := cam_rig.cam.unproject_position(hero.global_position + Vector3(0, 1.0, 0))
		if hs.distance_to(sp) < 52.0:
			_select_hero()
			return
	# enemy pick (screen space): tap a monster to read its live stats
	var pick: Enemy = null
	var pd := 34.0
	for e: Enemy in enemies:
		if not e.alive:
			continue
		var p3 := e.global_position + Vector3(0, e.height * 0.5, 0)
		if cam_rig.cam.is_position_behind(p3):
			continue
		var dd := cam_rig.cam.unproject_position(p3).distance_to(sp)
		if dd < pd:
			pd = dd
			pick = e
	if pick != null:
		_select_enemy(pick)
		return
	# plot / tower pick
	var best := -1
	var bd := 2.4
	for i in plots.size():
		var d := (plots[i] as Vector2).distance_to(Vector2(gp.x, gp.z))
		if d < bd:
			bd = d
			best = i
	if best >= 0:
		if towers.has(best):
			_select_tower(best)
		else:
			_select_plot(best)
		return
	if selection.get("kind", "") == "hero" and hero and hero.alive:
		var b: Rect2 = cam_rig.bounds
		gp.x = clampf(gp.x, b.position.x, b.end.x)
		gp.z = clampf(gp.z, b.position.y, b.end.y)
		gp.y = terrain.walk_height(gp.x, gp.z)
		hero.move_to(gp)
		_deselect()
		return
	_deselect()

func _deselect() -> void:
	selection = {}
	hud.radial.close()
	hud.hide_info()
	range_ring.visible = false
	if hero:
		hero.set_selected(false)
	if targeting == "rally":
		targeting = ""
		hud.target_hint.text = ""

func _select_hero() -> void:
	if hero == null or not hero.alive:
		return
	_deselect()
	selection = {"kind": "hero"}
	hero.set_selected(true)
	Audio.voice(hero.hid + "_select", 0.0, 6.0)
	var s2n := tr(DB.hero_def()["skill2"]["name"])
	if not hero.skill2_open():
		s2n += " (Lv%d)" % DB.SKILL2_LEVEL
	hud.show_info(tr(DB.hero_def()["name"]) + "  Lv.%d" % hero.level, tr("땅을 탭하면 이동 · 스킬: %s, %s (자동/수동)") % [tr(DB.hero_def()["skill_name"]), s2n],
		[["heart", "%d/%d" % [hero.hp, hero.max_hp]], ["st_dmg", "%d-%d" % [hero.dmg[0], hero.dmg[1]]], ["st_armor", "%d%%" % int(hero.armor * 100)]])
	Audio.play("hero_select", -4.0, 0.05)

func _select_plot(i: int) -> void:
	_deselect()
	selection = {"kind": "plot", "idx": i}
	var p: Vector2 = plots[i]
	var opts := []
	for t in DB.TOWER_ORDER:
		if t in banned_towers:
			continue
		var c: int = DB.TOWERS[t]["levels"][0]["cost"]
		opts.append({"id": "build_" + t, "icon": Assets.tex("tower_%s_1" % t), "label": str(c), "coin": true, "cost": c, "enabled": gold >= c})
	hud.radial.open(Vector3(p.x, terrain.height_at(p.x, p.y) + 0.5, p.y), opts)
	if plot_runes[i] != "":
		var rd: Dictionary = DB.RUNES[plot_runes[i]]
		hud.show_info(rd["name"], rd["desc"])
	if tutorial_step == 0:
		hud.show_hint("")

func _select_tower(i: int) -> void:
	_deselect()
	selection = {"kind": "tower", "idx": i}
	var t: Tower = towers[i]
	var opts := []
	if t.level < 3:
		var c := t.next_cost()
		opts.append({"id": "upgrade", "icon": Assets.tex("upgrade"), "label": str(c), "coin": true, "cost": c, "enabled": gold >= c, "kind": "green"})
	elif t.level == 3:
		for m in t.data()["masteries"]:
			opts.append({"id": "mastery_" + m["id"], "icon": Assets.tex("m_" + m["id"]), "label": str(m["cost"]), "coin": true, "cost": m["cost"], "enabled": gold >= int(m["cost"]), "kind": "purple"})
	elif t.mastery != "" and t.ability == "":
		var ad := DB.ability_def(t.type, t.mastery)
		if not ad.is_empty():
			var ac := DB.ability_cost(t.type, t.mastery)
			opts.append({"id": "ability", "icon": Assets.tex("a_" + ad["id"]), "label": str(ac), "coin": true, "cost": ac, "enabled": gold >= ac, "kind": "teal"})
	if t.type == "barracks":
		opts.append({"id": "rally", "icon": Assets.tex("rally"), "instant": true})
	else:
		opts.append({"id": "priority", "icon": Assets.tex("target_" + t.priority), "label": PRIORITY_NAMES[t.priority], "instant": true})
	opts.append({"id": "sell", "icon": Assets.tex("sell"), "label": "+%d" % t.sell_value(), "coin": true, "kind": "red"})
	hud.radial.open(t.global_position + Vector3(0, 1.5, 0), opts)
	_show_range(t.global_position, t.range_r())
	var sp := _tower_special_text(t.stats)
	if t.rune != "":
		sp = "◆ " + tr(DB.RUNES[t.rune]["name"]) + (" · " + sp if sp != "" else "")
	if t.ability != "":
		sp = ("◆ " + tr(DB.ability_def(t.type, t.mastery)["name"])) + (" · " + sp if sp != "" else "")
	hud.show_info(_tower_title(t), sp, _tower_stats(t.type, t.stats))

const PRIORITY_NAMES := {"first": "선두", "strong": "강적", "close": "근접"}

func _tower_title(t: Tower) -> String:
	if t.mastery != "":
		return DB.mastery_def(t.type, t.mastery)["name"]
	return "%s  Lv.%d" % [tr(t.data()["name"]), t.level]

func _tower_stats_text(type: String, st: Dictionary) -> String:
	var parts: Array = []
	for row in _tower_stats(type, st):
		parts.append(row[1])
	var sp := _tower_special_text(st)
	return " · ".join(parts) + ("\n" + sp if sp != "" else "")

## [icon, text, improved?] rows for the selection card; `prev` marks what an upgrade changes.
func _tower_stats(type: String, st: Dictionary, prev := {}) -> Array:
	var up := func(k: String) -> bool:
		return not prev.is_empty() and prev.has(k) and str(prev[k]) != str(st[k])
	if type == "barracks":
		return [["st_unit", tr("병사 %d") % st["count"], up.call("count")],
			["heart", "%d" % st["soldier_hp"], up.call("soldier_hp")],
			["st_dmg", "%d-%d" % [st["soldier_dmg"][0], st["soldier_dmg"][1]], up.call("soldier_dmg")],
			["st_armor", "%d%%" % int(st["soldier_armor"] * 100), up.call("soldier_armor")],
			["st_range", tr("집결 %.1f") % st["range"], up.call("range")]]
	return [["st_dmg", "%d-%d" % [st["dmg"][0], st["dmg"][1]], up.call("dmg")],
		["st_rate", tr("%.1f초") % st["rate"], up.call("rate")],
		["st_range", "%.1f" % st["range"], up.call("range")]]

func _tower_special_text(st: Dictionary) -> String:
	var extra: Array = []
	if st.has("splash"):
		extra.append(tr("폭발 범위 %.1f") % st["splash"])
	if st.has("multishot"):
		extra.append(tr("%d연발") % st["multishot"])
	if st.has("chain"):
		extra.append(tr("연쇄 %d") % st["chain"])
	if st.has("slow"):
		extra.append(tr("둔화 %d%%") % int(st["slow"] * 100))
	if st.has("crit"):
		extra.append(tr("치명 %d%%") % int(st["crit"] * 100))
	return " · ".join(extra)

# ------------------------------------------------------------------ enemy inspection

func _select_enemy(e: Enemy) -> void:
	_deselect()
	selection = {"kind": "enemy", "enemy": e}
	_enemy_info_t = 0.0
	_refresh_enemy_info()
	Audio.play("click", -6.0, 0.05)

func _track_enemy_selection(delta: float) -> void:
	var e: Enemy = selection.get("enemy")
	if e == null or not is_instance_valid(e) or not e.alive:
		_deselect()
		return
	_show_range(e.global_position, 0.75 if not e.boss else 1.4, Color(1.0, 0.35, 0.3))
	range_ring.global_position.y = e.global_position.y + 0.12  # follow bridges / ramps, not the river bed
	_enemy_info_t += delta
	if _enemy_info_t > 0.2:
		_enemy_info_t = 0.0
		_refresh_enemy_info()

func _refresh_enemy_info() -> void:
	var e: Enemy = selection.get("enemy")
	if e == null or not is_instance_valid(e):
		return
	var d: Dictionary = e.d
	var spd := float(d["speed"])
	var spd_t := "빠름" if spd >= 3.0 else ("느림" if spd < 1.5 else "보통")
	var title: String = tr(d["name"]) + (tr("  · 보스") if e.boss else "")
	hud.show_info(title, str(d.get("desc", "")), [
		["heart", "%d/%d" % [int(ceil(e.hp)), int(ceil(e.max_hp))]],
		["st_armor", tr("방어 %d%%") % int(float(d["armor"]) * 100)],
		["st_magic", tr("마저 %d%%") % int(float(d["mr"]) * 100)],
		["st_speed", spd_t],
		["coin", "%d" % int(d["gold"])],
		["skull", tr("생명 -%d") % int(d["lives"])]])

func _on_radial_preview(id: String) -> void:
	var kind: String = selection.get("kind", "")
	if kind == "plot":
		var p: Vector2 = plots[selection["idx"]]
		var t := id.trim_prefix("build_")
		var rune: String = plot_runes[selection["idx"]]
		var s: Dictionary = DB.TOWERS[t]["levels"][0]
		var sr := DB.tower_stats(t, 1, "", rune)
		if rune != "":
			_show_range(Vector3(p.x, 0, p.y), sr["range"], DB.RUNES[rune]["color"])
			hud.show_info(DB.TOWERS[t]["name"], "◆ " + tr(DB.RUNES[rune]["name"]) + "\n" + tr(DB.TOWERS[t]["desc"]), _tower_stats(t, sr, DB.tower_stats(t, 1, "")))
			return
		_show_range(Vector3(p.x, 0, p.y), s["range"], Color(0.5, 1.0, 0.6))
		hud.show_info(DB.TOWERS[t]["name"], DB.TOWERS[t]["desc"], _tower_stats(t, s))
	elif kind == "tower":
		var tw: Tower = towers[selection["idx"]]
		if id == "upgrade":
			var s2 := DB.tower_stats(tw.type, tw.level + 1, "", tw.rune)
			_show_range(tw.global_position, s2["range"], Color(0.5, 1.0, 0.6))
			hud.show_info(tr("업그레이드 → Lv.%d") % (tw.level + 1), _tower_special_text(s2), _tower_stats(tw.type, s2, tw.stats))
		elif id.begins_with("mastery_"):
			var mid := id.trim_prefix("mastery_")
			var s3 := DB.tower_stats(tw.type, 3, mid, tw.rune)
			var md := DB.mastery_def(tw.type, mid)
			_show_range(tw.global_position, s3["range"], md["tint"])
			hud.show_info(md["name"], md["desc"], _tower_stats(tw.type, s3, tw.stats))
		elif id == "ability":
			var ad := DB.ability_def(tw.type, tw.mastery)
			hud.show_info(tr("특수 능력 · ") + tr(ad["name"]), ad["desc"], [["coin", "%d" % DB.ability_cost(tw.type, tw.mastery)]])
		elif id == "sell":
			hud.show_info("타워 판매", "한 번 더 탭하면 판매합니다." if wave_idx >= 0 else "한 번 더 탭하면 판매합니다. 첫 웨이브 전에는 전액을 돌려받습니다.", [["coin", tr("+%d 골드") % tw.sell_value()]])
		elif id == "priority":
			hud.show_info(tr("공격 우선순위: ") + tr(PRIORITY_NAMES[tw.priority]), "탭할 때마다 변경: 선두(가장 앞선 적) → 강적(체력 최대) → 근접(가장 가까운 적)")

func _on_radial_chosen(id: String) -> void:
	var kind: String = selection.get("kind", "")
	if kind == "plot" and id.begins_with("build_"):
		var t := id.trim_prefix("build_")
		var c: int = DB.TOWERS[t]["levels"][0]["cost"]
		if gold < c:
			Audio.play("error", -4.0)
			return
		var i: int = selection["idx"]
		gold -= c
		hud.set_gold(gold)
		var tw := Tower.new()
		world.add_child(tw)
		tw.setup(t, plots[i])
		towers[i] = tw
		Game.stat("towers")
		set_plot_visible(i, false)
		_deselect()
		tower_bark(t, "build")
		if tutorial_step == 0:
			tutorial_step = 1
			hud.show_hint("좋아요! 왼쪽 위 포털의 해골 버튼을 눌러 첫 웨이브를 부르세요.\n일찍 부를수록 보너스 골드를 받습니다.")
		return
	if kind != "tower":
		return
	var idx: int = selection["idx"]
	var tower: Tower = towers[idx]
	if (id == "upgrade" or id.begins_with("mastery_")) and not tower.model_ready(tower.level + 1):
		# web, first battle: the upgraded towers are still downloading (Content, towers chunk)
		Audio.play("error", -4.0)
		hud.toast("업그레이드 준비 중", tr("추가 데이터를 받는 중...") + " %d%%" % int(Content.progress(["towers"]) * 100.0), "upgrade")
		return
	if id == "upgrade":
		var c2 := tower.next_cost()
		if gold < c2:
			Audio.play("error", -4.0)
			return
		gold -= c2
		hud.set_gold(gold)
		tower.upgrade()
		Audio.play("upgrade", -2.0)
		_deselect()
		tower_bark(tower.type, "up")
	elif id.begins_with("mastery_"):
		var mid := id.trim_prefix("mastery_")
		var md := DB.mastery_def(tower.type, mid)
		if gold < int(md["cost"]):
			Audio.play("error", -4.0)
			return
		gold -= int(md["cost"])
		hud.set_gold(gold)
		tower.apply_mastery(mid)
		Game.stat("masteries")
		Audio.play("upgrade", 0.0)
		tower_bark(tower.type, "master", true)
		hud.show_banner(md["name"], "전문화 완료!", md["tint"])
		_deselect()
		# one-time pointer to the next step (special abilities), for players who have not found it yet
		if int(Game.stats.get("abilities", 0)) == 0 and int(Game.stats.get("ability_tip", 0)) == 0:
			Game.stats["ability_tip"] = 1
			var ad0 := DB.ability_def(tower.type, mid)
			hud.toast("특수 능력을 배울 수 있어요", "전문화한 타워를 다시 탭하면 특수 능력을 배울 수 있어요.", "a_" + str(ad0.get("id", "poison")))
	elif id == "ability":
		var ac := DB.ability_cost(tower.type, tower.mastery)
		if gold < ac or tower.ability != "":
			Audio.play("error", -4.0)
			return
		gold -= ac
		hud.set_gold(gold)
		tower.buy_ability()
		Game.stat("abilities")
		Audio.play("upgrade", 0.0)
		var ad := DB.ability_def(tower.type, tower.mastery)
		hud.show_banner(ad["name"], "특수 능력 습득!", Color(0.45, 0.9, 1.0))
		_deselect()
	elif id == "sell":
		add_gold(tower.sell_value(), tower.global_position)
		fx.dust(tower.global_position, 1.5)
		Audio.play("sell", -2.0)
		tower.remove()
		towers.erase(idx)
		set_plot_visible(idx, true)
		_deselect()
	elif id == "priority":
		var pr := tower.cycle_priority()
		Audio.play("tick", -2.0)
		overlay.float_text(tower.global_position + Vector3(0, 4.5, 0), tr("우선순위: ") + tr(PRIORITY_NAMES[pr]), Color(1.0, 0.7, 0.5), 1.0)
		_select_tower(idx)
	elif id == "rally":
		hud.radial.close()
		targeting = "rally"
		_show_range(tower.global_position, tower.range_r(), Color(0.5, 0.8, 1.0))
		hud.target_hint.text = "집결 지점을 탭하세요 (길 위, 범위 내)"

func _spell_pressed(id: String) -> void:
	if Game.challenge or Game.daily_has("no_spells"):
		return
	if spell_cd[id] > 0.0 or state == "won" or state == "lost":
		Audio.play("error", -6.0)
		return
	_deselect()
	if targeting == id:
		targeting = ""
		hud.target_hint.text = ""
		return
	targeting = id
	hud.target_hint.text = "유성을 떨어뜨릴 곳을 탭하세요" if id == "meteor" else "지원군을 배치할 길 위를 탭하세요"

func _handle_targeting(gp: Vector3) -> void:
	var t := targeting
	targeting = ""
	hud.target_hint.text = ""
	if (Game.challenge or Game.daily_has("no_spells")) and t in ["meteor", "reinforce"]:
		return
	match t:
		"meteor":
			spell_cd["meteor"] = spell_defs["meteor"]["cd"]
			Game.stat("meteors")
			_spells_used += 1
			var sp: Dictionary = spell_defs["meteor"]
			for i in int(sp["count"]):
				var off := Vector3.ZERO if i == 0 else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(1.2, 2.6)
				var to := gp + off
				to.y = terrain.walk_height(to.x, to.z)
				Projectile.meteor(to, sp["dmg"], sp["radius"], i * 0.22)
			Audio.play("meteor_cast", 0.0)
		"reinforce":
			if terrain.path_dist(gp.x, gp.z) > 3.0:
				hud.target_hint.text = "길 근처에만 배치할 수 있습니다"
				targeting = "reinforce"
				Audio.play("error", -6.0)
				return
			spell_cd["reinforce"] = spell_defs["reinforce"]["cd"]
			_spells_used += 1
			var sd: Dictionary = spell_defs["reinforce"]
			var cnt: int = sd["count"]
			for i in cnt:
				var s := Soldier.new()
				world.add_child(s)
				s.setup_unit("footman", 1.7, Color(0.8, 0.9, 1.15), CharacterModel.FOOTMAN_ARMS)
				s.set_stats(sd["hp"], sd["dmg"], 0.1, 1.0)
				s.hp = s.max_hp
				s.lifetime = sd["duration"]
				s.rally = Vector3(gp.x, terrain.walk_height(gp.x, gp.z), gp.z)
				s.slot = Vector3(-0.6 * (cnt - 1) + i * 1.2, 0, 0)
				s.global_position = s.rally + s.slot
				soldiers.append(s)
				fx.magic_burst(s.aim_point(), Color(0.6, 0.85, 1.0), 1.0)
			Audio.play("reinforce", -2.0)
		"rally":
			var kind: String = selection.get("kind", "")
			if kind == "tower":
				var tw: Tower = towers[selection["idx"]]
				if not tw.set_rally(gp):
					Audio.play("error", -6.0)
					hud.target_hint.text = "범위 안의 길 위를 탭하세요"
					targeting = "rally"
					return
				Audio.play("rally", -4.0)
				if tw.type == "barracks":
					tower_bark("barracks", "rally")
			_deselect()

## Tower crews answer when built, upgraded, specialised (and soldiers when sent to a rally point),
## Kingdom Rush style. At most one line every few seconds so a building spree does not chatter;
## a specialisation always speaks (it is rare and a big moment).
var _bark_at := -99.0

func tower_bark(type: String, what: String, always := false) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not always and now - _bark_at < 5.0:
		return
	_bark_at = now
	Audio.voice("%s_%s" % [type, what], -2.0, 2.0)

# ------------------------------------------------------------------ cards & menus

func _show_enemy_card(type: String) -> void:
	var e: Dictionary = DB.ENEMIES[type]
	if _info_card:
		_info_card.queue_free()
	var p := UI.framed("card", 6)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	hb.add_child(UI.bust(Assets.tex("portrait_" + type), 84, 1.3))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	vb.add_child(UI.ink("새로운 적", UI.T_SMALL, UI.EMBER, "ui_black"))
	vb.add_child(UI.ink(e["name"], 23, UI.INK, "title_kr"))
	var tw_w := hud.note_width() - 84.0 - 12.0 - 26.0
	var desc := UI.ink(tr(e["desc"]), UI.T_SMALL, UI.INK_SOFT)
	UI.wrap_words(desc, tw_w)
	desc.custom_minimum_size.x = tw_w - 6.0
	vb.add_child(desc)
	hb.add_child(vb)
	p.add_child(hb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# joins the HUD's notice column (under the top bar, after the selection card on an upright
	# phone), drops in, stays for five seconds, fades out
	hud.add_note(p)
	_info_card = p
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(p, "modulate:a", 1.0, 0.3)
	tw.tween_interval(5.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(p.queue_free)

## Play this run again in the same mode (campaign, iron challenge, daily, endless).
func _restart() -> void:
	if Game.endless:
		Game.start_endless(level_idx)
	elif Game.daily:
		Game.start_daily()
	elif Game.elite:
		Game.start_elite(level_idx)
	elif Game.challenge:
		Game.start_challenge(level_idx)
	else:
		Game.start_level(level_idx)

## Daily "horde": every group a quarter bigger (bosses stay single), the same wave length.
func _scaled_waves(src: Array, k: float) -> Array:
	var out: Array = []
	for w in src:
		var nw: Array = []
		for g in w:
			var ng: Array = (g as Array).duplicate()
			if not DB.ENEMIES.get(ng[0], {}).get("boss", false):
				var n0 := int(ng[1])
				ng[1] = maxi(n0, int(round(n0 * k)))
				ng[2] = float(ng[2]) * float(n0) / float(ng[1])
			nw.append(ng)
		out.append(nw)
	return out

func _clear_cards() -> void:
	if _info_card and is_instance_valid(_info_card):
		_info_card.queue_free()
	_info_card = null
	_deselect()

## Keyboard shortcuts: Esc/P pause, Space next wave, F speed, 1/2 spells, H hero, Q/E hero skills.
func hotkey(k: int) -> bool:
	if k == KEY_ESCAPE and state == "won" and UI.close_top(hud.root):
		return true  # (the demo's full-version sheet over the result)
	if k == KEY_ESCAPE or k == KEY_P:
		if get_tree().paused and _modal != null:
			_resume()
		elif targeting != "" and k == KEY_ESCAPE:
			targeting = ""
			hud.target_hint.text = ""
		elif k == KEY_ESCAPE and _modal == null and hud.radial.visible:
			# Esc closes what is open first (the build / upgrade ring), then pauses
			_deselect()
		elif _modal == null:
			_pause()
		return true
	if _modal != null or state == "won" or state == "lost":
		return false
	if cine and cine.active != "":
		if k == KEY_SPACE or k == KEY_ENTER:
			cine.skip()
		return true
	match k:
		KEY_SPACE:
			_call_wave()
		KEY_F:
			_toggle_speed()
		KEY_1:
			_spell_pressed("meteor")
		KEY_2:
			_spell_pressed("reinforce")
		KEY_H:
			_select_hero()
		KEY_Q:
			if hero:
				hero.cast_skill()
		KEY_E:
			if hero:
				hero.cast_skill2()
		_:
			return false
	return true

## Mobile app switch / browser tab hidden: pause so nobody loses lives in the background.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_auto_pause()

func _auto_pause() -> void:
	if Game.autopause and state == "playing" and _modal == null and is_inside_tree():
		_pause()

func _toggle_speed() -> void:
	fast = not fast
	Engine.time_scale = 2.0 if fast else 1.0
	hud.set_speed(fast)

## One keyboard shortcut for the pause sheet: its key caps ("Q E": two caps), then what it does.
func _key_hint(keys: String, action: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for key in keys.split(" ", false):
		var cap := PanelContainer.new()
		var st := StyleBoxFlat.new()
		st.bg_color = Color(1, 1, 1, 0.07)
		st.border_color = Color(1, 1, 1, 0.22)
		st.set_border_width_all(1)
		st.border_width_bottom = 2
		st.set_corner_radius_all(5)
		st.content_margin_left = 7
		st.content_margin_right = 7
		st.content_margin_top = 1
		st.content_margin_bottom = 1
		cap.add_theme_stylebox_override("panel", st)
		var kl := UI.ink(key, UI.T_SMALL - 2, UI.INK)
		kl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		cap.add_child(kl)
		cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(cap)
	row.add_child(UI.ink(action, UI.T_SMALL, UI.MUTED))
	return row

func _pause() -> void:
	if _modal != null or state == "won" or state == "lost":
		return
	if cine:
		cine.abort()  # a cut-scene hides the HUD the pause menu lives in
	get_tree().paused = true
	_clear_cards()
	_modal = hud.modal("일시 정지", func(vb: VBoxContainer):
		vb.add_theme_constant_override("separation", 10)
		vb.add_child(_volume_row("음악", Game.music_volume, func(v): Game.music_volume = v; Audio.update_music_volume(); Game.save()))
		vb.add_child(_volume_row("효과음", Game.sfx_volume, func(v): Game.sfx_volume = v; Game.save()))
		var hq := CheckButton.new()
		hq.text = "고품질 그래픽"
		hq.button_pressed = Game.high_quality
		hq.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hq.toggled.connect(func(v): Game.high_quality = v; Game.apply_quality(); Game.save())
		vb.add_child(hq)
		# language: labels switch at once; the menu is rebuilt so its own lines follow
		vb.add_child(UI.choice("언어", UI.LANGUAGES, Game.language, func(v):
			if str(v) == Game.language:
				return
			Game.language = v
			Lang.apply(v)
			Game.save()
			hud.refresh_language()
			if _modal:
				_modal.queue_free()
				_modal = null
			_pause(), 92.0))
		if not Game.is_mobile and not Game.tall and Game.safe_size().y >= 620.0:
			# (not in a short window: they pushed the resume button below the fold)
			# keyboard shortcuts as key caps; each cap and its action wrap together, never apart
			var keys := HFlowContainer.new()
			keys.add_theme_constant_override("h_separation", 14)
			keys.add_theme_constant_override("v_separation", 6)
			for kv in [["Esc", "멈춤"], ["Space", "다음 웨이브"], ["F", "배속"], ["1 2", "주문"], ["H", "영웅 지정"], ["Q E", "영웅 스킬"]]:
				keys.add_child(_key_hint(kv[0], kv[1]))
			vb.add_child(keys)
		var sp := Control.new()
		sp.custom_minimum_size.y = 4
		vb.add_child(sp)
		var b2 := UI.button("다시 시작", 20, false, Vector2(0, 52), "secondary")
		b2.icon = Assets.tex("ic_retry")
		b2.pressed.connect(_restart)
		var b3 := UI.button("지도로", 20, false, Vector2(0, 52), "secondary")
		b3.icon = Assets.tex("ic_map")
		b3.pressed.connect(func(): Game.goto_scene("res://scenes/main_menu.tscn"))
		vb.add_child(UI.action_row([b3, b2]))
		var b1 := UI.button("계속하기", 24, true, Vector2(0, 60), "primary")
		b1.icon = Assets.tex("ic_play")
		b1.pressed.connect(_resume)
		b1.grab_focus.call_deferred(true)  # Enter presses it; the ring shows only once the keyboard moves focus
		vb.add_child(b1), 440, "", _resume)

## The phone was turned during the pause menu: open it again, laid out for the new shape.
func _on_layout_changed() -> void:
	if _modal and get_tree().paused and (state == "playing" or state == "ready"):
		_modal.queue_free()
		_modal = null
		_pause()

func _volume_row(label: String, v: float, cb: Callable) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var l := UI.label(label, UI.T_BODY, UI.TEXT, 0, "ui")
	l.custom_minimum_size.x = 112  # "Sound FX" too, so both sliders line up in either language
	hb.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = v
	s.custom_minimum_size = Vector2(160, 36)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(cb)
	hb.add_child(s)
	return hb

func _resume() -> void:
	get_tree().paused = false
	if _modal:
		_modal.queue_free()
		_modal = null

func _victory() -> void:
	if state == "won":
		return
	state = "won"
	var max_l: int = max_lives
	var stars := 3 if lives >= max_l - 2 else (2 if lives >= max_l / 2 else 1)
	var prev_stars := int(Game.stars[level_idx])
	if Game.daily:
		# the day's twists do not change the region's stars
		stars = prev_stars
		_daily_reward = Game.daily_won(hero.hid if hero else Game.hero_id)
	elif Game.elite:
		stars = prev_stars
		_daily_reward = Game.elite_won(level_idx, hero.hid if hero else Game.hero_id)
	elif Game.challenge:
		stars = prev_stars
		Game.stat("iron_%d" % level_idx, 1, "max")
		var iron_n := 0
		for li in DB.LEVELS.size():
			if Game.iron_done(li):
				iron_n += 1
		Game.stat("iron_clears", iron_n, "max")
	else:
		Game.set_stars(level_idx, stars)
	Game.stat("wins")
	if lives >= max_l:
		Game.stat("flawless")
	if Game.difficulty == 1:
		Game.stat("heroic_wins")
	if hero and hero.hid == "sera":
		Game.stat("sera_wins")
	if hero and hero.hid == "ren":
		Game.stat("ren_wins")
	if hero and hero.hid == "aldric":
		Game.stat("aldric_wins")
	var st_total := 0
	for v in Game.stars:
		st_total += int(v)
	Game.stat("stars", st_total, "max")
	_log_run("won", stars)
	Game.save()
	Audio.voice("ann_victory", 0.0, 1.0)
	cine.abort()
	# the winning moment plays in slow motion, then eases back to normal speed (real-time tween)
	Engine.time_scale = 0.3
	var slow := create_tween()
	slow.set_ignore_time_scale(true)
	slow.tween_interval(0.35)
	slow.tween_method(func(v: float): Engine.time_scale = v, 0.3, 1.0, 0.9).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_SINE)
	hud.flash(Color(1.0, 0.9, 0.6, 0.35))
	_celebrate()
	Audio.play("victory", 0.0, 0.0)
	Audio.play_music("menu", 3.0)
	_clear_cards()
	if level_idx == DB.FINAL_LEVEL and prev_stars == 0 and not Game.endless and not Game.testing:
		# first time the campaign is won: the epilogue plays before the results
		get_tree().create_timer(1.8, true, false, true).timeout.connect(func(): cine.story(DB.STORY["epilogue"], func(): _victory_modal(stars, prev_stars)))
	else:
		get_tree().create_timer(1.6, true, false, true).timeout.connect(func(): _victory_modal(stars, prev_stars))

## Everyone still standing cheers; fireworks go up over the gate.
func _celebrate() -> void:
	for s: Soldier in soldiers:
		if s.alive and s != hero:
			s.celebrate()
	if hero and hero.alive:
		hero.celebrate()
		cam_rig.focus(hero.global_position, 20.0)
	# fireworks go up where the camera is looking (the hero, else the gate)
	var at := cam_rig.target
	if hero and hero.alive:
		at = hero.global_position
	elif not paths.is_empty():
		var lp: LanePath = paths[0]
		var g := lp.sample(lp.length)
		at = Vector3(g.x, 0, g.y)
	cine.victory_fireworks(Vector3(at.x, terrain.height_at(at.x, at.z), at.z))

## Battle music by region (each theme has its own piece); while it is still downloading the
## first battle's piece plays.
## (Snow and autumn share pieces for now; a battle_snow / battle_autumn file dropped into
## assets/audio/music is picked up by the first lookup.)
const REGION_MUSIC := {"meadow": ["battle"], "river": ["battle_river"], "snow": ["battle_snow", "battle_night"],
	"night": ["battle_night"], "autumn": ["battle_autumn", "battle"], "necro": ["battle_dark"], "ruins": ["battle_dark"],
	"swamp": ["battle_dark"]}

func battle_music() -> String:
	if Game.endless:
		return "battle"
	for m in REGION_MUSIC.get(def.get("theme", ""), ["battle"]):
		if ResourceLoader.exists("res://assets/audio/music/%s.ogg" % m):
			# (not downloaded yet on the web: play_music waits for its chunk)
			return m
	return "battle"

## The music for the wave being fought: the last wave's piece, or the region's.
func wave_music() -> String:
	if not Game.endless and wave_idx == waves.size() - 1 and Audio.has_music("final"):
		return "final"
	return battle_music()

func _victory_modal(stars: int, prev_stars: int) -> void:
	var max_l: int = max_lives
	var fx: ResultFX
	var t0 := 0.5                                   # after the card and the ribbon have landed
	var t_done := t0 + maxi(stars, 1) * 0.42 + 0.2  # the last star has landed
	_modal = hud.modal("승리!", func(vb: VBoxContainer):
		vb.add_theme_constant_override("separation", 14)
		# the star stage: a fixed-width block centred in the card (it used to hug the left edge)
		var stage := Control.new()
		stage.custom_minimum_size = Vector2(420, 150)
		stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.name = "StarStage"
		vb.add_child(stage)
		var mid := Vector2(210, 64)
		var spots := [[Vector2(210 - 124, 86), 84.0], [mid, 108.0], [Vector2(210 + 124, 86), 84.0]]
		for i in 3:
			var sz: float = spots[i][1]
			var base := UI.icon(Assets.tex("star_empty"), int(sz))
			base.size = Vector2(sz, sz)
			base.position = spots[i][0] - base.size * 0.5
			stage.add_child(base)
		# four results; their numbers run up once the stars are in
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 34)
		grid.add_theme_constant_override("v_separation", 6)
		var cg := CenterContainer.new()
		cg.add_child(grid)
		vb.add_child(cg)
		var rows := [
			["heart", func(v): return tr("남은 생명 %d / %d") % [v, max_l], lives],
			["skull", func(v): return tr("처치 %d") % v, run_kills],
			["coin", func(v): return tr("획득 골드 %d") % v, run_gold],
			["st_rate", func(v): return tr("전투 %d:%02d") % [v / 60, v % 60], int(run_time)],
		]
		for r in rows:
			var stl := UI.stat(r[0], r[1].call(r[2]), 19, UI.TEXT)
			stl.set_meta("fmt", r[1])
			stl.set_meta("to", r[2])
			grid.add_child(stl)
		var gained := maxi(stars - prev_stars, 0)
		var notes: Array[Label] = []
		if Game.daily:
			var dtxt := (tr("오늘의 도전 성공! 영웅 경험치 +%d · 연속 %d일") % [_daily_reward, Game.daily_streak()]) if _daily_reward > 0 else tr("오늘의 도전 성공! 오늘 보상은 이미 받았습니다")
			notes.append(UI.label(dtxt, 19, Color(0.6, 0.88, 1.0), 5, "ui_black"))
		elif Game.elite:
			var etxt := (tr("정예 도전 성공! 정예 배지 · 영웅 경험치 +%d") % _daily_reward) if _daily_reward > 0 else tr("정예 도전 성공!")
			notes.append(UI.label(etxt, 19, Color(0.95, 0.75, 1.0), 5, "ui_black"))
		elif Game.challenge:
			notes.append(UI.label("철인 도전 성공! 지역 카드에 철인 배지가 붙었습니다", 19, Color(1.0, 0.62, 0.45), 5, "ui_black"))
		elif gained > 0 or (Game.difficulty == 1):
			notes.append(UI.label((tr("새로 얻은 ★ %d  — 왕국 강화에 사용하세요") % gained) if gained > 0 else "영웅 난이도 클리어!", 19, UI.GOLD, 5, "ui_black"))
		if level_idx == DB.FINAL_LEVEL:
			notes.append(UI.label("왕국을 지켜냈습니다! 모든 지역 정복", 21, UI.GOLD, 5, "ui_black"))
		var demo_end := Edition.locked(level_idx + 1) and not Edition.locked(level_idx)
		if demo_end:
			notes.append(UI.label("체험판은 여기까지입니다. 정식판에서 달빛 숲으로 이어집니다", 19, Color(0.6, 0.88, 1.0), 5, "ui_black"))
		for nl in notes:
			# long lines (English especially) wrap inside the card instead of running past its edge
			nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			nl.custom_minimum_size.x = minf(500.0, Game.safe_size().x - 60.0)
			nl.name = "Note"
			vb.add_child(nl)
		# map and retry on the left, the way forward on the right and widest
		var btns: Array = []
		var mb := UI.button("지도", 20, false, Vector2(0, 56), "secondary")
		mb.icon = Assets.tex("ic_map")
		mb.pressed.connect(func(): Game.goto_scene("res://scenes/main_menu.tscn"))
		btns.append(mb)
		var rb := UI.button("다시", 20, false, Vector2(0, 56), "secondary")
		rb.icon = Assets.tex("ic_retry")
		rb.pressed.connect(_restart)
		btns.append(rb)
		if demo_end:
			var fb := UI.button("정식판 보기", 22, true, Vector2(0, 56), "primary")
			fb.name = "Next"
			fb.pressed.connect(func(): FullVersion.open(hud.root, "result"))
			btns.append(fb)
		elif level_idx < DB.LEVELS.size() - 1 and not Game.daily and not Game.challenge and not Game.elite:
			var nb := UI.button("다음 지역", 22, true, Vector2(0, 56), "primary")
			nb.icon = Assets.tex("ic_play")
			nb.name = "Next"
			nb.pressed.connect(func(): Game.start_level(level_idx + 1))
			btns.append(nb)
		var row := UI.action_row(btns)
		row.name = "Buttons"
		if btns.size() == 3:
			(btns[2] as Control).size_flags_stretch_ratio = 1.7
		vb.add_child(row), 560, "red")
	# --- the sequence (see ResultFX): ribbon slam, stars one by one, numbers, then the buttons
	fx = ResultFX.new(_modal, _modal.get_meta("center"))
	_modal.set_meta("fx", fx)
	# a tap anywhere (backdrop or card) fast-forwards the sequence
	var skip_tap := func(e: InputEvent):
		if (e is InputEventMouseButton and e.pressed) or (e is InputEventScreenTouch and e.pressed):
			fx.skip()
	_modal.gui_input.connect(skip_tap)
	(_modal.get_meta("panel") as Control).gui_input.connect(skip_tap)
	fx.slam(_modal.get_meta("ribbon"), 0.15)
	var stage: Control = _modal.find_child("StarStage", true, false)
	var spots := [[Vector2(210 - 124, 86), 84.0], [Vector2(210, 64), 108.0], [Vector2(210 + 124, 86), 84.0]]
	for i in stars:
		fx.star(stage, spots[i][0], spots[i][1], t0 + i * 0.42, i)
	if stars >= 3:
		# a perfect clear gets the full celebration: a wide ring and tincture confetti
		var ct := fx.tween(_modal)
		ct.tween_interval(t_done - 0.1)
		ct.tween_callback(func():
			Audio.play("levelup", -4.0)
			fx.ring(stage, Vector2(210, 64), 60.0, 230.0))
		fx.confetti(56, t_done - 0.1)
	var k := 0
	for stl in _modal.find_children("*", "HBoxContainer", true, false):
		if not stl.has_meta("fmt"):
			continue
		fx.reveal(stl, t_done + k * 0.08)
		var l: Label = stl.get_child(1)
		fx.count_up(l, stl.get_meta("fmt"), int(stl.get_meta("to")), t_done + k * 0.08, 0.7)
		k += 1
	for nl in _modal.find_children("Note", "Label", true, false):
		fx.reveal(nl, t_done + 0.55)
		var nt := fx.tween(nl)
		nt.tween_interval(t_done + 0.55)
		nt.tween_callback(func(): Audio.play("coin", -6.0))
	var btns: Control = _modal.find_child("Buttons", true, false)
	var bi := 0
	for b in btns.get_children():
		fx.reveal(b, t_done + 0.75 + bi * 0.09)
		bi += 1
	var nb: Control = btns.get_node_or_null("Next")
	if nb:
		var pt := fx.tween(nb)
		pt.tween_interval(t_done + 1.2)
		pt.tween_callback(func(): ResultFX.breathe(nb))

## Defeat advice: about what actually broke through (most lives lost to it), else about an enemy
## of this level, else a general tip. (A tip about the lich on the first snow pass helps no one.)
const LEAK_TIPS := {
	"orc": "오크 돌격병은 방어력이 높아요. 마법 탑으로 녹이세요.",
	"warchief": "오크 족장은 함성으로 주변 적을 빠르게 해요. 명사수나 마법 탑으로 먼저 쓰러뜨리세요.",
	"gargoyle": "가고일은 하늘을 날아요. 궁수 탑과 마법 탑만 공격할 수 있어요.",
	"bat": "핏빛 박쥐는 떼로 빠르게 날아와요. 궁수 탑과 마법 탑을 길 초입에 두세요.",
	"wyvern": "와이번은 날면서 병사에게 폭탄을 떨궈요. 궁수 탑과 마법 탑으로 병영에 닿기 전에 떨어뜨리세요.",
	"shaman": "주술사는 주변 적을 치료해요. 먼저 처치하도록 우선순위를 '강적'으로 바꿔 보세요.",
	"sapper": "폭탄병은 병사를 무시하고 달려요. 길 초입에 화력을 모으세요.",
	"wolf": "다이어 울프는 매우 빨라요. 병영으로 막고 서리 첨탑으로 느리게 하세요.",
	"goblin": "떼로 오는 적은 포병의 광역 폭발로 한꺼번에 정리하세요.",
	"skeleton": "떼로 오는 적은 포병의 광역 폭발로 한꺼번에 정리하세요.",
	"ogre": "바위 오우거는 내려찍기로 병사를 기절시켜요. 병영 뒤에 마법 탑을 두어 체력을 깎으세요.",
	"skeleton_knight": "해골 기사는 한 번 다시 일어나요. 마법 피해가 더 잘 들어요.",
	"troll": "트롤 군주는 체력이 절반이 되면 고블린을 불러요. 유성 낙하를 그때를 위해 아껴 두세요.",
	"lich": "리치 군주는 해골을 계속 불러내요. 광역 공격으로 잔챙이를 정리하세요.",
	"ogre_king": "오우거 왕은 병사를 기절시키고 주변 적을 빠르게 해요. 길 끝 쪽에 마지막 방어선을 두세요.",
	"rogue": "그림자 도적은 궁수와 포병이 보지 못해요. 길목에 마법 탑이나 병영을 두세요.",
	"shield": "오크 방패병 곁의 적은 물리 피해를 덜 받아요. 마법 탑으로 방패병부터 쓰러뜨리세요.",
	"shade": "그림자 왕은 모습을 감추고 도적을 불러요. 마법사 탑은 숨은 적도 보고, 등대를 켜면 도적이 드러나요.",
	"spear": "고블린 투창병은 멈춰 서서 병사를 노려요. 궁수로 먼저 잡거나 병사를 가까이 붙이세요.",
}
const GENERAL_TIPS := [
	"병영 병사로 길목을 막으면 궁수와 포병이 안전하게 공격해요.",
	"웨이브 버튼을 일찍 누르면 보너스 골드를 받아요. 여유가 있을 때 활용하세요.",
	"유성 낙하는 적이 뭉쳤을 때 쓰면 효과가 커요.",
	"레벨 3 타워의 전문화가 전세를 뒤집어요. 상황에 맞는 쪽을 고르세요.",
	"전문화한 타워를 다시 탭하면 특수 능력을 배울 수 있어요.",
	"빛나는 룬이 있는 부지에 지은 타워는 더 강해요. 룬에 어울리는 타워를 고르세요.",
	"지역 현상은 세 웨이브마다 찾아와요. 왼쪽 위 카드를 탭하면 무엇이 달라지는지 볼 수 있어요.",
]

func _defeat_tip() -> String:
	var worst := ""
	for k in _leaks:
		if LEAK_TIPS.has(k) and (worst == "" or int(_leaks[k]) > int(_leaks[worst])):
			worst = k
	if worst != "":
		return LEAK_TIPS[worst]
	var pool := []
	for w in waves:
		for g in w:
			var tp: String = LEAK_TIPS.get(g[0], "")
			if tp != "" and not pool.has(tp):
				pool.append(tp)
	if pool.is_empty():
		pool = GENERAL_TIPS
	return pool[randi() % pool.size()]

func _defeat() -> void:
	if state == "lost":
		return
	state = "lost"
	Engine.time_scale = 1.0
	Audio.play("defeat", 0.0, 0.0)
	Audio.play_music("", 1.5)
	Game.vibrate(300)
	_log_run("lost")
	Game.save()
	_clear_cards()
	cine.defeat(_env, _after_defeat)

func _after_defeat() -> void:
	if Game.endless:
		_endless_over()
		return
	Audio.voice("ann_defeat", 0.0, 1.0)
	_modal = hud.modal("패배...", func(vb: VBoxContainer):
		var l := UI.label("성문이 뚫렸습니다. 전략을 바꿔 다시 도전하세요!", 20, UI.TEXT, 0, "ui_black")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(l)
		var grid := HBoxContainer.new()
		grid.alignment = BoxContainer.ALIGNMENT_CENTER
		grid.add_theme_constant_override("separation", 28)
		grid.add_child(UI.stat("skull", tr("처치 %d") % run_kills, 18, UI.TEXT))
		grid.add_child(UI.stat("st_rate", tr("웨이브 %d / %d") % [maxi(wave_idx + 1, 0), waves.size()], 18, UI.TEXT))
		vb.add_child(grid)
		# one tip, set apart as advice rather than a second message
		var tipp := UI.framed("well", 8)
		var th := HBoxContainer.new()
		th.add_theme_constant_override("separation", 12)
		var tip := UI.ink(_defeat_tip(), UI.T_BODY, UI.INK)
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		th.add_child(UI.ink("팁", UI.T_SMALL, UI.GOLD, "ui_black"))
		th.add_child(tip)
		tipp.add_child(th)
		vb.add_child(tipp)
		var mb := UI.button("지도로", 20, false, Vector2(0, 56), "secondary")
		mb.icon = Assets.tex("ic_map")
		mb.pressed.connect(func(): Game.goto_scene("res://scenes/main_menu.tscn"))
		var rb := UI.button("다시 도전", 22, true, Vector2(0, 56), "primary")
		rb.icon = Assets.tex("ic_retry")
		rb.pressed.connect(_restart)
		var row := UI.action_row([mb, rb])
		rb.size_flags_stretch_ratio = 1.6
		vb.add_child(row), 520, "dark")

func _on_achievement(id: String) -> void:
	for a in DB.ACHIEVEMENTS:
		if a["id"] == id:
			hud.toast(tr("업적 달성: ") + tr(a["name"]), tr(a["desc"]) + tr("  (보상 ★1)"), a["icon"])
			Audio.play("levelup", -4.0)
			Game.save()
			return

func _endless_over() -> void:
	var reached := wave_idx + 1
	var key := str(level_idx)
	var best := int(Game.endless_best.get(key, 0))
	var record := reached > best
	if record:
		Game.endless_best[key] = reached
	Game.stat("endless_wave", reached, "max")
	Game.save()
	_clear_cards()
	_modal = hud.modal("전투 종료", func(vb: VBoxContainer):
		var l := UI.title(tr("웨이브 %d") % reached, 54, "title_kr", 12)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(l)
		var r := UI.label("신기록 달성!" if record else tr("최고 기록  웨이브 %d") % maxi(best, reached), 23, Color(1.0, 0.75, 0.4) if record else UI.TEXT, 5, "ui_black")
		r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(r)
		var grid := HBoxContainer.new()
		grid.alignment = BoxContainer.ALIGNMENT_CENTER
		grid.add_theme_constant_override("separation", 28)
		grid.add_child(UI.stat("skull", tr("처치 %d") % run_kills, 18, UI.TEXT))
		grid.add_child(UI.stat("coin", tr("획득 골드 %d") % run_gold, 18, UI.TEXT))
		vb.add_child(grid)
		var mb := UI.button("지도로", 20, false, Vector2(0, 56), "secondary")
		mb.icon = Assets.tex("ic_map")
		mb.pressed.connect(func(): Game.goto_scene("res://scenes/main_menu.tscn"))
		var rb := UI.button("다시 도전", 22, true, Vector2(0, 56), "primary")
		rb.icon = Assets.tex("ic_retry")
		rb.pressed.connect(func(): Game.start_endless(level_idx))
		var row := UI.action_row([mb, rb])
		rb.size_flags_stretch_ratio = 1.6
		vb.add_child(row), 520, "blue")

## One line in the playtest log: how far the run got, where lives were lost and what was built.
func _log_run(result: String, stars := 0) -> void:
	if _logged or Game.testing or wave_idx < 0:
		return
	_logged = true
	var tw := []
	for k in towers:
		var t: Tower = towers[k]
		tw.append("%s%d%s%s" % [t.type.substr(0, 2), t.level, ("-" + t.mastery) if t.mastery != "" else "", "+" if t.ability != "" else ""])
	Game.log_play({"lv": level_idx, "d": Game.difficulty, "e": Game.endless, "c": Game.challenge, "el": Game.elite, "h": hero.hid if hero else "",
		"r": result, "s": stars, "wv": wave_idx + 1, "nw": waves.size(), "li": lives, "ml": max_lives,
		"t": int(run_time), "k": run_kills, "g": gold, "tw": tw, "lw": _lost_by_wave, "lt": _leaks,
		"sp": _spells_used, "hl": hero.level if hero else 0, "ts": int(Time.get_unix_time_from_system())})
	Analytics.level_end(level_idx, hero.hid if hero else "", {"result": result, "wave": wave_idx + 1, "waves": waves.size(),
		"lives": lives, "stars": stars, "time_s": int(run_time)})

func _exit_tree() -> void:
	if state == "playing" or state == "ready":
		_log_run("quit")
	if Game.achievement_unlocked.is_connected(_on_achievement):
		Game.achievement_unlocked.disconnect(_on_achievement)
	if I == self:
		I = null
	Engine.time_scale = 1.0
