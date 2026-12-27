extends Node
## Automated playtest / screenshot harness.  Args (after --):  level=<i> mode=<auto|shots|menu> speed=<f> shots=<dir>

var args := {}
var level: LevelMain
var t := 0.0
var shot_i := 0
var built := false
var _next_report := 0.0
var _next_ab := 0.0
var _shots_at := []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keep shooting while the game is paused (pause menu shots)
	Game.autopause = false
	Game.testing = true
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	if args.has("win"):
		# win=WxH: the window shape without a display (headless runs have a 64x64 window), for
		# layout tests in either orientation
		var wh: PackedStringArray = (args["win"] as String).split("x")
		get_tree().root.size = Vector2i(int(wh[0]), int(wh[1]))
		Game._fit_ui()
	if args.has("safe"):
		# safe=l,t,r,b: notch / home-indicator insets in canvas units (safe-area layout checks)
		Game.safe_override = args["safe"]
		Game._fit_ui()
	if args.has("wipe_k"):
		# wipe_k=<0..1>[,out]: freeze the scene-change wipe at that point (out: the uncover half)
		var wk: PackedStringArray = (args["wipe_k"] as String).split(",")
		Game._wipe._leaving = wk.size() > 1
		Game._wipe._set_k(float(wk[0]))
	if args.get("restored", "0") == "1":
		Game.restored_from_backup = true  # the menu's "save restored" notice
	if args.get("cine", "0") == "1":
		Game.testing = false  # review runs: keep the level intro / boss cinematics
	var mode: String = args.get("mode", "auto")
	if args.get("noidlelife", "0") == "1":
		CharacterModel.life_enabled = false
	if args.has("lang"):
		Game.language = args["lang"]
		Lang.apply(Game.language)
	if args.has("perf"):
		# headless waits low_processor_usage_mode_sleep_usec (6.9 ms) after every frame because no
		# window can draw: that wait used to be most of the measured frame. With --fixed-fps 60 and no
		# wait the frame time is the CPU work itself
		OS.low_processor_usage_mode_sleep_usec = 0
	if args.has("decorcell"):
		Terrain.decor_cell = float(args["decorcell"])
	if args.has("perf_off"):
		# A/B cost probe: switch a whole subsystem off for every node that enters the tree
		var off: String = args["perf_off"]
		get_tree().node_added.connect(func(n):
			if off.contains("anim") and n is AnimationMixer:
				(n as AnimationMixer).set_deferred("active", false)
			if off.contains("particles") and n is CPUParticles3D:
				n.set_deferred("emitting", false)
			if off.contains("tween") and n is Node:
				pass)
	if args.has("hq"):
		Game.high_quality = args["hq"] == "1"
		Game.apply_quality()
	if args.has("ui_scale"):
		Game.ui_scale = float(args["ui_scale"])
		Game._fit_ui()
	if args.get("selftest", "0") == "1":
		_selftest()
		return
	if args.get("curve", "0") == "1":
		_curve_report()
		return
	if args.has("seed"):
		seed(int(args["seed"]))
	if Recorder.wanted(args):
		var rec := Recorder.new()  # rec=<folder>: store footage, see recorder.gd
		rec.args = args
		add_child(rec)
	if mode == "menu":
		if args.get("progress", "0") == "1":
			# fake a mid-game save so locked content shows up unlocked
			Game.stars = [3, 3, 2, 1, 0, 0, 0, 0]
			if args.get("progress_all", "0") == "1":
				Game.stars = [3, 3, 3, 2, 3, 2, 1, 0]
				Game.hero_xp = {"kael": 3000.0, "sera": 900.0}
			if args.get("spend_all", "0") == "1":
				# every talent point already spent (the talent sheet with nothing left to buy)
				for id in Game.hero_xp:
					var n := DB.talent_points(id)
					var cur := {}
					for td in DB.HERO_TALENTS:
						var k := mini(n, DB.TALENT_MAX)
						cur[td["id"]] = k
						n -= k
					Game.hero_talents[id] = cur
			if args.get("progress_max", "0") == "1":
				Game.stars = [3, 3, 3, 3, 3, 3, 3, 3, 3, 2]
			if args.has("stars_csv"):
				Game.stars = Array((args["stars_csv"] as String).split(",")).map(func(x): return int(x))
			while Game.stars.size() < DB.LEVELS.size():
				Game.stars.append(0)
			Game.seen_enemies = {"goblin": true, "wolf": true, "shaman": true, "orc": true, "sapper": true, "gargoyle": true}
			Game.stats = {"kills": 812, "wins": 4, "towers": 41, "masteries": 5, "meteors": 12, "gold": 9000, "endless_wave": 0}
			if args.get("progress_max", "0") == "1":
				Game.stats["iron_1"] = 1
			Game._check_achievements()
		if args.has("hero"):
			Game.hero_id = args["hero"]
			var need_m := int((DB.HEROES.get(Game.hero_id, {}) as Dictionary).get("unlock", -1))
			if need_m >= 0 and Game.stars[need_m] == 0:
				Game.stars[need_m] = 1
		_menu = (load("res://scenes/main_menu.tscn") as PackedScene).instantiate()
		get_tree().root.add_child.call_deferred(_menu)
		_shots_at = [3.0, 6.0]
		if args.has("cover"):
			# cover=1: the live title scene without its UI (store cover / trailer footage)
			_shots_at = []
			get_tree().process_frame.connect(func():
				if is_instance_valid(_menu) and _menu.ui:
					_menu.ui.visible = false
					_menu.shift_override = float(args.get("cover_shift", "0"))
					_menu.cam_hold = float(args.get("cover_cam", "-1")))
		if args.has("backdrop"):
			# title backdrop for the streamed start: the diorama at the entrance's first camera pose, no UI
			_shots_at = []
			get_tree().create_timer(3.0).timeout.connect(_render_backdrop)
		if args.has("start_at"):
			# press start on level 1 from the title screen (streamed content: before it has arrived);
			# the menu is made the current scene so the scene change frees it as in the game
			(func(): get_tree().current_scene = _menu).call_deferred()
			get_tree().create_timer(float(args["start_at"])).timeout.connect(func(): Game.start_level(0))
		if args.has("open"):
			# open_arg=<x>: for a sheet that takes one (open=_open_talents open_arg=kael)
			get_tree().create_timer(4.0).timeout.connect(func():
				if args.has("open_arg"):
					_menu.call(args["open"], args["open_arg"])
				else:
					_menu.call(args["open"]))
		if args.has("map_card"):
			# open a region briefing card on the world map (endless card for "e")
			get_tree().create_timer(4.6).timeout.connect(func():
				var wm = _menu.get("_select")
				if wm:
					if args["map_card"] == "e":
						wm._open_endless_card()
					elif args["map_card"] == "d":
						wm._open_daily_card(wm)
					else:
						wm._open_card(int(args["map_card"])))
		if args.has("shot_times"):
			_shots_at = Array((args["shot_times"] as String).split(",")).map(func(x): return float(x))
		if args.has("closetest"):
			# closetest=1: every sheet opened and closed the three ways a player closes it
			_shots_at = []
			get_tree().create_timer(4.0).timeout.connect(_close_test_menu)
		return
	Game.current_level = int(args.get("level", "0"))
	if args.get("intro", "1") == "0":
		Game.stats["intro_%d" % Game.current_level] = 1
	Game.seen_tutorial = args.get("tutorial", "0") == "0"
	Game.difficulty = int(args.get("diff", "0"))
	Game.hero_id = args.get("hero", "kael")
	var need := int((DB.HEROES.get(Game.hero_id, {}) as Dictionary).get("unlock", -1))
	if need >= 0 and Game.stars[need] == 0:
		Game.stars[need] = 1
	Game.endless = args.get("endless", "0") == "1"
	Game.challenge = args.get("challenge", "0") == "1"
	# daily=1 mods=a,b: a daily challenge run with those twists (DB.DAILY_MODS)
	Game.daily = args.get("daily", "0") == "1"
	Game.daily_mods = Array((args.get("mods", "swift,no_hero") as String).split(",")) if Game.daily else []
	# elite=1: the region's elite challenge (DB.ELITE_*; mods= overrides its twist)
	Game.elite = args.get("elite", "0") == "1"
	if Game.elite:
		Game.daily_mods = Array((args.get("mods", DB.ELITE_MODS[int(args.get("level", "0")) % DB.ELITE_MODS.size()]) as String).split(","))
	if args.get("alt_mastery", "0") == "1":
		BEST_MASTERY = {"archer": "ranger", "barracks": "lancer", "mage": "frost", "artillery": "cluster"}
	# star upgrades a player would plausibly own by this level (default: 3 stars per earlier level;
	# spl=2: two per level, a player who did not perfect the earlier levels)
	Game.upgrades = {}
	var budget := int(args.get("stars", str(Game.current_level * int(args.get("spl", "3")))))
	for id in ["gold", "archer_dmg", "mage_dmg", "bar_hp", "meteor", "reinforce", "art_splash", "hero", "archer_range", "mage_speed", "art_dmg", "bar_dmg"]:
		for u in DB.UPGRADES:
			if u["id"] == id and budget >= int(u["cost"]):
				budget -= int(u["cost"])
				Game.upgrades[id] = true
	# hero rank a player would have by this level: every kill gives the hero 2 x its bounty in
	# lifetime experience, so take the bounties of all earlier levels; talents spent in turn
	if mode == "smart" and args.get("hero_prog", "1") == "1":
		var xp := float(args.get("hero_xp", "-1"))
		if xp < 0.0:
			xp = 0.0
			for li in Game.current_level:
				for w in DB.LEVELS[li]["waves"]:
					for g in w:
						xp += 2.0 * int(g[1]) * int(DB.ENEMIES[g[0]]["gold"])
		Game.hero_xp = {Game.hero_id: xp}
		var tal := {}
		var pts := maxi(DB.hero_rank(Game.hero_id) - 1, 0)
		var order := ["dmg", "hp", "skill", "cd"]
		for i in mini(pts, 12):
			tal[order[i % 4]] = int(tal.get(order[i % 4], 0)) + 1
		Game.hero_talents = {Game.hero_id: tal}
	if args.has("prewarm"):
		# what the briefing card preloads (Content.warm), done up front: first-use hitch comparison
		var t0 := Time.get_ticks_msec()
		for n in Assets.battle_models(Game.current_level):
			Assets.warm_one(n)
		print("PREWARM %d ms" % (Time.get_ticks_msec() - t0))
	var ps: PackedScene = load("res://scenes/level.tscn")
	level = ps.instantiate()
	get_tree().root.add_child.call_deferred(level)
	if args.has("shot_times"):
		for s in (args["shot_times"] as String).split(","):
			_shots_at.append(float(s))

var _hitch_us := 0
var _hitch_log: Array = []

