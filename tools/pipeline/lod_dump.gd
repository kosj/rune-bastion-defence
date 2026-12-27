extends SceneTree
## Step 1 of make_lods.sh: writes the vertex data of every static model big enough to need LODs
## (positions, normals, texture positions, triangle list, albedo colour under each vertex) for
## make_lods.mjs.   godot --headless --path . -s tools/pipeline/lod_dump.gd -- <out dir>
const MIN_TRIS := 900

func _init() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	for file in DirAccess.get_files_at("res://assets/models"):
		if not file.ends_with(".glb"):
			continue
		var n := (load("res://assets/models/" + file) as PackedScene).instantiate()
		var ms := []
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			ms.append((mi as MeshInstance3D).mesh)
		# characters and winged beasts keep Godot's LODs: theirs work (few, large texture islands)
		if n.find_children("*", "Skeleton3D", true, false).is_empty() and ms.size() == 1 and ms[0].get_surface_count() == 1:
			dump(ms[0], "%s/%s.bin" % [out, file.get_basename()])
		n.free()
	quit()

func dump(m: ArrayMesh, path: String) -> void:
	var arr := m.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	if ix.size() < MIN_TRIS * 3:
		return
	var mat := m.surface_get_material(0) as BaseMaterial3D
	var img: Image = null
	if mat != null and mat.albedo_texture != null:
		img = mat.albedo_texture.get_image()
		if img.is_compressed():
			img.decompress()
		img.resize(256, 256, Image.INTERPOLATE_TRILINEAR)
	var col := PackedFloat32Array()
	col.resize(v.size() * 3)
	for i in v.size():
		var c := Color(0.5, 0.5, 0.5)
		if img != null:
			c = img.get_pixel(posmod(int(uv[i].x * 256.0), 256), posmod(int(uv[i].y * 256.0), 256))
		col[i * 3] = c.r
		col[i * 3 + 1] = c.g
		col[i * 3 + 2] = c.b
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_32(v.size())
	f.store_32(ix.size())
	f.store_32(hash(ix.to_byte_array()) & 0xffffffff)
	f.store_buffer(v.to_byte_array())
	f.store_buffer((arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).to_byte_array())
	f.store_buffer(uv.to_byte_array())
	f.store_buffer(ix.to_byte_array())
	f.store_buffer(col.to_byte_array())
