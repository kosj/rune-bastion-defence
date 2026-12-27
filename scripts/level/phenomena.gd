class_name Phenomena
extends Node
## The phenomenon of a region (DB.PHENOMENA): the river floods its bridges, a blizzard closes the
## pass, the mountain spits lava. It comes with every third wave, foretold on the HUD waves ahead
## and counted down when that wave is called, so towers, soldiers and the hero can be placed for it.
##
## Everything it changes is asked for here by the towers (range_k, rate_k, dmg_k) and the enemies
## (speed_k), and falls back to 1 when it ends.

const EVERY := 3
const WARN := 8.0

var L: LevelMain
var d := {}
var id := ""
var phase := ""        # "", "warn", "on"
var t := 0.0
var runs := 0          # how often it came (tests, tuning)
var _tick := 0.0
var _n := 0
var _weather: Array = []
var _look := {}        # light and fog as they were
var _tw: Tween
var _sea := -1

func setup(level: LevelMain) -> void:
	L = level
	d = DB.PHENOMENA.get(L.def["id"], {})
	id = d.get("id", "")
	if L.terrain.land:
		for i in L.terrain.land.waters.size():
			if L.terrain.land.waters[i]["kind"] == "sea":
				_sea = i

## Waves until the next visit: 0 = with the wave being fought, -1 = none left.
func waves_ahead() -> int:
	if id == "":
		return -1
	var cur := maxi(L.wave_idx + 1, 0)
	if phase != "":
		return 0
	var n := (cur / EVERY + 1) * EVERY
	return n - cur if Game.endless or n <= L.waves.size() else -1

func on_wave(n: int) -> void:
	if id == "" or n % EVERY != 0:
		return
	if phase == "on":
		_end()
	phase = "warn"
	t = WARN
	var key := "phen_" + id
	if not Game.testing and int(Game.stats.get(key, 0)) == 0:
		# the first visit explains itself; later the card under the top bar is enough
		Game.stat(key)
		L.hud.toast(d["name"], d["desc"], d["icon"], 8.0)

func active(what: String) -> bool:
	return phase == "on" and id == what

# ---------------------------------------------------------------- what it changes

func range_k(tw: Tower) -> float:
	if phase != "on":
		return 1.0
	match id:
		"blizzard":
			return 0.85 if tw.type != "barracks" else 1.0
		"dark":
			if tw.type != "barracks" and not lit(tw.global_position):
				return 0.75
	return 1.0

## In the dark the hero carries the light: towers near them see as far as ever.
func lit(p: Vector3) -> bool:
	return L.hero != null and L.hero.alive and Vector2(L.hero.global_position.x - p.x, L.hero.global_position.z - p.z).length() < HERO_LIGHT

const HERO_LIGHT := 8.0

func rate_k(tw: Tower) -> float:
	return 1.25 if tw.type == "artillery" and active("spray") else 1.0

func dmg_k(tw: Tower) -> float:
	return 1.3 if tw.type == "mage" and active("moon") else 1.0

func speed_k(e: Enemy) -> float:
	if phase != "on":
		return 1.0
	match id:
		"blizzard":
			return 0.88 if e.flying else 0.78
		"flood":
			if not e.flying and L.terrain.shore_dist(e.position.x, e.position.z) < 0.3:
				return 0.5
		"moon":
			return 1.25 if e.type in ["wolf", "bat"] else 1.0
	return 1.0

## Temple: whoever falls while the dead are about gets up again as a skeleton.
func on_kill(e: Enemy) -> void:
	if not active("haunt") or e.flying or e.boss or e.type in LevelMain.UNDEAD or _n >= 6:
		return
	_n += 1
	var lp := e.path
	var at := e.dist
	var lane := e.lane
	var p := e.global_position
	L.fx.rune_circle(p + Vector3(0, 0.08, 0), Color(0.5, 1.0, 0.7), 1.6, 1.0)
	get_tree().create_timer(1.0, false).timeout.connect(func() -> void:
		if not is_instance_valid(L) or not L.is_inside_tree() or L.state != "playing":
			return
		var s := L.spawn_enemy_at("skeleton", lp, maxf(at - 0.5, 0.5))
		s.lane = lane
		L.fx.soul(s.aim_point(), Color(0.6, 1.0, 0.75)))

# ---------------------------------------------------------------- its course