func _process(delta: float) -> void:
	t += delta / maxf(Engine.time_scale, 0.01)
	if args.has("warmup") and LevelMain.I and not has_meta("warm_started"):
		# warmup=1: the shader warm-up a scene change runs behind the fade (Game.goto_scene)
		set_meta("warm_started", true)
		set_meta("warm_busy", true)
		print("NEWTHING t=%.1f warmup" % t)
		ShaderWarmup.staged = args.get("warmstaged", "0") == "1"
		await ShaderWarmup.run(LevelMain.I)
		print("NEWTHING t=%.1f after-warmup" % t)
		if args.get("newlog", "") == "2":
			_watch_materials()
		remove_meta("warm_busy")
		if args.get("warmonly", "0") == "1":
			# measuring the warm-up alone: one more frame drawn after it, then stop
			await get_tree().process_frame
			await get_tree().process_frame
			get_tree().quit()
			return
	if has_meta("warm_busy"):
		return  # as in the game: nothing happens behind the loading fade
	if args.get("skip3d", "0") == "1":
		# skip3d=1 (menu screens): the 3D scene is only drawn just before a picture is taken. Without
		# a GPU a title frame takes seconds, and a sheet's picture needs the scene only once
		var near := false
		for s: float in _shots_at:
			near = near or t >= s - 0.5
		get_viewport().disable_3d = not near or (_menu != null and _menu._select != null)
	if args.has("herocam") and LevelMain.I and LevelMain.I.hero:
		# herocam=<zoom>: keep the camera on the hero (idle / animation review with --write-movie)
		var rig := LevelMain.I.cam_rig
		rig.free = true
		rig.input_enabled = false
		rig.zoom_min = 1.0
		rig.zoom = float(args["herocam"])
		rig.pitch_deg = float(args.get("heropitch", "54"))
		rig.target = LevelMain.I.hero.global_position + Vector3(0, float(args.get("heroy", "1.0")), 0)
		if args.has("herodir") and not has_meta("herodir_set"):
			set_meta("herodir_set", true)
			LevelMain.I.hero.model.rotation.y = deg_to_rad(float(args["herodir"]))
	if args.has("facing") and LevelMain.I:
		if args.has("facing_hero") and LevelMain.I.hero and t >= 2.0 and not has_meta("fh_done"):
			# a skill aimed to the hero's side, then an order to walk somewhere else: the hero must
			# run the way he goes (the skill used to turn the hero node and the model both)
			set_meta("fh_done", true)
			var H := LevelMain.I.hero
			H._face_to(H.global_position + Vector3(6, 0, 0))
			get_tree().create_timer(0.2).timeout.connect(func(): H.move_to(H.global_position + Vector3(-1.5, 0, -5)))
		_facing_audit(delta)
		if int(t / 20.0) != int((t - delta) / 20.0):
			print("FACING_SUMMARY t=%d" % int(t))
			_facing_summary()
	if args.has("phen") and LevelMain.I and LevelMain.I.region and t >= 1.5 and not has_meta("phen_done"):
		# phen=<s>: call the third wave now; its phenomenon starts s seconds later
		set_meta("phen_done", true)
		LevelMain.I.wave_idx = Phenomena.EVERY - 2
		LevelMain.I._call_wave()
		LevelMain.I.region.t = float(args["phen"])
	if args.has("landcheck") and LevelMain.I and LevelMain.I.hero and t >= 1.0 and not has_meta("lc_done"):
		set_meta("lc_done", true)
		_land_check()
	if args.has("herocheck") and LevelMain.I and LevelMain.I.hero and t >= 1.0 and not has_meta("hc_done"):
		set_meta("hc_done", true)
		_hero_check()
	if args.has("fxprobe") and LevelMain.I and t >= 3.0 and not has_meta("fx_started"):
		set_meta("fx_started", true)
		_fx_probe()
	if args.has("fxgallery") and LevelMain.I and t >= 3.0 and not has_meta("fg_started"):
		set_meta("fg_started", true)
		_fx_gallery()
	if args.has("closetest") and LevelMain.I and t >= 3.0 and not has_meta("ct_started"):
		set_meta("ct_started", true)
		_close_test_level()
	if args.has("rotate_at") and t >= float(args["rotate_at"]) and not has_meta("rotated"):
		# turn the "phone": swap the window's width and height (layout_changed screens)
		set_meta("rotated", true)
		var ws := DisplayServer.window_get_size()
		get_window().size = Vector2i(ws.y, ws.x)
		get_tree().create_timer(0.5).timeout.connect(func(): print("ROTATED ", DisplayServer.window_get_size(), " ", get_window().size, " tall=", Game.tall))
	var mode: String = args.get("mode", "auto")
	if args.has("newlog") and LevelMain.I:
		# newlog=1 (2 also names the node behind each new shader): print a line when something appears for the first time (enemy kind, tower
		# type/level/mastery, hero skill...): marks for logs of first-use costs
		var L := LevelMain.I
		var seen: Dictionary = get_meta("newlog", {})
		for e in L.enemies:
			if not is_instance_valid(e):
				continue
			var k := "enemy " + (e as Enemy).type
			if not seen.has(k):
				seen[k] = true
				print("NEWTHING t=%.1f %s" % [t, k])
		for key in L.towers:
			var tw := L.towers[key] as Tower
			var k2 := "tower %s%d%s" % [tw.type, tw.level, ("_" + tw.mastery) if tw.mastery != "" else ""]
			if not seen.has(k2):
				seen[k2] = true
				print("NEWTHING t=%.1f %s" % [t, k2])
		var wv := "wave %d" % L.wave_idx
		if not seen.has(wv):
			seen[wv] = true
			print("NEWTHING t=%.1f %s" % [t, wv])
		set_meta("newlog", seen)
	if args.has("hitch"):
		# hitch=<ms>: log every frame slower than that (first-use loads / shader compiles)
		var now := Time.get_ticks_usec()
		if _hitch_us > 0 and LevelMain.I:
			var ms := (now - _hitch_us) / 1000.0
			if ms > float(args["hitch"]):
				var L := LevelMain.I
				var kinds := {}
				for e in L.enemies:
					kinds[(e as Enemy).type] = true
				var tws := {}
				for k in L.towers:
					tws["%s%d" % [(L.towers[k] as Tower).type, (L.towers[k] as Tower).level]] = true
				print("HITCH t=%.1f %.0fms tick=%d enemies=%s towers=%s" % [t, ms, Time.get_ticks_msec(), ",".join(kinds.keys()), ",".join(tws.keys())])
				_hitch_log.append(ms)
		_hitch_us = now
	if args.has("dbg_anim") and t >= float(args["dbg_anim"]) and not has_meta("dbg_anim") and LevelMain.I:
		set_meta("dbg_anim", true)
		for bl in get_tree().root.find_children("*", "BlobLayer", true, false):
			if bl.members.size() > 0:
				print("DBGBLOB xf0=", bl.multimesh.get_instance_transform(0), " model0=", bl.members[0].global_position, " mesh=", bl.multimesh.mesh, " mat=", bl.material_override, " gxf=", bl.global_transform)
			print("DBGBLOB members=", bl.members.size(), " vis=", bl.multimesh.visible_instance_count, " inside=", bl.is_inside_tree(), " parent=", bl.get_parent(), " aabb=", bl.custom_aabb, " visible=", bl.is_visible_in_tree())
		print("DBGBLOB layers=", BlobLayer._layers.size())

		for cm in get_tree().get_nodes_in_group("unit_shadow").slice(0, 6):
			var en: VisibleOnScreenEnabler3D = null
			for c in cm.get_children():
				if c is VisibleOnScreenEnabler3D:
					en = c
			print("DBGANIM ", cm.model_name, " anim_pm=", cm.anim.process_mode if cm.anim else -1, " can_process=", cm.anim.can_process() if cm.anim else false, " playing=", cm.anim.is_playing() if cm.anim else false, " cur=", cm.current, " onscreen=", en.is_on_screen() if en else "none", " active=", cm.anim.active if cm.anim else false)
	if args.has("perf") and LevelMain.I:
		_perf_tick()
	if args.has("lodprobe") and t >= float(args["lodprobe"]) and not has_meta("lodprobe") and LevelMain.I:
		set_meta("lodprobe", true)
		_lod_probe()
	if args.has("radial_at") and t >= float(args["radial_at"]) and not has_meta("radial") and LevelMain.I:
		set_meta("radial", true)
		var L := LevelMain.I
		for i in L.plots.size():
			if not L.towers.has(i):
				L._select_plot(i)
				L.cam_rig.focus(Vector3(L.plots[i].x, 0, L.plots[i].y))
				L._on_radial_preview("build_mage")
				L.hud.radial._on_press("build_mage")
				break
	if args.has("taps") and LevelMain.I and LevelMain.I.cine:
		# simulated taps on a running cut-scene (story advance / skip)
		var due: Array = get_meta("taps_left", Array((args["taps"] as String).split(",")).map(func(x): return float(x)))
		if not due.is_empty() and t >= float(due[0]):
			due.pop_front()
			var cn = LevelMain.I.cine
			if cn._skip.is_valid():
				cn._skip.call()
		set_meta("taps_left", due)
	if args.get("print_events", "0") == "1" and t > 1.0 and not has_meta("pe") and LevelMain.I:
		set_meta("pe", true)
		print("EVENTS %s %d/%d" % [LevelMain.I.def["id"], LevelMain.I.events.size(), (LevelMain.EVENTS.get(LevelMain.I.def["id"], []) as Array).size()])
		get_tree().quit()
	if args.has("evt_at") and t >= float(args["evt_at"]) and not has_meta("evt_done") and LevelMain.I and not LevelMain.I.events.is_empty():
		# review a map event: frame it, put a few enemies on the road beside it
		set_meta("evt_done", true)
		var L4 := LevelMain.I
		var ev: Dictionary = L4.events[int(args.get("evt", "0")) % L4.events.size()]
		var ep: Vector3 = ev["pos"]
		var rd: Vector3 = ev["road"]
		L4.cam_rig.focus((ep + rd) * 0.5, float(args.get("zoom", "15")))
		for lp4 in L4.paths:
			var al: float = lp4.closest(Vector2(rd.x, rd.z)).y
			if lp4.sample(al).distance_to(Vector2(rd.x, rd.z)) < 1.5:
				for k in int(args.get("n", "5")):
					L4.spawn_enemy_at(args.get("enemy", "orc"), lp4, clampf(al - 2.0 + k * 0.9, 1.0, lp4.length - 1.0))
				break
	if args.has("evt_fire") and t >= float(args["evt_fire"]) and not has_meta("evt_fired") and LevelMain.I and not LevelMain.I.events.is_empty():
		set_meta("evt_fired", true)
		var evd: Dictionary = LevelMain.I.events[int(args.get("evt", "0")) % LevelMain.I.events.size()]
		if args.has("evt_cam"):
			LevelMain.I.cam_rig.focus((evd["pos"] + evd["road"]) * 0.5, float(args.get("zoom", "16")))
			LevelMain.I.cam_rig._pos = LevelMain.I.cam_rig.target
		LevelMain.I._trigger_event(evd)
	if args.has("skip_at") and t >= float(args["skip_at"]) and not has_meta("skip_done") and LevelMain.I:
		set_meta("skip_done", true)
		var sk = LevelMain.I.cine.root.get_node_or_null("StorySkip")
		if sk:
			sk.emit_signal("pressed")
	if args.has("ui_at") and t >= float(args["ui_at"]) and not has_meta("ui_done") and LevelMain.I:
		# put the level UI into a given state for review screenshots
		set_meta("ui_done", true)
		var L2 := LevelMain.I
		match args.get("ui", ""):
			"tower":
				var ks: Array = L2.towers.keys()
				if not ks.is_empty():
					var tw: Tower = L2.towers[ks[0]]
					# cam_off=x,z: aim the camera off the tower (to put it in a corner, under a panel)
					var co := Vector3.ZERO
					if args.has("cam_off"):
						var parts := (args["cam_off"] as String).split(",")
						co = Vector3(float(parts[0]), 0, float(parts[1]))
					L2.cam_rig.focus(tw.global_position + co, float(args.get("zoom", "18")))
					L2._select_tower(ks[0])
					if args.get("then", "") == "hero":
						# then the hero: its card must shrink to its own content
						L2.get_tree().create_timer(0.6).timeout.connect(L2._select_hero)
			"plot":
				# the shots harness builds on every plot: clear the first one so there is a plot to pick
				if L2.towers.size() >= L2.plots.size() and L2.towers.has(0):
					L2.towers[0].remove()
					L2.towers.erase(0)
					L2.set_plot_visible(0, true)
				for i in L2.plots.size():
					if not L2.towers.has(i):
						L2.cam_rig.focus(Vector3(L2.plots[i].x, 0, L2.plots[i].y), float(args.get("zoom", "18")))
						L2._select_plot(i)
						break
			"hero":
				L2._select_hero()
			"notes":
				# the selection card plus notices stacked under it (layering check on an upright phone)
				L2._select_hero()
				L2.hud.toast(tr("업적 달성: ") + tr("건축가"), tr("타워 60개 건설") + tr("  (보상 ★1)"), "ic_upgrade")
				L2._show_enemy_card(str(args.get("enemy_type", "goblin")))
			"pause":
				L2._pause()
			"pause_lang":
				# pause, then press a language button in the pause menu (lang_to=en|ko|auto)
				L2._pause()
				L2.get_tree().create_timer(0.6).timeout.connect(func():
					var want := {"en": "English", "ko": "한국어", "auto": "자동"}.get(args.get("lang_to", "en"), "English") as String
					for b in L2._modal.find_children("*", "Button", true, false):
						if (b as Button).text == want:
							(b as Button).pressed.emit()
							break)
			"victory":
				if args.has("wave_shown"):
					# the top bar as at the end of a real run (e.g. wave_shown=10 -> "웨이브 10/10")
					L2.hud.set_wave(int(args["wave_shown"]), L2.waves.size())
				L2._victory()
				if args.has("demoend"):
					_demo_end(L2)
			"defeat":
				L2._defeat()
			"enemy":
				L2._show_enemy_card(args.get("enemy", "orc"))
			"boss":
				L2._spawn_enemy(args.get("enemy", "troll"), 0)
			"skillshow":
				# enemies on the road beside the hero, then the hero's skill on them
				var lp2: LanePath = L2.paths[0]
				var hp2 := L2.hero.global_position
				var off: float = lp2.closest(Vector2(hp2.x, hp2.z)).y
				for k in int(args.get("n", "8")):
					L2.spawn_enemy_at(args.get("enemy", "goblin"), lp2, clampf(off - 1.5 + k * 0.5, 1.0, lp2.length - 1.0))
				var cp := lp2.sample(off)
				L2.cam_rig.focus(Vector3(cp.x, 0, cp.y), float(args.get("zoom", "14")))
				L2.cam_rig._pos = L2.cam_rig.target
				L2.get_tree().create_timer(0.3).timeout.connect(func(): L2.hero.cast_skill())
			"flyby":
				# n fliers (enemy=) on the road a little ahead of the hero's soldiers, the camera on them
				var lpf: LanePath = L2.paths[int(args.get("path", "0")) % L2.paths.size()]
				var atf := float(args.get("at", "14"))
				for k in int(args.get("n", "6")):
					L2.spawn_enemy_at(args.get("enemy", "bat"), lpf, clampf(atf - k * float(args.get("gap", "0.7")), 1.0, lpf.length - 1.0))
				var cpf := lpf.sample(atf + float(args.get("lead", "3")))
				L2.cam_rig.focus(Vector3(cpf.x, 0, cpf.y), float(args.get("zoom", "16")))
				L2.cam_rig._pos = L2.cam_rig.target
			"skill2show":
				# the hero at battle level 3 casts the second skill into enemies a little up the road
				L2.hero.add_xp(float(DB.HERO_XP[DB.SKILL2_LEVEL - 1]))
				L2.hero.skill_cd = 999.0  # only the second skill in the picture
				var lps: LanePath = L2.paths[0]
				var hps := L2.hero.global_position
				var offs: float = lps.closest(Vector2(hps.x, hps.z)).y
				var ahead := float(args.get("ahead", "4"))
				for k in int(args.get("n", "8")):
					L2.spawn_enemy_at(args.get("enemy", "goblin"), lps, clampf(offs - ahead - 1.5 + k * 0.6, 1.0, lps.length - 1.0))
				var cps := lps.sample(offs - ahead * 0.5)
				L2.cam_rig.focus(Vector3(cps.x, 0, cps.y), float(args.get("zoom", "14")))
				L2.cam_rig._pos = L2.cam_rig.target
				L2.get_tree().create_timer(float(args.get("cast_after", "0.3"))).timeout.connect(func(): L2.hero.cast_skill2())
			"meteor":
				var lpm: LanePath = L2.paths[0]
				var mp := lpm.sample(float(args.get("at", "12")))
				for k in 3:
					Projectile.meteor(Vector3(mp.x + k * 1.2 - 1.2, 0, mp.y), 1.0, 2.0, k * 0.22)
				L2.cam_rig.focus(Vector3(mp.x, 0, mp.y), float(args.get("zoom", "14")))
				L2.cam_rig._pos = L2.cam_rig.target
				if args.has("slowmo"):
					Engine.time_scale = float(args["slowmo"])
			"chimney":
				# close look at a cottage's chimney smoke (AmbientLife)
				var hs: Array = L2._vignette_houses.duplicate()
				hs.append_array(L2.terrain.decor_xf.get("house", []))
				if not hs.is_empty():
					var hxf: Transform3D = hs[0]
					L2.cam_rig.focus(hxf.origin, float(args.get("zoom", "9")))
					L2.cam_rig._pos = L2.cam_rig.target
			"props":
				# a row of models on the road for look-dev: name or name!glow, comma-separated
				var lpp: LanePath = L2.paths[0]
				var pp := lpp.sample(float(args.get("at", "12")))
				var names: Array = (args.get("props", "meteor") as String).split(",")
				for k in names.size():
					var nm: String = names[k]
					var nd: Node3D = Assets.instance_glow(nm.trim_suffix("!glow"), float(args.get("energy", "1.0"))) if nm.ends_with("!glow") else Assets.instance(nm)
					nd.scale = Vector3.ONE * float(args.get("pscale", "1.0"))
					L2.add_child(nd)
					nd.global_position = Vector3(pp.x + (k - (names.size() - 1) * 0.5) * float(args.get("gap", "1.8")), float(args.get("py", "0.6")), pp.y)
				L2.cam_rig.focus(Vector3(pp.x, 0, pp.y), float(args.get("zoom", "8")))
				L2.cam_rig._pos = L2.cam_rig.target
			"enemyshow":
				# a mixed group a little up the road from the hero: enemies=a,b,c (comma list, in order)
				var lpe: LanePath = L2.paths[0]
				var hpe := L2.hero.global_position
				var offe: float = lpe.closest(Vector2(hpe.x, hpe.z)).y
				var names_e: Array = (args.get("enemies", "rogue,shield,spear") as String).split(",")
				var ahead_e := float(args.get("ahead", "6"))
				for k in names_e.size():
					L2.spawn_enemy_at(names_e[k], lpe, clampf(offe - ahead_e - k * float(args.get("gap", "1.2")), 1.0, lpe.length - 1.0))
				var cpe := lpe.sample(offe - ahead_e * 0.6)
				L2.cam_rig.focus(Vector3(cpe.x, 0, cpe.y), float(args.get("zoom", "12")))
				L2.cam_rig._pos = L2.cam_rig.target
			"boss":
				# a wave-style spawn (enemy card, boss cinematic with cine=1): enemy=<type>
				L2._spawn_enemy(args.get("enemy", "shade"), 0)
			"spawn":
				var lp: LanePath = L2.paths[0]
				for k in int(args.get("n", "6")):
					L2.spawn_enemy_at(args.get("enemy", "wolf"), lp, float(args.get("at", "6")) + k * 1.3)
			"inspect":
				if not L2.enemies.is_empty():
					var e: Enemy = L2.enemies[L2.enemies.size() / 2]
					L2.cam_rig.focus(e.global_position, float(args.get("zoom", "16")))
					L2._select_enemy(e)
			"endless":
				L2._endless_over()
	if LevelMain.I and not has_meta("env_over") and (args.has("tm") or args.has("white") or args.has("exp") or args.has("sun") or args.has("amb")):
		set_meta("env_over", true)
		for we in LevelMain.I.find_children("*", "WorldEnvironment", true, false):
			var env: Environment = (we as WorldEnvironment).environment
			if args.has("tm"):
				env.tonemap_mode = {"filmic": Environment.TONE_MAPPER_FILMIC, "agx": Environment.TONE_MAPPER_AGX, "aces": Environment.TONE_MAPPER_ACES, "linear": Environment.TONE_MAPPER_LINEAR}[args["tm"]]
			if args.has("white"):
				env.tonemap_white = float(args["white"])
			if args.has("exp"):
				env.tonemap_exposure = float(args["exp"])
			if args.has("amb"):
				env.ambient_light_energy = float(args["amb"])
		if args.has("sun"):
			for l in LevelMain.I.find_children("*", "DirectionalLight3D", true, false):
				(l as DirectionalLight3D).light_energy = float(args["sun"])
	if not _shots_at.is_empty() and t >= _shots_at[0]:
		_shots_at.pop_front()
		if args.get("overview", "0") == "1" and LevelMain.I:
			var b: Rect2 = LevelMain.I.cam_rig.bounds
			LevelMain.I.cam_rig.free = float(args.get("zoom", "40")) > 54.0  # (further out than play allows)
			LevelMain.I.cam_rig.zoom = float(args.get("zoom", "40"))
			LevelMain.I.cam_rig.target = Vector3(b.get_center().x, 0, b.get_center().y)
			LevelMain.I.cam_rig._pos = LevelMain.I.cam_rig.target
			LevelMain.I.cam_rig._apply(0.0)
			LevelMain.I.hud.root.visible = args.get("hud", "1") == "1"
			LevelMain.I.hud.world_ui.visible = LevelMain.I.hud.root.visible
			LevelMain.I.hud.overlay.visible = args.get("hud", "1") == "1"
			await get_tree().process_frame
		if args.has("focus") and LevelMain.I:
			var L2 := LevelMain.I
			var fp := Vector3.ZERO
			var f: String = args["focus"]
			if f.begins_with("xy:"):
				var parts := f.split(":")
				fp = Vector3(float(parts[1]), 0, float(parts[2]))
			elif f.begins_with("tower_type:"):
				for k in L2.towers:
					if (L2.towers[k] as Tower).type == f.split(":")[1]:
						fp = (L2.towers[k] as Tower).global_position
						break
			elif f.begins_with("decor:"):
				# decor:<model>: the placed copy nearest the middle of the map
				var xs: Array = L2.terrain.decor_xf.get(f.split(":")[1], [])
				var mid := Vector3(L2.cam_rig.bounds.get_center().x, 0, L2.cam_rig.bounds.get_center().y)
				var best := INF
				for x: Transform3D in xs:
					if x.origin.distance_to(mid) < best:
						best = x.origin.distance_to(mid)
						fp = x.origin
			elif f == "hero" and L2.hero:
				fp = L2.hero.global_position
			elif f == "portal":
				var s0: Vector2 = (L2.paths[0] as LanePath).sample(2.0)
				fp = Vector3(s0.x, 0, s0.y)
			elif f == "castle":
				var lp0: LanePath = L2.paths[0]
				var e0: Vector2 = lp0.sample(lp0.length - 2.0)
				fp = Vector3(e0.x, 0, e0.y)
			else:
				var keys := L2.towers.keys()
				keys.sort()
				var ti := int(f) % maxi(keys.size(), 1)
				if not keys.is_empty():
					fp = (L2.towers[keys[ti]] as Tower).global_position
			fp.y += float(args.get("fy", "0"))
			L2.cam_rig.zoom = float(args.get("zoom", "14"))
			L2.cam_rig.target = fp
			L2.cam_rig._pos = fp
			L2.hud.root.visible = args.get("hud", "1") == "1"
			L2.hud.world_ui.visible = L2.hud.root.visible
			L2.hud.overlay.visible = args.get("hud", "1") == "1"
			await get_tree().process_frame
		if args.get("follow", "0") == "1" and LevelMain.I and not LevelMain.I.enemies.is_empty():
			var e: Enemy = LevelMain.I.enemies[LevelMain.I.enemies.size() / 2]
			for c: Enemy in LevelMain.I.enemies:
				if c.type == args.get("follow_type", "") and c.alive:
					e = c
					break
			LevelMain.I.cam_rig.focus(e.global_position, float(args.get("zoom", "22")))
			LevelMain.I.cam_rig._pos = LevelMain.I.cam_rig.target
			await get_tree().process_frame
		_shot()
	if has_meta("texab_done") and not has_meta("texab_fin"):
		return  # the texture A/B probe is still shooting
	if mode == "menu":
		if t > float(args.get("max_t", "7.0")) and not _shot_busy:
			get_tree().quit()
		return
	if level == null or not is_instance_valid(level) or LevelMain.I == null:
		return
	if mode == "ai":
		_ai_tick(delta)
		return
	if mode == "smart":
		_smart_tick(delta)
		if args.get("track", "0") == "1":
			_track_fight()
		return
	if not built and t > 1.5:
		built = true
		_build_all()
	if mode == "auto" or mode == "shots":
		if args.has("warp") and LevelMain.I.state == "playing":
			_gt += delta
			Engine.time_scale = 6.0 if _gt < float(args["warp"]) else float(args.get("speed", "1"))
		if args.get("track", "0") == "1":
			_track_fight()
		if args.get("god", "0") == "1":
			LevelMain.I.lives = maxi(LevelMain.I.lives, 15)
		if args.has("abreport") and t > _next_ab:
			_next_ab = t + 10.0
			print("ABILITIES ", Tower.ability_hits)
		if LevelMain.I.state == "ready" and t > 2.0 and args.get("nowave", "0") != "1":
			Engine.time_scale = float(args.get("speed", "3"))
			LevelMain.I._call_wave()
		elif LevelMain.I.state == "playing" and LevelMain.I._spawning_done() and randf() < 0.01:
			LevelMain.I._call_wave()
		if t > _next_report:
			_next_report = t + 5.0
			var L := LevelMain.I
			print("[t=%.0f] wave %d/%d enemies=%d soldiers=%d lives=%d gold=%d state=%s fps=%d" % [t, L.wave_idx + 1, L.waves.size(), L.enemies.size(), L.soldiers.size(), L.lives, L.gold, L.state, Engine.get_frames_per_second()])
			if randf() < 0.5 and L.spell_cd["meteor"] <= 0.0 and not L.enemies.is_empty():
				L.targeting = "meteor"
				L._handle_targeting(L.enemies[0].global_position)
			if L.spell_cd["reinforce"] <= 0.0 and not L.enemies.is_empty():
				L.targeting = "reinforce"
				L._handle_targeting(L.enemies[0].global_position)
		if LevelMain.I.state == "won" or LevelMain.I.state == "lost":
			if not has_meta("end"):
				set_meta("end", t)
				print("RESULT ", LevelMain.I.state, " lives=", LevelMain.I.lives, " stars=", Game.stars)
			elif t - float(get_meta("end")) > float(args.get("end_wait", "3")):
				if args.has("final_shot"):
					_shot()
				get_tree().quit()
	if t > float(args.get("max_t", "600")) and not _shot_busy:
		print("TIMEOUT")
		get_tree().quit()

