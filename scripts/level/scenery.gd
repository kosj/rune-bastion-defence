class_name Scenery
extends RefCounted
## Set pieces that belong to a region's landforms (LandData): what grows in and around its water,
## rubble under its cliffs, spray under its waterfalls, and the pieces listed in "props" - ruined
## columns, ships, a fountain, the black fortress, the houses of the capital.
##
## Small pieces are made in code (one mesh each, vertex colours, drawn as a MultiMesh); the rest are
## the game's own models.

static func build(L: LevelMain) -> void:
	var t := L.terrain
	if t.land == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 4200 + L.level_idx
	for p: Array in t.land.d.get("props", []):
		_prop(L, p, rng)
	for w: Dictionary in t.land.waters:
		if float(w["y"]) > 1.0:
			continue
		match String(w["kind"]):
			"pond", "moon": _lilies(L, w, rng, 1.0)
			"swamp": _lilies(L, w, rng, 1.6)
			"lava": _glow(L, w, Color(1.0, 0.42, 0.12), 2.6)
			"abyss":
				_glow(L, w, Color(0.6, 0.3, 1.0), 2.2)
				_drift(L, w, rng)
	_reeds(L, rng)
	_rubble(L, rng)
	for f: Dictionary in t.land.falls:
		if f.has("foot") and f["kind"] != "ice":
			L.fx.spray(f["foot"], float(f["w"]), {"lava": Color(1.0, 0.5, 0.15), "moon": Color(0.7, 0.85, 1.0)}.get(f["kind"], Color(0.95, 0.98, 1.0)), f["kind"] == "lava")

# ---------------------------------------------------------------- listed pieces

## [what, x, z, turn in degrees, scale, keep-clear radius]
static func _prop(L: LevelMain, p: Array, rng: RandomNumberGenerator) -> void:
	var t := L.terrain
	var x: float = p[1]
	var z: float = p[2]
	var turn := deg_to_rad(p[3] if p.size() > 3 else 0.0)
	var s: float = p[4] if p.size() > 4 else 1.0
	var y := t.height_at(x, z)
	var r: float = p[5] if p.size() > 5 else 1.4
	if r > 0.0:
		t.keepout.append(Vector3(x, z, r))
	var n: Node3D
	match String(p[0]):
		"column", "stump":
			n = MeshInstance3D.new()
			(n as MeshInstance3D).mesh = column(p[0] == "stump", rng)
		"fallen":
			n = Node3D.new()
			var c := MeshInstance3D.new()
			c.mesh = column(true, rng)
			c.material_override = _paint()
			c.rotation.z = PI * 0.5 - 0.06
			c.position = Vector3(1.6, 0.42, 0.0)
			n.add_child(c)
		"ship":
			n = ship(rng)
			n.add_to_group("raid_ship")
			y = _water_y(t, x, z) - 0.28
			var tw := n.create_tween().set_loops()
			tw.tween_property(n, "position:y", y + 0.14, 1.9).set_trans(Tween.TRANS_SINE)
			tw.tween_property(n, "position:y", y - 0.06, 1.9).set_trans(Tween.TRANS_SINE)
			var tw2 := n.create_tween().set_loops()
			tw2.tween_property(n, "rotation:z", 0.035, 2.6).set_trans(Tween.TRANS_SINE)
			tw2.tween_property(n, "rotation:z", -0.035, 2.6).set_trans(Tween.TRANS_SINE)
		"pier":
			n = Assets.instance("bridge")
			y = 0.02
		"fountain":
			n = fountain()
		"fortress":
			n = Assets.instance("castle")
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				(mi as MeshInstance3D).material_override = Assets.dark_stone((mi as MeshInstance3D).mesh)
			L._set_light(Vector3(x, y + 2.4, z + 2.6), Color(1.0, 0.35, 0.15), 2.4, 8.0)
		_:
			n = Assets.instance(p[0])
	if n is MeshInstance3D and (n as MeshInstance3D).mesh and p[0] in ["column", "stump"]:
		(n as MeshInstance3D).material_override = _paint()
	L.world.add_child(n)
	n.position = Vector3(x, y - 0.06 if p[0] != "ship" else y, z)
	n.rotation.y = turn
	n.scale = Vector3.ONE * s
	if p[0] == "house":
		L._vignette_houses.append(n.transform)
	if p[0] != "ship":
		L._theme_overlay(n)

static func _water_y(t: Terrain, x: float, z: float) -> float:
	for i in t.land.waters.size():
		if float(t.land.waters[i]["y"]) < 1.0 and t.land.water_dist(i, x, z, 99.0) < 0.5:
			return t.land.waters[i]["y"]
	return t.height_at(x, z)

