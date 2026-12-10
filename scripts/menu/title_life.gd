class_name TitleLife
extends Node3D
## The title diorama at work, so the screen never stands still:
##  - every so often a few goblins charge in from the right. Each one runs at a defender (the hero
##    always takes one, footmen the rest), who turns to meet it; they trade blows - the goblin
##    swings and is blocked, the defender cuts back and the goblin reels - until it falls
##  - the towers shoot at the goblins while they are still running in (they wound, the melee kills)
##  - when the last one falls the defenders turn back to the camera and cheer
##  - flocks of birds cross the sky behind the castle
## Cosmetic only. Nothing spawns while the 3D view is switched off (the world map covers it).

const START := Vector3(15.5, 0, -0.2)    # off the right edge
const WAY := Vector3(8.6, 0, 0.8)        # between the barracks and the mage tower
const RAID_GAP := Vector2(4.0, 7.0)      # seconds between two raids
# Who fights, by defender index (0 the hero, 1-3 the footmen left to right): where his goblin
# stops (from his post: in front of him and to the right, so the pair faces the camera and no
# other pair or the title's buttons hide it) and the last turn of its run in (from the spot).
# The middle footman stands right behind the hero, so he only cheers.
const FIGHTS := {
	0: [Vector3(0.75, 0, 1.1), Vector3(2.2, 0, 0.2)],
	3: [Vector3(1.0, 0, 0.6), Vector3(2.0, 0, -1.3)],
	1: [Vector3(0.8, 0, 0.7), Vector3(2.0, 0, -1.3)],
}
const RUN_SPEED := 2.2
# The run clip's stride for that speed (the battle's rule: speed / model scale x 1.7). It played at
# 1.15 while the goblin moved 2.6 m/s, three times its stride: the feet skated along the path.
const RUN_ANIM := RUN_SPEED / 1.4 * 1.7
const CORNER := 7.0         # 1/s: a goblin follows its path a little behind, round the corners
# A defender turns on a damped spring toward where he wants to face (_steer): it starts gently and
# settles softly, capped at TURN_MAX. The head and chest lead (IdleLife.turn_lead) and the feet
# step round under him (IdleLife.step_turns). Turned straight at the goblin at up to 180 deg/s,
# he swung round in a quarter of a second, head, shoulders, hips and sword as one block.
const TURN_W := 4.5
const TURN_MAX := 2.0       # rad/s
# (the blows land at CharacterModel.attack_impact(), as in battle)
# How an exchange flows. Every attack clip stands still in its first pose for 0.43 s before it
# moves: played from the start, each blow began with a frozen stance (the goblin froze where it
# stopped running, the defender froze before every cut). Swings start just short of the motion.
const LEAD := 0.06          # seconds of the held start kept, for the blend to ease out of
const ARRIVE := 0.45        # metres short of its spot where a goblin's swing starts (it closes in mid-swing)
const SWING_SPEED := 1.4    # the goblin's blow
const CUT_SPEED := 1.7      # the defender's
const REEL_SPEED := 1.5
const REEL_PART := 0.5      # of the hit clip played before the goblin's next swing takes over
# Weight in the blows: a damped spring (critically, angular rate W) pulls each fighter back to
# his place, and every blow kicks it (m/s): the goblin bounces off the shield, staggers back
# from a cut and is thrown back as it falls; the defender gives a little as he blocks.
const GOB_W := 3.7          # (at the arrival it closes the last ARRIVE metres at running speed)
const DEF_W := 6.0
const KICK_BLOCK := 1.0
const KICK_BRACE := 1.2
const KICK_REEL := 3.2
const KICK_DEATH := 3.0
# ...and leans them back about the feet (angular springs, rad/s): a reel, a bounce off the shield,
# the defender's give as he blocks
const LEAN_W := 8.0
const LEAN_REEL := 3.6
const LEAN_BLOCK := 1.1
const LEAN_BRACE := 1.5
# A blocked blow still jolts the defender: a moment of his hit clip (its flinch, from BRACE_FROM)
# before he cuts back, while the goblin's swing plays out slower (RECOVER_SPEED). Without it the
# goblin struck a statue, and the counter came from nowhere.
const BRACE_FROM := 0.3
const BRACE_SPEED := 1.4
const BRACE_T := 0.28
const RECOVER_SPEED := 0.8
const CUT_FOLLOW := 0.12    # seconds of the follow-through after a cut lands
const SETTLE_BLEND := 0.45  # from there back into the stance
const FLASH := 0.2          # hit flash strength (CharacterModel.hit_flash)
const BOLT_COL := Color(0.72, 0.45, 1.0)
const BOLT_HEAD := Color(0.8, 0.6, 1.0, 0.9)
const STEEL := Color(0.85, 0.92, 1.0)    # a blow caught on a shield or a blade
const EMBER := Color(1.0, 0.62, 0.25)    # the hero's cuts
# (the title's FX keeps the particles' written size: FX.keep_scale)
# under the ground island, on the camera's side of its far rim: drawn (so compiled) but hidden
# behind the island's top, from every pose the title camera takes
const HIDE_AT := Vector3(1.0, -3.2, -10.0)

