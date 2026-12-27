class_name Land
extends RefCounted
## Landforms of one region (LandData): distances to its water and cliffs for Terrain, and the
## water surfaces, waterfalls and their materials.

## Water looks. deep / shallow / foam colours, how it moves, how bright it glows.
const KINDS := {
	"river": {"deep": Color(0.05, 0.3, 0.44), "shallow": Color(0.2, 0.62, 0.68), "shore": Color(0.8, 0.74, 0.55), "flow": Vector2(0.0, 0.1), "wave": 0.03},
	"pond": {"deep": Color(0.05, 0.27, 0.36), "shallow": Color(0.2, 0.57, 0.55), "shore": Color(0.6, 0.58, 0.4), "flow": Vector2(0.012, 0.02), "wave": 0.012},
	"moon": {"deep": Color(0.04, 0.12, 0.34), "shallow": Color(0.2, 0.52, 0.8), "shore": Color(0.42, 0.48, 0.62), "flow": Vector2(0.01, 0.018), "wave": 0.012, "glow": 0.35},
	"sea": {"deep": Color(0.02, 0.2, 0.36), "shallow": Color(0.12, 0.56, 0.62), "shore": Color(0.86, 0.78, 0.58), "flow": Vector2(0.015, -0.03), "wave": 0.09, "surf": 1.0, "reach": 9.0},
	"swamp": {"deep": Color(0.05, 0.13, 0.09), "shallow": Color(0.2, 0.32, 0.16), "shore": Color(0.24, 0.25, 0.17), "flow": Vector2(0.006, 0.008), "wave": 0.0, "scum": 1.0, "glow": 0.1},
	"gorge": {"deep": Color(0.05, 0.24, 0.32), "shallow": Color(0.3, 0.6, 0.62), "shore": Color(0.42, 0.32, 0.26), "flow": Vector2(0.0, 0.22), "wave": 0.05, "wall": 1.0},
	"ice": {"deep": Color(0.42, 0.64, 0.82), "shallow": Color(0.74, 0.88, 0.96), "shore": Color(0.86, 0.9, 0.97)},
	"lava": {"deep": Color(1.0, 0.34, 0.04), "shallow": Color(0.16, 0.04, 0.03), "shore": Color(0.12, 0.09, 0.09)},
	"abyss": {"deep": Color(0.05, 0.02, 0.14), "shallow": Color(0.36, 0.14, 0.62), "shore": Color(0.2, 0.18, 0.3), "wall": 1.0},
}

var d: Dictionary
var highs: Array = []
var waters: Array = []
var falls: Array = []
var paved: Array = []
var noise: FastNoiseLite

static func of(id: String) -> Land:
	if not LandData.DATA.has(id):
		return null
	var l := Land.new()
	l.d = LandData.DATA[id]
	l.highs = l.d.get("high", [])
	l.waters = l.d.get("water", [])
	l.falls = l.d.get("falls", []).duplicate(true)
	l.paved = l.d.get("paved", [])
	l.noise = FastNoiseLite.new()
	l.noise.seed = hash(id) & 0xffff
	l.noise.frequency = 0.16
	l.noise.fractal_octaves = 2
	return l

## Distance from (x, z) to the edge of a set of shapes: negative inside. `pd` = distance to the road.
static func dist(shapes: Array, x: float, z: float, pd: float) -> float:
	var best := 1e9
	for s: Array in shapes:
		var k: String = s[0]
		var cut := k.begins_with("-")
		var v := 1e9
		match k.trim_prefix("-"):
			"c":
				var px: float = x - s[1]
				var pz: float = z - s[2]
				var rx: float = s[3]
				var rz: float = s[4]
				var k0 := sqrt(px * px / (rx * rx) + pz * pz / (rz * rz))
				if k0 < 0.05:
					v = -minf(rx, rz)
				else:
					v = k0 * (k0 - 1.0) / sqrt(px * px / (rx * rx * rx * rx) + pz * pz / (rz * rz * rz * rz))
			"l":
				var pts: Array = s[1]
				var p := Vector2(x, z)
				for i in pts.size() - 1:
					var a := Vector2(pts[i][0], pts[i][1])
					var ab := Vector2(pts[i + 1][0], pts[i + 1][1]) - a
					var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
					v = minf(v, (p - a - ab * t).length())
				v -= float(s[2])
			"r":
				v = absf(x - float(s[1]) - sin(z * 0.15) * 1.5) - float(s[2])
			"h":
				v = float(s[3]) - (float(s[1]) * x + float(s[2]) * z)
			"road":
				v = float(s[1]) - pd
		best = maxf(best, -v) if cut else minf(best, v)
	return best