static var _mat: StandardMaterial3D

## Plain painted material of the pieces made in code: colours come from the vertices.
static func _paint() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
		_mat.roughness = 0.9
	return _mat

## Mesh turned around the y axis from [radius, height, colour] rings; `flutes` cuts grooves.
static func _lathe(rings: Array, segs: int, flutes := 0.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rings.size() - 1:
		var a: Array = rings[j]
		var b: Array = rings[j + 1]
		for i in segs:
			var q := []
			for o in [[a, i], [a, i + 1], [b, i], [b, i + 1]]:
				var rg: Array = o[0]
				var an := TAU * float(o[1]) / segs
				var fl: float = 1.0 - (flutes if int(o[1]) % 2 == 1 and rg.size() > 3 else 0.0)
				q.append([Vector3(cos(an) * rg[0] * fl, rg[1], sin(an) * rg[0] * fl), (rg[2] as Color) * (0.86 if fl < 1.0 else 1.0)])
			for k in [0, 1, 2, 1, 3, 2]:
				st.set_color(q[k][1])
				st.add_vertex(q[k][0])
	st.index()
	st.generate_normals()
	return st.commit()

## Greek-looking column of pale stone, moss toward the foot; a stump is broken off at an angle.
static func column(broken: bool, rng: RandomNumberGenerator) -> ArrayMesh:
	var st := Color(0.78, 0.77, 0.7)
	var dk := Color(0.55, 0.57, 0.5)
	var moss := Color(0.38, 0.48, 0.3)
	var top := rng.randf_range(1.2, 2.4) if broken else 4.0
	var rings: Array = [[0.78, 0.0, moss], [0.78, 0.22, dk], [0.62, 0.24, dk], [0.62, 0.42, st], [0.48, 0.5, st.lerp(moss, 0.4), 1]]
	var n := 4 if broken else 6
	for i in range(1, n + 1):
		var k := float(i) / n
		rings.append([0.48 - 0.07 * k, lerpf(0.5, top, k), st.lerp(moss, 0.35 * (1.0 - k)) * (0.94 if i % 2 == 0 else 1.0), 1])
	if broken:
		rings.append([0.0, top - 0.25, dk])
	else:
		rings.append_array([[0.46, top + 0.05, dk], [0.64, top + 0.28, st], [0.7, top + 0.3, st], [0.7, top + 0.5, st], [0.0, top + 0.5, st.lightened(0.1)]])
	return _lathe(rings, 16, 0.1)

static func fountain() -> Node3D:
	var root := Node3D.new()
	var s := Color(0.8, 0.78, 0.74)
	var d := Color(0.6, 0.58, 0.56)
	var body := MeshInstance3D.new()
	body.mesh = _lathe([[2.2, 0.0, d], [2.2, 0.55, s], [2.3, 0.6, s], [2.3, 0.72, s], [1.95, 0.72, s], [1.95, 0.3, d], [0.5, 0.3, d], [0.34, 0.6, s], [0.3, 1.5, s],
		[1.0, 1.75, s], [1.06, 1.86, s], [0.94, 1.86, d], [0.3, 1.7, d], [0.2, 1.9, s], [0.18, 2.4, s], [0.3, 2.55, s], [0.0, 2.8, Color(0.95, 0.8, 0.4)]], 24)
	body.material_override = _paint()
	root.add_child(body)
	for r in [[1.94, 0.56], [0.95, 1.8]]:
		var w := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = r[0]
		cm.bottom_radius = r[0]
		cm.height = 0.02
		cm.radial_segments = 24
		w.mesh = cm
		w.position.y = r[1]
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.32, 0.68, 0.78)
		m.roughness = 0.1
		w.material_override = m
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(w)
	return root