var _ai_cd := 0.0
var _ai_build_i := 0

# ---------------------------------------------------------------- facing audit
# facing=1 (facing=wide: the whole map on screen): while characters run, compare the way they go
# with the way their body faces (hips and shoulders of the skeleton, in world space). Prints a line
# the first time a model runs more than 35 degrees off its heading (facing_log=1: every time), and
# every 20 s a summary per model and clip: mean/max off, split into "code" (where the game points
# the model) and "clip" (how far the clip's body turns from that: the asset, or YAW_FIX).
# facing_hero=1: at 2 s, aims the hero sideways (a skill) and then orders him to walk elsewhere.
# Needs a display: off-screen units do not animate (VisibleOnScreenEnabler3D), headless none do.
# Use --fixed-fps 20 or more: with big frame steps every clip change reads as a turn.
var _fa_prev := {}
var _fa_stats := {}
var _fa_t := 0.0

static func _fa_bone(sk: Skeleton3D, n: String) -> Variant:
	var i := sk.find_bone(n)
	return (sk.global_transform * sk.get_bone_global_pose(i).origin) if i >= 0 else null

static func body_yaw(m: CharacterModel) -> float:
	if m == null or m.skel == null:
		return NAN
	var f := Vector3.ZERO
	for pair in [["LeftUpLeg", "RightUpLeg"], ["LeftArm", "RightArm"]]:
		var l = _fa_bone(m.skel, pair[0])
		var r = _fa_bone(m.skel, pair[1])
		if l != null and r != null:
			f += ((l as Vector3) - (r as Vector3)).cross(Vector3.UP)
	if f.length() < 0.001:
		return NAN
	return atan2(f.x, f.z)