func _ragged(amount: float, x: float, z: float) -> float:
	return noise.get_noise_2d(x, z) * 2.0 * amount

## Height of the plateaus at a point (0 on the plain). Cliffs fall in two steps, so they read as
## rock and not as a dune; they melt away towards roads and build plots (`open` 0..1).
func rise(x: float, z: float, pd: float) -> float:
	var h := 0.0
	for hi in highs:
		var sd := dist(hi["s"], x, z, pd)
		if sd > 2.0:
			continue
		sd += _ragged(hi["n"], x, z)
		var hh: float = hi["h"]
		h = maxf(h, hh * (0.58 * smoothstep(0.5, -0.45, sd) + 0.42 * smoothstep(-0.9, -1.9, sd)))
	return h

func water_dist(i: int, x: float, z: float, pd: float) -> float:
	var w: Dictionary = waters[i]
	var sd := dist(w["s"], x, z, pd)
	if absf(sd) < 6.0:
		sd += _ragged(w["n"], x + 31.0, z - 17.0)
	return sd

func paved_at(x: float, z: float) -> float:
	if paved.is_empty():
		return 0.0
	return smoothstep(0.5, -0.4, dist(paved, x, z, 1e9) + _ragged(0.35, x, z))

# ---------------------------------------------------------------- water surfaces

static var _shaders := {}

static func _shader(name: String, code: String) -> Shader:
	if not _shaders.has(name):
		var s := Shader.new()
		s.code = code
		_shaders[name] = s
	return _shaders[name]

## Surface material of one body of water. `detail`: the terrain's tiling noise texture.
static func water_material(kind: String, detail: Texture2D) -> ShaderMaterial:
	var k: Dictionary = KINDS[kind]
	var m := ShaderMaterial.new()
	match kind:
		"ice": m.shader = _shader("ice", ICE)
		"lava": m.shader = _shader("lava", LAVA)
		"abyss": m.shader = _shader("abyss", ABYSS)
		_:
			m.shader = _shader("water", WATER)
			m.set_shader_parameter("flow", k["flow"])
			m.set_shader_parameter("wave", k["wave"])
			m.set_shader_parameter("surf", k.get("surf", 0.0))
			m.set_shader_parameter("scum", k.get("scum", 0.0))
			m.set_shader_parameter("glow", k.get("glow", 0.0))
			m.set_shader_parameter("reach", k.get("reach", 3.4))
	m.set_shader_parameter("detail", detail)
	m.set_shader_parameter("deep", k["deep"])
	m.set_shader_parameter("shallow", k["shallow"])
	return m

