class_name IdleLife
extends SkeletonModifier3D
## Life on top of the idle clip: breathing, a slow shift of weight from leg to leg, and the head
## looking around now and then.
##
## The VARCO idle clips barely move (the hero's turns the head 6 degrees and the hips 1.4 in ten
## seconds), so a hero waiting between fights stood like a statue. This runs after the
## AnimationPlayer as a skeleton modifier and adds small rotations to the animated pose, only
## while the idle clip plays: it fades in after the blend from running or attacking and fades out
## at once when another clip starts, so attacks, runs and skills are exactly as animated. The
## skeleton restores the animated pose after skinning, so nothing accumulates. Rotations are given
## about the skeleton's axes (the model faces +Z, its left is +X) and turned into each bone's
## parent space, so the same numbers work for every VARCO character.

## How strongly to move (1 = hero).
var amount := 1.0
## Set by CharacterModel: true while "idle" is the current clip.
var want := false
## A sword in a fist (CharacterModel.GRIPS): at rest the forearm turns the hand over (degrees
## about the forearm) so the blade hangs point-down beside the leg instead of across the thighs.
## 0: no weapon hand. Unlike the rest, this is a pose and not motion: it follows the idle clip
## closely (in and out with the clip's own blend) and starts at full weight, so the title's
## pre-rendered picture and the live scene match.
var wrist_twist := 0.0
## Then the wrist bends so the blade points this way at rest (skeleton space: the model faces +Z,
## its left is +X), given the blade's axis in the hand bone's space (both set by CharacterModel).
## Turning the forearm alone leaves the blade hanging straight down onto the foot.
var blade_rest := Vector3.ZERO
var blade_in_hand := Vector3.ZERO
## The hand that holds it (Ren's bow is in the left hand).
var blade_bone := "RightHand"
## The same turn in the clips that only carry the weapon (CARRY): they hold the arm with the palm
## facing back, which swung a sword across the shins at every stride and across the thighs at the
## start of a salute; the thumb side forward carries it beside the leg. Only while the arm hangs:
## the turn unwinds as the hand comes up. In the salute the raised blade then stands up.
const CARRY := ["run", "hit", "cheer"]
const SALUTE_BEND := 40.0      # degrees the wrist gives at most
var carry_twist := 0.0
var _carry := ""
var _rw := 0.0
var _sw := 0.0                 # the salute's weight
var _ww := -1.0
var _ww_rate := 7.0   # 1 / the clip's blend time (set_clip): the wrist turns with the blend
## Feet that keep their place on the ground while the body turns (the title's defenders): each
## foot holds its spot and heading until it has fallen too far behind where the clip puts it,
## then steps there, one foot at a time. (Turned as a whole, a standing figure swivelled on its
## soles: the feet skated round under it.)
var step_turns := false
const ARMS_IN := 14.0          # degrees the upper arms come in toward the body
const STEP_T := 0.22          # seconds a step takes
const STEP_LIFT := 0.08       # of the leg's length
const STEP_YAW := 0.33        # radians a planted foot may be turned from the clip's before it steps
const STEP_DIST := 0.14       # of the leg's length
const STEP_TIDY := 0.6        # standing still this long, the feet tidy up smaller differences
var _pins := {}               # foot bone -> {"at": world transform, "from": ..., "t": 0..1 or -1}
var _still := 0.0
var _leg := 0.0
var _yaw_prev := INF          # the body's heading last frame, and how fast it turns (rad/s):
var _yaw_rate := 0.0          # a step lands where the foot will be by the time it is down
## How far (radians, + = the way the body's yaw grows) the body still has to turn toward where
## it is going (set by whoever turns it, e.g. TitleLife). The head and then the chest lead the
## turn: a turn starts with a look, the shoulders follow and the hips and feet come last.
var turn_lead := 0.0
var _lead := 0.0
var _lead_v := 0.0
var _leading := false

var _w := 0.0
var _t := 0.0
var _breath := 0.0        # phase 0..1 of the current breath
var _breath_len := 3.8    # seconds; varies a little from breath to breath
var _sway_len := 8.0
var _sway_ph := 0.0
var _twist_len := 11.0
var _look := Vector2.ZERO      # head (yaw, pitch) in radians
var _look_v := Vector2.ZERO
var _look_to := Vector2.ZERO
var _look_hold := 1.5
var _bones := {}