## A broad raiders' ship with a striped sail, about nine metres long, bow toward local +Z.
static func ship(rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := Color(0.46, 0.29, 0.17)
	var pale := Color(0.62, 0.43, 0.26)
	var L := 4.5
	var n := 16
	# strakes from the rail down to the keel: [share of the half width, height below the rail]
	var ribs := [[1.0, 0.0], [1.04, 0.28], [1.0, 0.55], [0.86, 0.9], [0.55, 1.2], [0.0, 1.38]]
	var at := func(i: int, j: int, side: float) -> Vector3:
		var u := float(i) / n * 2.0 - 1.0
		var w := 1.35 * pow(maxf(1.0 - pow(absf(u), 2.4), 0.0), 0.75)
		var rail := 0.95 + 1.25 * pow(absf(u), 3.0)
		var deep: float = ribs[j][1] * (1.0 - 0.35 * absf(u))
		return Vector3(side * w * float(ribs[j][0]), rail - deep, u * L * (1.0 - 0.06 * float(j) / 5.0))
	for side: float in [-1.0, 1.0]:
		for i in n:
			for j in ribs.size() - 1:
				var a: Vector3 = at.call(i, j, side)
				var b: Vector3 = at.call(i + 1, j, side)
				var c: Vector3 = at.call(i, j + 1, side)
				var d: Vector3 = at.call(i + 1, j + 1, side)
				var col := (pale if j == 0 else wood) * (1.0 if j % 2 == 0 else 0.8)
				var tri := [a, b, c, b, d, c] if side < 0.0 else [a, c, b, b, c, d]
				for v: Vector3 in tri:
					st.set_color(col)
					st.add_vertex(v)
	# deck
	for i in n:
		var a: Vector3 = at.call(i, 1, -1.0)
		var b: Vector3 = at.call(i + 1, 1, -1.0)
		var c: Vector3 = at.call(i, 1, 1.0)
		var d: Vector3 = at.call(i + 1, 1, 1.0)
		for v: Vector3 in [a, c, b, b, c, d]:
			st.set_color(pale * (0.92 if i % 2 == 0 else 0.8))
			st.add_vertex(v)
	st.generate_normals()
	var hull := MeshInstance3D.new()
	hull.mesh = st.commit()
	var hm := StandardMaterial3D.new()
	hm.vertex_color_use_as_albedo = true
	hm.vertex_color_is_srgb = true
	hm.roughness = 0.85
	hm.cull_mode = BaseMaterial3D.CULL_DISABLED
	hull.material_override = hm
	root.add_child(hull)
	var rod := func(h: float, r: float, p: Vector3, rot: Vector3) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = _lathe([[0.0, 0.0, wood], [r, 0.0, wood], [r * 0.7, h, pale], [0.0, h, pale]], 8)
		mi.material_override = _paint()
		mi.position = p
		mi.rotation = rot
		root.add_child(mi)
	rod.call(5.4, 0.13, Vector3(0, 0.4, 0.3), Vector3.ZERO)
	rod.call(4.2, 0.08, Vector3(-2.1, 4.9, 0.36), Vector3(0, 0, -PI * 0.5))
	# sail: bellied by the wind, broad stripes
	var ss := SurfaceTool.new()
	ss.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := 10
	var rows := 6
	var red := Color(0.62, 0.13, 0.11)
	var cream := Color(0.9, 0.84, 0.7)
	for j in rows:
		for i in cols:
			var q := []
			for o in [[i, j], [i + 1, j], [i, j + 1], [i + 1, j + 1]]:
				var u := float(o[0]) / cols * 2.0 - 1.0
				var v := float(o[1]) / rows
				var belly := sin(v * PI * 0.85 + 0.15) * (1.0 - u * u * 0.55) * 0.95
				q.append(Vector3(u * (1.95 - v * 0.15), 4.85 - v * 3.1 - (1.0 - u * u) * v * 0.2, 0.42 + belly))
			for k in [0, 1, 2, 1, 3, 2]:
				ss.set_color((red if (i / 2) % 2 == 0 else cream) * (1.0 - 0.12 * float(j) / rows))
				ss.add_vertex(q[k])
	ss.index()
	ss.generate_normals()
	var sail := MeshInstance3D.new()
	sail.mesh = ss.commit()
	sail.material_override = hm
	root.add_child(sail)
	# shields along the rail
	for side: float in [-1.0, 1.0]:
		for i in 6:
			var u := -0.55 + i * 0.2
			var w := 1.35 * pow(1.0 - pow(absf(u), 2.4), 0.75)
			var sh := MeshInstance3D.new()
			var c2: Color = [red, cream, Color(0.24, 0.34, 0.5)][i % 3]
			sh.mesh = _lathe([[0.0, 0.1, Color(0.85, 0.7, 0.35)], [0.1, 0.09, Color(0.85, 0.7, 0.35)], [0.12, 0.06, c2], [0.36, 0.0, c2], [0.36, -0.04, wood]], 12)
			sh.material_override = _paint()
			sh.position = Vector3(side * (w + 0.06), 0.82, u * L)
			sh.rotation = Vector3(0, 0, -side * PI * 0.5)
			sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(sh)
	return root

# ---------------------------------------------------------------- what grows by itself

static func _spots(t: Terrain, rng: RandomNumberGenerator, tries: int, want: int, ok: Callable) -> Array:
	var out: Array = []
	var b := t.bounds.grow(4.0)
	for i in tries:
		if out.size() >= want:
			break
		var x := rng.randf_range(b.position.x, b.end.x)
		var z := rng.randf_range(b.position.y, b.end.y)
		if ok.call(x, z):
			out.append(Vector2(x, z))
	return out

static func _multi(L: LevelMain, mesh: Mesh, xf: Array, cols: Array, mat: Material, name: String) -> void:
	if xf.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not cols.is_empty()
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		if not cols.is_empty():
			mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = name
	L.world.add_child(mi)

## Lily pads on still water, a few with a flower.
static func _lilies(L: LevelMain, w: Dictionary, rng: RandomNumberGenerator, amount: float) -> void:
	var t := L.terrain
	var idx := t.land.waters.find(w)
	var pads := _spots(t, rng, 2600, int(26 * amount), func(x: float, z: float) -> bool:
		var sd := t.land.water_dist(idx, x, z, 99.0)
		return sd < -0.35 and sd > -2.4)
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var n := 11
	for i in n:
		# a round leaf with a notch
		var a := 0.35 + (TAU - 0.5) * float(i) / n
		var b := 0.35 + (TAU - 0.5) * float(i + 1) / n
		v.append_array([Vector3.ZERO, Vector3(cos(a), 0.05, sin(a)), Vector3(cos(b), 0.05, sin(b))])
		c.append_array([Color(0.75, 0.8, 0.6), Color.WHITE, Color.WHITE])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_COLOR] = c
	var nr := PackedVector3Array()
	nr.resize(v.size())
	nr.fill(Vector3.UP)
	arr[Mesh.ARRAY_NORMAL] = nr
	var leaf := ArrayMesh.new()
	leaf.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var xf: Array = []
	var cols: Array = []
	var flowers: Array = []
	var green: Color = {"moon": Color(0.24, 0.5, 0.5), "swamp": Color(0.3, 0.44, 0.18)}.get(w["kind"], Color(0.3, 0.6, 0.24))
	for p: Vector2 in pads:
		var s := rng.randf_range(0.26, 0.5)
		var at := Vector3(p.x, float(w["y"]) + 0.05, p.y)
		xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, 1, s)), at))
		cols.append(green.lightened(rng.randf() * 0.18))
		if rng.randf() < 0.28:
			flowers.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.2)), at + Vector3(0, 0.03, 0)))
	var pm := StandardMaterial3D.new()
	pm.vertex_color_use_as_albedo = true
	pm.vertex_color_is_srgb = true
	pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	pm.roughness = 0.6
	_multi(L, leaf, xf, cols, pm, "Lilies")
	var pink: Color = {"moon": Color(0.8, 0.9, 1.0), "swamp": Color(0.86, 0.85, 0.55)}.get(w["kind"], Color(1.0, 0.72, 0.84))
	_multi(L, _lathe([[0.04, 0.0, pink * 0.8], [0.17, 0.1, pink], [0.2, 0.17, pink.lightened(0.3)], [0.07, 0.1, Color(1.0, 0.85, 0.4)], [0.0, 0.13, Color(1.0, 0.85, 0.4)]], 9, 0.3), flowers, [], _paint(), "LilyFlowers")

