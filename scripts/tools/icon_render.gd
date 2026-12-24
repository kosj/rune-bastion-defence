extends Node3D
## Renders tower thumbnails and character portraits to PNG (run under a real renderer).

const OUT := "res://assets/ui/"
var vp: SubViewport
var cam: Camera3D
var holder: Node3D

func _ready() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(256, 256)
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.9)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# (a sky only to be reflected: blades and armour came out black without one)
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
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -35, 0)
	sun.light_energy = 1.2
	vp.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 150, 0)
	rim.light_energy = 0.6
	rim.light_color = Color(0.7, 0.8, 1.0)
	vp.add_child(rim)
	cam = Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	holder = Node3D.new()
	vp.add_child(holder)
	_run.call_deferred()

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(OUT + name + ".png"))
	print("ICON ", name)

func _clear() -> void:
	for c in holder.get_children():
		c.queue_free()
	await get_tree().process_frame

func _run() -> void:
	var view := OS.get_cmdline_user_args()
	var only: Array = []
	for a in view:
		if a.begins_with("only="):
			only = a.substr(5).split(",")
	# towers
	for t in ["archer", "barracks", "mage", "artillery"]:
		for lv in [1, 2, 3]:
			if not only.is_empty() and not only.has("towers"):
				continue
			await _clear()
			var m := Node3D.new()
			m.add_child(Assets.instance("%s_%d" % [t, lv]))
			var top := ModelMeta.top("%s_%d" % [t, lv])
			if t == "archer":
				for k in 2:
					var u := CharacterModel.new()
					m.add_child(u)
					u.setup("archer_unit", 1.3, Color.WHITE, "w_bow")
					u.position = Vector3(-0.45 + 0.9 * k, top, 0.15)
					u.play("idle", 0.0001)
			elif t == "mage":
				var mu := CharacterModel.new()
				m.add_child(mu)
				mu.setup("mage_unit", 1.35)
				mu.position = Vector3(0, top, 0.1)
				mu.play("idle", 0.0001)
			elif t == "artillery":
				var mo := Assets.instance("mortar")
				m.add_child(mo)
				mo.scale = Vector3.ONE * (0.72 + lv * 0.1)
				mo.position = Vector3(0, top - 0.05, 0.1)
			holder.add_child(m)
			var aabb := _aabb(m)
			var h := aabb.size.y
			var c := aabb.get_center()
			await _fit_portrait("tower_%s_%d" % [t, lv], c, maxf(h, aabb.size.x) * 2.15, true, Vector3(0.55, 0.6, 1.3))
	# characters
	var chars := {"footman": [1.7, "w_sword+w_fshield", "idle"], "ogre_king": [3.0, "", "roar"], "ranger": [1.85, "w_bow", "idle"], "sera": [1.8, "", "idle"], "sapper": [1.3, "", "run"], "ogre": [3.0, "", "roar"], "hero": [1.95, "w_sword", "idle"], "goblin": [1.25, "w_dagger", "run"], "shaman": [1.35, "", "run"],
		"orc": [2.2, "w_axe", "run"], "warchief": [2.8, "w_axe", "run"], "troll": [4.2, "w_club", "idle", 25.0], "wolf": [1.7, "", "", -28.0], "gargoyle": [1.6, "", ""],
		"skeleton": [1.45, "w_dagger", "hit", 0.0, 0.0], "skeleton_knight": [2.1, "w_sword", "hit", 0.0, 0.0], "lich": [3.7, "", "run", 0.0, 0.3],
		"spear": [1.4, "", "run"], "rogue": [1.45, "w_dagger", "run"], "shield": [2.25, "w_axe+w_shield", "run"], "shade": [3.3, "w_dagger", "run"],
		"aldric": [1.95, "w_hammer+w_pshield", "idle"], "bat": [1.0, "", ""], "wyvern": [2.6, "", ""]}
	# how close the camera stands, for the ones whose head was a dot in the slot (1 = the bust's
	# usual distance): portraits are mostly seen at 40-70 px, so the face has to fill them
	const NEAR := {"goblin": 0.72, "shaman": 0.72, "spear": 0.72, "rogue": 0.72, "sapper": 0.9, "aldric": 0.72,
		"footman": 0.8, "lich": 0.8, "skeleton": 0.7, "skeleton_knight": 0.7, "orc": 0.85, "warchief": 0.85,
		"shield": 0.85, "hero": 0.9, "troll": 0.85}
	for k in chars:
		if not only.is_empty() and not only.has(k):
			continue
		await _clear()
		var model: String = {"shaman": "goblin", "warchief": "orc", "skeleton": "skeleton_knight", "ogre_king": "ogre",
			"spear": "goblin", "rogue": "goblin", "shield": "orc"}.get(k, k)
		var tint := Color.WHITE
		if DB.ENEMIES.has(k):
			tint = DB.ENEMIES[k].get("tint", Color.WHITE)
		var cm := CharacterModel.new()
		holder.add_child(cm)
		cm.setup(model, chars[k][0], tint, chars[k][1])
		var seek_t: float = chars[k][4] if chars[k].size() > 4 else 0.4
		for a in view:
			if a.begins_with("seek_" + k + "="):
				seek_t = float(a.split("=")[1])
			if a.begins_with("anim_" + k + "="):
				chars[k][2] = a.split("=")[1]
			if a.begins_with("yaw_" + k + "="):
				cm.rotation_degrees.y = float(a.split("=")[1])
		var yaw_set := false
		for a in view:
			if a.begins_with("yaw_" + k + "="):
				yaw_set = true
		if chars[k].size() > 3 and not yaw_set:
			cm.rotation_degrees.y = chars[k][3]
		if chars[k][2] != "":
			cm.play(chars[k][2], 0.0001)
			cm.anim.seek(seek_t, true)
		await get_tree().process_frame
		var aabb := _aabb(cm)
		var top := aabb.end.y
		var c := Vector3(aabb.get_center().x, top - aabb.size.y * 0.3, aabb.get_center().z)
		var dist: float = aabb.size.y * 1.25 * float(NEAR.get(k, 1.0))
		if k == "wolf":
			# four-legged: framed whole, his face sat in a corner and the round slots cropped it
			# away. Aimed at the head instead, neck and shoulders behind it
			var hb := cm.skel.find_bone("spine.006")
			var hp := cm.skel.global_transform * cm.skel.get_bone_global_pose(hb).origin
			await _head_portrait("portrait_" + k, hp + Vector3(0.06, -0.12, 0.0), 1.75, Vector3(0.45, 0.16, 1.0))
			continue
		var whole: bool = k in ["gargoyle", "bat", "wyvern"]
		if whole:
			c = aabb.get_center()
			dist = maxf(aabb.size.x, aabb.size.z) * 1.6
		# the wyvern is built leaning into level flight (wing_rig.py pitch): seen from above and ahead
		await _fit_portrait("portrait_" + k, c, dist, whole, Vector3(0.35, 1.1, 1.0) if k == "wyvern" else Vector3(0.35, 0.12, 1.0))
	get_tree().quit()