func _process(delta: float) -> void:
	if delta <= 0.0 or phase == "" or L.state != "playing":
		return
	t -= delta
	if phase == "warn":
		if t <= 0.0:
			_begin()
		return
	_tick -= delta
	if _tick <= 0.0:
		_pulse()
	if t <= 0.0:
		_end()

func _begin() -> void:
	phase = "on"
	runs += 1
	t = float(d["time"])
	_tick = 0.0
	_n = 0
	L.hud.show_banner(d["name"], d["short"], d["color"])
	Audio.play(d.get("sound", "horn"), -2.0, 0.05)
	_look = {"sun": L._sun.light_energy, "amb": L._env.ambient_light_energy, "fog": L._env.fog_density, "exp": L._env.tonemap_exposure}
	_weather = weather(L.fx, id, false)
	match id:
		"flood":
			_water(0.34)
			for b: Vector3 in L.bridges:
				_weather.append(L.fx.spray(b + Vector3(0, 0.1, 0), 5.0, Color(0.92, 0.97, 1.0)))
			L.cam_rig.shake(0.3)
		"blizzard":
			_shade(0.8, 1.05, 0.0075, 0.94)
		"moon":
			_shade(1.75, 1.2, _look["fog"], 1.08)
		"spray":
			_shade(0.95, 1.1, _look["fog"] * 1.7, 1.0)
		"haunt":
			_shade(0.7, 0.95, _look["fog"] * 1.9, 0.96)
		"lava":
			_shade(0.85, 1.1, _look["fog"], 1.06)
			L.cam_rig.shake(0.5)
		"dark":
			_shade(0.42, 0.62, _look["fog"] * 1.8, 0.86)
		"rocks":
			L.cam_rig.shake(0.5)
		"bell":
			_guard()

func _end() -> void:
	phase = ""
	for w in _weather:
		if is_instance_valid(w):
			var p := w as CPUParticles3D
			p.emitting = false
			p.create_tween().tween_callback(p.queue_free).set_delay(p.lifetime)
	_weather.clear()
	if id == "flood":
		_water(0.0)
	if _lamp:
		var lamp := _lamp
		_lamp = null
		var tw := lamp.create_tween()
		tw.tween_property(lamp, "light_energy", 0.0, 1.2)
		tw.tween_callback(lamp.queue_free)
	if not _look.is_empty():
		_fade(_look["sun"], _look["amb"], _look["fog"], _look["exp"])

var _lamp: OmniLight3D      # the light the hero carries in the dark

func _pulse() -> void:
	_tick = 0.5
	match id:
		"moon":
			for e: Enemy in L.enemies:
				if e.alive and e.d.get("stealth", false):
					e.reveal_t = maxf(e.reveal_t, 1.0)
		"spray":
			for s: Soldier in L.soldiers:
				if s.alive and s.hp < s.max_hp:
					s.hp = minf(s.max_hp, s.hp + s.max_hp * 0.03)
					if randf() < 0.3:
						L.fx.heal(s.aim_point())
		"dark":
			if _lamp == null and L.hero:
				_lamp = OmniLight3D.new()
				_lamp.light_color = Color(1.0, 0.8, 0.5)
				_lamp.light_energy = 0.0
				_lamp.omni_range = HERO_LIGHT * 1.25
				_lamp.omni_attenuation = 0.7
				_lamp.light_specular = 0.2
				L.hero.add_child(_lamp)
				_lamp.position = Vector3(0, 3.4, 0)
				_lamp.create_tween().tween_property(_lamp, "light_energy", 5.0, 1.2)
		"rocks":
			_tick = 1.5
			var e := _mark()
			if e:
				var at := _ahead(e, 1.4)
				L.fx.telegraph(at, 2.2, 1.3, Color(1.0, 0.6, 0.25))
				_boulder(at)
		"lava":
			_tick = 2.2
			var e := _mark()
			if e and not L.terrain.land.waters.is_empty():
				_lava_bomb(_ahead(e, 1.7))
		"ships":
			_tick = 5.0
			if t > 3.0:
				_broadside()

## An enemy on the ground to aim near: any but the last few metres of the road.
func _mark() -> Enemy:
	var all: Array = L.enemies.filter(func(e: Enemy) -> bool: return e.alive and not e.flying and e.dist > 3.0 and e.dist < e.path.length - 6.0)
	return all.pick_random() if not all.is_empty() else null