var fx: FX
var pool: Array[CharacterModel] = []      # goblins, built hidden by the menu
var defenders: Array[CharacterModel] = [] # the hero first, then the footmen
var archers: Array[CharacterModel] = []   # the archer tower's two units
var archer_from: Array[Vector3] = []
var mage: CharacterModel
var mage_from := Vector3.ZERO

var armed := false        # set by the menu once the whole diorama is built
var _next := 5.0      # (after the hero's salute at the end of the entrance)
var _warmed := false
var _cheered := false
var _raid: Array = []     # one dictionary per goblin (see _start_raid)
var _shots: Array = []    # [{node, from, raider, to, t, dur, arc, kind}]
var _mage_cd := 0.6
var _arch_cd := 0.0
var _arch_i := 0
var _unit_t := {}         # tower unit -> seconds until it goes back to idle
var _cheer_t := -1.0
var _bird_next := 5.0
var _flocks: Array = []
static var _bolt_mesh: SphereMesh
static var _bolt_mat: StandardMaterial3D

## Everything the raid draws, drawn once out of sight so its programs are compiled before the first
## raid (the web has no shader cache: a first arrow would otherwise stutter). Runs the first time
## the diorama is on screen (the world map may cover it when it is built).
func _warm() -> void:
	for m in pool:
		m.visible = true
		m.position = HIDE_AT
		m.play("run")
	pool[0].hit_flash()
	var a := Assets.instance("p_arrow")
	a.position = HIDE_AT
	add_child(a)
	var b := _bolt_node(HIDE_AT)
	var tr := _bolt_trail(b)
	var bird := AmbientLife.probe("bird", HIDE_AT)
	add_child(bird)
	fx.magic_burst(HIDE_AT, BOLT_COL, 0.8)
	fx.hit_spark(HIDE_AT, STEEL, 0.6)
	fx.dust(HIDE_AT, 0.5)
	for i in 3:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	fx.detach_trail(tr)
	a.queue_free()
	b.queue_free()
	bird.queue_free()
	for m in pool:
		m.visible = false

func _process(delta: float) -> void:
	var shown := not get_viewport().disable_3d
	if not _warmed:
		if shown and armed:
			_warmed = true
			_warm()
		return
	_next -= delta
	if _next <= 0.0 and _raid.is_empty() and shown:
		_start_raid()
	_run_raid(delta)
	_steer(delta)
	_fire(delta)
	_move_shots(delta)
	for u in _unit_t.keys():
		_unit_t[u] -= delta
		if _unit_t[u] <= 0.0:
			_unit_t.erase(u)
			if is_instance_valid(u):
				(u as CharacterModel).play("idle", 1.0, 0.25)
				_turn(u, float(u.get_meta("yaw0", 0.0)), 0.5)
	if _cheer_t >= 0.0:
		_cheer_t -= delta
		if _cheer_t < 0.0:
			for c in defenders:
				if is_instance_valid(c):
					c.play("idle", 1.0, 0.4)
	_bird_next -= delta
	if _bird_next <= 0.0 and shown:
		_bird_next = randf_range(11.0, 19.0)
		_spawn_flock()
	_move_flocks(delta)

# ---------------------------------------------------------------- the raid

