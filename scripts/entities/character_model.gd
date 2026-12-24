class_name CharacterModel
extends Node3D
## Wraps an imported VARCO character (skeleton + AnimationPlayer) with weapons, tint and helpers.

const LOOPING := ["idle", "run", "roar_loop"]
## Some VARCO motion clips are authored facing sideways (jog_looping, the brutes' roar; the
## skeleton's run turns its hips 80 deg): degrees each clip is turned so the body faces the way the
## unit goes, measured from the hips and shoulders (test_runner facing=wide). The turn is baked into
## the clip (_turn_clip), so blending from one clip to the next stays in one frame: turning the
## whole model per clip instead spun units by 90 deg whenever they started or stopped running.
const YAW_FIX := {"hero": {"run": 90.0}, "footman": {"run": 90.0}, "goblin": {"run": 90.0}, "sapper": {"run": 90.0}, "sera": {"run": 90.0}, "ranger": {"run": 90.0}, "aldric": {"run": 90.0}, "ogre": {"roar": -90.0}, "troll": {"roar": -90.0}, "skeleton_knight": {"run": 80.0}}
## The blow lands this long after the swing starts. merge_character.py cut each attack clip to
## 0.62 s before and 0.42 s after the hands' fastest moment, but the export keeps the cut's start
## as a held pose (0.43 s for the humanoids, ~2 s for the brutes): see attack_impact().
const ATTACK_IMPACT := 0.62
## An attack whose held start is longer than this is a bad cut (the orc's swing sat 19.6 s into
## its source action, so it held its first pose for 19.6 s and swung in the last instant: it read
## as a frozen stance facing away). Its swing is moved to start after the humanoids' 0.43 s hold.
const MAX_HOLD := 5.0
const STD_HOLD := 0.43

## Render layer of every unit's meshes (with the common one): the dark regions light it on its own.
const UNIT_LAYER := 2

static var _prepared := {}
## Off for before/after review captures (test_runner noidlelife=1).
static var life_enabled := true
static var _tint_mats := {}
static var _blob_mesh: QuadMesh
static var _blob_mat: ShaderMaterial

var anim: AnimationPlayer
var skel: Skeleton3D
var body: MeshInstance3D
var model_name := ""
var current := ""
var flash := 0.0
const FLASH_T := 0.16
var _flash_k := 0.55
var _flash_mat: StandardMaterial3D
var _base_mat: Material
var _inst: Node3D
var _blob := false  # wants a contact shadow in the shared BlobLayer (one draw call for all units)
var _blob_size := 1.0
var _carry_wrist := 0.0  # and in the clips that only carry it
var _wrist := 0.0  # IdleLife's turn of a sword hand at rest (GRIPS)
var _blade := []  # [blade axis in the hand bone's space, where it points at rest] (GRIPS)
var _blade_bone := "RightHand"  # the hand that holds it (a bow: the left)
## Height of the contact shadow above this node's origin (models lifted off their root put it lower).
var blob_y := 0.14
## Flying units (gargoyles) hover above the ground: no contact shadow under them.
var ground_blob := true
## Breathing / weight shift / looking around over the idle clip (heroes; see IdleLife).
var life: IdleLife