## Frames a portrait from what actually rendered (skinned/animated meshes make the AABB a
## poor guide): the head sits a little under the top edge, the figure is centred, nothing
## is cut at the top or sides, and a bust that runs off the bottom fades out softly
## instead of ending in a hard line.
func _fit_portrait(name: String, c: Vector3, dist: float, whole: bool, view_dir := Vector3(0.35, 0.12, 1.0)) -> void:
	const N := 256.0
	const TOP := 16.0
	const SIDE := 10.0
	var dirv := view_dir.normalized()
	var img: Image
	# framed by the body alone: a raised axe or a bow pushed the face into a corner
	var held := holder.find_children("*", "BoneAttachment3D", true, false)
	if not whole:
		for h in held:
			(h as Node3D).visible = false
	for it in 10:
		cam.position = c + dirv * dist
		cam.look_at(c, Vector3.UP)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		img = vp.get_texture().get_image()
		var r := img.get_used_rect()
		if r.size.x == 0:
			break
		var wpp := 2.0 * tan(deg_to_rad(cam.fov * 0.5)) * dist / N
		var right := cam.global_transform.basis.x
		var up := cam.global_transform.basis.y
		var cut_side := r.position.x < SIDE * 0.5 or r.end.x > N - SIDE * 0.5
		var cut_top := r.position.y < 2
		var cut_bottom := whole and r.end.y > N - 3
		var dx := (r.position.x + r.end.x) * 0.5 - N * 0.5
		var dy := float(r.position.y) - TOP
		if whole:
			dy = (r.position.y + r.end.y) * 0.5 - N * 0.5
		var fill := (N - 2.0 * TOP) / float(maxi(r.size.x, r.size.y))
		var done := absf(dx) < 4.0 and absf(dy) < 4.0 and not cut_side and not cut_top and not cut_bottom
		if whole and done and fill > 1.05:
			# a whole object that came out small: move in until it fills the frame
			dist /= minf(fill, 1.3)
			continue
		if done:
			break
		c += right * dx * wpp * 0.9
		c -= up * dy * wpp * 0.9
		if cut_side or cut_bottom or (cut_top and whole):
			dist *= 1.14
		elif cut_top:
			c += up * 30.0 * wpp
	if not whole and not held.is_empty():
		for h in held:
			(h as Node3D).visible = true
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		img = vp.get_texture().get_image()
		# a weapon that runs out of the picture fades instead of ending in a cut
		for y in int(N):
			for x in int(N):
				var px := img.get_pixel(x, y)
				if px.a > 0.0:
					px.a *= clampf(minf(x, N - 1.0 - x) / 12.0, 0.0, 1.0) * clampf(y / 8.0, 0.0, 1.0)
					img.set_pixel(x, y, px)
	var used := img.get_used_rect()
	if not whole and used.end.y >= int(N) - 2:
		# soft fade over the lowest fifth instead of a hard crop line
		for y in range(int(N * 0.78), int(N)):
			var f := 1.0 - smoothstep(N * 0.78, N - 1.0, float(y))
			for x in int(N):
				var px := img.get_pixel(x, y)
				if px.a > 0.0:
					px.a *= f
					img.set_pixel(x, y, px)
	img.save_png(ProjectSettings.globalize_path(OUT + name + ".png"))
	print("ICON ", name, " rect=", img.get_used_rect())

## A close portrait aimed at one point, faded out toward the sides and the bottom.
func _head_portrait(name: String, c: Vector3, dist: float, view_dir: Vector3) -> void:
	cam.position = c + view_dir.normalized() * dist
	cam.look_at(c, Vector3.UP)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var n := img.get_width()
	for y in n:
		for x in n:
			var px := img.get_pixel(x, y)
			if px.a > 0.0:
				var side := smoothstep(0.0, n * 0.16, minf(x, n - 1.0 - x))
				px.a *= side * (1.0 - smoothstep(n * 0.78, n - 1.0, float(y))) * clampf(y / 8.0, 0.0, 1.0)
				img.set_pixel(x, y, px)
	img.save_png(ProjectSettings.globalize_path(OUT + name + ".png"))
	print("ICON ", name)

func _aabb(n: Node) -> AABB:
	var first := true
	var box := AABB()
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var a := m.global_transform * m.get_aabb()
		if first:
			box = a
			first = false
		else:
			box = box.merge(a)
	return box
