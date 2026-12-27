class_name Recorder
extends Node
## Footage for the store page and the devlog (tools/promo/record.sh): lets an AI playthrough
## (mode=smart) run without drawing, waits for the moment asked for, then draws and saves frames.
##   rec=<folder>          where the frames go (f0000.jpg ...)
##   rec_wave=<n>          not before this wave (1 = first)
##   rec_when=n:<count>    that many enemies near one another, with towers around (default n:8)
##            boss:<0..1>  the boss has walked this share of the road
##            phen         the region's event is on
##            wave         as soon as the wave has come
##   rec_after=<s>         that long after the moment
##   rec_len=<s> rec_step=<n>   length, and every how many frames one is saved (--fixed-fps 30, step 2 = 15 fps)
##   rec_cam=fight|boss|hero|map|xy:<x>:<z>   rec_zoom=<m>   rec_dx= rec_dz=   (held still: a GIF stays small)
##   rec_do=hero:0.5,meteor:1.2,hero2:3,reinforce:0.2,build:1   what the player does, in seconds
##   rec_hud=1             with the interface
## With mode=menu (the title scene, the store cover): rec_at=<s> is when it starts drawing.

var args := {}
var on := false
var _wait := -1.0
var _t := 0.0
var _i := 0
var _n := 0
var _skip := 4  # the first drawn frames settle shadows, LODs and shaders
var _at := Vector3.ZERO
var _todo: Array = []

static func wanted(a: Dictionary) -> bool:
	return a.has("rec") and DisplayServer.get_name() != "headless"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100
	RenderingServer.render_loop_enabled = false
	DirAccess.make_dir_recursive_absolute(args["rec"])
	for s in (args.get("rec_do", "") as String).split(",", false):
		_todo.append([s.get_slice(":", 0), float(s.get_slice(":", 1))])

func _process(delta: float) -> void:
	if args.get("mode", "") == "menu":
		_t += delta
		if _t < float(args.get("rec_at", "0")):
			return
		_save(_t >= float(args.get("rec_at", "0")) + float(args.get("rec_len", "5")))
		return
	var L := LevelMain.I
	if L == null or not is_instance_valid(L.cam_rig):
		return
	if not on:
		for k in DB.ENEMIES:
			L.seen[k] = true  # no "new enemy" cards over the picture
		if L.state == "won" or L.state == "lost":
			print("REC MISSED the moment never came")
			RenderingServer.render_loop_enabled = true
			get_tree().quit(1)
			return
		if _wait < 0.0:
			if L.state != "playing" or L.wave_idx + 1 < int(args.get("rec_wave", "1")) or not _moment(L):
				return
			_wait = float(args.get("rec_after", "0"))
			args["speed"] = "1"
		_wait -= delta
		if _wait > 0.0:
			return
		on = true
		_at = _aim(L)
		var show: bool = args.get("rec_hud", "0") == "1"
		L.hud.root.visible = show
		L.hud.world_ui.visible = true  # health bars are part of the picture
		L.hud.overlay.visible = show
		L.hud.markers.visible = show
		print("REC wave %d at %s enemies=%d towers=%d" % [L.wave_idx + 1, _at, L.enemies.size(), L.towers.size()])
	_hold(L)
	if _skip > 0:
		_skip -= 1
		RenderingServer.render_loop_enabled = true
		return
	_t += delta
	for a in _todo.duplicate():
		if _t >= float(a[1]):
			_todo.erase(a)
			_act(L, a[0])
	_save(_t > float(args.get("rec_len", "5")))

func _save(done: bool) -> void:
	if done:
		RenderingServer.render_loop_enabled = true
		print("REC DONE %d frames" % _n)
		get_tree().quit()
		return
	var draw := _i % int(args.get("rec_step", "2")) == 0
	_i += 1
	RenderingServer.render_loop_enabled = draw
	if draw:
		var p := "%s/f%04d.jpg" % [args["rec"], _n]
		_n += 1
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(p, 0.96)