func setup(p_model: String, p_scale: float, tint := Color.WHITE, weapon := "") -> CharacterModel:
	model_name = p_model
	var life_amount := life.amount if is_instance_valid(life) else -1.0
	var life_steps := life.step_turns if is_instance_valid(life) else false
	life = null  # it belongs to the previous skeleton
	_wrist = 0.0
	_blade = []
	_blade_bone = "RightHand"
	# setting up again (the title hero after another hero is chosen) replaces the old model: it
	# used to stay, so the old and the new hero stood in the same spot
	for c in get_children():
		if c == _inst or c is VisibleOnScreenEnabler3D:
			remove_child(c)
			c.queue_free()
	_inst = null
	anim = null
	skel = null
	body = null
	var inst := Assets.instance(p_model)
	_inst = inst
	add_child(inst)
	inst.scale = Vector3.ONE * p_scale
	anim = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	skel = inst.find_child("Skeleton3D", true, false) as Skeleton3D
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		body = mi
		break
	if anim:
		_prepare_anims(p_model)
		anim.playback_default_blend_time = 0.15
		anim.animation_finished.connect(_hold_last)
		# off-screen units skip skeletal animation (mixer, skeleton pose and skin upload are a large
		# share of each frame); they carry on from the same pose as soon as they are seen again
		var k := maxf(p_scale, 0.5)
		var en := VisibleOnScreenEnabler3D.new()
		en.aabb = AABB(Vector3(-0.9, -0.2, -0.9) * k, Vector3(1.8, 1.9, 1.8) * k)
		# the path must be set before it enters the tree: its default ("..") would switch this whole
		# model off on the first off-screen check
		en.enable_node_path = NodePath("../" + String(get_path_to(anim)))
		add_child(en)
	if body:
		_base_mat = body.mesh.surface_get_material(0)
		if tint != Color.WHITE:
			body.material_override = _tinted(p_model, tint)
	if weapon != "" and skel:
		# "w_axe+w_shield": a weapon in the right hand and a shield on the left forearm
		for w in weapon.split("+"):
			attach_weapon(w, "LeftForeArm" if w.ends_with("shield") else "LeftHand" if w == "w_bow" else "RightHand")
	if life_amount > 0.0:
		add_idle_life(life_amount)
	elif not _blade.is_empty():
		add_idle_life(0.0)  # only the resting sword
	if life:
		life.step_turns = life_steps
	_blob_size = clampf(p_scale * 0.55, 0.7, 3.0)
	add_to_group("unit_shadow")
	refresh_shadow()
	return self