func _facing_audit(delta: float) -> void:
	_fa_t += delta
	if _fa_t < 0.1:
		return
	var dt := _fa_t
	_fa_t = 0.0
	var L := LevelMain.I
	if args["facing"] == "wide":
		# the whole map on screen, so every unit animates (see below)
		var b: Rect2 = L.cam_rig.bounds
		L.cam_rig.zoom = float(args.get("zoom", "40"))
		L.cam_rig.target = Vector3(b.get_center().x, 0, b.get_center().y)
	var who: Array = []
	for e in L.enemies:
		if is_instance_valid(e) and e.alive:
			who.append([e, (e as Enemy).model, "enemy " + (e as Enemy).type])
	for s in L.soldiers:
		if is_instance_valid(s) and s.alive:
			who.append([s, (s as Soldier).model, "soldier"])
	if L.hero and is_instance_valid(L.hero) and L.hero.alive:
		who.append([L.hero, L.hero.model, "hero"])
	var seen := {}
	for w in who:
		var n: Node3D = w[0]
		var m: CharacterModel = w[1]
		var id := n.get_instance_id()
		seen[id] = true
		var p := n.global_position
		if _fa_prev.has(id):
			var v: Vector3 = (p - (_fa_prev[id] as Vector3)) / dt
			v.y = 0.0
			# (only units whose animation runs: off-screen ones are paused by their
			# VisibleOnScreenEnabler3D and stand in their last pose; headless, that is all of them)
			if v.length() > 0.5 and m and m.current == "run" and m.anim and m.anim.can_process():
				var by := body_yaw(m)
				if not is_nan(by):
					var hd := atan2(v.x, v.z)
					var off := rad_to_deg(wrapf(by - hd, -PI, PI))
					# split: where the code points the model (its yaw, lagging or wrong) and how far
					# the clip's body turns from that (the asset, or YAW_FIX)
					var my := m.global_rotation.y
					var code_off := rad_to_deg(wrapf(my - hd, -PI, PI))
					var anim_off := rad_to_deg(wrapf(by - my, -PI, PI))
					var key := "%s (%s) %s" % [w[2], m.model_name, m.current]
					var st: Array = _fa_stats.get(key, [0, 0.0, 0.0, 0.0, 0.0])
					st[0] += 1
					st[1] += absf(off)
					st[2] = maxf(st[2], absf(off))
					st[3] += absf(code_off)
					st[4] += absf(anim_off)
					_fa_stats[key] = st
					if args.has("facing_log") and absf(off) > 35.0:
						print("FACING_LOG %s off=%+.0f code=%+.0f clip=%+.0f v=%.2f clip_pos=%.2f" % [key, off, code_off, anim_off, v.length(), m.anim.current_animation_position])
					if absf(off) > 35.0 and not _fa_stats.has("warn " + key):
						_fa_stats["warn " + key] = true
						print("FACING_OFF t=%.1f %s off=%+.0f code=%+.0f clip=%+.0f" % [Time.get_ticks_msec() / 1000.0, key, off, code_off, anim_off])
		_fa_prev[id] = p
	for id in _fa_prev.keys():
		if not seen.has(id):
			_fa_prev.erase(id)

func _exit_tree() -> void:
	if args.has("facing"):
		_facing_summary()

func _facing_summary() -> void:
	var keys := _fa_stats.keys().filter(func(k): return not (k as String).begins_with("warn "))
	keys.sort()
	for k in keys:
		var st: Array = _fa_stats[k]
		var n := maxf(float(st[0]), 1.0)
		print("FACING %-44s n=%4d mean=%5.1f max=%5.1f  code=%5.1f clip=%5.1f" % [k, st[0], float(st[1]) / n, st[2], float(st[3]) / n, float(st[4]) / n])

func _ai_tick(delta: float) -> void:
	var L := LevelMain.I
	if t < 1.0:
		return
	Engine.time_scale = float(args.get("speed", "4"))
	_ai_cd -= delta
	if _ai_cd <= 0.0:
		_ai_cd = 0.5
		var types := ["archer", "barracks", "mage", "artillery", "archer", "mage"]
		var max_towers := int(args.get("max_towers", "10"))
		# prefer: build until 4 towers, then alternate upgrades and new towers
		var built_n := L.towers.size()
		var did := false
		if built_n < 4 or (built_n < max_towers and randf() < 0.5):
			var tp: String = types[_ai_build_i % types.size()]
			var c: int = DB.TOWERS[tp]["levels"][0]["cost"]
			if L.gold >= c:
				for i in L.plots.size():
					if not L.towers.has(i):
						L._select_plot(i)
						L._on_radial_chosen("build_" + tp)
						_ai_build_i += 1
						did = true
						break
		if not did:
			for i in L.towers.keys():
				var tw: Tower = L.towers[i]
				if tw.level < 3 and L.gold >= tw.next_cost():
					L._select_tower(i)
					L._on_radial_chosen("upgrade")
					break
				elif tw.level == 3 and tw.mastery == "" and args.get("mastery", "1") == "1":
					var md: Dictionary = tw.data()["masteries"][i % 2]
					if L.gold >= int(md["cost"]):
						L._select_tower(i)
						L._on_radial_chosen("mastery_" + md["id"])
						break
		# spells on the most advanced enemy cluster
		if not L.enemies.is_empty():
			var lead: Enemy = L.enemies[0]
			for e: Enemy in L.enemies:
				if e.dist > lead.dist:
					lead = e
			if L.spell_cd["meteor"] <= 0.0 and L.enemies.size() >= 4:
				L.targeting = "meteor"
				L._handle_targeting(lead.global_position)
			if L.spell_cd["reinforce"] <= 0.0:
				L.targeting = "reinforce"
				L._handle_targeting(lead.global_position)
			if L.hero and L.hero.alive and not L.hero.commanded and L.hero.target == null and randf() < 0.1:
				L.hero.move_to(lead.global_position)
	if L.state == "ready":
		L._call_wave()
	if args.get("bosslog", "0") == "1" and t > _next_boss_log:
		# boss fight trace: health and progress along the path every two seconds
		_next_boss_log = t + 2.0 / maxf(Engine.time_scale, 1.0)
		for e: Enemy in L.enemies:
			if e.alive and e.boss:
				print("BOSS %s hp=%d/%d at=%.0f%% towers_in_range=%d" % [e.type, e.hp, e.max_hp, 100.0 * e.dist / e.path.length,
					L.towers.values().filter(func(tw): return Vector2(tw.global_position.x, tw.global_position.z).distance_to(Vector2(e.global_position.x, e.global_position.z)) <= tw.range_r()).size()])
	if t > _next_report:
		_next_report = t + 10.0
		print("[t=%.0f] wave %d/%d enemies=%d towers=%d lives=%d gold=%d" % [t, L.wave_idx + 1, L.waves.size(), L.enemies.size(), L.towers.size(), L.lives, L.gold])
	# per-wave telemetry for tools/balance/sim.py: lives and gold when each wave is called, and
	# how much is invested in towers (the defence the economy has paid for so far)
	_tele_pressure(L, delta)
	if L.wave_idx != _tele_wave or L.state == "won" or L.state == "lost":
		var inv := 0
		for k in L.towers:
			inv += int(L.towers[k].invested)
		if L.wave_idx != _tele_wave:
			print("WAVE %d lives=%d gold=%d invested=%d towers=%d" % [L.wave_idx + 1, L.lives, L.gold, inv, L.towers.size()])
			_tele_wave = L.wave_idx
	if L.state == "won" or L.state == "lost":
		var lv := []
		for k in L.towers.keys():
			lv.append("%s%d%s" % [L.towers[k].type.substr(0, 2), L.towers[k].level, L.towers[k].mastery.substr(0, 2)])
		print("RESULT ", L.state, " wave=", L.wave_idx + 1, " lives=", L.lives, " towers=", lv)
		get_tree().quit()

# ------------------------------------------------------------------ smart AI (balance testing)

var BEST_MASTERY := {"archer": "marksman", "barracks": "paladin", "mage": "arcane", "artillery": "bombard"}

func _upcoming(L: LevelMain, n: int) -> Dictionary:
	var c := {}
	for wi in range(L.wave_idx + 1, mini(L.wave_idx + 1 + n, L.waves.size())):
		for g in L.waves[wi]:
			c[g[0]] = int(c.get(g[0], 0)) + int(g[1])
	return c

func _desired_type(L: LevelMain) -> String:
	var w := _upcoming(L, 3)
	var have := {"archer": 0, "barracks": 0, "mage": 0, "artillery": 0}
	for k in L.towers:
		have[L.towers[k].type] += 1
	var armored := 0.0
	var flying := 0.0
	var swarm := 0.0
	var fast := 0.0
	var hidden := 0.0
	for t in w:
		var d: Dictionary = DB.ENEMIES[t]
		var hpw := float(w[t]) * float(d["hp"]) / 60.0
		if float(d["armor"]) >= 0.3:
			armored += hpw
		if d.get("flying", false):
			flying += hpw
		if float(d["hp"]) <= 70.0:
			swarm += float(w[t])
		if float(d["speed"]) >= 3.0:
			fast += float(w[t])
		if d.get("stealth", false):
			hidden += hpw
	var sc := {
		"archer": 1.2 + flying * 1.5,
		"barracks": 0.9 + fast * 0.08 + swarm * 0.02 + hidden * 0.3,
		"mage": 0.8 + armored * 0.6 + hidden * 0.6,
		"artillery": 0.7 + swarm * 0.06,
	}
	if have["barracks"] >= 3:
		sc["barracks"] = 0.0
	var best := "archer"
	var bv := -1.0
	for t in sc:
		var v: float = sc[t] / (1.0 + have[t] * 0.9)
		if v > bv:
			bv = v
			best = t
	if L.towers.is_empty():
		best = "archer" if w.has("gargoyle") else "barracks"
	return best

var _last_lives := 999
var _tele_peak := 0.0
var _tele_crowd := 0
var _tele_dt := 0.0
var _tele_pwave := -1

## Pressure telemetry for tools/balance (the fun curve): for each stretch from one wave call to the
## next (or to the end), how far along its path the front-most enemy got (1.0 = the gate), the most
## enemies on the field at once, and the game seconds it took. Printed when the stretch ends:
##   PRESSURE <wave> peak=<0..1> crowd=<n> dt=<s> lives=<lives at the end of the stretch>
func _tele_pressure(L: LevelMain, delta: float) -> void:
	for e: Enemy in L.enemies:
		if e.alive and e.path and e.path.length > 0.0:
			_tele_peak = maxf(_tele_peak, e.dist / e.path.length)
	_tele_crowd = maxi(_tele_crowd, L.enemies.size())
	_tele_dt += delta
	var ended := L.state == "won" or L.state == "lost"
	if (L.wave_idx != _tele_pwave or ended) and not has_meta("tele_end"):
		if _tele_pwave >= 0:
			print("PRESSURE %d peak=%.2f crowd=%d dt=%.1f lives=%d" % [_tele_pwave + 1, _tele_peak, _tele_crowd, _tele_dt, L.lives])
		if ended:
			set_meta("tele_end", true)
		_tele_peak = 0.0
		_tele_crowd = 0
		_tele_dt = 0.0
		_tele_pwave = L.wave_idx
var _tele_wave := -1
var _next_boss_log := 0.0

func _ai_build(L: LevelMain, want: String) -> void:
	var free := []
	for i in L.plots.size():
		if not L.towers.has(i):
			free.append(i)
	if free.is_empty():
		return
	# a beginner taps whichever empty plot catches the eye; the expert takes the plot that covers
	# the most road (every path sampled each metre, shared stretches counted once per path) and,
	# for a barracks, the plot closest to the road
	var pick: int = free[randi() % free.size()]
	if not _casual():
		var rng_r: float = DB.TOWERS[want]["levels"][0]["range"]
		var best := -1.0
		for i in free:
			var pp: Vector2 = L.plots[i]
			var cov := 0.0
			for lp: LanePath in L.paths:
				var d := 0.0
				while d < lp.length:
					if lp.sample(d).distance_to(pp) <= rng_r:
						cov += 1.0
					d += 1.0
			if want == "barracks":
				var near := 1e9
				for lp: LanePath in L.paths:
					near = minf(near, lp.closest(pp).x)  # (distance, offset along the path)
				cov = cov * 0.2 - near * 3.0
			if cov > best:
				best = cov
				pick = i
	L._select_plot(pick)
	L._on_radial_chosen("build_" + want)

var _mastery_pick := {}

func _mastery_for(tw: Tower) -> String:
	if not _casual():
		return BEST_MASTERY[tw.type]
	if not _mastery_pick.has(tw):
		var ms: Array = tw.data()["masteries"]
		_mastery_pick[tw] = String((ms[randi() % ms.size()] as Dictionary)["id"])
	return _mastery_pick[tw]

var _menu: Node
var _gt := 0.0

## skill=casual imitates a first-time player: slow reactions, half-random tower picks,
## random specialisations, no ability purchases, sparse spells, no hero micro, no early calls.
func _casual() -> bool:
	return args.get("skill", "expert") == "casual"

