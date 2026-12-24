class_name ModelView
extends TextureRect
## A character or a tower on a small stone stage inside a menu page (the codex): turns slowly by
## itself, a drag turns it, a tap makes it strike. It renders in its own world only while it is on
## screen. Check can_show() first: the model may still be in a download chunk that has not arrived.

const STAGE_R := 0.48
const FOV := 26.0
const SPIN := 0.35       # rad/s once left alone
const SPIN_WAIT := 1.5   # seconds after a touch before it turns by itself again

var _vp: SubViewport
var _cam: Camera3D
var _sun: DirectionalLight3D
var _turn: Node3D        # what turns: the stage and the model on it
var _held: Node3D        # the model
var _stage: Node3D
var _unit: CharacterModel
var _yaw := -0.35
var _wait := 0.0
var _drag := false
var _moved := 0.0
var _rate := 1.0
var _flap: Array = []
var _flap_ph := 0.0
var _strike := 0.0
var _crew: Array[CharacterModel] = []

static func can_show(model: String) -> bool:
	return Content.allows(Assets.CHAR_DIR + model + ".glb")

static func make(sz: Vector2) -> ModelView:
	var v := ModelView.new()
	v.custom_minimum_size = sz
	v.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	v.stretch_mode = TextureRect.STRETCH_SCALE
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	v.mouse_default_cursor_shape = Control.CURSOR_DRAG
	v._build(sz)
	return v

func _build(sz: Vector2) -> void:
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.size = Vector2i(sz)
	_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_vp)
	texture = _vp.get_texture()
	# a transparent viewport's colours come multiplied by their alpha: blended as plain colour,
	# every soft edge gets a dark rim
	var cm := CanvasItemMaterial.new()
	cm.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	material = cm
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.92)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 2.0
	# (a sky only to be reflected: armour and blades came out black without one)
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.4, 0.58, 0.9)
	sm.sky_horizon_color = Color(0.95, 0.9, 0.82)
	sm.ground_horizon_color = Color(0.5, 0.48, 0.45)
	sm.ground_bottom_color = Color(0.18, 0.18, 0.22)
	var sky := Sky.new()
	sky.sky_material = sm
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.rotation_degrees = Vector3(-46, -32, 0)
	sun.light_energy = 1.05
	sun.shadow_enabled = Game.high_quality
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 6.0
	_vp.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18, 155, 0)
	rim.light_color = Color(0.6, 0.74, 1.0)
	rim.light_energy = 0.55
	_vp.add_child(rim)
	_cam = Camera3D.new()
	_cam.fov = FOV
	_vp.add_child(_cam)
	_turn = Node3D.new()
	_turn.rotation.y = _yaw
	_vp.add_child(_turn)
	_stage = Node3D.new()
	_turn.add_child(_stage)
	var disc := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = STAGE_R
	cy.bottom_radius = STAGE_R * 1.04
	cy.height = 0.07
	cy.radial_segments = 48
	disc.mesh = cy
	disc.position.y = -0.035
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.17, 0.19, 0.27)
	stone.roughness = 0.85
	disc.material_override = stone
	_stage.add_child(disc)
	var ring := MeshInstance3D.new()
	var to := TorusMesh.new()
	to.inner_radius = STAGE_R - 0.012
	to.outer_radius = STAGE_R + 0.012
	to.rings = 48
	to.ring_segments = 8
	ring.mesh = to
	var gold := StandardMaterial3D.new()
	gold.albedo_color = UI.GOLD
	gold.metallic = 0.9
	gold.roughness = 0.38
	ring.material_override = gold
	_stage.add_child(ring)
	_frame(1.0)

## Camera so that a model `top` high (stage units) and the stage fill the picture.
func _frame(top: float) -> void:
	var asp := custom_minimum_size.x / custom_minimum_size.y
	var half := tan(deg_to_rad(FOV * 0.5))
	var h := top + 0.2
	var d := maxf(h * 0.5 / half, (STAGE_R + 0.06) / (half * asp)) + STAGE_R * 0.6
	var mid := Vector3(0, h * 0.5 - 0.1, 0)
	_cam.position = mid + Vector3(0, d * 0.16, d)
	_cam.look_at_from_position(_cam.position, mid, Vector3.UP)

func _clear() -> void:
	if _held:
		_held.queue_free()
	_held = Node3D.new()
	_turn.add_child(_held)
	_unit = null
	_crew = []
	_flap = []
	_strike = 0.0