func _ahead(e: Enemy, s: float) -> Vector3:
	var q := e.path.sample(clampf(e.dist + (0.0 if e.engaged else e.speed * s) + randf_range(-1.0, 1.0), 1.0, e.path.length - 4.0))
	return Vector3(q.x, L.terrain.walk_height(q.x, q.y), q.y)

## Damage to everyone standing there, friend and foe.
func _strike(at: Vector3, r: float, dmg: float, dtype: String, stun: float, own: float) -> void:
	for e: Enemy in L.enemies.duplicate():
		if e.alive and not e.flying and e.global_position.distance_to(at) < r:
			e.damage(dmg * L.hp_mult, dtype, true, 0.4)
			if e.alive and stun > 0.0:
				e.stun(stun)
	for s: Soldier in L.soldiers.duplicate():
		if s.alive and s.global_position.distance_to(at) < r * 0.85:
			s.take_damage(s.max_hp * own * (0.4 if s.is_hero else 1.0))

func _boulder(at: Vector3) -> void:
	var rock := Assets.instance("rocks_v")
	rock.scale = Vector3.ONE * randf_range(0.85, 1.15)
	L.world.add_child(rock)
	rock.global_position = at + Vector3(randf_range(-3.0, 3.0), 13.0, -5.0)
	rock.visible = false
	var tw := rock.create_tween()
	tw.tween_interval(0.65)
	tw.tween_callback(func() -> void: rock.visible = true)
	tw.tween_property(rock, "global_position", at + Vector3(0, 0.35, 0), 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(rock, "rotation:x", TAU * 0.9, 0.65)
	tw.tween_callback(func() -> void:
		L.fx.explosion(at, 0.7)
		L.fx.dust(at, 1.4)
		L.cam_rig.shake(0.3)
		Audio.play("boom", -5.0, 0.12, 2)
		_strike(at, 2.4, 70.0, "physical", 1.0, 0.45))
	tw.tween_interval(0.5)
	tw.tween_property(rock, "scale", Vector3.ONE * 0.01, 0.4)
	tw.tween_callback(rock.queue_free)

## A glowing bomb out of the nearest lava lake; the road burns where it lands.
func _lava_bomb(at: Vector3) -> void:
	var from := at + Vector3(0, 0, -20)
	var bd := INF
	for w: Dictionary in L.terrain.land.waters:
		for s: Array in w["s"]:
			if s[0] == "c":
				var c := Vector3(s[1], w["y"], s[2])
				if c.distance_to(at) < bd:
					bd = c.distance_to(at)
					from = c
	L.fx.telegraph(at, 2.0, 1.6, Color(1.0, 0.4, 0.12))
	var sh := Assets.instance_glow("p_bomb", 1.2, Color(1.0, 0.45, 0.15))
	sh.scale = Vector3.ONE * 1.5
	L.world.add_child(sh)
	sh.global_position = from
	var tail := L.fx.trail(sh, Color(1.0, 0.5, 0.15), 0.6, true)
	L.fx.spray(from, 1.6, Color(1.0, 0.5, 0.15), true).one_shot = true
	Audio.play("meteor_cast", -8.0, 0.1, 2)
	var h := 7.0 + from.distance_to(at) * 0.2
	var fly := func(k: float) -> void:
		sh.global_position = from.lerp(at, k) + Vector3(0, sin(k * PI) * h, 0)
	var tw := sh.create_tween()
	tw.tween_method(fly, 0.0, 1.0, 1.6)
	tw.tween_callback(func() -> void:
		L.fx.detach_trail(tail)
		sh.queue_free()
		L.fx.explosion(at, 0.8)
		L.cam_rig.shake(0.25)
		Audio.play("boom", -5.0, 0.12, 2)
		_strike(at, 2.2, 45.0, "magic", 0.0, 0.3)
		L.fx.fire_patch(at, 2.0, 16.0 * L.hp_mult))

## The raiders' ships fire on the two towers nearest the sea; a hit crew is out for a while.
func _broadside() -> void:
	if _sea < 0:
		return
	var near: Array = []
	for i in L.towers:
		var tw: Tower = L.towers[i]
		if tw.type == "barracks" or tw.jam_t > 0.0:
			continue
		var sd := L.terrain.land.water_dist(_sea, tw.position.x, tw.position.z, 99.0)
		if sd < SHIP_REACH:
			near.append([sd, tw])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in mini(2, near.size()):
		var tw: Tower = near[k][1]
		var at := tw.global_position
		var from := Vector3(clampf(at.x + (3.0 if k == 0 else -5.0), -16.0, 26.0), 1.4, 20.0)
		for sh: Node3D in L.get_tree().get_nodes_in_group("raid_ship"):
			if sh.global_position.distance_to(at) < from.distance_to(at):
				from = sh.global_position + Vector3(0, 1.4, 0)
		L.fx.telegraph(at, 2.2, 1.5, Color(1.0, 0.35, 0.25))
		L.fx.muzzle_flash(from, (at - from).normalized())
		L.fx.smoke(from, 1.4)
		Audio.play("cannon", -4.0, 0.1, 2)
		var ball := Assets.instance("p_bomb")
		ball.scale = Vector3.ONE * 1.3
		L.world.add_child(ball)
		ball.global_position = from
		var tail := L.fx.trail(ball, Color(0.5, 0.5, 0.5), 0.5, true)
		var fly := func(q: float) -> void:
			ball.global_position = from.lerp(at + Vector3(0, 1.6, 0), q) + Vector3(0, sin(q * PI) * 7.0, 0)
		var tid := tw.get_instance_id()  # the tower may be sold before the shot lands
		var an := ball.create_tween()
		an.tween_method(fly, 0.0, 1.0, 1.5)
		an.tween_callback(func() -> void:
			L.fx.detach_trail(tail)
			ball.queue_free()
			L.fx.explosion(at + Vector3(0, 1.8, 0), 0.8)
			L.cam_rig.shake(0.25)
			Audio.play("boom", -4.0, 0.12, 2)
			var hit := instance_from_id(tid) as Tower
			if hit and not hit.is_queued_for_deletion():
				hit.jam(5.0))

const SHIP_REACH := 12.0

## The capital's bell calls the garrison out of the gate.
func _guard() -> void:
	var lp: LanePath = L.paths[0]
	var n := 4
	for i in n:
		var s := Soldier.new()
		L.world.add_child(s)
		s.setup_unit("footman", 1.8, Color(1.0, 0.92, 0.72), CharacterModel.FOOTMAN_ARMS)
		s.set_stats(150.0, [9, 14], 0.35, 1.0)
		s.hp = s.max_hp
		s.lifetime = float(d["time"])
		var post := lp.sample(lp.length - 15.0)
		s.rally = Vector3(post.x, L.terrain.walk_height(post.x, post.y), post.y)
		s.slot = Vector3((i % 2) * 1.3 - 0.65, 0, (i / 2) * 1.3 - 0.65)
		var gate := lp.sample(lp.length - 5.0 + (i % 2) * 0.8)
		s.global_position = Vector3(gate.x, L.terrain.walk_height(gate.x, gate.y), gate.y + (i / 2) * 0.9)
		L.soldiers.append(s)
		L.fx.magic_burst(s.aim_point(), Color(1.0, 0.85, 0.5), 0.8)
	Audio.play("reinforce", -2.0)

# ---------------------------------------------------------------- its look

func _water(up: float) -> void:
	for w: Dictionary in L.terrain.land.waters:
		if w.has("node") and w["kind"] == "river" and float(w["y"]) < 1.0:
			var n: Node3D = w["node"]
			n.create_tween().tween_property(n, "position:y", up, 1.8).set_trans(Tween.TRANS_SINE)

func _shade(sun: float, amb: float, fog: float, exposure: float) -> void:
	_fade(_look["sun"] * sun, _look["amb"] * amb, fog, _look["exp"] * exposure)

func _fade(sun: float, amb: float, fog: float, exposure: float) -> void:
	if _tw:
		_tw.kill()
	_tw = create_tween().set_parallel(true)
	_tw.tween_property(L._sun, "light_energy", sun, 1.6)
	_tw.tween_property(L._env, "ambient_light_energy", amb, 1.6)
	_tw.tween_property(L._env, "fog_density", fog, 1.6)
	_tw.tween_property(L._env, "tonemap_exposure", exposure, 1.6)

## The particles of a phenomenon. Also drawn once behind the loading screen (ShaderWarmup).
static func weather(fx: FX, what: String, warm: bool) -> Array:
	var kinds: Array = {"blizzard": ["gale", "haze"], "spray": ["mist"], "haunt": ["wisps", "mist"], "dark": ["gloom"], "moon": ["moonlight"], "lava": ["embers"]}.get(what, [])
	var out: Array = []
	for k: String in kinds:
		out.append(fx.weather(k, warm))
	return out