## Two or three goblins, one per defender: the hero always gets one (and the first), the footmen
## are picked at random. Each runs its own path to the spot beside its defender.
func _start_raid() -> void:
	# the right footman's goblin first (its run is the shortest), the hero's, now and then a third
	# for the left footman
	var who: Array = [3, 0]
	if randf() < 0.4:
		who.append(1)
	var gob := pool.duplicate()
	gob.shuffle()
	_cheered = false
	for i in who.size():
		var di: int = who[i]
		if di >= defenders.size():
			continue
		var dm: CharacterModel = defenders[di]
		if not dm.has_meta("post"):
			dm.set_meta("post", dm.global_position)
			dm.set_meta("yaw0", dm.global_rotation.y)
		var post: Vector3 = dm.get_meta("post")
		var f: Array = FIGHTS[di]
		var spot := post + (f[0] as Vector3)
		var path: Array = [START + Vector3(0, 0, randf_range(-0.8, 0.8)), WAY + Vector3(0, 0, randf_range(-0.4, 0.4)), spot + (f[1] as Vector3), spot]
		var r := {
			"m": gob[i], "def": dm, "hero": di == 0, "path": path, "d": 0.0, "vel": Vector3.ZERO,
			"state": "wait", "wait": 0.2 + i * randf_range(1.1, 1.5),
			"hp": 3 if di == 0 else 2, "ft": 0.0, "beat": "", "bt": 0.0,
			"dead_t": -1.0, "home_t": -1.0, "spot": spot, "post": post,
			"x": Vector3.ZERO, "v": Vector3.ZERO, "dx": Vector3.ZERO, "dv": Vector3.ZERO,
			"gl": 0.0, "glv": 0.0, "dl": 0.0, "dlv": 0.0,
		}
		_raid.append(r)

func fighting() -> bool:
	for r in _raid:
		if r["state"] == "fight" or (r["state"] == "run" and float(r["d"]) > 4.0):
			return true
	return false

func _path_len(path: Array) -> float:
	var L := 0.0
	for i in path.size() - 1:
		L += (path[i] as Vector3).distance_to(path[i + 1])
	return L

## The point `d` along the path, and the direction there.
func _along(path: Array, d: float) -> Array:
	for i in path.size() - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		var seg := a.distance_to(b)
		if d <= seg or i == path.size() - 2:
			var k := clampf(d / maxf(seg, 0.001), 0.0, 1.0)
			return [a.lerp(b, k), (b - a).normalized()]
		d -= seg
	return [path[-1], Vector3.LEFT]

func _face(m: Node3D, at: Vector3) -> float:
	var dd := at - m.global_position
	return atan2(dd.x, dd.z)

func _run_raid(delta: float) -> void:
	if _raid.is_empty():
		return
	var settled := true
	for r in _raid:
		var m: CharacterModel = r["m"]
		var dm: CharacterModel = r["def"]
		match r["state"]:
			"wait":
				settled = false
				r["wait"] = float(r["wait"]) - delta
				if float(r["wait"]) <= 0.0:
					r["state"] = "run"
					m.visible = true
					m.position.y = 0.0
					m.play("run", RUN_ANIM, 0.0, true)
					var p0: Array = _along(r["path"], 0.0)
					m.global_position = p0[0]
					m.rotation.y = atan2((p0[1] as Vector3).x, (p0[1] as Vector3).z)
			"run":
				settled = false
				r["d"] = float(r["d"]) + RUN_SPEED * delta
				var L := _path_len(r["path"])
				var at: Array = _along(r["path"], minf(float(r["d"]), L))
				# it chases its point on the path a little behind and faces the way it moves: round
				# the corners, where it used to snap to the new heading in one frame
				var was := m.global_position
				var to: Vector3 = at[0]
				var now := was.lerp(to, 1.0 - exp(-CORNER * delta))
				m.global_position = now
				if delta > 0.0:
					r["vel"] = (now - was) / delta
				var vel: Vector3 = r["vel"]
				if vel.length_squared() > 0.04:
					m.rotation.y = lerp_angle(m.rotation.y, atan2(vel.x, vel.z), clampf(delta * 12.0, 0.0, 1.0))
				# the defender sees it coming and turns to meet it: once it is close (from further off
				# he stood side-on, staring for seconds at a goblin still off the screen)
				if m.global_position.distance_to(dm.global_position) < 3.5:
					_track(dm, m.global_position, delta)
				if float(r["d"]) >= L - ARRIVE and m.global_position.distance_to(r["spot"]) <= ARRIVE + 0.35:
					# into the fight without stopping: the swing starts in stride and the spring
					# carries it the last steps, slowing (no stop-then-swing)
					r["state"] = "fight"
					r["ft"] = 0.0
					r["x"] = m.global_position - (r["spot"] as Vector3)
					r["v"] = r["vel"]
					_beat(r, "swing", 0.22)
			"fight":
				settled = false
				_track(dm, m.global_position, delta)
				m.rotation.y = lerp_angle(m.rotation.y, _face(m, dm.global_position), clampf(delta * 10.0, 0.0, 1.0))
				_settle(r, delta)
				_fight(r, delta)
			"dead":
				_settle(r, delta)
				# fallen: lie still a moment, then sink into the ground
				r["dead_t"] = float(r["dead_t"]) + delta
				# (from the end of the clip it fell with)
				var t := float(r["dead_t"]) - float(r.get("death_len", 1.8)) - 0.6
				if t > 0.0:
					m.position.y = -t * 1.6
					if t > 0.9:
						m.visible = false
				# the defender stands a moment over it, then turns back to his post
				if float(r["home_t"]) >= 0.0:
					r["home_t"] = float(r["home_t"]) - delta
					if float(r["home_t"]) < 0.0:
						dm.set_meta("want_yaw", float(dm.get_meta("yaw0")))
						if dm.current != "idle":
							dm.play("idle", 1.0, 0.3)
				if m.visible or float(r["home_t"]) >= 0.0:
					settled = false
	var all_dead := _raid.all(func(x): return x["state"] == "dead")
	if all_dead and not _cheered:
		var home := _raid.all(func(x): return float(x["home_t"]) < 0.0)
		if home:
			_cheered = true
			_do_cheer()
	if settled and _cheered:
		for r in _raid:
			(r["m"] as CharacterModel).lean(0.0)
			(r["def"] as CharacterModel).lean(0.0)
		_raid.clear()
		_next = randf_range(RAID_GAP.x, RAID_GAP.y)