## Shadows by quality: real shadow-map shadows on the high setting; on the low setting (phones)
## units skip the shadow pass (their dense skinned meshes are most of its cost) and get a soft
## contact blob instead. Called again for every unit when the setting changes.
func refresh_shadow() -> void:
	var cheap := not Game.high_quality
	for g in find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).layers = 1 | UNIT_LAYER
		(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if cheap else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var want := cheap and ground_blob
	if want != _blob:
		_blob = want
		if is_inside_tree():
			if want:
				BlobLayer.join(self)
			else:
				BlobLayer.leave(self)

func _enter_tree() -> void:
	if _blob:
		BlobLayer.join(self)

func _exit_tree() -> void:
	if _blob:
		BlobLayer.leave(self)

static func _blob_quad() -> QuadMesh:
	if _blob_mesh == null:
		_blob_mesh = QuadMesh.new()
		_blob_mesh.size = Vector2(1, 1)
	return _blob_mesh

static func _blob_material() -> ShaderMaterial:
	if _blob_mat == null:
		# soft radial contact shadow worked out from the quad's own coordinates (0.8 -> 0.55 -> 0);
		# no texture, so it does not depend on UVs (MultiMesh instances of a QuadMesh lost them here)
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
varying vec2 lp;
void vertex() {
	lp = VERTEX.xy;
}
void fragment() {
	float d = length(lp) * 2.0;
	float a = d < 0.5 ? mix(0.8, 0.55, d / 0.5) : mix(0.55, 0.0, clamp((d - 0.5) / 0.5, 0.0, 1.0));
	ALBEDO = vec3(0.02, 0.02, 0.03);
	ALPHA = a;
}"""
		_blob_mat = ShaderMaterial.new()
		_blob_mat.shader = sh
		_blob_mat.render_priority = -1
	return _blob_mat

func _prepare_anims(key: String) -> void:
	if _prepared.has(key):
		return
	_prepared[key] = true
	for n in anim.get_animation_list():
		var a := anim.get_animation(n)
		if n in LOOPING:
			a.loop_mode = Animation.LOOP_LINEAR
		else:
			a.loop_mode = Animation.LOOP_NONE
		if n == "attack" and _hold(a) > MAX_HOLD:
			_shift_motion(a, _hold(a) - STD_HOLD)
		if (n == "death" or n == "death2") and not _trimmed.has(a):
			_trimmed[a] = true
			_trim_fall(a)
		var up: Array = GroundLift.LIFT.get(key, {}).get(n, [])
		if not up.is_empty() and not a.has_meta("lifted"):
			a.set_meta("lifted", true)
			_lift_clip(a, up)
		var fix: float = YAW_FIX.get(key, {}).get(n, 0.0)
		if fix != 0.0:
			_turn_clip(a, deg_to_rad(fix))

static var _trimmed := {}

## The VARCO death clips come back up at the end: the body lies flat, then in the last 0.2-0.3 s
## rises toward the first (standing) pose, the clip looped back for export. Held on its last
## frame, a fallen goblin stood up again over its own body, arms out. The clip is cut at the
## last moment the body is down (the root's height back within a sixth of its fall from the
## lowest); a clip that does not fall (fliers drop by a tween) is left as it is.
static func _trim_fall(a: Animation) -> void:
	var tr := -1
	for want in [":Root", ":Hips"]:
		for t in a.get_track_count():
			if a.track_get_type(t) == Animation.TYPE_POSITION_3D and str(a.track_get_path(t)).ends_with(want):
				tr = t
				break
		if tr >= 0:
			break
	if tr < 0 or a.track_get_key_count(tr) < 3:
		return
	var kc := a.track_get_key_count(tr)
	var y0: float = (a.track_get_key_value(tr, 0) as Vector3).y
	var ymin := INF
	for k in kc:
		ymin = minf(ymin, (a.track_get_key_value(tr, k) as Vector3).y)
	if y0 - ymin < 0.08:
		return
	var down := ymin + (y0 - ymin) / 6.0
	for k in range(kc - 1, -1, -1):
		if (a.track_get_key_value(tr, k) as Vector3).y <= down:
			var end := a.track_get_key_time(tr, k)
			if end < a.length - 0.02 and end > a.length * 0.4:
				a.length = end
			return

## Raises (or lowers) the root through a clip so the skinned body lies on the ground: the clips were
## made for a slimmer body, so a fallen orc's back sank 0.1 into the grass, the wolf's paws dipped
## at every stride, and a skeleton rising hovered over its grave. `lift` holds the height to add at
## GroundLift.RATE samples a second (measured by tools/pipeline/ground_lift.py).
static func _lift_clip(a: Animation, lift: Array) -> void:
	var tr := -1
	for want in [":Root", ":Hips"]:
		for t in a.get_track_count():
			if a.track_get_type(t) == Animation.TYPE_POSITION_3D and str(a.track_get_path(t)).ends_with(want):
				tr = t
				break
		if tr >= 0:
			break
	if tr < 0:
		return
	var times := {}
	for k in a.track_get_key_count(tr):
		times[snappedf(a.track_get_key_time(tr, k), 0.0001)] = true
	for i in lift.size():
		if i / GroundLift.RATE <= a.length:
			times[snappedf(i / GroundLift.RATE, 0.0001)] = true
	var keys := []
	for t: float in times:
		var f := clampf(t * GroundLift.RATE, 0.0, lift.size() - 1.0)
		var i := int(f)
		var up := lerpf(lift[i], lift[mini(i + 1, lift.size() - 1)], f - i)
		keys.append([t, a.position_track_interpolate(tr, t) + Vector3(0, up, 0)])
	for k in keys:
		a.position_track_insert_key(tr, k[0], k[1])

## Turns a clip about the vertical: the root's travel (Root position) and the body (the top rotated
## bone: Root if the clip rotates it, else Hips, whose parent Root stays unrotated in these rigs).
static func _turn_clip(a: Animation, yaw: float) -> void:
	var q := Quaternion(Vector3.UP, yaw)
	var root_rot := false
	for t in a.get_track_count():
		if a.track_get_type(t) == Animation.TYPE_ROTATION_3D and str(a.track_get_path(t)).ends_with(":Root"):
			root_rot = true
	for t in a.get_track_count():
		var bone := str(a.track_get_path(t)).get_slice(":", 1)
		var ty := a.track_get_type(t)
		if ty == Animation.TYPE_POSITION_3D and (bone == "Root" or (bone == "Hips" and not root_rot)):
			for k in a.track_get_key_count(t):
				a.track_set_key_value(t, k, q * (a.track_get_key_value(t, k) as Vector3))
		elif ty == Animation.TYPE_ROTATION_3D and bone == ("Root" if root_rot else "Hips"):
			for k in a.track_get_key_count(t):
				a.track_set_key_value(t, k, q * (a.track_get_key_value(t, k) as Quaternion))

## How long an attack clip holds its first pose before the swing (the time of the first key after
## the one at 0, over all tracks).
static func _hold(a: Animation) -> float:
	var t1 := INF
	for t in a.get_track_count():
		if a.track_get_key_count(t) > 1:
			t1 = minf(t1, a.track_get_key_time(t, 1))
	return t1 if t1 != INF else 0.0

## Moves every key after the first earlier by `by` seconds (the first stays at 0) and shortens
## the clip to match. (The clip is the GLB's shared resource: done once per model.)
static func _shift_motion(a: Animation, by: float) -> void:
	for t in a.get_track_count():
		for k in range(1, a.track_get_key_count(t)):
			a.track_set_key_time(t, k, a.track_get_key_time(t, k) - by)
	a.length = maxf(a.length - by, 0.05)

## Seconds the attack clip holds its first pose before the swing moves.
func attack_hold() -> float:
	if anim == null or not anim.has_animation("attack"):
		return 0.0
	return _hold(anim.get_animation("attack"))

## Seconds into the attack clip at which the blow lands (its held start plus ATTACK_IMPACT).
func attack_impact() -> float:
	if anim == null or not anim.has_animation("attack"):
		return ATTACK_IMPACT
	return _hold(anim.get_animation("attack")) + ATTACK_IMPACT

func _tinted(key: String, tint: Color) -> Material:
	var k := key + str(tint)
	if _tint_mats.has(k):
		return _tint_mats[k]
	var src := _base_mat
	var m: Material
	if src is StandardMaterial3D:
		var sm := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
		sm.albedo_color = tint
		m = sm
	else:
		m = src
	_tint_mats[k] = m
	return m

func attach_weapon(weapon: String, bone := "RightHand") -> void:
	var idx := skel.find_bone(bone)
	if idx < 0:
		return
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	skel.add_child(ba)
	var w := Assets.instance(weapon)
	ba.add_child(w)
	# weapons are modelled in metres; the skeleton space is the ~1 unit tall raw model
	var s := 0.43
	match weapon:
		"w_axe": s = 0.46
		"w_club": s = 0.36
		"w_dagger": s = 0.55
		"p_arrow": s = 0.95  # the spear-thrower's javelin (the arrow model, stretched)
		"w_bow": s = BOW_SCALE
	if model_name == "footman" and weapon == "w_sword":
		s = 0.37  # an arming sword: the heroes' longsword reached his shins
	w.scale = Vector3.ONE * s
	if weapon == "p_arrow":
		w.scale = Vector3(s, s * 1.3, s)
	w.rotation_degrees = WEAPON_ROT
	w.position = WEAPON_POS
	if bone == "RightHand" and GRIPS.has(model_name) and HANDLE.has(weapon):
		# a hand closed into a fist: the handle through the fist, the blade out of the thumb side,
		# its edge in line with the knuckles
		var g: Array = GRIPS[model_name]
		# the handle lies across the palm on a slant (index knuckle to heel of the hand), so the
		# blade leans toward the fingers' direction (the bone's +Y) rather than straight out
		var thumb: Vector3 = g[1]
		var slant := float(g[4]) if g.size() > 4 else GRIP_SLANT
		var up := (thumb * cos(slant) + Vector3.UP * sin(slant)).normalized()
		var edge := (Vector3.UP - up * up.dot(Vector3.UP)).normalized()
		w.basis = Basis(edge, up, edge.cross(up)).scaled(Vector3.ONE * s)
		w.position = (g[0] as Vector3) - up * float(HANDLE[weapon]) * s
		_wrist = float(g[2])
		_carry_wrist = float(g[5]) if g.size() > 5 else 0.0
		_blade = [up, g[3] if g.size() > 3 else Vector3.ZERO]
		if life:
			_arm_life()
	if weapon == "w_bow" and BOW_GRIPS.has(model_name):
		# the bow hand's fist (hand_pose.py --left grip): the handle through the fist on the same
		# slant as a sword's, the upper limb out of the thumb side and the string toward the wrist
		# (the archer), the belly on the fingers' side
		var bg: Array = BOW_GRIPS[model_name]
		var bthumb: Vector3 = bg[1]
		var bup := (bthumb * cos(GRIP_SLANT) + Vector3.UP * sin(GRIP_SLANT)).normalized()
		var to_string := (Vector3.DOWN - bup * bup.dot(Vector3.DOWN)).normalized()
		w.basis = Basis(to_string, bup, to_string.cross(bup)).scaled(Vector3.ONE * s)
		w.position = (bg[0] as Vector3) - w.basis * BOW_HANDLE
		# at rest (idle) the bow hangs beside the leg, the upper limb forward and a little out, as
		# an archer stands; the idle clip's open hand held it level across the thighs
		_blade = [bup, BOW_REST]
		_blade_bone = "LeftHand"
		if life:
			_arm_life()
	if weapon.ends_with("shield"):
		w.scale = Vector3.ONE * 0.42
		w.rotation_degrees = SHIELD_ROT
		# (the soldier's kite shield is flatter and longer than the round ones)
		# (Aldric's curves the other way: his fingertips came through beside the boss)
		w.position = SHIELD_POS + ({"w_fshield": Vector3(0, -0.02, 0.045), "w_pshield": Vector3(0, -0.02, 0.04)}.get(weapon, Vector3.ZERO) as Vector3)

## Weapon hands that tools/pipeline/hand_pose.py closed into a fist. In order, all but the first
## two optional:
##   where the handle runs through the fist, and which way its thumb side points: the Hand bone's
##     space, from the tool's log ("grip centre (bone space)", "toward the thumb")
##   how far IdleLife turns the forearm and hand at rest (degrees). The VARCO idle holds the palm
##     backwards, a sword across the thighs; +72 turns the thumb side to the front, as an arm hangs.
##     (It was -75, thumb to the back, and the wrist then bent 85 degrees to bring the tip forward)
##   where the blade points at rest (model space: faces +Z, left is +X); the wrist bends to it
##   how far the handle leans toward the fingers (the tool's "handle slant"; GRIP_SLANT)
##   the same turn in the clips that carry it: running, hit, the salute (IdleLife.CARRY)
const GRIPS := {
	"hero": [Vector3(0.0009, 0.0518, -0.022), Vector3(-1, 0, 0), 72.0, Vector3(-0.36, -0.6, 0.71), deg_to_rad(15.0), 55.0],
	"shade": [Vector3(0.0055, 0.0179, -0.0004), Vector3(1, 0, 0), 0.0],
	"aldric": [Vector3(0.004, 0.0565, -0.02), Vector3(-1, 0, 0), 72.0, Vector3(-0.36, -0.63, 0.69), GRIP_SLANT, 55.0],
	"goblin": [Vector3(-0.0041, 0.0662, -0.0273), Vector3(-1, 0, 0), 0.0],
	"orc": [Vector3(-0.0061, 0.0585, -0.0296), Vector3(-1, 0, 0), 0.0],
	"skeleton_knight": [Vector3(0.0029, 0.0564, -0.0256), Vector3(-1, 0, 0), 0.0],
	"troll": [Vector3(0.0159, 0.0674, -0.0165), Vector3(-1, 0, 0), 0.0],
	"footman": [Vector3(-0.0025, 0.0603, -0.0305), Vector3(-1, 0, 0), 72.0, Vector3(-0.36, -0.63, 0.69), GRIP_SLANT, 55.0],
}
const GRIP_SLANT := deg_to_rad(40.0)
## Bow hands (hand_pose.py --left grip): the fist's centre and its thumb side in the LeftHand bone's
## space, as for GRIPS. The bow model (tools/pipeline/rebuild_assets.sh, w_bow) stands along +Y with
## the string on +X; its handle's middle is at BOW_HANDLE. BOW_SCALE makes it about 1.1 m next to a
## 1.85 m archer.
const BOW_GRIPS := {"ranger": [Vector3(-0.0034, 0.0602, -0.0344), Vector3(1, 0, 0)],
	"archer_unit": [Vector3(-0.0053, 0.0509, -0.0315), Vector3(1, 0, 0)]}
const BOW_HANDLE := Vector3(-0.078, 0.0, 0.002)
const BOW_SCALE := 0.95
const BOW_REST := Vector3(0.25, -0.55, 0.8)
## What the kingdom's soldiers carry (barracks, militia, title). His weapons used to be modelled into
## his mesh: a torn grip and half a shield that no pose could straighten out.
const FOOTMAN_ARMS := "w_sword+w_fshield"
## The middle of each bladed weapon's handle along its length (model units, before scaling).
const HANDLE := {"w_sword": 0.035, "w_dagger": -0.015, "w_hammer": 0.02, "w_axe": -0.05, "w_club": 0.02}
const WEAPON_ROT := Vector3(-90, 0, 0)
const WEAPON_POS := Vector3(0.0, 0.04, 0.0)
## The shield rides the left forearm, face forward, centred halfway down it and clear of the arm.
const SHIELD_ROT := Vector3.ZERO
const SHIELD_POS := Vector3(0.0, 0.12, 0.05)

func _arm_life() -> void:
	life.wrist_twist = _wrist
	life.carry_twist = _carry_wrist
	life.blade_bone = _blade_bone
	if _blade.size() == 2:
		life.blade_in_hand = _blade[0]
		life.blade_rest = _blade[1]

## Adds IdleLife to the skeleton (after the AnimationPlayer's pose).
func add_idle_life(amount := 1.0) -> void:
	if skel == null or (not life_enabled and amount > 0.0):
		return
	if life != null:
		# a sword hand already has one at 0 (only the resting blade): asking for the full life
		# raises it. It used to return here, so the heroes stood still again
		life.amount = maxf(life.amount, amount)
		return
	life = IdleLife.new()
	life.amount = amount
	_arm_life()
	skel.add_child(life)
	life.set_clip(current)

## Leans the whole body back about the feet (radians): the title's fights give each blow some
## weight with it (TitleLife).
func lean(back: float) -> void:
	if _inst == null:
		return
	_inst.rotation.x = -back

func has(n: String) -> bool:
	return anim != null and anim.has_animation(n)

func play(n: String, speed := 1.0, blend := -1.0, restart := false) -> void:
	if anim == null:
		return
	if not anim.has_animation(n):
		if n == "idle" and anim.has_animation("run"):
			n = "run"
			speed *= 0.0001
		else:
			return
	if n == current and not restart:
		anim.speed_scale = speed
		return
	current = n
	if life:
		life.set_clip(n, blend)
	anim.speed_scale = speed
	anim.play(n, blend)
	if restart:
		anim.seek(0.0, true)

## A clip that plays once stays on its last frame. Left to run out, the player stops and the
## skeleton falls back to its rest pose: a fallen goblin stood up again, arms out, as it sank (in
## battle too), and a swing that ended before the next clip snapped through that pose. Put back
## (paused at the end, so is_playing() is still false) before the frame is drawn.
func _hold_last(n: StringName) -> void:
	# (deferred: the player clears its clip after this signal; still before the frame is drawn)
	_hold_last_now.call_deferred(n)

func _hold_last_now(n: StringName) -> void:
	if anim == null or String(n) in LOOPING or not anim.has_animation(n):
		return
	if anim.is_playing() or String(n) != current:
		return  # something else has started since
	var sp := anim.speed_scale
	anim.play(n, 0.0)
	anim.seek(anim.get_animation(n).length, true)
	anim.pause()
	anim.speed_scale = sp

func anim_length(n: String) -> float:
	if anim and anim.has_animation(n):
		return anim.get_animation(n).length
	return 1.0

# ---------------------------------------------------------------- wing beats (fliers)

## Fliers rigged by tools/pipeline/wing_rig.py (Body, WingL/WingL2, WingR/WingR2, Tail) have no
## clips; flap() turns the bones. [bone, rest rotation, hinge axis in the bone's space, sign]
var _wings := []

## pitch: how far wing_rig.py leaned the creature forward (degrees); the hinge leans with it.
func has_wings(pitch := 0.0) -> bool:
	if _wings.is_empty() and skel and skel.find_bone("WingL") >= 0:
		# the hinge runs along the creature's forward axis (+Z, leaned forward and down by pitch),
		# whatever the bones' own axes are
		var fwd := Vector3(0, -sin(deg_to_rad(pitch)), cos(deg_to_rad(pitch)))
		for n in ["WingL", "WingL2", "WingR", "WingR2", "Tail"]:
			var bi := skel.find_bone(n)
			if bi < 0:
				continue
			var rest := skel.get_bone_global_rest(bi).basis.orthonormalized()
			var axis := Vector3.UP if n == "Tail" else fwd
			var sgn := -1.0 if n.begins_with("WingR") else 1.0
			_wings.append([bi, skel.get_bone_rest(bi).basis.get_rotation_quaternion(), (rest.inverse() * axis).normalized(), sgn, n])
	return not _wings.is_empty()

## One wing beat pose at phase ph (radians; a beat per TAU): the downstroke takes 40% of the beat
## and the upstroke 60%, the outer half lags the shoulder and bends further, and the tail sways at
## half the rate. amp = shoulder swing in degrees around the spread pose.
func flap(ph: float, amp: float, lift := 12.0) -> float:
	if not has_wings():
		return 0.0
	var u := fposmod(ph, TAU) / TAU
	# 1 at the top of the beat, -1 at the bottom; fast down, slow up
	var w := cos(PI * u / 0.4) if u < 0.4 else -cos(PI * (u - 0.4) / 0.6)
	var u2 := fposmod(ph - 0.7, TAU) / TAU
	var w2 := cos(PI * u2 / 0.4) if u2 < 0.4 else -cos(PI * (u2 - 0.4) / 0.6)
	for wd in _wings:
		var n: String = wd[4]
		var a := 0.0
		if n == "Tail":
			a = sin(ph * 0.5) * deg_to_rad(10.0)
		elif n.ends_with("2"):
			a = deg_to_rad(amp * 0.55 * w2 + lift * 0.4) * float(wd[3])
		else:
			a = deg_to_rad(amp * w + lift) * float(wd[3])
		skel.set_bone_pose_rotation(wd[0], (wd[1] as Quaternion) * Quaternion(wd[2] as Vector3, a))
	return w

## A white flash over the body on a hit, fading out over FLASH_T. `strength`: its opacity at the
## start (the title's close camera uses a softer one: at full strength a goblin a few metres off
## turned into a white ghost for a moment).
func hit_flash(strength := 0.55) -> void:
	if body == null:
		return
	flash = FLASH_T
	_flash_k = strength
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.albedo_color = Color(1, 1, 1, strength)
		_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	body.material_overlay = _flash_mat

func _process(delta: float) -> void:
	if flash > 0.0:
		flash -= delta / maxf(Engine.time_scale, 0.05)  # real time: no stuck white flash in slow motion
		if flash <= 0.0 and body:
			body.material_overlay = null
		elif _flash_mat:
			# out with an ease, not off in one frame
			var k := flash / FLASH_T
			_flash_mat.albedo_color.a = _flash_k * k * (2.0 - k)