## Reeds in clumps along soft shores.
static func _reeds(L: LevelMain, rng: RandomNumberGenerator) -> void:
	var t := L.terrain
	var soft := false
	for w: Dictionary in t.land.waters:
		soft = soft or (w["kind"] in ["pond", "river", "swamp", "moon"] and float(w["y"]) < 1.0)
	if not soft or t.land.d.has("road"):
		return
	var clumps := _spots(t, rng, 6000, 46 if Game.high_quality else 26, func(x: float, z: float) -> bool:
		var sd := t.shore_dist(x, z)
		return sd > -0.35 and sd < 0.3 and t.road_dist(x, z) > 2.6 and t.height_at(x, z) < 0.6)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r2 := RandomNumberGenerator.new()
	r2.seed = 5
	# both windings with the same upward normal: a double-sided material turns the normal of the
	# back over, and half of the blades came out nearly black
	var tri := func(v: Array, n: Array, c: Array) -> void:
		for k: int in [0, 1, 2, 0, 2, 1]:
			st.set_normal(n[k])
			st.set_color(c[k])
			st.add_vertex(v[k])
	var up := [Vector3.UP, Vector3.UP, Vector3.UP]
	for i in 11:
		var a := r2.randf() * TAU
		var o := Vector3(cos(a), 0, sin(a)) * r2.randf_range(0.05, 0.42)
		var lean := Vector3(cos(a), 0, sin(a)) * r2.randf_range(0.08, 0.3)
		var h := r2.randf_range(0.7, 1.35)
		var sd := Vector3(-sin(a), 0, cos(a)) * 0.065
		var g := Color(0.5, 0.66, 0.26) * r2.randf_range(0.85, 1.1)
		tri.call([o - sd, o + sd, o + lean + Vector3(0, h, 0)], up, [g * 0.6, g * 0.6, g * 1.2])
		if i % 4 == 0:
			var c := o + lean * 0.7 + Vector3(0, h * 0.86, 0)
			var col := Color(0.55, 0.35, 0.18)
			for k in 4:
				var p0 := Vector3(cos(k * PI * 0.5), 0, sin(k * PI * 0.5)) * 0.055
				var p1 := Vector3(cos((k + 1) * PI * 0.5), 0, sin((k + 1) * PI * 0.5)) * 0.055
				var top := Vector3(0, 0.3, 0)
				var n := ((p0 + p1).normalized() + Vector3.UP).normalized()
				tri.call([c + p0, c + p1, c + p0 + top], [n, n, n], [col, col, col])
				tri.call([c + p1, c + p1 + top, c + p0 + top], [n, n, n], [col, col, col])
	var xf: Array = []
	for p: Vector2 in clumps:
		var s := rng.randf_range(0.75, 1.2)
		xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.2), s)), Vector3(p.x, t.height_at(p.x, p.y) - 0.05, p.y)))
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	_multi(L, st.commit(), xf, [], m, "Reeds")