## A defender wants to face a point (he keeps his eyes on the goblin as it comes); _steer turns him.
func _track(dm: Node3D, at: Vector3, _delta: float) -> void:
	dm.set_meta("want_yaw", _face(dm, at))

## Turns the defenders toward where they want to face (see TURN_W).
func _steer(delta: float) -> void:
	var dt := minf(delta, 0.05)
	for dm in defenders:
		if not is_instance_valid(dm) or not dm.has_meta("want_yaw"):
			continue
		var y := dm.global_rotation.y
		var diff := wrapf(float(dm.get_meta("want_yaw")) - y, -PI, PI)
		var v := float(dm.get_meta("yaw_v", 0.0))
		v = clampf(v + (TURN_W * TURN_W * diff - 2.0 * TURN_W * v) * dt, -TURN_MAX, TURN_MAX)
		dm.set_meta("yaw_v", v)
		dm.global_rotation = Vector3(0, y + v * dt, 0)
		if dm.life:
			dm.life.turn_lead = diff - v * dt

## The fighters' places: the springs (see GOB_W), and the defender's cut played out back into his
## stance. (Only x and z: a fallen goblin sinks on its own.)
func _settle(r: Dictionary, delta: float) -> void:
	var dt := minf(delta, 0.05)
	var m: CharacterModel = r["m"]
	var dm: CharacterModel = r["def"]
	var x: Vector3 = r["x"]
	var v: Vector3 = r["v"]
	v += (-GOB_W * GOB_W * x - 2.0 * GOB_W * v) * dt
	x += v * dt
	r["x"] = x
	r["v"] = v
	var p: Vector3 = (r["spot"] as Vector3) + x
	m.global_position = Vector3(p.x, m.global_position.y, p.z)
	var dx: Vector3 = r["dx"]
	var dv: Vector3 = r["dv"]
	dv += (-DEF_W * DEF_W * dx - 2.0 * DEF_W * dv) * dt
	dx += dv * dt
	r["dx"] = dx
	r["dv"] = dv
	dm.global_position = (r["post"] as Vector3) + dx
	var gl := _lean_step(r, "gl", "glv", dt)
	var dl := _lean_step(r, "dl", "dlv", dt)
	m.lean(gl)
	dm.lean(dl)
	if r.has("cut_end"):
		r["cut_end"] = float(r["cut_end"]) - delta
		if float(r["cut_end"]) <= 0.0:
			r.erase("cut_end")
			dm.play("idle", 1.0, SETTLE_BLEND)

func _lean_step(r: Dictionary, k: String, kv: String, dt: float) -> float:
	var a := float(r[k])
	var av := float(r[kv])
	av += (-LEAN_W * LEAN_W * a - 2.0 * LEAN_W * av) * dt
	a += av * dt
	r[k] = a
	r[kv] = av
	return a