func _ready() -> void:
	_sway_len = randf_range(7.0, 9.5)
	_sway_ph = randf() * TAU
	_twist_len = randf_range(10.0, 13.0)
	_breath = randf()
	_breath_len = randf_range(3.4, 4.2)
	_look_hold = randf_range(0.8, 2.5)
	active = false

func _bone(n: String) -> int:
	if not _bones.has(n):
		_bones[n] = get_skeleton().find_bone(n) if get_skeleton() else -1
	return _bones[n]

## Called by CharacterModel.play(), with the clip's blend time. (The wrist used to turn in a
## fixed 0.14 s: into a slower blend - the title's fights ease back to idle over 0.25 s - the blade
## flipped over while the arm was still in the swing.)
func set_clip(clip: String, blend := -1.0) -> void:
	want = clip == "idle"
	_carry = clip if clip in CARRY and carry_twist != 0.0 else ""
	_ww_rate = 1.0 / blend if blend > 0.0 else 7.0
	if want or _carry != "":
		active = true

func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	delta = minf(delta, 0.1)
	# in slowly (the clip blends in from a run or a swing first), out at once
	_w = move_toward(_w, 1.0 if want else 0.0, delta * (1.6 if want else 8.0))
	if _ww < 0.0:
		_ww = 1.0 if want else 0.0
	_ww = move_toward(_ww, 1.0 if want else 0.0, delta * _ww_rate)
	_rw = move_toward(_rw, 1.0 if _carry != "" else 0.0, delta * _ww_rate)
	_sw = move_toward(_sw, 1.0 if _carry == "cheer" else 0.0, delta * _ww_rate)
	var twist := wrist_twist * _ww
	if _rw > 0.0:
		var fb := _bone(blade_bone.replace("Hand", "ForeArm"))
		if fb >= 0:
			var raised := sk.get_bone_global_pose(fb).basis.y.normalized().y
			twist += carry_twist * _rw * smoothstep(0.0, 0.6, -raised)
			var hi := _bone(blade_bone)
			if _sw > 0.0 and raised > 0.1 and hi >= 0:
				var cur := (sk.get_bone_global_pose(hi).basis.get_rotation_quaternion() * blade_in_hand).normalized()
				var axis := cur.cross(Vector3.UP)
				if axis.length() > 0.001:
					_rot(sk, blade_bone, axis.normalized(), minf(cur.angle_to(Vector3.UP), deg_to_rad(SALUTE_BEND)) * smoothstep(0.1, 0.7, raised) * _sw)
	if twist != 0.0:
		# half in the forearm, half in the wrist, as an arm turns: all of it in the wrist wrung the
		# cuff against the vambrace
		for n in [blade_bone.replace("Hand", "ForeArm"), blade_bone]:
			var hb := _bone(n)
			if hb >= 0:
				_rot(sk, n, sk.get_bone_global_pose(hb).basis.y.normalized(), deg_to_rad(twist) * 0.5)
	if not want:
		_pins.clear()
	if _w <= 0.0:
		_aim_blade(sk)
		# (not while a clip that wants it has just begun: the first update after set_clip can come
		# with a delta of 0, the weights are still 0, and it switched itself off for good. After his
		# first fight the hero stood stiff, his sword held as the bare clip holds it)
		if _ww <= 0.0 and _rw <= 0.0 and _carry == "" and not want:
			active = false
		return
	_t += delta
	var k := _w * amount
	# breathing: a little quicker in than out; the next breath is a little longer or shorter
	_breath += delta / _breath_len
	if _breath >= 1.0:
		_breath -= 1.0
		_breath_len = randf_range(3.4, 4.2)
	var x := _breath * TAU
	var b := sin(x) + 0.22 * sin(2.0 * x - 0.6)
	# weight from one leg to the other (+1: on the left leg), with a slower twist of the hips
	var s := sin(_t * TAU / _sway_len + _sway_ph)
	var tw := sin(_t * TAU / _twist_len + _sway_ph * 1.7)
	_update_look(delta)
	_update_lead(delta)
	var d := deg_to_rad(1.0) * k
	# where the clip puts the feet: everything below moves the hips, and the legs are bent back
	# to these afterwards (_plant). Turning the pelvis about its own centre lifted one foot and
	# sank the other, its twist and the breath swung both feet, and the resting knee drew its foot
	# back and up: on the ground the hero seemed to float a few centimetres above his soles
	var feet := _feet(sk)
	if step_turns and want:
		feet = _pinned(sk, feet, delta)
	# pelvis tilts over the standing leg and moves across onto it, a little lower while the other
	# knee gives
	_rot(sk, "Hips", Vector3.BACK, 3.4 * s * d)
	_rot(sk, "Hips", Vector3.UP, 2.6 * tw * d)
	_rot(sk, "Hips", Vector3.RIGHT, 0.6 * b * d)
	_rot(sk, "LeftUpLeg", Vector3.BACK, -3.4 * s * d)
	_rot(sk, "RightUpLeg", Vector3.BACK, -3.4 * s * d)
	var rest_l := maxf(-s, 0.0)
	var rest_r := maxf(s, 0.0)
	_rot(sk, "LeftUpLeg", Vector3.RIGHT, -4.0 * rest_l * d)
	_rot(sk, "LeftLeg", Vector3.RIGHT, 8.0 * rest_l * d)
	_rot(sk, "RightUpLeg", Vector3.RIGHT, -4.0 * rest_r * d)
	_rot(sk, "RightLeg", Vector3.RIGHT, 8.0 * rest_r * d)
	_shift_hips(sk, Vector3(HIP_SHIFT * s, -HIP_DROP * absf(s), 0.0) * k)
	_plant(sk, feet)
	# the spine bends back the other way (shoulders stay level) and the chest rises with each
	# breath, lifting the shoulders
	_rot(sk, "Spine", Vector3.BACK, -2.2 * s * d)
	_rot(sk, "Spine1", Vector3.BACK, -1.3 * s * d)
	_rot(sk, "Spine", Vector3.UP, -1.6 * tw * d)
	_rot(sk, "Spine1", Vector3.RIGHT, -1.2 * b * d)
	_rot(sk, "Spine2", Vector3.RIGHT, -1.8 * b * d)
	_rot(sk, "Spine2", Vector3.UP, _look.x * 0.15 * k)
	# the chest into the turn ahead of the hips (with the head: _update_look)
	_rot(sk, "Spine", Vector3.UP, _lead * 0.12 * _w)
	_rot(sk, "Spine1", Vector3.UP, _lead * 0.14 * _w)
	_rot(sk, "Spine2", Vector3.UP, _lead * 0.16 * _w)
	var lift := (b + 1.0) * 0.5
	_rot(sk, "LeftShoulder", Vector3.BACK, 2.6 * lift * d)
	_rot(sk, "RightShoulder", Vector3.BACK, -2.6 * lift * d)
	# arms: relaxed rather than mannequin-straight (elbows a little bent, hands a little forward),
	# swinging with the body a beat late
	var sw := sin(x - 0.9)
	_rot(sk, "LeftArm", Vector3.RIGHT, (-5.0 + 2.0 * sw) * d)
	_rot(sk, "RightArm", Vector3.RIGHT, (-4.0 + 1.6 * sw) * d)
	_rot(sk, "LeftArm", Vector3.BACK, -1.8 * s * d)
	_rot(sk, "RightArm", Vector3.BACK, -1.8 * s * d)
	_rot(sk, "LeftForeArm", Vector3.RIGHT, (-16.0 - 2.0 * lift) * d)
	_rot(sk, "RightForeArm", Vector3.RIGHT, (-12.0 - 2.0 * lift) * d)
	# and in toward the body: the VARCO idle holds the arms 20-25 deg out from the sides, stiff as
	# a mannequin's A-pose (the sword arm less, so the blade stays clear of the leg)
	_rot(sk, "LeftArm", Vector3.BACK, -ARMS_IN * d)
	# (with a sword in hand hardly at all: the pommel went into the tunic)
	_rot(sk, "RightArm", Vector3.BACK, ARMS_IN * (0.7 if wrist_twist == 0.0 else 0.15) * d)
	# the head keeps the eyes level through the breath and looks around
	_rot(sk, "Neck", Vector3.UP, _look.x * 0.35 * k)
	_rot(sk, "Neck", Vector3.RIGHT, _look.y * 0.4 * k)
	_rot(sk, "Head", Vector3.UP, _look.x * 0.5 * k)
	_rot(sk, "Head", Vector3.RIGHT, _look.y * 0.6 * k + 1.6 * b * d)
	_rot(sk, "Head", Vector3.BACK, 1.4 * s * d - _look.x * 0.08 * k)  # a slight tilt into the turn
	_aim_blade(sk)

