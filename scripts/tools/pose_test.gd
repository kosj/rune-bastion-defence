extends Node3D
## Renders a lineup of characters/animations from the front (+Z) for visual checks.

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.35, 0.4, 0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.8, 0.9)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -20, 0)
	add_child(sun)
	# POSE_SPEC="model,clip,scale,weapon,seconds;..." (weapon may be empty), POSE_YAW=degrees,
	# POSE_OUT=png: e.g. POSE_SPEC="archer_unit,attack,1.3,w_bow,0.9;archer_unit,idle,1.3,w_bow,1"
	var spec := [["ogre", "roar", 1.9, "", 0.55], ["sera", "run", 1.9, "", 0.55], ["sapper", "attack", 1.9, "", 0.55], ["sera", "attack", 1.9, "", 0.55]]
	if OS.has_environment("POSE_SPEC"):
		spec = []
		for part in OS.get_environment("POSE_SPEC").split(";", false):
			var f := part.split(",")
			spec.append([f[0], f[1], float(f[2]), f[3], float(f[4])])
	var yaw := float(OS.get_environment("POSE_YAW")) if OS.has_environment("POSE_YAW") else 0.0
	var gap := 2.0
	var i := 0
	for s in spec:
		var cm := CharacterModel.new()
		add_child(cm)
		cm.setup(s[0], s[2], Color.WHITE, s[3])
		cm.position = Vector3((i - (spec.size() - 1) * 0.5) * gap, 0, 0)
		cm.rotation_degrees.y = yaw
		if str(s[1]).begins_with("flap"):
			# "flap" / "flap60": a flier's wing pose (CharacterModel.flap) at phase seconds x TAU, the
			# model leaned by the number (DB "flap" third value)
			var pitch := float(str(s[1]).substr(4)) if str(s[1]).length() > 4 else 0.0
			cm.has_wings(pitch)
			cm.flap(float(s[4]) * TAU, 36.0)
		else:
			cm.play(s[1], 0.0001)
			cm.anim.seek(s[4], true)
		i += 1
	var cam := Camera3D.new()
	cam.fov = 40
	add_child(cam)
	cam.position = Vector3(0, 1.4, 1.5 + spec.size() * 1.5)
	if OS.has_environment("POSE_CAM"):
		# POSE_CAM="x,y,z": the camera position (it still looks at the lineup's middle)
		var c := OS.get_environment("POSE_CAM").split(",")
		cam.position = Vector3(float(c[0]), float(c[1]), float(c[2]))
	cam.look_at(Vector3(0, 1.0, 0))
	for k in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("POSE_OUT") if OS.has_environment("POSE_OUT") else "/tmp/pose.png")
	print("POSE DONE")
	get_tree().quit()
