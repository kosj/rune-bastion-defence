extends Node3D
## Close-ups of one hand through a character's clips, from four sides, as one sheet:
##   HAND_SPEC="hero,w_sword,RightHand"  HAND_AT="idle@0.5;run@0.2;attack@0.9"  HAND_OUT=png
## For checking that a handle runs through the fist (tools/pipeline/hand_pose.py, GRIPS in
## scripts/entities/character_model.gd). Uses the lighting of pose_test.tscn.
## HAND_RANGE=metres of the picture's height at the model's own scale (default 0.34).

const N := 420
const VIEWS := [["front", Vector3(0, 0.15, 1)], ["out", Vector3(-1, 0.15, 0.15)], ["back", Vector3(0, 0.15, -1)], ["in", Vector3(1, 0.15, 0.25)]]

func _ready() -> void:
	get_window().size = Vector2i(N, N)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.35, 0.4, 0.5)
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
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 2.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	var spec := OS.get_environment("HAND_SPEC").split(",")
	var bone := spec[2] if spec.size() > 2 else "RightHand"
	var cm := CharacterModel.new()
	add_child(cm)
	cm.setup(spec[0], 1.0, Color.WHITE, spec[1])
	if OS.get_environment("HAND_LIFE") != "0":
		cm.add_idle_life()
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = float(OS.get_environment("HAND_RANGE")) if OS.has_environment("HAND_RANGE") else 0.34
	cam.near = 0.01
	add_child(cam)
	var at := OS.get_environment("HAND_AT").split(";", false)
	var sheet := Image.create(N * VIEWS.size(), N * at.size(), false, Image.FORMAT_RGB8)
	for r in at.size():
		var a := at[r].split("@")
		cm.play(a[0], 0.0001, 0.0)
		cm.anim.seek(float(a[1]), true)
		for k in 12:  # (the idle layer eases in)
			await get_tree().process_frame
		for v in VIEWS.size():
			var b := cm.skel.find_bone(bone)
			var t: Transform3D = cm.skel.global_transform * cm.skel.get_bone_global_pose(b)
			var c := t * Vector3(0, 0.05, -0.02)
			var d: Vector3 = (VIEWS[v][1] as Vector3).normalized()
			cam.look_at_from_position(c + d * 2.0, c, Vector3.UP)
			sun.global_transform = cam.global_transform * Transform3D(Basis.from_euler(Vector3(-0.6, 0.5, 0)), Vector3.ZERO)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(img, Rect2i(0, 0, N, N), Vector2i(v * N, r * N))
	sheet.save_png(OS.get_environment("HAND_OUT") if OS.has_environment("HAND_OUT") else "/tmp/hand.png")
	print("HAND DONE")
	get_tree().quit()