## The wrist bend of blade_rest, last (after the arm has moved), with the pose weight.
func _aim_blade(sk: Skeleton3D) -> void:
	if blade_rest == Vector3.ZERO or blade_in_hand == Vector3.ZERO or _ww <= 0.0:
		return
	var hb := _bone(blade_bone)
	if hb < 0:
		return
	var cur := (sk.get_bone_global_pose(hb).basis.get_rotation_quaternion() * blade_in_hand).normalized()
	var to := blade_rest.normalized()
	var axis := cur.cross(to)
	if axis.length() < 0.0001:
		return
	_rot(sk, blade_bone, axis.normalized(), cur.angle_to(to) * _ww)

## turn_lead, smoothed (a damped spring, so a turn that starts at once still eases the chest round),
## and the head: while there is a turn to make it looks where the body is going.
func _update_lead(delta: float) -> void:
	var want := clampf(turn_lead, -1.0, 1.0)
	var w := 9.0
	_lead_v += ((want - _lead) * w * w - _lead_v * 2.0 * w) * delta
	_lead += _lead_v * delta
	if absf(turn_lead) > 0.12:
		_leading = true
		_look_to = Vector2(clampf(turn_lead, -1.1, 1.1), 0.0)
		_look_hold = 0.9
	elif _leading:
		_leading = false
		_look_to = Vector2.ZERO
		_look_hold = randf_range(1.5, 3.0)