## Starts a swing just short of where the clip starts to move (see LEAD). Returns the seconds until
## the blow lands.
func _swing(c: CharacterModel, speed: float, blend: float) -> float:
	c.play("attack", speed, blend, true)
	var from := maxf(c.attack_hold() - LEAD, 0.0)
	if from > 0.0 and c.anim:
		c.anim.seek(from, true)
	return maxf(c.attack_impact() - from, 0.05) / speed

## One exchange, as beats: the goblin swings ("swing") and the blow is caught on the shield (or
## the hero's blade); the defender cuts back ("cut") and the goblin reels ("reel") or falls.
func _beat(r: Dictionary, b: String, blend: float) -> void:
	r["beat"] = b
	r["bt"] = 0.0
	r["struck"] = false
	var m: CharacterModel = r["m"]
	var dm: CharacterModel = r["def"]
	match b:
		"swing":
			r["hit_at"] = _swing(m, SWING_SPEED, blend)
		"cut":
			r["hit_at"] = _swing(dm, CUT_SPEED, blend)
		"reel":
			m.play("hit", REEL_SPEED, blend, true)

func _fight(r: Dictionary, delta: float) -> void:
	r["bt"] = float(r["bt"]) + delta
	var bt := float(r["bt"])
	var m: CharacterModel = r["m"]
	var dm: CharacterModel = r["def"]
	var to_m := (m.global_position - dm.global_position) * Vector3(1, 0, 1)
	to_m = to_m.normalized() if to_m.length_squared() > 0.0001 else Vector3.RIGHT
	match r["beat"]:
		"swing":
			var hit_at := float(r["hit_at"])
			if bt >= hit_at and not r["struck"]:
				# caught: the goblin bounces off, the defender gives and flinches (BRACE_FROM)
				r["struck"] = true
				fx.hit_spark(dm.global_position + to_m * 0.5 + Vector3(0, 1.1, 0), STEEL, 1.0)
				r["v"] = (r["v"] as Vector3) + to_m * KICK_BLOCK
				r["dv"] = (r["dv"] as Vector3) - to_m * KICK_BRACE
				r["glv"] = float(r["glv"]) + LEAN_BLOCK
				r["dlv"] = float(r["dlv"]) + LEAN_BRACE
				m.play("attack", RECOVER_SPEED)
				if dm.has("hit"):
					r.erase("cut_end")
					dm.play("hit", BRACE_SPEED, 0.08, true)
					dm.anim.seek(BRACE_FROM, true)
			if bt >= hit_at + BRACE_T:
				# the counter, out of the flinch; it lands as the goblin's swing plays out
				_beat(r, "cut", 0.15)
		"cut":
			var hit_at2 := float(r["hit_at"])
			if bt >= hit_at2 and not r["struck"]:
				r["struck"] = true
				var chest := m.global_position + Vector3(0, 0.75, 0)
				m.hit_flash(FLASH)
				if r["hero"]:
					fx.hit_spark(chest, EMBER, 1.4)
				else:
					fx.hit_spark(chest, Color(1, 0.95, 0.8), 1.0)
				r["hp"] = int(r["hp"]) - (2 if r["hero"] else 1)
				# the defender follows through, then eases back into his stance (_settle). Not at the
				# clip's end: its last 0.3 s raise the blade back overhead for the next swing, and
				# that read as a second, empty swing with a snap into the stance after it.
				r["cut_end"] = CUT_FOLLOW
				if int(r["hp"]) <= 0:
					r["v"] = (r["v"] as Vector3) + to_m * KICK_DEATH
					_die(r)
					return
				r["v"] = (r["v"] as Vector3) + to_m * KICK_REEL
				r["glv"] = float(r["glv"]) + LEAN_REEL
				_beat(r, "reel", 0.08)
		"reel":
			# it recovers into its next swing before the hit clip has played out
			if bt >= m.anim_length("hit") * REEL_PART / REEL_SPEED:
				_beat(r, "swing", 0.2)

func _die(r: Dictionary) -> void:
	var m: CharacterModel = r["m"]
	r["state"] = "dead"
	r["dead_t"] = 0.0
	r["home_t"] = 1.1
	# (only "death": the goblin's death2 ends half risen, and held on its last frame the fallen
	# goblin stood back up in front of the cheering hero)
	var clip := "death"
	m.play(clip, 1.0, 0.1, true)
	r["death_len"] = m.anim_length(clip)
	fx.dust(m.global_position, 0.6)