## Keeps the camera on the busiest fight (track=1 zoom=<z>): movie capture and store screenshots.
func _track_fight() -> void:
	var L3 := LevelMain.I
	if L3 == null or L3.enemies.is_empty():
		return
	var c := Vector3.ZERO
	var n := 0
	for e: Enemy in L3.enemies:
		if e.alive and n < 6:
			c += e.global_position
			n += 1
	if n > 0:
		c /= n
		L3.cam_rig.zoom = float(args.get("zoom", "16"))
		L3.cam_rig.target = L3.cam_rig.target.lerp(c, 0.04)

func _smart_tick(delta: float) -> void:
	var L := LevelMain.I
	if t < 1.0:
		return
	Engine.time_scale = float(args.get("speed", "6"))
	_ai_cd -= delta
	if _ai_cd <= 0.0 and args.get("ai", "") != "off":
		_ai_cd = 2.5 if _casual() else 0.35
		var limit := mini(L.plots.size(), int(args.get("base_towers", "5")) + int((L.wave_idx + 1) * float(args.get("tower_rate", "0.7"))))
		var want := _desired_type(L)
		if _casual() and randf() < 0.5:
			want = ["archer", "barracks", "mage", "artillery"][randi() % 4]
		var cost: int = DB.TOWERS[want]["levels"][0]["cost"]
		# cheapest pending upgrade (towers below Lv3 first, then masteries)
		var up_i := -1
		var up_c := 1 << 30
		var all_l3 := true
		for i in L.towers.keys():
			var tw: Tower = L.towers[i]
			if tw.level < 3:
				all_l3 = false
				if tw.next_cost() < up_c:
					up_c = tw.next_cost()
					up_i = i
		var buy_ability := false
		if all_l3:
			for i in L.towers.keys():
				var tw: Tower = L.towers[i]
				if tw.level == 3 and tw.mastery == "":
					var mc := int(DB.mastery_def(tw.type, _mastery_for(tw))["cost"])
					if mc < up_c:
						up_c = mc
						up_i = i
			if up_i < 0 and not _casual():
				for i in L.towers.keys():
					var tw: Tower = L.towers[i]
					if tw.mastery != "" and tw.ability == "":
						var ac := DB.ability_cost(tw.type, tw.mastery)
						if ac < up_c:
							up_c = ac
							up_i = i
							buy_ability = true
		var leaking := L.lives < _last_lives
		_last_lives = L.lives
		var can_build := L.towers.size() < limit and L.gold >= cost
		if L.towers.size() < 4 or leaking:
			if can_build:
				_ai_build(L, want)
		elif up_i >= 0 and L.gold >= up_c:
			var tw2: Tower = L.towers[up_i]
			L._select_tower(up_i)
			if buy_ability:
				L._on_radial_chosen("ability")
			else:
				L._on_radial_chosen("upgrade" if tw2.level < 3 else "mastery_" + _mastery_for(tw2))
		elif can_build and (up_i < 0 or L.gold >= cost + up_c or (L.towers.size() < 4 + L.paths.size() * 2 and up_c > cost)):
			_ai_build(L, want)
		L._deselect()
		# spells: meteor on the densest cluster, reinforcements on the leak
		if not L.enemies.is_empty():
			var lead: Enemy = null
			var dense: Enemy = null
			var dn := 0
			for e: Enemy in L.enemies:
				if not e.alive:
					continue
				if lead == null or e.dist / e.path.length > lead.dist / lead.path.length:
					lead = e
				var n := 0
				for o: Enemy in L.enemies:
					if o.alive and o.global_position.distance_to(e.global_position) < 2.6:
						n += 1
				if e.boss:
					n += 6
				if n > dn:
					dn = n
					dense = e
			var spells_ok := not _casual() or randf() < 0.3
			if dense and L.spell_cd["meteor"] <= 0.0 and dn >= (8 if _casual() else 5) and spells_ok:
				L.targeting = "meteor"
				L._handle_targeting(dense.global_position + dense.vel * 0.6)
			if lead and L.spell_cd["reinforce"] <= 0.0 and lead.dist / lead.path.length > (0.7 if _casual() else 0.45) and spells_ok:
				L.targeting = "reinforce"
				L._handle_targeting(lead.global_position + lead.vel * 1.5)
			if not _casual() and L.hero and L.hero.alive and lead and L.hero.target == null and randf() < 0.15:
				L.hero.move_to(lead.global_position + lead.vel * 1.2)
	if L.state == "ready":
		L._call_wave()
	elif L.state == "playing" and L._spawning_done() and L.enemies.is_empty() and args.get("early", "1") == "1" and not _casual():
		L._call_wave()
	if args.get("bosslog", "0") == "1" and t > _next_boss_log:
		# boss fight trace: health and progress along the path every two seconds
		_next_boss_log = t + 2.0 / maxf(Engine.time_scale, 1.0)
		for e: Enemy in L.enemies:
			if e.alive and e.boss:
				print("BOSS %s hp=%d/%d at=%.0f%% towers_in_range=%d" % [e.type, e.hp, e.max_hp, 100.0 * e.dist / e.path.length,
					L.towers.values().filter(func(tw): return Vector2(tw.global_position.x, tw.global_position.z).distance_to(Vector2(e.global_position.x, e.global_position.z)) <= tw.range_r()).size()])
	if t > _next_report:
		_next_report = t + 10.0
		print("[t=%.0f] wave %d/%d enemies=%d towers=%d lives=%d gold=%d" % [t, L.wave_idx + 1, L.waves.size(), L.enemies.size(), L.towers.size(), L.lives, L.gold])
	# per-wave telemetry for tools/balance/sim.py: lives and gold when each wave is called, and
	# how much is invested in towers (the defence the economy has paid for so far)
	_tele_pressure(L, delta)
	if L.wave_idx != _tele_wave or L.state == "won" or L.state == "lost":
		var inv := 0
		for k in L.towers:
			inv += int(L.towers[k].invested)
		if L.wave_idx != _tele_wave:
			print("WAVE %d lives=%d gold=%d invested=%d towers=%d" % [L.wave_idx + 1, L.lives, L.gold, inv, L.towers.size()])
			_tele_wave = L.wave_idx
	if L.state == "won" or L.state == "lost":
		var lv := []
		for k in L.towers.keys():
			lv.append("%s%d%s" % [L.towers[k].type.substr(0, 2), L.towers[k].level, L.towers[k].mastery.substr(0, 2)])
		if L.state == "lost":
			# what broke through: type, health left and how far along its path
			for e: Enemy in L.enemies:
				if e.alive:
					print("LEFT %s hp=%d/%d at=%.0f%%" % [e.type, e.hp, e.max_hp, 100.0 * e.dist / e.path.length])
		# lives lost by enemy type (what got through)
		print("LEAKS ", JSON.stringify(L._leaks))
		print("RESULT ", L.state, " wave=", L.wave_idx + 1, "/", L.waves.size(), " lives=", L.lives, "/", L.max_lives, " towers=", lv)
		get_tree().quit()

func _build_all() -> void:
	var L := LevelMain.I
	L.gold = int(args.get("gold", "4000"))
	var types := ["archer", "barracks", "mage", "artillery"]
	var n := int(args.get("towers", "99"))
	for i in mini(L.plots.size(), n):
		L._select_plot(i)
		var tp: String = types[i % 4]
		L._on_radial_chosen("build_" + tp)
	var up := int(args.get("upgrade", "2"))
	for i in L.towers.keys():
		var tw: Tower = L.towers[i]
		for k in up:
			if tw.level < 3:
				tw.upgrade()
		if args.get("mastery", "0") == "1" and tw.level == 3:
			var ms: Array = tw.data()["masteries"]
			tw.apply_mastery(ms[(i + int(args.get("mflip", "0"))) % 2]["id"])
			if args.get("abilities", "0") == "1":
				tw.buy_ability()
	L.hud.set_gold(L.gold)

## curve=1 (headless): every level's waves as data for tools/balance/curve.py — per wave the
## enemy count, raw HP, effective HP (armour / magic resistance against an even physical-magic
## mix; a reviving knight counts 1.5 times), spawn span, bounty and the lives it can take, plus
## each path's length and the level's start gold and HP multiplier. One "CURVE {json}" line per level.
func _curve_report() -> void:
	var en := {}
	for k in DB.ENEMIES:
		var d: Dictionary = DB.ENEMIES[k]
		en[k] = {"hp": d["hp"], "gold": d["gold"], "armor": d["armor"], "mr": d["mr"], "speed": d["speed"], "lives": d["lives"], "boss": d.get("boss", false), "revive": d.has("revive"), "flying": d.get("flying", false),
			"mech": ["slam", "warcry", "heal", "explode", "summon", "stealth", "aura", "ranged", "bomber"].filter(func(m): return d.has(m))}
	print("ENEMIES ", JSON.stringify(en))
	var tw := {}
	for k in DB.TOWERS:
		tw[k] = DB.TOWERS[k]
	print("TOWERS ", JSON.stringify(tw))
	for li in DB.LEVELS.size():
		var lv: Dictionary = DB.LEVELS[li]
		var plens := []
		for p in lv["paths"]:
			var ln := 0.0
			for i in range(1, (p as Array).size()):
				ln += Vector2(p[i][0], p[i][1]).distance_to(Vector2(p[i - 1][0], p[i - 1][1]))
			plens.append(ln)
		var ws := []
		for w in lv["waves"]:
			var o := {"n": 0, "hp": 0.0, "ehp": 0.0, "span": 0.0, "gold": 0, "lives": 0, "slow": 0.0, "types": {}}
			for g in w:
				var d: Dictionary = DB.ENEMIES[g[0]]
				var c := int(g[1])
				var hp := float(d["hp"]) * float(lv["hp_mult"]) * (1.5 if d.has("revive") else 1.0)
				var f := 1.0 / (0.5 * (1.0 - float(d["armor"])) + 0.5 * (1.0 - maxf(float(d["mr"]), -0.5)))
				o["n"] += c
				o["hp"] += c * hp
				o["ehp"] += c * hp * f
				o["gold"] += c * int(d["gold"])
				o["lives"] += c * int(d["lives"])
				o["span"] = maxf(o["span"], float(g[3]) + (c - 1) * float(g[2]))
				# time the slowest group needs to walk its path (it is under fire that long)
				var pl: float = plens[mini(int(g[4]), plens.size() - 1)]
				o["slow"] = maxf(o["slow"], pl / float(d["speed"]))
				o["types"][g[0]] = int(o["types"].get(g[0], 0)) + c
			ws.append(o)
		print("CURVE ", JSON.stringify({"level": li, "id": lv["id"], "gold": lv["gold"], "lives": lv["lives"], "hp_mult": lv["hp_mult"], "paths": plens, "waves": ws}))
	get_tree().quit()

## Save-code round trip, corrupted codes, talent math (headless).
func _selftest() -> void:
	var ok := true
	var keep_stars := Game.stars.duplicate()
	Game.stars = [3, 2, 1, 0, 0, 0, 0, 0]
	Game.hero_xp = {"kael": 1300.0}
	Game.hero_talents = {"kael": {"hp": 2}}
	Game.upgrades = {"gold": true}
	var code := Game.export_code()
	Game.reset_progress()
	var err := Game.import_code(code)
	ok = ok and err == "" and Game.stars[0] == 3 and Game.stars[2] == 1 and Game.upgrades.get("gold", false)
	ok = ok and is_equal_approx(float(Game.hero_xp.get("kael", 0)), 1300.0) and DB.talent("kael", "hp") == 2
	print("SELFTEST roundtrip ", err == "", " rank=", DB.hero_rank("kael"), " points=", DB.talent_points("kael"), " hp_mult=", DB.talent_mult("kael", "hp"))
	var bad1 := Game.import_code("hello")
	var bad2 := Game.import_code(code.substr(0, code.length() - 8) + "AAAAAAAA")
	ok = ok and bad1 != "" and bad2 != ""
	print("SELFTEST bad codes: [", bad1, "] [", bad2, "]")
	# old 5-region saves load into the 8-region list
	var cf := ConfigFile.new()
	cf.set_value("progress", "stars", [3, 3, 3, 3, 3])
	Game.reset_progress()
	Game._apply_config(cf)
	ok = ok and Game.stars.size() == DB.LEVELS.size() and Game.stars[4] == 3 and Game.stars[5] == 0
	print("SELFTEST old save stars=", Game.stars, " unlocked6=", Game.unlocked(5), " unlocked7=", Game.unlocked(6))
	# a full game's save opened in the demo (GitHub Pages switched from one to the other) loses nothing
	var was_demo := Edition.demo
	Game.reset_progress()
	for i in Game.stars.size():
		Game.stars[i] = 1 + i % 3
	Game.hero_xp = {"aldric": 900.0}
	Game.hero_id = "aldric"
	var full_code := Game.export_code()
	var full_stars := Game.stars.duplicate()
	Edition.demo = true
	var derr := Game.import_code(full_code)
	var locked := not Game.unlocked(Edition.DEMO_LEVELS) and Game.unlocked(0) and Game.hero_id == "kael"
	var back := Game.export_code()
	Edition.demo = was_demo
	derr += Game.import_code(back)
	var kept := derr == "" and Game.stars == full_stars and is_equal_approx(float(Game.hero_xp.get("aldric", 0)), 900.0)
	ok = ok and locked and kept
	print("SELFTEST full save through the demo: kept=", kept, " locked=", locked)
	# notices broken into lines by hand must be broken after translation, or they stay Korean
	Lang.apply("en")
	var lines: Array = ["영웅 화면에서 재능 포인트를 사용하세요", "전문화한 타워를 다시 탭하면 특수 능력을 배울 수 있어요."]
	for ph in DB.PHENOMENA.values():
		lines.append(ph["desc"])
	var left := 0
	for txt: String in lines:
		var wl := UI.ink(txt, 16)
		UI.wrap_words(wl, 240.0)
		var shown := String(TranslationServer.translate(wl.text))
		for i in shown.length():
			if shown.unicode_at(i) >= 0xAC00 and shown.unicode_at(i) <= 0xD7A3:  # a Hangul syllable
				left += 1
				break
		wl.free()
	Lang.apply("ko")
	ok = ok and left == 0
	print("SELFTEST notices left untranslated: ", left)
	# playtest log code: gzip + base64 round trip
	Game.playlog = [{"lv": 3, "r": "lost", "wv": 7, "lw": {"7": 12}, "tw": ["ar3", "ma2"]}]
	var pcode := Game.playlog_code()
	var pp := pcode.split("-", true, 2)
	var raw := Marshalls.base64_to_raw(pp[2]).decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	var parsed = JSON.parse_string(raw.get_string_from_utf8())
	var pl_ok: bool = pp[0] == "RBP1" and pp[2].md5_text().substr(0, 6) == pp[1] and parsed is Dictionary and int(parsed["runs"][0]["wv"]) == 7
	ok = ok and pl_ok
	print("SELFTEST playlog code len=", pcode.length(), " ok=", pl_ok)
	print("PLAYLOG_CODE ", pcode)
	print("SELFTEST ", "PASS" if ok else "FAIL")
	Game.reset_progress()
	Game.stars = keep_stars
	Game.save()
	get_tree().quit()

