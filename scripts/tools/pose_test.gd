extends Node3D
## Renders a lineup of characters/animations from the front (+Z) for visual checks.

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.35, 0.4, 0.5)
	# lit and reflecting like a battle map (a sky): with a flat ambient colour, metal (blades,
	# armour) had nothing to reflect and came out black
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.35, 0.55, 0.85)
	sm.sky_horizon_color = Color(0.85, 0.88, 0.9)
	sm.ground_horizon_color = Color(0.6, 0.6, 0.55)
	sm.ground_bottom_color = Color(0.3, 0.32, 0.28)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 2.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -20, 0)
	add_child(sun)
	# POSE_SPEC="model,clip,scale,weapon,seconds;..." (weapon may be empty), POSE_YAW=degrees,
	# "m:<model>,,<scale>,,<yaw>" puts a static model there instead; POSE_GAP=metres between them
	# POSE_OUT=png: e.g. POSE_SPEC="archer_unit,attack,1.3,w_bow,0.9;archer_unit,idle,1.3,w_bow,1"
	var spec := [["ogre", "roar", 1.9, "", 0.55], ["sera", "run", 1.9, "", 0.55], ["sapper", "attack", 1.9, "", 0.55], ["sera", "attack", 1.9, "", 0.55]]
	if OS.has_environment("POSE_SPEC"):
		spec = []
		for part in OS.get_environment("POSE_SPEC").split(";", false):
			var f := part.split(",")
			spec.append([f[0], f[1], float(f[2]), f[3], float(f[4])])
	var yaw := float(OS.get_environment("POSE_YAW")) if OS.has_environment("POSE_YAW") else 0.0
	var gap := float(OS.get_environment("POSE_GAP")) if OS.has_environment("POSE_GAP") else 2.0
	var i := 0
	for s in spec:
		if str(s[0]).begins_with("m:"):
			var mm := Assets.instance(str(s[0]).substr(2))
			add_child(mm)
			mm.scale = Vector3.ONE * float(s[2])
			mm.position = Vector3((i - (spec.size() - 1) * 0.5) * gap, 0, 0)
			mm.rotation_degrees.y = yaw + float(s[4])
			i += 1
			continue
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