## Boulders at the foot of cliffs and in rivers: they hide where the wall meets the ground.
static func _rubble(L: LevelMain, rng: RandomNumberGenerator) -> void:
	var t := L.terrain
	var xf: Array = []
	var clear := func(x: float, z: float) -> bool:
		if t.road_dist(x, z) < 2.9:
			return false
		for pl: Vector2 in t.plots:
			if pl.distance_to(Vector2(x, z)) < 2.6:
				return false
		for k: Vector3 in t.keepout:
			if Vector2(k.x, k.y).distance_to(Vector2(x, z)) < k.z:
				return false
		return true
	if not t.land.highs.is_empty():
		for p: Vector2 in _spots(t, rng, 5000, 26 if Game.high_quality else 16, func(x: float, z: float) -> bool:
			return t.height_at(x, z) < 0.7 and t.slope_at(x, z - 0.9) > 0.9 and t.shore_dist(x, z) > 0.4 and clear.call(x, z)):
			var s := rng.randf_range(0.4, 1.05)
			xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 0.9, s)), Vector3(p.x, t.height_at(p.x, p.y) - 0.12, p.y)))
	for w in t.land.waters.size():
		if t.land.waters[w]["kind"] != "river" or float(t.land.waters[w]["y"]) > 1.0 or t.land.d.has("road"):
			continue
		for p: Vector2 in _spots(t, rng, 1600, 9, func(x: float, z: float) -> bool:
			var sd: float = t.land.water_dist(w, x, z, 99.0)
			return sd < -0.5 and sd > -1.8 and t.road_dist(x, z) > 3.4):
			var s := rng.randf_range(0.35, 0.7)
			xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 0.8, s)), Vector3(p.x, -0.72, p.y)))
	if not xf.is_empty():
		t.put("rocks_v", xf, Game.high_quality)

## Warm or eerie light over glowing ground.
static func _glow(L: LevelMain, w: Dictionary, c: Color, e: float) -> void:
	for s: Array in w["s"]:
		if s[0] == "c":
			L._set_light(Vector3(s[1], 1.6, s[2]), c, e, maxf(s[3], s[4]) + 5.0)

## Rocks hanging over the abyss, turning and bobbing.
static func _drift(L: LevelMain, w: Dictionary, rng: RandomNumberGenerator) -> void:
	var s: Array = w["s"][0]
	for i in 5:
		var a := TAU * i / 5.0 + rng.randf() * 0.7
		var k := rng.randf_range(0.2, 0.62)
		var n := Assets.instance("crystals" if i == 0 else "rocks_v")
		var sc := rng.randf_range(0.35, 0.75) if i > 0 else 0.9
		n.scale = Vector3.ONE * sc
		L.world.add_child(n)
		var y := rng.randf_range(-1.2, 0.5)
		n.position = Vector3(s[1] + cos(a) * s[3] * k, y, s[2] + sin(a) * s[4] * k)
		n.rotation = Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4))
		var d := rng.randf_range(2.4, 3.8)
		var tw := n.create_tween().set_loops()
		tw.tween_property(n, "position:y", y + 0.35, d).set_trans(Tween.TRANS_SINE)
		tw.tween_property(n, "position:y", y, d).set_trans(Tween.TRANS_SINE)