## Prints drawn primitives at several mesh LOD thresholds and the cost of each group of 3D nodes.
func _lod_probe() -> void:
	var vp := get_viewport()
	get_tree().paused = true
	print("FEATURES etc2=%s astc=%s s3tc=%s bptc=%s" % [OS.has_feature("etc2"), OS.has_feature("astc"), OS.has_feature("s3tc"), OS.has_feature("bptc")])
	for th in [0.0, 1.0, 4.0, 32.0]:
		vp.mesh_lod_threshold = th
		for k in 4:
			await RenderingServer.frame_post_draw
		print("LOD threshold=%.1f primitives=%d draws=%d" % [th, Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	vp.mesh_lod_threshold = 1.0
	for k in 4:
		await RenderingServer.frame_post_draw
	var base := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	print("BASE primitives=%d draws=%d" % [base, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	var us := get_tree().get_nodes_in_group("unit_shadow")
	var nb := 0
	for u in us:
		if u._blob:
			nb += 1
	print("UNITS %d with blob %d hq=%s" % [us.size(), nb, Game.high_quality])
	if not us.is_empty():
		var u0: CharacterModel = us[0]
		print("blob0 ", u0._blob, " model ", u0.global_position, " body_shadow ", u0.body.cast_shadow if u0.body else -1)
	if args.get("groups", "0") != "1":
		get_tree().quit()
		return
	var groups := {}
	for n in LevelMain.I.find_children("*", "GeometryInstance3D", true, false):
		if not (n as GeometryInstance3D).visible:
			continue
		var top: Node = n
		while top.get_parent() != LevelMain.I and top.get_parent() != null:
			top = top.get_parent()
		var key := String(top.name).rstrip("0123456789_") + "/" + n.get_class()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var mp := (n as MeshInstance3D).mesh.resource_path
			var own: Node = n.owner
			key += "(" + (mp.get_file().get_basename() if mp != "" and not mp.contains("::") else (own.scene_file_path.get_file().get_basename() if own and own.scene_file_path != "" else mp.get_file())) + ")"
		if n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh and (n as MultiMeshInstance3D).multimesh.mesh:
			key += "(" + (n as MultiMeshInstance3D).multimesh.mesh.resource_path.get_file().get_basename() + ")"
		if not groups.has(key):
			groups[key] = []
		groups[key].append(n)
	var costs := {}
	var dcosts := {}
	var base_draws := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	for key in groups:
		for n in groups[key]:
			if is_instance_valid(n):
				(n as GeometryInstance3D).visible = false
		for k in 2:
			await RenderingServer.frame_post_draw
		costs[key] = base - Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		dcosts[key] = base_draws - Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		for n in groups[key]:
			if is_instance_valid(n):
				(n as GeometryInstance3D).visible = true
	var ks := costs.keys()
	ks.sort_custom(func(a, b): return costs[a] > costs[b])
	for k in ks.slice(0, 30):
		print("COST %8d n=%d %s" % [costs[k], groups[k].size(), k])
	ks.sort_custom(func(a, b): return dcosts[a] > dcosts[b])
	for k in ks.slice(0, 30):
		print("DRAWS %4d n=%d %s" % [dcosts[k], groups[k].size(), k])
	# shadow-pass share of each group: switch only its shadow casting off
	var scosts := {}
	for key in groups:
		var was := {}
		for n in groups[key]:
			if is_instance_valid(n):
				was[n] = (n as GeometryInstance3D).cast_shadow
				(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for k in 2:
			await RenderingServer.frame_post_draw
		scosts[key] = base - Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		for n in was:
			(n as GeometryInstance3D).cast_shadow = was[n]
	ks.sort_custom(func(a, b): return scosts[a] > scosts[b])
	for k in ks.slice(0, 16):
		var info := ""
		var g0 = groups[k][0]
		if g0 is MultiMeshInstance3D and g0.multimesh and g0.multimesh.mesh:
			var mm: MultiMesh = g0.multimesh
			var tri := 0
			for si in mm.mesh.get_surface_count():
				var ia = mm.mesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX]
				tri += (ia.size() if ia else mm.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX].size()) / 3
			info = " tris=%d inst=%d surf=%d" % [tri, mm.instance_count, mm.mesh.get_surface_count()]
		print("SHADOWCOST %8d of %8d n=%d %s%s" % [scosts[k], costs[k], groups[k].size(), k, info])
	for l in LevelMain.I.find_children("*", "DirectionalLight3D", true, false):
		(l as Light3D).shadow_enabled = false
	for k in 3:
		await RenderingServer.frame_post_draw
	print("NO-SHADOW primitives=%d (base %d)" % [Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), base])

func _render_backdrop() -> void:
	_menu.ui.visible = false
	_menu._t = 0.0
	_menu._intro = 0.0  # where the camera's entrance starts: the live scene takes over from here
	_menu._intro_hold = true
	if _menu._life:
		_menu._life.queue_free()  # the picture is the still opening pose: no raid, no birds
	for i in 4:
		await get_tree().process_frame
	_menu._t = 0.0
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.save_png(args["backdrop"])
	print("BACKDROP ", args["backdrop"], " ", img.get_size())
	get_tree().quit()


var _shot_busy := false

func _shot() -> void:
	if DisplayServer.get_name() == "headless":
		return  # nothing is drawn (and frame_post_draw never comes)
	var dir: String = args.get("shots", "/tmp/shots")
	DirAccess.make_dir_recursive_absolute(dir)
	_shot_busy = true
	await RenderingServer.frame_post_draw
	_shot_busy = false
	var img := get_viewport().get_texture().get_image()
	var p := "%s/%s_%02d.png" % [dir, args.get("tag", "shot"), shot_i]
	shot_i += 1
	img.save_png(p)
	print("SHOT %s prims=%dk draws=%d" % [p, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0), int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))])
	if args.has("texab") and not has_meta("texab_done"):
		set_meta("texab_done", true)
		await _texab(p)


## texab=normal:0.5,orm:0.5,c_albedo:0.5,castle_albedo:0.5 — texture-size A/B probe.  After the
## normal shot (A) the tree is paused, a second shot (A2) measures what still moves (shader time),
## then every matching model / character texture is resized in place (cubic, as the importer's
## size_limit does) and shot again (B).  Keys: role (albedo|normal|orm), m_<role> / c_<role> for
## models / characters only, or a texture name such as castle_normal.
func _texab(p: String) -> void:
	# freeze everything, shader time included (it advances by the scaled frame step)
	get_tree().paused = true
	Engine.time_scale = 0.0
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(p.replace(".png", "_a2.png"))
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(p.replace(".png", "_a3.png"))
	var stage := 0
	for spec in (args["texab"] as String).split("|"):
		stage += 1
		var rules := {}
		for r in spec.split(","):
			var kv := r.split(":")
			rules[kv[0]] = float(kv[1])
		var swapped := {}
		var stack: Array[Node] = [get_tree().root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			var mats: Array = []
			if n is GeometryInstance3D and (n as GeometryInstance3D).material_override:
				mats.append((n as GeometryInstance3D).material_override)
			var mesh: Mesh = null
			if n is MeshInstance3D:
				mesh = (n as MeshInstance3D).mesh
				for s in (n as MeshInstance3D).get_surface_override_material_count():
					if (n as MeshInstance3D).get_surface_override_material(s):
						mats.append((n as MeshInstance3D).get_surface_override_material(s))
			elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh:
				mesh = (n as MultiMeshInstance3D).multimesh.mesh
			if mesh:
				for s in mesh.get_surface_count():
					if mesh.surface_get_material(s):
						mats.append(mesh.surface_get_material(s))
			for m in mats:
				if m is BaseMaterial3D:
					for tp in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ORM,
							BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION, BaseMaterial3D.TEXTURE_EMISSION]:
						var nt := _texab_swap((m as BaseMaterial3D).get_texture(tp), rules, swapped)
						if nt:
							(m as BaseMaterial3D).set_texture(tp, nt)
				elif m is ShaderMaterial and (m as ShaderMaterial).shader:
					for u in (m as ShaderMaterial).shader.get_shader_uniform_list():
						var v = (m as ShaderMaterial).get_shader_parameter(u["name"])
						if v is Texture2D:
							var nt2 := _texab_swap(v, rules, swapped)
							if nt2:
								(m as ShaderMaterial).set_shader_parameter(u["name"], nt2)
		print("TEXAB stage ", stage, " swapped ", swapped.size(), " ", swapped.keys())
		for i in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var pb := p.replace(".png", "_b%d.png" % stage)
		get_viewport().get_texture().get_image().save_png(pb)
		print("SHOT ", pb)
	set_meta("texab_fin", true)


func _texab_swap(tx: Texture2D, rules: Dictionary, swapped: Dictionary) -> Texture2D:
	if tx == null or tx is ImageTexture or tx.resource_path == "":
		return null
	var path := tx.resource_path
	if swapped.has(path):
		return swapped[path]
	var nm := path.get_file().get_basename()
	var role := nm.get_slice("_", nm.get_slice_count("_") - 1)
	var grp := "c_" if path.contains("/characters/") else ("m_" if path.contains("/models/") else "x_")
	var f := -1.0
	for k in [nm, grp + role, role]:
		if rules.has(k):
			f = rules[k]
			break
	if f <= 0.0 or f >= 1.0:
		return null
	var img := tx.get_image()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.resize(maxi(1, int(img.get_width() * f)), maxi(1, int(img.get_height() * f)), Image.INTERPOLATE_CUBIC)
	img.generate_mipmaps(role == "normal")
	var nt := ImageTexture.create_from_image(img)
	swapped[path] = nt
	return nt


## perf=START,DUR: from START (test seconds) sample DUR seconds of frames and print one summary line:
## real frame time (mean / p95), script+animation process time, physics, render CPU time,
## draw calls, primitives, visible objects, node count and live enemies.
var _pf := {}