func _do_cheer() -> void:
	_cheer_t = 0.0
	for c in defenders:
		if is_instance_valid(c) and c.has("cheer"):
			c.play("cheer", randf_range(0.95, 1.1), 0.3, true)
			_cheer_t = maxf(_cheer_t, c.anim_length("cheer"))

## The goblin a tower shoots at: the front-most one still running in, inside the tower's reach.
## The towers wound and the melee finishes: a shot never takes the last point of health.
func _target(min_x: float, max_x: float) -> Dictionary:
	var best := {}
	for r in _raid:
		if r["state"] != "run" or float(r["d"]) < 0.5:
			continue
		var x := (r["m"] as CharacterModel).global_position.x
		if x < min_x or x > max_x:
			continue
		var incoming := 0
		for s in _shots:
			if s["raider"] == r:
				incoming += 1
		if incoming >= int(r["hp"]) - 1:
			continue
		if best.is_empty() or float(r["d"]) > float(best["d"]):
			best = r
	return best

# ---------------------------------------------------------------- the towers' shots

func _fire(delta: float) -> void:
	_mage_cd -= delta
	_arch_cd -= delta
	if _mage_cd <= 0.0 and mage:
		var r := _target(5.0, 12.5)
		if not r.is_empty():
			_mage_cd = 1.8
			_shoot("bolt", mage_from, r)
			_unit_attack(mage, _aim(r))
	if _arch_cd <= 0.0 and not archers.is_empty():
		var r2 := _target(5.0, 10.0)
		if not r2.is_empty():
			_arch_cd = 0.8
			_arch_i = (_arch_i + 1) % archers.size()
			_shoot("arrow", archer_from[_arch_i], r2)
			_unit_attack(archers[_arch_i], _aim(r2))

func _aim(r: Dictionary) -> Vector3:
	return (r["m"] as CharacterModel).global_position + Vector3(0, 0.8, 0)

## A tower's crew member turns to its target and looses; back to its post (and idle) after.
func _unit_attack(u: CharacterModel, at: Vector3) -> void:
	if not u.has_meta("yaw0"):
		u.set_meta("yaw0", u.global_rotation.y)
	_turn(u, _face(u, at), 0.3)
	if u.has("attack"):
		u.play("attack", 1.3, 0.05, true)
		_unit_t[u] = u.anim_length("attack") / 1.3 + 0.5

## Turns to a heading, eased. dur < 0: by the angle, at a walking turn (a defender going back to
## his post); the tower crews turn quicker, but not in one snap.
func _turn(u: Node3D, yaw: float, dur := -1.0) -> void:
	var from := u.global_rotation.y
	var d := wrapf(yaw - from, -PI, PI)
	if dur < 0.0:
		dur = maxf(0.35, absf(d) / (TURN_MAX * 0.6))
	if u.has_meta("turn_tw"):
		var old: Tween = u.get_meta("turn_tw")
		if old and old.is_valid():
			old.kill()
	var tw := u.create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_method(func(y: float): u.global_rotation = Vector3(0, y, 0), from, from + d, dur)
	u.set_meta("turn_tw", tw)

func _shoot(kind: String, from: Vector3, r: Dictionary) -> void:
	var to := _aim(r)
	var dist := from.distance_to(to)
	var s := {"from": from, "raider": r, "to": to, "t": 0.0, "kind": kind}
	if kind == "arrow":
		var a := Assets.instance("p_arrow")
		a.scale = Vector3.ONE * 1.3
		a.position = from
		add_child(a)
		s["node"] = a
		s["dur"] = clampf(dist / 20.0, 0.35, 0.8)
		s["arc"] = dist * 0.14
		_point(a, to - from + Vector3(0, 4.0 * float(s["arc"]), 0))
	else:
		var b := _bolt_node(from)
		s["node"] = b
		s["dur"] = clampf(dist / 13.0, 0.4, 0.9)
		s["arc"] = 1.2
		s["trail"] = _bolt_trail(b)
	_shots.append(s)

## The bolt's streak: thin and violet, held in place (the battle's trail drifts up).
func _bolt_trail(b: Node3D) -> CPUParticles3D:
	var tr := fx.trail(b, BOLT_COL, 0.16, false, BOLT_HEAD)
	tr.gravity = Vector3.ZERO
	tr.initial_velocity_max = 0.05
	tr.lifetime = 0.28
	return tr