## Now and then a new place to look at (often straight ahead again), reached with a damped spring:
## quick to start, soft to settle, like a real turn of the head.
func _update_look(delta: float) -> void:
	_look_hold -= delta
	if _look_hold <= 0.0:
		if _look_to != Vector2.ZERO and randf() < 0.45:
			_look_to = Vector2.ZERO
			_look_hold = randf_range(1.8, 4.0)
		else:
			_look_to = Vector2(deg_to_rad(randf_range(-38.0, 38.0)), deg_to_rad(randf_range(-4.0, 10.0)))
			_look_hold = randf_range(1.2, 3.2)
	var w := 7.0
	var acc := (_look_to - _look) * w * w - _look_v * 2.0 * w
	_look_v += acc * delta
	_look += _look_v * delta

## Hips move this far toward the standing leg and down at the end of the shift (skeleton units:
## a VARCO character's hips are at about 0.5, so 0.015 is some 3 cm on a hero).
const HIP_SHIFT := 0.015
const HIP_DROP := 0.006
const LEGS := [["LeftUpLeg", "LeftLeg", "LeftFoot"], ["RightUpLeg", "RightLeg", "RightFoot"]]

## The feet as the clip poses them, skeleton space: {foot bone: Transform3D}.
func _feet(sk: Skeleton3D) -> Dictionary:
	var out := {}
	for leg in LEGS:
		var f := _bone(leg[2])
		if f >= 0 and _bone(leg[0]) >= 0 and _bone(leg[1]) >= 0:
			out[f] = sk.get_bone_global_pose(f)
	return out

## The feet of step_turns, in the skeleton's space for _plant.
func _pinned(sk: Skeleton3D, feet: Dictionary, delta: float) -> Dictionary:
	var g := sk.global_transform
	if _leg <= 0.0:
		var a := _bone(LEGS[0][0])
		var b := _bone(LEGS[0][1])
		var c := _bone(LEGS[0][2])
		_leg = (g * sk.get_bone_global_rest(a).origin).distance_to(g * sk.get_bone_global_rest(b).origin) \
			+ (g * sk.get_bone_global_rest(b).origin).distance_to(g * sk.get_bone_global_rest(c).origin)
	# the body's turn rate, from its heading frame to frame
	var yaw := atan2(g.basis.z.x, g.basis.z.z)
	if _yaw_prev != INF and delta > 0.0:
		_yaw_rate = lerpf(_yaw_rate, wrapf(yaw - _yaw_prev, -PI, PI) / delta, clampf(delta * 12.0, 0.0, 1.0))
	_yaw_prev = yaw
	var clip := {}
	var stepping := false
	for c in feet:
		clip[c] = g * (feet[c] as Transform3D)
		if not _pins.has(c):
			_pins[c] = {"at": clip[c], "from": clip[c], "t": -1.0}
		if float(_pins[c]["t"]) >= 0.0:
			stepping = true
	# the foot furthest behind steps first; small differences only once the body has stopped
	if not stepping:
		var worst := -1
		var worst_e := 0.0
		for c in feet:
			var at: Transform3D = _pins[c]["at"]
			var to: Transform3D = clip[c]
			var turn := at.basis.get_rotation_quaternion().angle_to(to.basis.get_rotation_quaternion())
			var off := Vector2(at.origin.x - to.origin.x, at.origin.z - to.origin.z).length() / _leg
			var e := maxf(turn / STEP_YAW, off / STEP_DIST)
			if e > worst_e:
				worst_e = e
				worst = c
		_still = _still + delta if worst_e < 0.25 else 0.0
		if worst >= 0 and (worst_e >= 1.0 or (_still > STEP_TIDY and worst_e > 0.12)):
			_pins[worst]["from"] = _pins[worst]["at"]
			_pins[worst]["t"] = 0.0
			_still = 0.0
	var gi := g.affine_inverse()
	var out := {}
	for c in feet:
		var p: Dictionary = _pins[c]
		var to: Transform3D = clip[c]
		var cur: Transform3D
		var t := float(p["t"])
		if t >= 0.0:
			t = minf(t + delta / STEP_T, 1.0)
			var e := t * t * (3.0 - 2.0 * t)
			# aimed where the clip's foot will be when it lands: turned on about the body
			var ahead := clampf(_yaw_rate * (1.0 - t) * STEP_T, -0.6, 0.6)
			if absf(ahead) > 0.001:
				var piv := g.origin
				var r := Basis(Vector3.UP, ahead)
				to = Transform3D(r * to.basis, piv + r * (to.origin - piv))
			cur = (p["from"] as Transform3D).interpolate_with(to, e)
			cur.origin.y = to.origin.y + sin(t * PI) * STEP_LIFT * _leg
			if t >= 1.0:
				p["at"] = to
				t = -1.0
			p["t"] = t
		else:
			cur = p["at"]
			cur.origin.y = to.origin.y  # (the height is the clip's: the ground)
		out[c] = gi * cur
	return out