func _perf_tick() -> void:
	var a := (args["perf"] as String).split(",")
	var t0 := float(a[0])
	var dur := float(a[1]) if a.size() > 1 else 10.0
	if t < t0:
		return
	var now := Time.get_ticks_usec()
	if _pf.is_empty():
		_pf = {"last": now, "start": now, "ft": [], "pt": [], "ph": [], "rc": [], "dc": [], "pr": [], "ob": [], "en": []}
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
		Prof.on = args.has("prof")
		Prof.acc.clear()
		Prof.cnt.clear()
		return
	if _pf.has("done"):
		return
	_pf["ft"].append((now - int(_pf["last"])) / 1000.0)
	_pf["last"] = now
	_pf["pt"].append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	_pf["ph"].append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	_pf["rc"].append(RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()))
	_pf["dc"].append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_pf["pr"].append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	_pf["ob"].append(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	_pf["en"].append(LevelMain.I.enemies.size())
	if (now - int(_pf["start"])) / 1e6 >= dur:
		_pf["done"] = true
		var mean := func(k): return (_pf[k] as Array).reduce(func(x, y): return x + y, 0.0) / maxf((_pf[k] as Array).size(), 1)
		var ft: Array = (_pf["ft"] as Array).duplicate()
		ft.sort()
		var p95: float = ft[int(ft.size() * 0.95)] if not ft.is_empty() else 0.0
		print("PERF level=%s hq=%s frames=%d frame=%.2fms p95=%.2fms process=%.2fms physics=%.2fms render_cpu=%.2fms draws=%.0f prims=%.0f objs=%.0f nodes=%d enemies=%.1f towers=%d" % [
			LevelMain.I.def["id"], Game.high_quality, ft.size(), mean.call("ft"), p95, mean.call("pt"), mean.call("ph"), mean.call("rc"),
			mean.call("dc"), mean.call("pr"), mean.call("ob"), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), mean.call("en"), LevelMain.I.towers.size()])
		print("MEM video=%.0fMB textures=%.0fMB buffers=%.0fMB static=%.0fMB objects=%d resources=%d" % [
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
			Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)])
		if Prof.on:
			var nf: int = ft.size()
			var keys: Array = Prof.acc.keys()
			keys.sort_custom(func(x, y): return Prof.acc[x] > Prof.acc[y])
			var pl := "PROF per-frame:"
			for k in keys:
				pl += " %s=%.2fms(%.1fus x%.1f)" % [k, Prof.acc[k] / 1000.0 / nf, float(Prof.acc[k]) / Prof.cnt[k], float(Prof.cnt[k]) / nf]
			print(pl)
		if args.has("perf_list"):
			var by := {}
			for n in LevelMain.I.find_children("*", "CPUParticles3D", true, false):
				var c := n as CPUParticles3D
				var k := "%s/%s amt=%d em=%s fps=%d" % [c.get_parent().name.rstrip("0123456789_@"), c.name.rstrip("0123456789_@"), c.amount, c.emitting, c.fixed_fps]
				by[k] = by.get(k, 0) + 1
			for k in by:
				print("PLIST x%d %s" % [by[k], k])
			var mx := {}
			for n in LevelMain.I.find_children("*", "AnimationMixer", true, false):
				var own: Node = n.get_parent()
				var k2 := own.scene_file_path.get_file() if own.scene_file_path != "" else String(own.name)
				mx[k2] = mx.get(k2, 0) + 1
			print("MLIST ", mx)
		if args.has("proc_list"):
			# who runs every frame: processing nodes by script (or class) under the level and the HUD
			var by2 := {}
			for n in LevelMain.I.find_children("*", "", true, false):
				if n.is_processing() or n.is_physics_processing():
					var sc: Script = n.get_script()
					var k3 := (sc.resource_path.get_file() if sc and sc.resource_path != "" else n.get_class()) + ("/phys" if n.is_physics_processing() else "")
					by2[k3] = by2.get(k3, 0) + 1
			var ks: Array = by2.keys()
			ks.sort_custom(func(x, y): return by2[x] > by2[y])
			print("PROCLIST ", ", ".join(ks.map(func(k): return "%s x%d" % [k, by2[k]])))
		if args.has("perf_split"):
			_perf_split()
		elif args.get("perf_quit", "1") == "1":
			get_tree().quit()

## Process-time share of each system: switch one group of nodes off for a moment and see how much
## script + animation time disappears (entities freeze meanwhile; only the timing matters).
func _perf_split() -> void:
	var L := LevelMain.I
	var phases := {
		"enemies": func(on): for e in L.enemies: if is_instance_valid(e): e.set_process(on),
		"towers": func(on): for k in L.towers: L.towers[k].set_process(on),
		"projectiles": func(on): for n in get_tree().get_nodes_in_group("projectile"): n.set_process(on),
		"soldiers": func(on): for n in get_tree().get_nodes_in_group("soldier"): n.set_process(on),
		"anim": func(on): for n in L.find_children("*", "AnimationMixer", true, false): (n as AnimationMixer).active = on,
		"particles": func(on): for n in L.find_children("*", "CPUParticles3D", true, false): (n as CPUParticles3D).speed_scale = 1.0 if on else 0.0,
		"hud": func(on): L.hud.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED,
		"level": func(on): L.set_process(on),
	}
	var res := {}
	for k in ["base"] + phases.keys():
		if k != "base":
			phases[k].call(false)
		# real frame time (headless, no frame wait, --fixed-fps): TIME_PROCESS reads wrong there
		await get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		for f in 120:
			await get_tree().process_frame
		res[k] = (Time.get_ticks_usec() - t0) / 1000.0 / 120.0
		if k != "base":
			phases[k].call(true)
		for f in 10:
			await get_tree().process_frame
	var line := "SPLIT base=%.2fms" % res["base"]
	for k in phases.keys():
		line += " %s=-%.2f" % [k, res["base"] - res[k]]
	print(line, " groups: soldier=", get_tree().get_nodes_in_group("soldier").size(), " projectile=", get_tree().get_nodes_in_group("projectile").size(),
		" mixers=", L.find_children("*", "AnimationMixer", true, false).size(), " cpuparticles=", L.find_children("*", "CPUParticles3D", true, false).size())
	get_tree().quit()


# ---------------------------------------------------------------- demoend (the demo's last result)

## demoend=1 (with ui=victory): the way forward after a win. In the demo's last region it must open
## the full-version sheet over the result, which Esc closes without leaving the result.
func _demo_end(L: LevelMain) -> void:
	await get_tree().create_timer(5.0, true, false, true).timeout
	var nb := L._modal.find_child("Next", true, false) as Button if L._modal else null
	if nb == null:
		print("DEMOEND FAIL no forward button")
		return
	if nb.text != "정식판 보기" and nb.text != tr("정식판 보기"):
		print("DEMOEND next=%s" % nb.text)
		return
	nb.pressed.emit()
	await get_tree().create_timer(0.6, true, false, true).timeout
	var sh := _ct_top(L.hud.root)
	var opened := sh != null and sh != L._modal
	L.hotkey(KEY_ESCAPE)
	await get_tree().create_timer(0.6, true, false, true).timeout
	var closed := not is_instance_valid(sh) and is_instance_valid(L._modal)
	print("DEMOEND next=%s sheet=%s" % [nb.text, "true" if opened and closed else "FAIL opened=%s closed=%s" % [opened, closed]])

# ---------------------------------------------------------------- closetest (sheets close)

var _ct_fails := 0

func _ct_wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _ct_click(canvas_pos: Vector2) -> void:
	# events enter in window pixels; the UI lays out on the stretched canvas
	var pos: Vector2 = get_tree().root.get_final_transform() * canvas_pos
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = pos
		ev.global_position = pos
		get_viewport().push_input(ev)
		await get_tree().process_frame