static func fall_material(kind: String, detail: Texture2D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("fall", FALL)
	m.set_shader_parameter("detail", detail)
	var c: Array = {
		"water": [Color(0.2, 0.56, 0.68), Color(0.93, 0.97, 1.0), 0.9, 0.0],
		"moon": [Color(0.16, 0.36, 0.72), Color(0.75, 0.9, 1.0), 0.7, 0.4],
		"ice": [Color(0.5, 0.74, 0.92), Color(0.95, 0.98, 1.0), 0.0, 0.0],
		"lava": [Color(0.75, 0.13, 0.02), Color(1.0, 0.62, 0.12), 0.22, 1.6],
	}[kind]
	m.set_shader_parameter("body", c[0])
	m.set_shader_parameter("foam", c[1])
	m.set_shader_parameter("speed", c[2])
	m.set_shader_parameter("glow", c[3])
	return m

## A waterfall: a sheet that leaves the lip, bends over and drops. `at` = middle of the lip.
static func fall_mesh(width: float, drop: float) -> ArrayMesh:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	# outline, seen from the side: (out from the lip, height below the lip)
	var line := [Vector2(-1.1, 0.02), Vector2(-0.3, 0.02), Vector2(0.15, -0.06), Vector2(0.45, -0.28), Vector2(0.68, -0.7)]
	var steps := maxi(3, int(drop / 1.2))
	for i in range(1, steps + 1):
		var t := float(i) / steps
		line.append(Vector2(0.68 + 0.42 * t, lerpf(-0.7, -drop, t)))
	var cols := 6
	var run := 0.0
	for j in line.size():
		if j > 0:
			run += (line[j] as Vector2).distance_to(line[j - 1])
		var tg: Vector2 = (line[mini(j + 1, line.size() - 1)] - line[maxi(j - 1, 0)]).normalized()
		for i in cols + 1:
			var u := float(i) / cols * 2.0 - 1.0
			var spread := 1.0 + 0.12 * clampf(run / maxf(drop, 0.1), 0.0, 1.0)
			# the middle of the sheet falls a little further out than its sides
			v.append(Vector3(u * width * 0.5 * spread, line[j].y, line[j].x + 0.16 * (1.0 - u * u) * clampf(run, 0.0, 1.0)))
			n.append(Vector3(u * 0.35, -tg.x * -1.0 if tg.y > -0.1 else -tg.y * 0.15, 1.0 if tg.y < -0.1 else 0.2).normalized())
			uv.append(Vector2(float(i) / cols, run))
	for j in line.size() - 1:
		for i in cols:
			var a := j * (cols + 1) + i
			idx.append_array([a, a + 1, a + cols + 1, a + 1, a + cols + 2, a + cols + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

# UV.x of a water mesh = distance to the shore (negative in the water)
const WATER := """
shader_type spatial;
render_mode blend_mix, specular_schlick_ggx, cull_disabled, depth_draw_opaque;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
uniform vec2 flow = vec2(0.0, 0.1);
uniform float wave = 0.03;
uniform float surf = 0.0;
uniform float scum = 0.0;
uniform float glow = 0.0;
uniform float reach = 3.4;
uniform vec4 fall_a = vec4(0.0, 0.0, 0.0, 0.0);
varying vec3 wpos;
float fall(float lo, float hi, float x) { return 1.0 - smoothstep(lo, hi, x); }
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += (sin(wpos.z * 1.1 + TIME * 1.5) + sin(wpos.x * 0.8 + TIME * 1.1)) * 0.5 * wave;
}
void fragment() {
	float sd = -UV.x;
	vec2 p = wpos.xz * 0.075;
	vec2 fl = flow * TIME;
	float a = texture(detail, p - fl).r;
	float b = texture(detail, p * 1.37 + vec2(0.37, 0.11) - fl * 1.6).r;
	float c2 = texture(detail, p * 3.1 + vec2(0.1, 0.6) - fl * 2.4).r;
	// bright web of light where the two layers cross
	float web = fall(0.0, 0.075, abs(a - b) - (c2 - 0.5) * 0.03);
	vec3 col = mix(shallow, deep, smoothstep(0.15, reach, sd + (a - 0.5) * 1.6));
	col *= 0.8 + b * 0.4;
	col += web * (shallow * 0.55 + 0.012) * mix(1.0, 0.45, smoothstep(0.0, reach, sd)) * (1.0 - scum * 0.75);
	// foam along the shore, and bands of surf rolling in on the sea
	// (a thin rim, and a broken line lapping just off it)
	float lap = sd + (c2 - 0.5) * 0.7 + sin(TIME * 0.9 + a * 9.0) * 0.08;
	float foam = fall(0.04, 0.34, lap) * 0.9;
	foam = max(foam, (1.0 - smoothstep(0.03, 0.12, abs(lap - 0.62))) * smoothstep(0.45, 0.62, a) * 0.6);
	if (surf > 0.0) {
		float ph = sd * 1.5 + TIME * 0.75 + (a - 0.5) * 5.0;
		foam = max(foam, smoothstep(0.86, 0.99, sin(ph)) * fall(0.6, 5.5, sd) * smoothstep(0.42, 0.6, c2 + 0.12) * surf);
	}
	if (fall_a.w > 0.0) {
		float fd = length((wpos.xz - fall_a.xy) * vec2(1.0, 1.35)) / fall_a.w;
		float ring = smoothstep(0.55, 0.95, sin(fd * 9.0 - TIME * 3.4 + c2 * 4.0) * 0.5 + 0.5) * fall(0.7, 1.7, fd);
		foam = max(foam, max(fall(0.35, 1.0, fd + (c2 - 0.5) * 0.9), ring * 0.7));
	}
	foam *= 1.0 - scum * 0.8;
	col = mix(col, vec3(0.9, 0.96, 1.0), clamp(foam, 0.0, 1.0) * 0.82);
	// duckweed on still marsh water
	float weed = scum * smoothstep(0.5, 0.56, texture(detail, wpos.xz * 0.05 + vec2(TIME * 0.002)).r * 0.65 + c2 * 0.35);
	col = mix(col, vec3(0.2, 0.34, 0.1) * (0.7 + c2 * 0.7), weed * 0.9);
	ALBEDO = clamp(col, 0.0, 1.0);
	EMISSION = col * glow * (0.35 + web);
	ROUGHNESS = mix(0.09, 0.8, max(weed, foam * 0.6));
	SPECULAR = mix(0.7, 0.2, weed);
	ALPHA = clamp(mix(0.72, 0.95, smoothstep(0.0, 1.6, sd)) + foam * 0.3 + weed * 0.3, 0.0, 1.0) * smoothstep(-0.75, -0.25, sd);
	NORMAL_MAP = vec3(0.5 + (a - b) * 0.8, 0.5 + (c2 - 0.5) * 0.45, 1.0);
}
"""

const ICE := """
shader_type spatial;
render_mode specular_schlick_ggx, cull_disabled;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
varying vec3 wpos;
float fall(float lo, float hi, float x) { return 1.0 - smoothstep(lo, hi, x); }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float sd = -UV.x;
	float a = texture(detail, wpos.xz * 0.06).r;
	float b = texture(detail, wpos.xz * 0.083 + vec2(0.4, 0.2)).r;
	float c = texture(detail, wpos.xz * 0.31).r;
	vec3 col = mix(shallow, deep, smoothstep(0.0, 3.6, sd + (a - 0.5) * 3.0));
	float crack = fall(0.0, 0.012, abs(a - 0.52)) + fall(0.0, 0.009, abs(b - 0.47)) * 0.8 + fall(0.0, 0.008, abs(b - 0.6)) * 0.5;
	col = mix(col, vec3(0.96, 0.99, 1.0), clamp(crack, 0.0, 1.0) * 0.75);
	col += (c - 0.5) * 0.06;
	// wind-blown snow lies on part of the ice and along the shore
	float snow = max(smoothstep(0.54, 0.68, b * 0.7 + c * 0.3), fall(0.0, 0.7, sd + (c - 0.5)));
	col = mix(col, vec3(0.82, 0.87, 0.95), snow * 0.9);
	ALBEDO = col;
	ROUGHNESS = mix(0.16, 0.85, max(snow, crack * 0.4));
	SPECULAR = 0.65;
}
"""

const LAVA := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
uniform vec4 fall_a = vec4(0.0, 0.0, 0.0, 0.0);
varying vec3 wpos;
float fall(float lo, float hi, float x) { return 1.0 - smoothstep(lo, hi, x); }
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(wpos.x * 0.7 + wpos.z * 0.9 + TIME * 0.7) * 0.03;
}
void fragment() {
	float sd = -UV.x;
	vec2 p = wpos.xz * 0.06;
	float a = texture(detail, p + vec2(TIME * 0.006, TIME * 0.004)).r;
	float b = texture(detail, p * 1.7 + vec2(a * 0.12 - TIME * 0.008, 0.3)).r;
	float c = texture(detail, p * 4.2 + vec2(0.2, TIME * 0.01)).r;
	// dark plates drifting on the melt, bright seams between them, a crusted shore
	float seam = fall(0.0, 0.17, abs(a - b) - (c - 0.5) * 0.1);
	float heat = clamp(seam * 0.95 + smoothstep(0.52, 0.7, a) * 0.6, 0.0, 1.0) * smoothstep(-0.1, 0.9, sd + (c - 0.5) * 0.8);
	if (fall_a.w > 0.0) {
		heat = max(heat, fall(0.3, 1.4, length(wpos.xz - fall_a.xy) / fall_a.w + (c - 0.5) * 0.8));
	}
	vec3 hot = mix(deep, vec3(1.0, 0.78, 0.3), smoothstep(0.72, 1.0, heat));
	ALBEDO = mix(shallow * (0.6 + c * 0.8), deep * 0.5, heat);
	EMISSION = hot * heat * (1.25 + 0.3 * sin(TIME * 0.8 + a * 12.0));
	ROUGHNESS = 0.9;
}
"""

const ABYSS := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
varying vec3 wpos;
float fall(float lo, float hi, float x) { return 1.0 - smoothstep(lo, hi, x); }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float sd = -UV.x;
	vec2 p = wpos.xz * 0.05;
	float a = texture(detail, p + vec2(TIME * 0.008, -TIME * 0.005)).r;
	float b = texture(detail, p * 1.6 + vec2(a * 0.25 - TIME * 0.006, TIME * 0.007)).r;
	float c = texture(detail, p * 5.0 - vec2(TIME * 0.01, 0.0)).r;
	float mist = smoothstep(0.42, 0.72, a * 0.55 + b * 0.45);
	vec3 col = mix(deep, shallow, mist * 0.8);
	col += vec3(0.55, 0.3, 1.0) * fall(0.0, 0.03, abs(a - b)) * 0.4;
	float star = smoothstep(0.76, 0.82, texture(detail, p * 11.0).r) * (0.5 + 0.5 * sin(TIME * 2.0 + c * 20.0));
	col += star * vec3(0.7, 0.75, 1.0) * (1.0 - mist);
	ALBEDO = col * 1.15;
	ALPHA = 1.0;
}
"""

const FALL := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_disabled;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform vec3 body : source_color;
uniform vec3 foam : source_color;
uniform float speed = 0.9;
uniform float glow = 0.0;
varying float side;
float fall(float lo, float hi, float x) { return 1.0 - smoothstep(lo, hi, x); }
void vertex() { side = UV.x * 2.0 - 1.0; }
void fragment() {
	float x = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).x * 0.0 + UV.x;
	float a = texture(detail, vec2(x * 0.55, UV.y * 0.055 - TIME * speed * 0.16)).r;
	float b = texture(detail, vec2(x * 1.3 + 0.4, UV.y * 0.09 - TIME * speed * 0.27)).r;
	float streak = smoothstep(0.42, 0.68, a * 0.55 + b * 0.45);
	float lip = fall(0.9, 1.7, UV.y);
	vec3 c = mix(body, foam, clamp(streak * 0.85 + lip * 0.18, 0.0, 1.0));
	ALBEDO = c;
	EMISSION = c * (glow + 0.06);
	ROUGHNESS = 0.5;
	float edge = fall(0.8, 1.0, abs(side) + (b - 0.5) * 0.35);
	ALPHA = edge * mix(0.86, 1.0, streak) * smoothstep(0.0, 0.5, UV.y);
}
"""
