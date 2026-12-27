class_name Terrain
extends Node3D
## Procedural terrain: height field, vertex painted path, water, wind grass and decor scatter.

const X0 := -48.0
const X1 := 48.0
const Z0 := -34.0
const Z1 := 32.0
const RES := 1.0

var paths: Array = []          # Array[LanePath]
var plots: Array = []          # Array[Vector2]
var keepout: Array = []        # Array[Vector3] (x, z, radius)
var theme := "meadow"
var river_x := INF
var bounds := Rect2(-30, -18, 60, 34)
var decor_colorize := Color(0, 0, 0, 0)
var decor_snow := 0.0
var decor_xf := {}
var noise := FastNoiseLite.new()
var noise2 := FastNoiseLite.new()
var land: Land = null          # landforms of the region (null: rolling meadow, the title)
var road_tex := "terrain_dirt"
var _nx := 0
var _nz := 0
var _heights := PackedFloat32Array()
var _ax := PackedFloat32Array()  # x of each column, z of each row
var _az := PackedFloat32Array()
var _segx: Array = []            # [from, to, step, first index]
var _segz: Array = []
var _pd := PackedFloat32Array()  # distance to the nearest road, on a grid of PD_STEP
var _pnx := 0
var _wsd: Array = []             # per body of water: distance to its shore at each vertex
var _shore := PackedFloat32Array()  # the nearest shore of the water at ground level
var _bare := PackedFloat32Array()   # heights before the water was cut in
var _paved := PackedFloat32Array()
const PD_STEP := 1.0

const THEMES := {
	"meadow": {"grass": "terrain_grass", "grass_tint": Color(0.8, 0.9, 0.62), "colorize": Color(0, 0, 0, 0), "dirt_tint": Color(1, 1, 1),
		"rock": Color(0.52, 0.5, 0.47), "sand": Color(0.82, 0.74, 0.52), "tuft": Color(0.36, 0.6, 0.2), "tufts": 1.0},
	"river": {"grass": "terrain_grass", "grass_tint": Color(0.77, 0.89, 0.66), "colorize": Color(0, 0, 0, 0), "dirt_tint": Color(0.95, 0.95, 0.95),
		"rock": Color(0.48, 0.5, 0.5), "sand": Color(0.8, 0.74, 0.56), "tuft": Color(0.32, 0.56, 0.24), "tufts": 1.0},
	"autumn": {"grass": "terrain_grass", "grass_tint": Color(0.88, 0.84, 0.8), "colorize": Color(0.8, 0.6, 0.3, 0.45), "dirt_tint": Color(0.9, 0.82, 0.78),
		"rock": Color(0.5, 0.45, 0.42), "sand": Color(0.8, 0.66, 0.46), "tuft": Color(0.66, 0.54, 0.24), "tufts": 0.8},
	"snow": {"grass": "terrain_snow", "grass_tint": Color(0.72, 0.78, 0.89), "colorize": Color(0, 0, 0, 0), "dirt_tint": Color(0.72, 0.72, 0.8),
		"rock": Color(0.5, 0.53, 0.6), "sand": Color(0.85, 0.88, 0.95), "tuft": Color(0.75, 0.82, 0.9), "tufts": 0.0},
	"night": {"grass": "terrain_grass", "grass_tint": Color(0.7, 0.86, 0.9), "colorize": Color(0.3, 0.55, 0.6, 0.35), "dirt_tint": Color(0.8, 0.8, 0.9),
		"rock": Color(0.42, 0.44, 0.52), "sand": Color(0.6, 0.62, 0.7), "tuft": Color(0.24, 0.42, 0.36), "tufts": 0.9},
	"ruins": {"grass": "terrain_grass", "grass_tint": Color(0.66, 0.78, 0.7), "colorize": Color(0.4, 0.55, 0.5, 0.3), "dirt_tint": Color(0.78, 0.76, 0.74),
		"rock": Color(0.5, 0.53, 0.55), "sand": Color(0.72, 0.72, 0.68), "tuft": Color(0.32, 0.5, 0.38), "tufts": 0.9},
	"swamp": {"grass": "terrain_grass", "grass_tint": Color(0.5, 0.6, 0.52), "colorize": Color(0.32, 0.42, 0.36, 0.55), "dirt_tint": Color(0.6, 0.62, 0.55),
		"rock": Color(0.32, 0.36, 0.34), "sand": Color(0.45, 0.5, 0.42), "tuft": Color(0.22, 0.38, 0.24), "tufts": 1.0},
	"necro": {"grass": "terrain_grass", "grass_tint": Color(0.6, 0.58, 0.56), "colorize": Color(0.42, 0.4, 0.4, 0.75), "dirt_tint": Color(0.66, 0.6, 0.58),
		"rock": Color(0.3, 0.28, 0.3), "sand": Color(0.45, 0.4, 0.38), "tuft": Color(0.38, 0.34, 0.3), "tufts": 0.5},
}