func _shift_hips(sk: Skeleton3D, by: Vector3) -> void:
	var h := _bone("Hips")
	if h < 0 or by == Vector3.ZERO:
		return
	var parent := sk.get_bone_parent(h)
	var pb := sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	sk.set_bone_pose_position(h, sk.get_bone_pose_position(h) + pb.inverse() * by)

## Two-bone IK back to the clip's feet: the knee opens or closes to the hip-to-foot distance, the
## thigh swings the foot onto its spot, and the foot takes back its own turn.
func _plant(sk: Skeleton3D, feet: Dictionary) -> void:
	for leg in LEGS:
		var a := _bone(leg[0])
		var b := _bone(leg[1])
		var c := _bone(leg[2])
		if not feet.has(c):
			continue
		var want: Transform3D = feet[c]
		var pa := sk.get_bone_global_pose(a).origin
		var pb := sk.get_bone_global_pose(b).origin
		var pc := sk.get_bone_global_pose(c).origin
		var l1 := pa.distance_to(pb)
		var l2 := pb.distance_to(pc)
		var dist := clampf(pa.distance_to(want.origin), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
		var u := pa - pb
		var v := pc - pb
		var n := u.cross(v)
		if n.length() < 0.000001:
			n = Vector3.RIGHT
		var cur := u.angle_to(v)
		var goal := acos(clampf((l1 * l1 + l2 * l2 - dist * dist) / (2.0 * l1 * l2), -1.0, 1.0))
		_rot_i(sk, b, n.normalized(), goal - cur)
		pc = sk.get_bone_global_pose(c).origin
		var from := pc - pa
		var to := want.origin - pa
		var ax := from.cross(to)
		if ax.length() > 0.000001:
			_rot_i(sk, a, ax.normalized(), from.angle_to(to))
		var lp := sk.get_bone_global_pose(b).basis.get_rotation_quaternion()
		sk.set_bone_pose_rotation(c, lp.inverse() * want.basis.get_rotation_quaternion())

## Turns a bone about an axis of the skeleton (not of the bone): the axis is carried into the
## parent's space, where the bone's pose rotation lives.
func _rot(sk: Skeleton3D, bone_name: String, axis: Vector3, ang: float) -> void:
	_rot_i(sk, _bone(bone_name), axis, ang)

func _rot_i(sk: Skeleton3D, bi: int, axis: Vector3, ang: float) -> void:
	if absf(ang) < 0.00001 or bi < 0:
		return
	var parent := sk.get_bone_parent(bi)
	var pq := Quaternion.IDENTITY
	if parent >= 0:
		pq = sk.get_bone_global_pose(parent).basis.get_rotation_quaternion()
	var la := (pq.inverse() * axis).normalized()
	sk.set_bone_pose_rotation(bi, Quaternion(la, ang) * sk.get_bone_pose_rotation(bi))