func _ct_key(k: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = down
		get_viewport().push_input(ev)
		await get_tree().process_frame

## Closes sheet `sh` by "button" (its close button), "backdrop" (a tap beside it) or "esc".
func _ct_close(sh: Control, how: String) -> void:
	match how:
		"button":
			var x := sh.find_child("Close", true, false) as Control
			if x == null:
				print("CLOSETEST   no close button")
				return
			await _ct_click(x.get_global_rect().get_center())
		"backdrop":
			await _ct_click(Vector2(6, 6))
		"esc":
			await _ct_key(KEY_ESCAPE)

func _ct_top(parent: Node) -> Control:
	var kids := parent.get_children()
	for i in range(kids.size() - 1, -1, -1):
		if kids[i].has_meta("body") and not kids[i].has_meta("closing"):
			return kids[i]
	return null

func _ct_check(name: String, how: String, sh: Control) -> void:
	await _ct_wait(0.6)
	var still := is_instance_valid(sh) and sh.is_inside_tree()
	print("CLOSETEST %-22s %-9s %s" % [name, how, "FAIL" if still else "ok"])
	if still:
		_ct_fails += 1
		sh.queue_free()

## The sheet's panel must lie inside the window (a long translation can widen it past the edge,
## which also pushes its close button off screen).
func _ct_fit(name: String, sh: Control) -> void:
	var panel: Control = sh.get_meta("panel", sh.get_meta("sheet", null))
	if panel == null:
		return
	var r := panel.get_global_rect()
	# inside the safe area (an upright sheet may run on under the home indicator at the bottom)
	var vr := Game.safe_rect().grow(2.0)
	if Game.tall:
		vr.size.y += Game.safe.w
	if not vr.encloses(r):
		print("CLOSETEST %-22s %-9s FAIL (panel %s outside %s)" % [name, "fit", r, vr.size])
		_ct_fails += 1
	else:
		print("CLOSETEST %-22s %-9s ok" % [name, "fit"])

func _close_test_menu() -> void:
	get_viewport().disable_3d = true  # only the UI matters here (and software GL draws 3D slowly)
	print("CLOSETEST window %s tall=%s" % [get_tree().root.size, Game.tall])
	var ui: Control = _menu.get("ui")
	for how in ["button", "backdrop", "esc"]:
		for op in ["_open_heroes", "_open_bestiary", "_open_achievements", "_open_upgrades", "_open_settings", "_open_credits", "_test_talents", "_test_save", "_test_playlog"] + (["_open_full"] if Edition.demo else []):
			_menu.call(op)
			await _ct_wait(0.6)
			var sh := _ct_top(ui)
			if sh == null:
				print("CLOSETEST %-22s %-9s FAIL (did not open)" % [op, how])
				_ct_fails += 1
				continue
			if how == "button":
				_ct_fit(op, sh)
			await _ct_close(sh, how)
			await _ct_check(op, how, sh)
	# the map's briefing cards, and the map itself on Esc
	_menu.call("_open_select")
	await _ct_wait(1.0)
	var wm: Node = _menu.get("_select")
	for how in ["button", "backdrop", "esc"]:
		for which in ["card", "endless", "daily"]:
			if which == "card":
				wm.call("_open_card", 0)
			elif which == "daily":
				wm.call("_open_daily_card", wm)
			else:
				wm.call("_open_endless_card")
			await _ct_wait(0.6)
			var sh := _ct_top(wm)
			if sh == null:
				print("CLOSETEST %-22s %-9s FAIL (did not open)" % [which, how])
				_ct_fails += 1
				continue
			if how == "button":
				_ct_fit(which, sh)
			await _ct_close(sh, how)
			await _ct_check(which, how, sh)
	# a menu sheet opened from the map dock closes before the map does
	_menu.call("_open_upgrades")
	await _ct_wait(0.6)
	var up := _ct_top(_menu.get("ui"))
	await _ct_key(KEY_ESCAPE)
	await _ct_check("upgrades over map", "esc", up)
	var map_open: bool = _menu.get("_select") != null
	print("CLOSETEST %-22s %-9s %s" % ["map stays", "", "ok" if map_open else "FAIL"])
	if not map_open:
		_ct_fails += 1
	await _ct_key(KEY_ESCAPE)
	await _ct_wait(0.4)
	var map_closed: bool = _menu.get("_select") == null
	print("CLOSETEST %-22s %-9s %s" % ["map", "esc", "ok" if map_closed else "FAIL"])
	if not map_closed:
		_ct_fails += 1
	print("CLOSETEST DONE fails=%d" % _ct_fails)
	get_tree().quit()

func _close_test_level() -> void:
	var L: LevelMain = LevelMain.I
	for how in ["button", "backdrop", "esc"]:
		L._pause()
		await _ct_wait(0.6)
		var sh: Control = L._modal
		await _ct_close(sh, how)
		await _ct_wait(0.6)
		var ok: bool = not get_tree().paused and L._modal == null and not (is_instance_valid(sh) and sh.is_inside_tree())
		print("CLOSETEST %-22s %-9s %s" % ["pause", how, "ok" if ok else "FAIL"])
		if not ok:
			_ct_fails += 1
	print("CLOSETEST DONE fails=%d" % _ct_fails)
	get_tree().quit()


# ---------------------------------------------------------------- fxprobe (first-use hitches)

## fxprobe=1: fires every effect (and builds every tower, spawns every enemy of the level) twice,
## a second apart, and prints the slowest frame after each: the first time minus the second time
## is what that thing costs the first time it is drawn (shader compile, first load).
## Run at a tiny window: software GL draws slowly, the compile cost is what is being measured.
func _fx_probe_frame_max(frames: int) -> float:
	var worst := 0.0
	var last := Time.get_ticks_usec()
	for i in frames:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
	return worst

## fxgallery=<dir> [fxmodes=0,0.6] [zoom=18] [only=a,b] [fxt=0.1,0.3]: fires each battle effect at the view centre and
## saves frames at fxt=0.05,0.2,0.45 s after it (<dir>/<name>_<i>.png), to compare effect sizes.
func _fx_gallery() -> void:
	var L: LevelMain = LevelMain.I
	var fx: FX = L.fx
	var c: Vector3 = L.cam_rig.target
	L.cam_rig.focus(c, float(args.get("zoom", "18")))
	await get_tree().create_timer(1.0).timeout
	var p := Vector3(c.x, L.terrain.height_at(c.x, c.z) + 0.5, c.z)
	var dummy := Node3D.new()
	L.world.add_child(dummy)
	dummy.global_position = p
	var items := {
		"hit_spark": func(): fx.hit_spark(p, Color(1, 0.8, 0.4)),
		"magic_burst": func(): fx.magic_burst(p, Color(0.6, 0.4, 1.0)),
		"heal": func(): fx.heal(p),
		"burn_puff": func(): fx.burn_puff(p),
		"dust": func(): fx.dust(p),
		"smoke": func(): fx.smoke(p),
		"muzzle_flash": func(): fx.muzzle_flash(p, Vector3.FORWARD),
		"explosion": func(): fx.explosion(p),
		"firework": func(): fx.firework(p + Vector3(0, 6, 0), Color(1, 0.8, 0.3)),
		"fire_ring": func(): fx.fire_ring(p, 2.0),
		"build_poof": func(): fx.build_poof(p),
		"upgrade_beam": func(): fx.upgrade_beam(p),
		"move_marker": func(): fx.move_marker(p),
		"stun_stars": func(): fx.stun_stars(dummy),
		"frost_nova": func(): fx.frost_nova(p, 2.5),
		"charge": func(): fx.charge(p, Color(0.5, 0.8, 1.0)),
		"lightning": func(): fx.lightning(p + Vector3(0, 4, 0), p, Color(0.6, 0.8, 1.0)),
		"soul": func(): fx.soul(p),
		"coin_burst": func(): fx.coin_burst(p),
		"fire_patch": func(): fx.fire_patch(p, 1.5, 0.0),
		"trail": func():
			var n := Node3D.new()
			L.world.add_child(n)
			n.global_position = p + Vector3(-3, 1, 0)
			var tr := fx.trail(n, Color(1, 0.6, 0.2), 0.35)
			n.create_tween().tween_property(n, "global_position", p + Vector3(3, 1, 0), 0.5)
			get_tree().create_timer(0.6).timeout.connect(func(): fx.detach_trail(tr)),
	}
	var only: Array = (args.get("only", "") as String).split(",", false)
	var times: Array = (args.get("fxt", "0.05,0.2,0.45") as String).split(",")
	var dir: String = args["fxgallery"]
	DirAccess.make_dir_recursive_absolute(dir)
	# fxmodes=0,0.6,1: 0 = particle scale dropped (1 m quads), else keep_scale with that size floor
	var modes: Array = (args.get("fxmodes", "0,0.6") as String).split(",")
	for k in items:
		if only.size() > 0 and not k in only:
			continue
		for mi in modes.size():
			fx.keep_scale = float(modes[mi]) > 0.0
			fx.size_floor = float(modes[mi])
			Engine.time_scale = 1.0
			await get_tree().create_timer(1.6).timeout
			# slow time so a slow software renderer still catches the effect at the asked moments
			Engine.time_scale = 0.02
			(items[k] as Callable).call()
			var gt := 0.0
			for i in times.size():
				while gt < float(times[i]):
					await get_tree().process_frame
					gt += get_process_delta_time()
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/%s_%d_%d.png" % [dir, k, mi, i])
	Engine.time_scale = 1.0
	print("FXGALLERY done")
	get_tree().quit()

func _fx_probe() -> void:
	var L: LevelMain = LevelMain.I
	var fx: FX = L.fx
	var c: Vector3 = L.cam_rig.target
	var p := Vector3(c.x, L.terrain.height_at(c.x, c.z) + 0.5, c.z)
	var dummy := Node3D.new()
	L.world.add_child(dummy)
	dummy.global_position = p
	var items: Array = [
		["light_flash", func(): fx.light_flash(p, Color(1, 0.6, 0.3), 3.0, 8.0, 0.4)],
		["hit_spark", func(): fx.hit_spark(p, Color(1, 0.8, 0.4))],
		["magic_burst", func(): fx.magic_burst(p, Color(0.6, 0.4, 1.0))],
		["heal", func(): fx.heal(p)],
		["burn_puff", func(): fx.burn_puff(p)],
		["dust", func(): fx.dust(p)],
		["smoke", func(): fx.smoke(p)],
		["muzzle_flash", func(): fx.muzzle_flash(p, Vector3.FORWARD)],
		["explosion", func(): fx.explosion(p)],
		["telegraph", func(): fx.telegraph(p, 2.0, 0.6, Color(1, 0.3, 0.2))],
		["firework", func(): fx.firework(p, Color(1, 0.8, 0.3))],
		["shockwave", func(): fx.shockwave(p, 3.0, Color(0.6, 0.8, 1.0))],
		["fire_ring", func(): fx.fire_ring(p, 2.0)],
		["slash_arc", func(): fx.slash_arc(p, Color(1, 1, 1))],
		["build_poof", func(): fx.build_poof(p)],
		["upgrade_beam", func(): fx.upgrade_beam(p)],
		["level_up", func(): fx.level_up(dummy)],
		["move_marker", func(): fx.move_marker(p)],
		["stun_stars", func(): fx.stun_stars(dummy)],
		["frost_nova", func(): fx.frost_nova(p, 2.5)],
		["ice_shards", func(): fx.ice_shards(p, 2.5)],
		["rune_circle", func(): fx.rune_circle(p, Color(0.5, 0.8, 1.0))],
		["charge", func(): fx.charge(p, Color(0.5, 0.8, 1.0))],
		["lightning", func(): fx.lightning(p + Vector3(0, 4, 0), p, Color(0.6, 0.8, 1.0))],
		["scorch", func(): fx.scorch(p, 1.5)],
		["soul", func(): fx.soul(p)],
		["coin_burst", func(): fx.coin_burst(p)],
		["fire_patch", func(): fx.fire_patch(p, 1.5, 0.0)],
	]
	var res := {}
	print("FXMARK -1 start")
	for pass_i in 2:
		for it in items:
			await _fx_probe_frame_max(8)  # settle
			print("FXMARK %d %s" % [pass_i, it[0]])
			(it[1] as Callable).call()
			var ms: float = await _fx_probe_frame_max(6)
			if pass_i == 0:
				res[it[0]] = [ms, 0.0]
			else:
				res[it[0]][1] = ms
	var total := 0.0
	for k in res:
		var d: float = res[k][0] - res[k][1]
		total += maxf(d, 0.0)
		print("FXPROBE %-14s first %6.0f ms  again %6.0f ms  extra %6.0f ms" % [k, res[k][0], res[k][1], d])
	print("FXPROBE TOTAL extra %.0f ms" % total)
	get_tree().quit()


# ---------------------------------------------------------------- landcheck (landforms and play agree)

## landcheck=1: build plots stand on flat dry ground beside a road, set pieces keep off plots and
## roads, the roads are walkable, and the hero's way between any two places goes round water and cliffs.
func _land_check() -> void:
	var L: LevelMain = LevelMain.I
	var T := L.terrain
	var bad: Array = []
	for i in L.plots.size():
		var p: Vector2 = L.plots[i]
		var lo := 1e9
		var hi := -1e9
		for a in 12:
			for r in [0.0, 0.8, 1.6]:
				var h := T.height_at(p.x + cos(a * TAU / 12.0) * r, p.y + sin(a * TAU / 12.0) * r)
				lo = minf(lo, h)
				hi = maxf(hi, h)
		if hi - lo > 0.3 or hi > 0.6:
			bad.append("plot %d %s not flat (%.2f..%.2f)" % [i, p, lo, hi])
		if T.shore_dist(p.x, p.y) < 1.7:
			bad.append("plot %d %s %.1f m from water" % [i, p, T.shore_dist(p.x, p.y)])
		var pd := T.path_dist(p.x, p.y)
		if pd < 2.7 or pd > 6.0:
			bad.append("plot %d %s %.1f m from the road" % [i, p, pd])
		if L.plot_runes[i] != "" and not DB.RUNES.has(L.plot_runes[i]):
			bad.append("plot %d unknown rune %s" % [i, L.plot_runes[i]])
		for j in i:
			if p.distance_to(L.plots[j]) < 3.4:
				bad.append("plots %d and %d only %.1f m apart" % [j, i, p.distance_to(L.plots[j])])
	if T.land:
		for pr: Array in T.land.d.get("props", []):
			var at := Vector2(pr[1], pr[2])
			var need := 1.0 if not pr[0] in ["house", "fountain", "fortress"] else 2.4
			for i in L.plots.size():
				if at.distance_to(L.plots[i]) < need + 1.4:
					bad.append("%s at %s on plot %d" % [pr[0], at, i])
			if T.path_dist(at.x, at.y) < need + 1.5:
				bad.append("%s at %s on the road" % [pr[0], at])
	for lp: LanePath in L.paths:
		var d := 1.0
		while d < lp.length - 1.0:
			var q := lp.sample(d)
			if T.impassable(q.x, q.y):
				bad.append("road blocked at %s" % q)
			elif absf(T.walk_height(q.x, q.y) - T.walk_height(lp.sample(d + 0.5).x, lp.sample(d + 0.5).y)) > 0.45:
				bad.append("step in the road at %s" % q)
			d += 0.5
	# ways between places all over the map
	var b: Rect2 = L.cam_rig.bounds
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var spots: Array = [Vector2(L.hero.spawn_point.x, L.hero.spawn_point.z)]
	while spots.size() < 26:
		var q := Vector2(rng.randf_range(b.position.x, b.end.x), rng.randf_range(b.position.y, b.end.y))
		if not T.impassable(q.x, q.y):
			spots.append(q)
	var ways := 0
	var bent := 0
	var lost := 0
	for i in spots.size():
		for j in range(i + 1, spots.size()):
			var way := T.route(spots[i], spots[j])
			ways += 1
			bent += int(way.size() > 1)
			if way[way.size() - 1].distance_to(spots[j]) > 2.0:
				lost += 1
				continue
			var at: Vector2 = spots[i]
			var wet := 0
			for w in way:
				var n := ceili(at.distance_to(w) / 0.25)
				for k in n:
					var q2 := at.lerp(w, float(k) / n)
					wet += int(T.impassable(q2.x, q2.y))
				at = w
			if wet > 6:
				bad.append("way %s -> %s through water or a cliff (%d steps)" % [spots[i], spots[j], wet])
	if lost > ways / 10:
		bad.append("%d of %d ways do not arrive" % [lost, ways])
	print("LANDCHECK level %d %s: plots %d, ways %d (%d bent, %d closed off) %s" % [L.level_idx, L.def["id"], L.plots.size(), ways, bent, lost, "ok" if bad.is_empty() else "BAD"])
	for m in bad:
		print("LANDCHECK   ", m)
	get_tree().quit(0 if bad.is_empty() else 1)

# ---------------------------------------------------------------- herocheck (spawn spot is clear)

## herocheck=1: what overlaps the hero where it appears: build plots, set pieces, props,
## landmarks, the river. Prints one line per overlap and HEROCHECK <level> clear|N overlaps.
func _hero_check() -> void:
	var L: LevelMain = LevelMain.I
	var hp: Vector3 = L.hero.spawn_point
	var foot := 0.7
	var hits: Array = []
	for pl in L.plots:
		var d := (pl as Vector2).distance_to(Vector2(hp.x, hp.z))
		if d < 2.0 + foot:
			hits.append("plot at %.1f m" % d)
	for k in L.terrain.keepout:
		var d2 := Vector2(k.x, k.y).distance_to(Vector2(hp.x, hp.z))
		if d2 < 0.05:
			continue  # the hero's own clearing
		if d2 < k.z:
			hits.append("keep-out area (r %.1f) at %.1f m" % [k.z, d2])
	if L.terrain.in_water(hp.x, hp.z):
		hits.append("river")
	var box := AABB(hp - Vector3(foot, -0.05, foot), Vector3(foot * 2.0, 1.9, foot * 2.0))
	var skip := {L.terrain: true, L.hero: true}
	for g in L.get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if not gi.visible or not gi.is_visible_in_tree():
			continue
		var under_skip := false
		var n: Node = gi
		while n:
			if skip.has(n):
				under_skip = true
				break
			n = n.get_parent()
		if under_skip and not (gi is MultiMeshInstance3D):
			continue
		if gi is MultiMeshInstance3D:
			continue  # props: checked from the scatter's own transforms below (headless runs keep no instance data)
		elif gi is MeshInstance3D:
			var mi := gi as MeshInstance3D
			if mi.mesh == null:
				continue
			var a: AABB = mi.global_transform * mi.mesh.get_aabb()
			if a.size.y < 0.35 or a.size.x > 30.0:
				continue
			if a.intersects(box):
				hits.append("mesh %s at %s" % [mi.get_path(), a.get_center()])
	for pname in L.terrain.decor_xf:
		var m := Assets.mesh(pname)
		if m == null:
			continue
		var ma := m.get_aabb()
		if ma.size.y < 0.35:
			continue
		for xf: Transform3D in L.terrain.decor_xf[pname]:
			var wa: AABB = xf * ma
			if wa.intersects(box):
				hits.append("prop %s at (%.1f, %.1f)" % [pname, xf.origin.x, xf.origin.z])
	var pm := Assets.mesh("plot")
	if pm:
		print("HEROCHECK   (plot ring half-width %.2f)" % (pm.get_aabb().size.x * 0.5))
	for h in hits:
		print("HEROCHECK   %s" % h)
	print("HEROCHECK level %d %s at (%.1f, %.1f) %s" % [L.level_idx, L.def["id"], hp.x, hp.z, "clear" if hits.is_empty() else "%d overlaps" % hits.size()])
	get_tree().quit()

## newlog=2: name the node behind every engine shader made after the warm-up. A StandardMaterial3D
## shares its shader with the others that have the same features, and the shader is freed with the
## last of them: made again in battle, it compiles again (tools/perf/shader_compiles.sh counts it).
func _watch_materials() -> void:
	var known := {}
	for n in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		for m in ShaderWarmup.materials_of(n):
			known[ShaderWarmup.shader_key(m)] = true
	for key in ShaderWarmup.kept:
		known[key] = true
	get_tree().node_added.connect(func(n: Node) -> void:
		if not n is GeometryInstance3D:
			return
		await get_tree().process_frame
		if not is_instance_valid(n):
			return
		for m in ShaderWarmup.materials_of(n):
			if not known.has(ShaderWarmup.shader_key(m)):
				known[ShaderWarmup.shader_key(m)] = true
				print("NEWMAT t=%.1f %s (%s)" % [t, n.get_path() if n.is_inside_tree() else n.name, m.resource_path]))