func _hold(L: LevelMain) -> void:
	var rig := L.cam_rig
	rig.input_enabled = false
	rig.free = true
	rig.zoom_min = 1.0
	rig.zoom_max = 80.0
	rig.zoom = float(args.get("rec_zoom", "20"))
	rig.target = _at + Vector3(float(args.get("rec_dx", "0")), 0, float(args.get("rec_dz", "0")))
	rig._pos = rig.target

## The enemy with the most others around it, among those the towers reach.
func _dense(L: LevelMain) -> Array:
	var best := [null, 0]
	for e: Enemy in L.enemies:
		if not e.alive:
			continue
		var near := 0
		for k in L.towers:
			if (L.towers[k] as Tower).global_position.distance_to(e.global_position) < 7.5:
				near += 1
		if near < int(args.get("rec_towers", "3")):
			continue
		var n := 0
		for o: Enemy in L.enemies:
			if o.alive and o.global_position.distance_to(e.global_position) < 6.0:
				n += 1
		if n > int(best[1]):
			best = [e, n]
	return best

func _boss(L: LevelMain) -> Enemy:
	for e: Enemy in L.enemies:
		if e.alive and e.boss:
			return e
	return null

func _moment(L: LevelMain) -> bool:
	var w: String = args.get("rec_when", "n:8")
	match w.get_slice(":", 0):
		"n":
			return int(_dense(L)[1]) >= int(w.get_slice(":", 1))
		"boss":
			var b := _boss(L)
			return b != null and b.dist / b.path.length >= float(w.get_slice(":", 1))
		"phen":
			return L.region != null and L.region.phase == "on"
	return true

func _aim(L: LevelMain) -> Vector3:
	var c: String = args.get("rec_cam", "fight")
	var p := Vector3.ZERO
	if c.begins_with("xy:"):
		return Vector3(float(c.get_slice(":", 1)), 0, float(c.get_slice(":", 2)))
	if c == "map":
		var m := L.cam_rig.bounds.get_center()
		return Vector3(m.x, 0, m.y)
	if c == "hero" and L.hero:
		p = L.hero.global_position
	elif c == "boss" and _boss(L):
		p = _boss(L).global_position
	else:
		var e: Enemy = _dense(L)[0]
		if e:
			p = e.global_position + e.vel * 1.0
	return Vector3(p.x, 0, p.z)

func _act(L: LevelMain, what: String) -> void:
	var e: Enemy = _dense(L)[0]
	if e == null:
		e = _boss(L)
	match what:
		"meteor", "reinforce":
			if e:
				L.spell_cd[what] = 0.0
				L.targeting = what
				L._handle_targeting(e.global_position + e.vel * 0.6)
		"come":
			if e and L.hero:
				L.hero.global_position = e.global_position + e.vel * 2.0
		"hero":
			if L.hero:
				L.hero.skill_cd = 0.0
				L.hero.cast_skill()
		"hero2":
			if L.hero:
				L.hero.level = maxi(L.hero.level, 3)
				L.hero.skill2_cd = 0.0
				L.hero.cast_skill2()
		"lava":
			# the eruption picks any enemy on the map: throw one at the walker nearest the picture's middle
			var near: Enemy = null
			for o: Enemy in L.enemies:
				if o.alive and not o.flying and (near == null or o.global_position.distance_to(_at) < near.global_position.distance_to(_at)):
					near = o
			if near and L.region:
				L.region._lava_bomb(L.region._ahead(near, 1.7))
		"build":
			args["ai"] = "off"  # (the AI closes any open menu)
			L.gold = maxi(L.gold, 300)
			# the build menu on the free plot nearest the picture's middle
			var best := -1
			for i in L.plots.size():
				if not L.towers.has(i) and (best < 0 or _d(L, i) < _d(L, best)):
					best = i
			if best >= 0:
				# the plot in the middle: near an edge the ring of buttons ends up under the bars
				_at = Vector3(L.plots[best].x, 0, L.plots[best].y)
				_hold(L)
				L._select_plot(best)
	print("REC %s at %.1f" % [what, _t])

func _d(L: LevelMain, i: int) -> float:
	return Vector2(L.plots[i].x, L.plots[i].y).distance_to(Vector2(_at.x, _at.z))