## (placed before it enters the tree: a trail made on a node still at the origin leaves a puff
## of its first particles there)
func _bolt_node(at: Vector3) -> Node3D:
	if _bolt_mesh == null:
		_bolt_mesh = SphereMesh.new()
		_bolt_mesh.radius = 0.13
		_bolt_mesh.height = 0.26
		_bolt_mesh.radial_segments = 10
		_bolt_mesh.rings = 6
		_bolt_mat = StandardMaterial3D.new()
		_bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bolt_mat.albedo_color = BOLT_COL
		_bolt_mat.emission_enabled = true
		_bolt_mat.emission = BOLT_COL
		# (much dimmer than the battle's bolts: the title camera is close, and a bright one bloomed
		# into a pale ball a metre across, drifting over the hero)
		_bolt_mat.emission_energy_multiplier = 0.6
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _bolt_mesh
	mi.material_override = _bolt_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mi)
	n.position = at
	add_child(n)
	return n

func _move_shots(delta: float) -> void:
	var keep: Array = []
	for s in _shots:
		var n: Node3D = s["node"]
		var r: Dictionary = s["raider"]
		if r["state"] == "run":
			s["to"] = _aim(r)  # (homing, like the battle's arrows)
		s["t"] = float(s["t"]) + delta
		var k := clampf(float(s["t"]) / float(s["dur"]), 0.0, 1.0)
		var p: Vector3 = (s["from"] as Vector3).lerp(s["to"], k)
		p.y += float(s["arc"]) * 4.0 * k * (1.0 - k)
		var prev := n.position
		n.position = p
		if s["kind"] == "arrow":
			_point(n, p - prev)
		if k >= 1.0:
			if s["kind"] == "arrow":
				fx.hit_spark(p, Color(1, 0.9, 0.7), 0.6)
			else:
				fx.magic_burst(p, BOLT_COL, 1.0)
			if r["state"] == "run" or r["state"] == "fight":
				(r["m"] as CharacterModel).hit_flash(FLASH)
				r["hp"] = maxi(int(r["hp"]) - 1, 1)
			if s.has("trail"):
				fx.detach_trail(s["trail"])
			n.queue_free()
		else:
			keep.append(s)
	_shots = keep

## An arrow along its flight (the model points up its Y axis, like the battle's arrows).
func _point(n: Node3D, dir: Vector3) -> void:
	if dir.length_squared() < 0.00001:
		return
	n.look_at(n.global_position + dir, Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.RIGHT)
	n.rotate_object_local(Vector3.RIGHT, -PI * 0.5)

# ---------------------------------------------------------------- birds

## A loose V of birds crossing the sky behind the castle, one way or the other.
func _spawn_flock() -> void:
	var dir := 1.0 if randf() < 0.5 else -1.0
	var root := Node3D.new()
	var z := randf_range(-24.0, -32.0)
	root.position = Vector3(-34.0 * dir, randf_range(9.0, 12.5), z)
	root.rotation.y = atan2(-dir, 0.0)
	add_child(root)
	var n := randi_range(4, 7)
	var offs := []
	for i in n:
		var row := (i + 1) / 2
		var side := -1.0 if i % 2 == 0 else 1.0
		var off := Vector3(side * row * 1.1, randf_range(-0.4, 0.4), row * 1.3) if i > 0 else Vector3.ZERO
		offs.append(off)
		var b := MeshInstance3D.new()
		b.mesh = AmbientLife._bird_mesh(1.3)
		b.material_override = AmbientLife._material("bird")
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.position = off
		root.add_child(b)
	_flocks.append({"root": root, "v": Vector3(6.0 * dir, 0.25, 0), "t": 0.0, "offs": offs})

func _move_flocks(delta: float) -> void:
	var keep: Array = []
	for f in _flocks:
		var root: Node3D = f["root"]
		if not is_instance_valid(root):
			continue
		root.position += f["v"] * delta
		f["t"] = float(f["t"]) + delta
		var t := float(f["t"])
		for i in root.get_child_count():
			(root.get_child(i) as Node3D).position = f["offs"][i] + Vector3(0, sin(t * 1.4 + i * 1.7) * 0.3, 0)
		if absf(root.position.x) > 36.0 and t > 2.0:
			root.queue_free()
		else:
			keep.append(f)
	_flocks = keep