func setup(p_paths: Array, p_plots: Array, p_theme: String, p_bounds: Rect2, p_keepout: Array, p_land: Land = null) -> void:
	paths = p_paths
	plots = p_plots
	theme = p_theme
	bounds = p_bounds
	keepout = p_keepout
	land = p_land
	noise.seed = hash(theme) & 0xffff
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	noise2.seed = noise.seed + 7
	noise2.frequency = 0.12
	if land:
		# finer where the battle is (cliffs and shores need it), coarser on the hills around it
		_segx = [[X0, -33.0, 1.5, 0], [-33.0, 33.0, 0.6, 10], [33.0, X1, 1.5, 120]]
		_segz = [[Z0, -22.0, 1.5, 0], [-22.0, 20.0, 0.6, 8], [20.0, Z1, 1.5, 78]]
	else:
		_segx = [[X0, X1, RES, 0]]
		_segz = [[Z0, Z1, RES, 0]]
	_ax = _axis(_segx)
	_az = _axis(_segz)
	_nx = _ax.size()
	_nz = _az.size()
	_build_path_grid()
	_build_heights()
	_build_mesh()
	if land:
		_build_waters()
		_build_walk()

static func _axis(segs: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for s in segs:
		for i in roundi((s[1] - s[0]) / s[2]):
			out.append(s[0] + i * s[2])
	out.append(segs[-1][1])
	return out

## Exact distance to the nearest road (slow: walks along every lane).
func path_dist(x: float, z: float) -> float:
	var best := 1e9
	var p := Vector2(x, z)
	for lp in paths:
		best = minf(best, (lp as LanePath).closest(p).x)
	return best

## Distance to the nearest road from a grid, within a few centimetres of path_dist beyond a metre
## of its middle. The terrain, grass and scatter ask for it tens of thousands of times.
func road_dist(x: float, z: float) -> float:
	var fx := clampf((x - X0) / PD_STEP, 0.0, _pnx - 1.001)
	var fz := clampf((z - Z0) / PD_STEP, 0.0, _pd.size() / _pnx - 1.001)
	var i := int(fx)
	var k := int(fz) * _pnx + i
	var tx := fx - i
	return lerpf(lerpf(_pd[k], _pd[k + 1], tx), lerpf(_pd[k + _pnx], _pd[k + _pnx + 1], tx), fz - int(fz))

func _build_path_grid() -> void:
	# distance transform: the cells a lane runs through know the nearest point on it, two sweeps
	# hand that point on to their neighbours
	_pnx = int((X1 - X0) / PD_STEP) + 1
	var nz := int((Z1 - Z0) / PD_STEP) + 1
	var at := PackedVector2Array()
	at.resize(_pnx * nz)
	at.fill(Vector2(1e5, 1e5))
	for lp in paths:
		for q in (lp as LanePath).pts:
			var ci := int((q.x - X0) / PD_STEP)
			var cj := int((q.y - Z0) / PD_STEP)
			for dj in 2:
				for di in 2:
					var i := ci + di
					var j := cj + dj
					if i < 0 or j < 0 or i >= _pnx or j >= nz:
						continue
					var c := Vector2(X0 + i * PD_STEP, Z0 + j * PD_STEP)
					if c.distance_squared_to(q) < c.distance_squared_to(at[j * _pnx + i]):
						at[j * _pnx + i] = q
	var sweeps := [[1, [[-1, 0], [0, -1], [-1, -1], [1, -1]]], [-1, [[1, 0], [0, 1], [1, 1], [-1, 1]]]]
	for rep in 2:
		for sw in sweeps:
			var fwd: bool = sw[0] > 0
			for jj in nz:
				var j: int = jj if fwd else nz - 1 - jj
				for ii in _pnx:
					var i: int = ii if fwd else _pnx - 1 - ii
					var c := Vector2(X0 + i * PD_STEP, Z0 + j * PD_STEP)
					var k := j * _pnx + i
					var bd := c.distance_squared_to(at[k])
					for o: Array in sw[1]:
						var a: int = i + o[0]
						var b: int = j + o[1]
						if a < 0 or b < 0 or a >= _pnx or b >= nz:
							continue
						var q := at[b * _pnx + a]
						var dd := c.distance_squared_to(q)
						if dd < bd:
							bd = dd
							at[k] = q
	_pd.resize(at.size())
	for j in nz:
		for i in _pnx:
			_pd[j * _pnx + i] = Vector2(X0 + i * PD_STEP, Z0 + j * PD_STEP).distance_to(at[j * _pnx + i])

func _raw_height(x: float, z: float, pd: float) -> float:
	var h := noise.get_noise_2d(x, z) * 0.55 + noise2.get_noise_2d(x, z) * 0.12
	# rise outside play bounds -> natural framing hills
	var dx := maxf(maxf(bounds.position.x - 2.0 - x, x - bounds.end.x - 2.0), 0.0)
	var dz := maxf(maxf(bounds.position.y - 2.0 - z, z - bounds.end.y - 2.0), 0.0)
	var edge := maxf(dx, dz)
	if edge > 0.0:
		# (a road leaves through a wide saddle: a steep cut there showed as a smear of bare rock)
		h += smoothstep(0.0, 12.0, edge) * (3.5 + noise.get_noise_2d(x * 2.0, z * 2.0) * 2.5) * smoothstep(1.5, 12.0, pd)
	# path & plots flatten
	var flat := smoothstep(5.0, 1.5, pd)
	var open := smoothstep(2.6, 4.6, pd)  # cliffs keep off roads, plots and set pieces
	var p := Vector2(x, z)
	for pl: Vector2 in plots:
		var d := pl.distance_squared_to(p)
		if d < 12.96:
			d = sqrt(d)
			flat = maxf(flat, smoothstep(3.6, 2.0, d))
			open = minf(open, smoothstep(2.1, 3.1, d))
	for k: Vector3 in keepout:
		var d2 := Vector2(k.x, k.y).distance_to(p)
		if d2 < k.z + 2.0:
			flat = maxf(flat, smoothstep(k.z + 2.0, k.z, d2))
			open = minf(open, smoothstep(k.z - 0.5, k.z + 1.0, d2))
	h = lerpf(h, -0.05 if pd < 1.8 else 0.0, flat)
	if land and open > 0.0:
		h += land.rise(x, z, pd) * open
	return h

func _build_heights() -> void:
	var n := _nx * _nz
	_heights.resize(n)
	if land == null:
		for j in _nz:
			for i in _nx:
				_heights[j * _nx + i] = _raw_height(_ax[i], _az[j], path_dist(_ax[i], _az[j]))
		return
	_bare.resize(n)
	_shore.resize(n)
	_shore.fill(99.0)
	_paved.resize(n)
	_wsd.clear()
	for w in land.waters.size():
		var a := PackedFloat32Array()
		a.resize(n)
		_wsd.append(a)
	for j in _nz:
		for i in _nx:
			var x := _ax[i]
			var z := _az[j]
			var k := j * _nx + i
			var pd := road_dist(x, z)
			var h := _raw_height(x, z, pd)
			_paved[k] = land.paved_at(x, z)
			var bare := h
			for w in land.waters.size():
				var wd: Dictionary = land.waters[w]
				var sd := land.water_dist(w, x, z, pd)
				_wsd[w][k] = sd
				if sd > 9.0:
					continue
				var y: float = wd["y"]
				if y < 1.0:
					# the hills around the map step back from a coast
					h = lerpf(minf(h, 0.35 + maxf(sd, 0.0) * 0.35), h, smoothstep(0.0, 9.0, sd))
					h = lerpf(y - float(wd["d"]), h, smoothstep(-1.15, 0.45, sd))
					_shore[k] = minf(_shore[k], sd)
				elif bare > y - 0.3:
					h = minf(h, lerpf(y - float(wd["d"]), h, smoothstep(-0.9, 0.35, sd)))
			_bare[k] = bare
			_heights[k] = h

static func _index(segs: Array, v: float, n: int) -> float:
	for s: Array in segs:
		if v < s[1]:
			return clampf(float(s[3]) + (v - float(s[0])) / float(s[2]), 0.0, n - 1.001)
	return n - 1.001

func _sample(a: PackedFloat32Array, x: float, z: float) -> float:
	var fx := _index(_segx, x, _nx)
	var fz := _index(_segz, z, _nz)
	var i := int(fx)
	var k := int(fz) * _nx + i
	var tx := fx - i
	return lerpf(lerpf(a[k], a[k + 1], tx), lerpf(a[k + _nx], a[k + _nx + 1], tx), fz - int(fz))

func height_at(x: float, z: float) -> float:
	return _sample(_heights, x, z)

## Distance to the nearest water at ground level (negative: in it).
func shore_dist(x: float, z: float) -> float:
	return 99.0 if land == null else _sample(_shore, x, z)

## Height feet stand on: roads cross water on bridges.
func walk_height(x: float, z: float) -> float:
	var h := height_at(x, z)
	if land and h < 0.32 and shore_dist(x, z) < 1.0:
		return 0.32
	return h

func in_water(x: float, z: float) -> bool:
	return land != null and shore_dist(x, z) < 0.3

## No footing: water away from the road, or a cliff.
func impassable(x: float, z: float) -> bool:
	if land == null:
		return false
	return (shore_dist(x, z) < 0.5 and road_dist(x, z) > 1.9) or height_at(x, z) > 1.3

## Footing for the hero and the soldiers on a 1 m grid, so they go round water and cliffs.
var _walk: AStarGrid2D

func _build_walk() -> void:
	if land == null:
		return
	_walk = AStarGrid2D.new()
	var b := bounds.grow(3.0)
	_walk.region = Rect2i(floori(b.position.x), floori(b.position.y), ceili(b.size.x), ceili(b.size.y))
	_walk.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_walk.update()
	for z in range(_walk.region.position.y, _walk.region.end.y):
		for x in range(_walk.region.position.x, _walk.region.end.x):
			if impassable(x, z):
				_walk.set_point_solid(Vector2i(x, z))

func clear_line(a: Vector2, b: Vector2) -> bool:
	if land == null:
		return true
	var n := ceili(a.distance_to(b) / 0.5)
	for i in range(1, n):
		var p := a.lerp(b, float(i) / n)
		if impassable(p.x, p.y):
			return false
	return true

## The free grid point nearest to p, within r metres; Vector2.INF if there is none.
func footing(p: Vector2, r := 5) -> Vector2:
	var c := Vector2i(p.round())
	var best := Vector2.INF
	var bd := INF
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var q := c + Vector2i(dx, dz)
			if not _walk.is_in_boundsv(q) or _walk.is_point_solid(q):
				continue
			var dd := Vector2(q).distance_squared_to(p)
			if dd < bd:
				bd = dd
				best = Vector2(q)
	return best

## Corner points of the way from a to b (without a). Straight when nothing is in between.
func route(a: Vector2, b: Vector2) -> PackedVector2Array:
	if _walk == null or clear_line(a, b):
		return PackedVector2Array([b])
	var from := footing(a)
	var to := footing(b)
	if from == Vector2.INF or to == Vector2.INF:
		return PackedVector2Array([b])
	var pts: PackedVector2Array = []
	for id in _walk.get_id_path(Vector2i(from), Vector2i(to), true):
		pts.append(Vector2(id))
	if clear_line(to, b):
		pts.append(b)
	# pull the string tight: keep only the corners that are needed
	var out: PackedVector2Array = []
	var at := a
	var i := 0
	while i < pts.size():
		var j := pts.size() - 1
		while j > i and not clear_line(at, pts[j]):
			j -= 1
		out.append(pts[j])
		at = pts[j]
		i = j + 1
	return out if not out.is_empty() else PackedVector2Array([b])

func slope_at(x: float, z: float) -> float:
	return Vector2(height_at(x + 0.4, z) - height_at(x - 0.4, z), height_at(x, z + 0.4) - height_at(x, z - 0.4)).length() / 0.8

func _vertex_data(k: int, x: float, z: float, h: float, slope: float) -> Array:
	var pd := road_dist(x, z) if land else path_dist(x, z)
	var pw := clampf(1.0 - (pd - 1.2) / 1.6, 0.0, 1.0)
	var shade := 1.0 - smoothstep(2.5, 7.0, h) * 0.25
	shade *= 0.92 + 0.08 * (noise2.get_noise_2d(x * 0.7, z * 0.7) * 0.5 + 0.5)
	var rock := smoothstep(0.5, 0.9, slope) * 0.9
	var sand := 0.0
	if land:
		# (the grassy hills around the map only where they are truly steep: bare patches looked smeared)
		var out := maxf(maxf(bounds.position.x - x, x - bounds.end.x), maxf(bounds.position.y - z, z - bounds.end.y))
		var steep := lerpf(0.5, 1.15, smoothstep(0.0, 3.0, out))
		rock = smoothstep(steep, steep + 0.5, slope)
		var sd := _shore[k]
		sand = smoothstep(1.7, 0.3, sd)
		pw *= smoothstep(0.0, 0.7, sd)
		shade *= lerpf(1.0, 0.62, smoothstep(0.2, -0.9, sd))
		if h > 1.0:
			sand = 0.0
			for w in land.waters.size():
				if float(land.waters[w]["y"]) > 1.0:
					sand = maxf(sand, smoothstep(0.9, 0.1, _wsd[w][k]) * smoothstep(1.2, 0.6, slope))
	return [Color(shade, shade, shade, pw), Vector2(rock, sand)]

func _build_mesh() -> void:
	var n := _nx * _nz
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var nrm := PackedVector3Array()
	verts.resize(n)
	cols.resize(n)
	uv.resize(n)
	uv2.resize(n)
	nrm.resize(n)
	for j in _nz:
		var j0 := maxi(j - 1, 0)
		var j1 := mini(j + 1, _nz - 1)
		for i in _nx:
			var i0 := maxi(i - 1, 0)
			var i1 := mini(i + 1, _nx - 1)
			var k := j * _nx + i
			var x := _ax[i]
			var z := _az[j]
			var h := _heights[k]
			var sx := (_heights[j * _nx + i1] - _heights[j * _nx + i0]) / (_ax[i1] - _ax[i0])
			var sz := (_heights[j1 * _nx + i] - _heights[j0 * _nx + i]) / (_az[j1] - _az[j0])
			verts[k] = Vector3(x, h, z)
			nrm[k] = Vector3(-sx, 1.0, -sz).normalized()
			var vd := _vertex_data(k, x, z, h, Vector2(sx, sz).length())
			cols[k] = vd[0]
			uv2[k] = vd[1]
			if land:
				uv[k] = Vector2(_paved[k], 0.0)
	var idx := PackedInt32Array()
	idx.resize((_nx - 1) * (_nz - 1) * 6)
	var o := 0
	for j in _nz - 1:
		for i in _nx - 1:
			var a := j * _nx + i
			var b := a + 1
			var c := a + _nx
			var d := c + 1
			# split each square along the diagonal that bends less: cliffs without saw teeth
			if absf(_heights[a] - _heights[d]) < absf(_heights[b] - _heights[c]) and land:
				idx[o] = a; idx[o + 1] = b; idx[o + 2] = d; idx[o + 3] = a; idx[o + 4] = d; idx[o + 5] = c
			else:
				idx[o] = a; idx[o + 1] = b; idx[o + 2] = c; idx[o + 3] = b; idx[o + 4] = d; idx[o + 5] = c
			o += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if land and not land.highs.is_empty() and Game.high_quality else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = _terrain_shader()
	mat.set_shader_parameter("detail", _detail_tex())
	var th: Dictionary = THEMES[theme]
	mat.set_shader_parameter("grass_tex", load("res://assets/textures/%s.png" % th["grass"]))
	mat.set_shader_parameter("dirt_tex", load("res://assets/textures/%s.png" % road_tex))
	mat.set_shader_parameter("grass_tint", th["grass_tint"])
	mat.set_shader_parameter("dirt_tint", th["dirt_tint"])
	mat.set_shader_parameter("colorize", th["colorize"])
	mat.set_shader_parameter("rock_col", th["rock"])
	mat.set_shader_parameter("sand_col", th["sand"])
	if land and not land.waters.is_empty():
		mat.set_shader_parameter("sand_col", Land.KINDS[land.waters[0]["kind"]]["shore"])
		if land.d.has("shore"):
			mat.set_shader_parameter("sand_col", land.d["shore"])
		var below: Color = Land.KINDS[land.waters[0]["kind"]]["deep"]
		mat.set_shader_parameter("depth_col", below.lerp(Color(0.03, 0.03, 0.05), 0.75))
	if land and not land.paved.is_empty():
		mat.set_shader_parameter("pave_tex", load("res://assets/textures/terrain_cobble.png"))
	mat.set_shader_parameter("snow_top", 1.0 if theme == "snow" else 0.0)
	mat.set_shader_parameter("cloud_strength", 0.12 if theme in ["night", "swamp", "necro"] else 0.24)
	mi.material_override = mat
	mi.name = "TerrainMesh"
	add_child(mi)

var _detail: NoiseTexture2D

func _detail_tex() -> NoiseTexture2D:
	if _detail == null:
		_detail = NoiseTexture2D.new()
		_detail.seamless = true
		_detail.width = 256
		_detail.height = 256
		var fn := FastNoiseLite.new()
		fn.frequency = 0.03
		_detail.noise = fn
	return _detail

## Water surfaces: the squares of the terrain grid that a body of water touches, at its own level.
func _build_waters() -> void:
	for w in land.waters.size():
		var wd: Dictionary = land.waters[w]
		var y: float = wd["y"]
		var sd: PackedFloat32Array = _wsd[w]
		var high := y > 1.0
		var margin := 1.2 if y > -1.0 else 2.6
		var map := {}
		var verts := PackedVector3Array()
		var uv := PackedVector2Array()
		var idx := PackedInt32Array()
		for j in _nz - 1:
			for i in _nx - 1:
				var q := [j * _nx + i, j * _nx + i + 1, (j + 1) * _nx + i, (j + 1) * _nx + i + 1]
				var lo := minf(minf(sd[q[0]], sd[q[1]]), minf(sd[q[2]], sd[q[3]]))
				if lo > (margin if not high else 0.7):
					continue
				if high and minf(minf(_bare[q[0]], _bare[q[1]]), minf(_bare[q[2]], _bare[q[3]])) < y - 0.35:
					continue  # past the lip of the cliff
				for k: int in q:
					if not map.has(k):
						map[k] = verts.size()
						verts.append(Vector3(_ax[k % _nx], y, _az[k / _nx]))
						uv.append(Vector2(sd[k], 0.0))
				idx.append_array([map[q[0]], map[q[1]], map[q[2]], map[q[1]], map[q[3]], map[q[2]]])
		if idx.is_empty():
			continue
		var nrm := PackedVector3Array()
		nrm.resize(verts.size())
		nrm.fill(Vector3.UP)
		var tan := PackedFloat32Array()
		tan.resize(verts.size() * 4)
		for i in verts.size():
			tan[i * 4] = 1.0
			tan[i * 4 + 3] = 1.0
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = nrm
		arr[Mesh.ARRAY_TANGENT] = tan
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = Land.water_material(wd["kind"], _detail_tex())
		mi.name = "Water%d" % w
		add_child(mi)
		wd = wd.duplicate()
		wd["node"] = mi
		land.waters = land.waters.duplicate()
		land.waters[w] = wd
	for f: Dictionary in land.falls:
		_build_fall(f)

func _build_fall(f: Dictionary) -> void:
	var at := Vector2(f["at"][0], f["at"][1])
	var dir := Vector2(f.get("dir", [0, 1])[0], f.get("dir", [0, 1])[1]).normalized()
	var top: float = f["top"]
	var bot: float = f["bot"]
	# the cliff has a ragged edge: walk out along the stream to where the ground drops away
	var lip := at - dir * 3.0
	for i in 40:
		if _sample(_bare, lip.x, lip.y) < top - 0.2 and i > 0:
			break
		lip += dir * 0.15
	var foot := lip + dir * 1.2
	if bot > -0.1:
		bot = height_at(foot.x, foot.y)
	var mi := MeshInstance3D.new()
	mi.mesh = Land.fall_mesh(f["w"], top - bot + 0.1)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = Land.fall_material(f["kind"], _detail_tex())
	mi.position = Vector3(lip.x, top, lip.y)
	mi.rotation.y = atan2(dir.x, dir.y)
	mi.name = "Fall"
	add_child(mi)
	f["foot"] = Vector3(foot.x, bot, foot.y)
	for w: Dictionary in land.waters:
		if w.has("node") and absf(float(w["y"]) - bot) < 0.3 and w["kind"] != "ice":
			((w["node"] as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("fall_a", Vector4(foot.x, foot.y, 0.0, float(f["w"]) * 0.62 + 0.8))

func _terrain_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform sampler2D grass_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D dirt_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D pave_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 grass_tint : source_color = vec3(1.0);
uniform vec3 dirt_tint : source_color = vec3(1.0);
uniform vec4 colorize = vec4(0.0);
uniform vec3 rock_col : source_color = vec3(0.5);
uniform vec3 sand_col : source_color = vec3(0.8, 0.7, 0.5);
uniform vec3 depth_col : source_color = vec3(0.02, 0.05, 0.08);
uniform float snow_top = 0.0;
uniform float cloud_strength = 0.24;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = wpos.xz * 0.16;
	float n = texture(detail, wpos.xz * 0.035).r;
	float n2 = texture(detail, wpos.xz * 0.11 + vec2(0.3, 0.7)).r;
	vec3 g = texture(grass_tex, uv).rgb;
	vec3 g2 = texture(grass_tex, uv * 0.37 + vec2(0.31, 0.17)).rgb;
	g = mix(g, g2, 0.4) * grass_tint * (0.82 + 0.36 * n);
	float lum = dot(g, vec3(0.3, 0.59, 0.11));
	g = mix(g, colorize.rgb * lum * 2.0, colorize.a);
	vec3 d = texture(dirt_tex, uv * 1.1 + vec2(n2 * 0.05)).rgb * dirt_tint * (0.9 + 0.2 * n);
	if (UV.x > 0.01) {
		d = mix(d, texture(pave_tex, uv * 0.9).rgb * dirt_tint * (0.9 + 0.2 * n), smoothstep(0.35, 0.65, UV.x + (n2 - 0.5) * 0.5));
	}
	float pw = max(COLOR.a, UV.x);
	float edge = smoothstep(0.42, 0.6, pw + (n2 - 0.5) * 0.4);
	vec3 c = mix(g, d, edge);
	c *= 1.0 - 0.28 * smoothstep(0.15, 0.42, pw) * (1.0 - edge);
	float rk = clamp(UV2.x, 0.0, 1.0);
	if (rk > 0.01) {
		// layered cliff: warped beds of rock, vertical cracks, darker at the foot
		vec2 side = vec2((wpos.x + wpos.z * 0.6) * 0.055, wpos.y * 0.16);
		float w1 = texture(detail, side + vec2(0.0, n * 0.12)).r;
		float bed = texture(detail, vec2(side.x * 0.35, wpos.y * 0.42 + n * 0.5)).r;
		float crack = texture(detail, vec2((wpos.x + wpos.z * 0.6) * 0.17, wpos.y * 0.05)).r;
		vec3 r = rock_col * (0.62 + 0.85 * smoothstep(0.25, 0.75, bed * 0.6 + w1 * 0.4));
		r *= 0.72 + 0.28 * smoothstep(0.3, 0.46, crack);
		r *= 0.8 + 0.3 * smoothstep(-0.4, 3.0, wpos.y);
		// grass or snow creeps over the upper edge
		float lip = smoothstep(0.45, 0.75, rk + (n2 - 0.5) * 0.7);
		c = mix(c, r, lip * mix(1.0, 0.8, snow_top * smoothstep(0.5, 0.7, w1)));
	}
	c = mix(c, sand_col * (0.85 + 0.3 * n2), clamp(UV2.y, 0.0, 1.0) * (1.0 - rk * 0.8));
	c *= COLOR.rgb;
	c = mix(depth_col, c, smoothstep(-5.0, -1.4, wpos.y));
	float cl = texture(detail, wpos.xz * 0.011 + vec2(TIME * 0.006, TIME * 0.0035)).r;
	c *= 1.0 - cloud_strength * smoothstep(0.48, 0.72, cl);
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
"""
	return sh

# ---------------------------------------------------------------- vegetation

func _blocked(x: float, z: float, path_clear: float, plot_clear: float) -> bool:
	if (road_dist(x, z) if land else path_dist(x, z)) < path_clear:
		return true
	var p := Vector2(x, z)
	for pl: Vector2 in plots:
		if pl.distance_squared_to(p) < plot_clear * plot_clear:
			return true
	for k in keepout:
		if Vector2(k.x, k.y).distance_to(p) < k.z:
			return true
	if land and (shore_dist(x, z) < 0.6 or slope_at(x, z) > 0.55 or _paved_near(x, z)):
		return true
	return false

func _paved_near(x: float, z: float) -> bool:
	return not land.paved.is_empty() and _sample(_paved, x, z) > 0.2

func build_grass(count: int) -> void:
	count = int(count * float(THEMES[theme]["tufts"]))
	if count <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var xf := []
	var cols := []
	var base: Color = THEMES[theme]["tuft"]
	var tries := 0
	while xf.size() < count and tries < count * 6:
		tries += 1
		var x := rng.randf_range(bounds.position.x - 6.0, bounds.end.x + 6.0)
		var z := rng.randf_range(bounds.position.y - 4.0, bounds.end.y + 5.0)
		if _blocked(x, z, 2.3, 2.1):
			continue
		var h := height_at(x, z)
		if h > 2.5 and land == null:
			continue
		var s := rng.randf_range(0.6, 1.25)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.3), s))
		xf.append(Transform3D(b, Vector3(x, h - 0.02, z)))
		cols.append(base.lerp(base.lightened(0.25), rng.randf()).lerp(base.darkened(0.2), rng.randf() * 0.5))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _tuft_mesh()
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform vec3 tint_a : source_color;
uniform vec3 tint_b : source_color;
varying vec3 tint;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * 2.2 + wp.x * 0.6 + wp.z * 0.4) * 0.12 + sin(TIME * 3.7 + wp.z) * 0.04;
	VERTEX.x += sway * UV.y;
	VERTEX.z += sway * 0.5 * UV.y;
	float n = fract(sin(dot(floor(wp.xz * 0.35), vec2(12.9898, 78.233))) * 43758.5453);
	float n2 = sin(wp.x * 0.21 + cos(wp.z * 0.17) * 2.0) * 0.5 + 0.5;
	tint = mix(tint_a, tint_b, n2 * 0.7 + n * 0.3);
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	ALBEDO = tint * mix(0.6, 1.12, UV.y);
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 1.0;
}
"""
	mat.shader = s
	mat.set_shader_parameter("tint_a", base.darkened(0.25))
	mat.set_shader_parameter("tint_b", base.lightened(0.18))
	mmi.material_override = mat
	mmi.name = "Grass"
	add_child(mmi)

func _tuft_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var blades := 6
	for b in blades:
		var a := b * TAU / blades + randf() * 0.5
		var r := 0.08
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-dir.z, 0, dir.x) * 0.045
		var base := dir * r
		var tip := dir * (r + 0.18) + Vector3(0, 0.42 + randf() * 0.18, 0)
		verts.append_array([base - side, base + side, tip])
		uvs.append_array([Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1)])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var nrm := PackedVector3Array()
	nrm.resize(verts.size())
	nrm.fill(Vector3.UP)
	arr[Mesh.ARRAY_NORMAL] = nrm
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

## Heavy placed props are drawn as one MultiMesh per decor_cell square instead of one per model. The
## renderer culls and picks the LOD of a MultiMesh as a whole by its bounding box: one that spans
## the map was always drawn in full (every tree off screen, and again in each shadow cascade) and
## at the closest LOD. Cells let the camera and each cascade skip the props outside them.
static var decor_cell := 20.0  # 0: one MultiMesh per model (test_runner decorcell=0, A/B)

## Only models with many triangles are split: every part is a draw call more in each pass, and
## flowers or fences cost less to draw whole than to cull.
const DECOR_SPLIT_TRIS := 7000

static func _heavy(name: String) -> bool:
	var m := Assets.mesh(name)
	if m == null:
		return false
	var tris := 0
	for i in m.get_surface_count():
		tris += (m as ArrayMesh).surface_get_array_index_len(i) / 3 if m is ArrayMesh else 0
	return tris >= DECOR_SPLIT_TRIS

func _decor_cells(xf: Array) -> Array:
	if decor_cell <= 0.0:
		return [xf]
	var cells := {}
	for x: Transform3D in xf:
		var k := Vector2i(floori(x.origin.x / decor_cell), floori(x.origin.z / decor_cell))
		if not cells.has(k):
			cells[k] = []
		(cells[k] as Array).append(x)
	return cells.values()

func scatter_decor(defs: Array, seed_val: int) -> void:
	## defs: [ [model_name, count, min_spacing, region("edge"/"inner"/"any"), scale_min, scale_max], ... ]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var placed: Array = []  # Vector3(x,z,r)
	for d in defs:
		var name: String = d[0]
		var count: int = d[1]
		var spacing: float = d[2]
		var region: String = d[3]
		var xf := []
		var tries := 0
		while xf.size() < count and tries < count * 40:
			tries += 1
			var x := rng.randf_range(X0 + 4.0, X1 - 4.0)
			var z := rng.randf_range(Z0 + 3.0, Z1 - 2.0)
			var inside := bounds.grow(-1.0).has_point(Vector2(x, z))
			if region == "edge" and inside:
				continue
			if region == "inner" and not inside:
				continue
			if region == "near" and not bounds.grow(4.0).has_point(Vector2(x, z)):
				continue
			if _blocked(x, z, 3.0 if region != "edge" else 3.6, 2.8):
				continue
			var h := height_at(x, z)
			if region == "edge" and h > 6.5:
				continue
			var ok := true
			for p in placed:
				if Vector2(p.x, p.y).distance_to(Vector2(x, z)) < maxf(spacing, p.z):
					ok = false
					break
			if not ok:
				continue
			placed.append(Vector3(x, z, spacing * 0.8))
			var s := rng.randf_range(d[4], d[5])
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
			xf.append(Transform3D(b, Vector3(x, h - 0.05, z)))
		if not decor_xf.has(name):
			decor_xf[name] = []
		(decor_xf[name] as Array).append_array(xf)
		# low quality (phones): only trees and houses keep shadow-map shadows; small props skip the shadow pass
		put(name, xf, region != "tiny" and (Game.high_quality or name.begins_with("tree") or name == "house"))

## Draws copies of a model in the colours of the region.
func put(name: String, xf: Array, shadows: bool) -> void:
	var em: Material = null  # one themed material for all the parts of a model
	for part in (_decor_cells(xf) if _heavy(name) else [xf]):
		var mmi := Assets.multimesh(name, part, self, shadows)
		if mmi and name in ["lamp", "crystals", "house", "barrels", "fence"] and decor_snow > 0.0:
			mmi.material_overlay = Assets.snow_overlay()
		elif mmi and (decor_colorize.a > 0.0 or decor_snow > 0.0):
			if em == null:
				em = Assets.env_material(mmi.multimesh.mesh, decor_colorize, decor_snow)
			if em:
				mmi.material_override = em