func show_enemy(type: String) -> void:
	_clear()
	_sun.light_energy = 1.05
	var e: Dictionary = DB.ENEMIES[type]
	_unit = CharacterModel.new()
	_unit.ground_blob = false
	_held.add_child(_unit)
	_unit.setup(e["model"], 1.0, e.get("tint", Color.WHITE), Enemy.weapon_of(type))
	var top := 1.02
	if e["model"] == "wolf":
		_held.scale = Vector3.ONE * 1.15
	if e.get("flying", false):
		_held.position.y = 0.22
		var fl: Array = e.get("flap", [2.6, 36.0, 0.0])
		if _unit.has_wings(float(fl[2]) if fl.size() > 2 else 0.0):
			_flap = fl
	_rate = Enemy.run_rate(e, float(e["speed"]))
	_unit.play("run", _rate)
	_frame(top)

func show_tower(t: String, lv: int) -> void:
	_clear()
	_sun.light_energy = 0.72  # (pale stone: at the figures' light the bricks washed out)
	var m := "%s_%d" % [t, lv]
	if not Content.allows(Assets.MODEL_DIR + m + ".glb"):
		lv = 1
		m = "%s_1" % t
	if not Content.allows(Assets.MODEL_DIR + m + ".glb"):
		return
	var tower := Assets.instance(m)
	_held.add_child(tower)
	var meta: Dictionary = ModelMeta.META.get(m, {})
	var top := ModelMeta.top(m)
	match t:
		"archer":
			for k in 2:
				_crew.append(_man("archer_unit", 1.3, "w_bow", Vector3(-0.45 + 0.9 * k, top, 0.15)))
		"mage":
			_crew.append(_man("mage_unit", 1.35, "", Vector3(0, top, 0.1)))
		"artillery":
			var mo := Assets.instance("mortar")
			mo.scale = Vector3.ONE * (0.72 + lv * 0.1)
			mo.position = Vector3(0, top - 0.05, 0.1)
			_held.add_child(mo)
	var high := maxf(float(meta.get("height", 3.0)), top + (1.35 if t in ["archer", "mage"] else 0.6))
	var k := minf(1.12 / high, STAGE_R * 1.9 / maxf(float(meta.get("width", 2.5)), 0.5))
	_held.scale = Vector3.ONE * k
	_frame(high * k)

func _man(model: String, sc: float, weapon: String, at: Vector3) -> CharacterModel:
	var u := CharacterModel.new()
	u.ground_blob = false
	_held.add_child(u)
	u.setup(model, sc, Color.WHITE, weapon)
	u.position = at
	u.play("idle", randf_range(0.9, 1.1))
	return u

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	# as many pixels as the picture covers on this screen
	var k := clampf(get_viewport().get_final_transform().get_scale().x * get_global_transform().get_scale().x, 0.5, 3.0)
	var want := Vector2i((size * k).round())
	if want.x > 8 and want.y > 8 and want != _vp.size:
		_vp.size = want
	_wait -= delta
	if not _drag and _wait <= 0.0:
		_yaw += SPIN * delta
	_turn.rotation.y = _yaw
	if _unit and not _flap.is_empty():
		_flap_ph += delta * TAU * float(_flap[0])
		_unit.position.y = -_unit.flap(_flap_ph, float(_flap[1])) * 0.035
	if _strike > 0.0:
		_strike -= delta
		if _strike <= 0.0:
			if _unit:
				_unit.play("run", _rate, 0.25)
			for c in _crew:
				c.play("idle", 1.0, 0.25)

func _attack() -> void:
	if _strike > 0.0:
		return
	var who: Array = [_unit] if _unit else _crew
	for u: CharacterModel in who:
		if u and u.has("attack"):
			u.play("attack", 1.0, 0.1, true)
			# (skip most of the clip's held first pose, as in battle)
			u.anim.seek(maxf(u.attack_hold() - 0.08, 0.0), true)
			_strike = u.anim_length("attack") - u.attack_hold() + 0.1

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_drag = true
			_moved = 0.0
		else:
			if _drag and _moved < 8.0:
				_attack()
			_drag = false
			_wait = SPIN_WAIT
	elif ev is InputEventMouseMotion and _drag:
		_moved += absf(ev.relative.x) + absf(ev.relative.y)
		_yaw += ev.relative.x * 0.012
		if absf(ev.relative.x) > absf(ev.relative.y):
			accept_event()
