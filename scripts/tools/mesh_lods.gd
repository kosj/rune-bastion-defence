extends RefCounted
## Reads .lods files (tools/pipeline/make_lods.mjs) into an ArrayMesh. Used by lod_import.gd.

## `src` with the LODs read from `f`; null when they belong to a different mesh.
static func apply(src: ArrayMesh, f: FileAccess) -> ArrayMesh:
	var nv := f.get_32()
	var sig := f.get_32()
	var ne := f.get_32()
	var extra := f.get_buffer(ne * 8).to_int32_array()  # pairs: copy of vertex a, with the texture position (and tangent) of b
	var lods := {}
	for i in f.get_32():
		var key := f.get_float()
		var n := f.get_32()
		var raw := f.get_buffer((n + n % 2) * 2)
		var ix := PackedInt32Array()
		ix.resize(n)
		for j in n:
			ix[j] = raw.decode_u16(j * 2)
		lods[key] = ix
	var arr := src.surface_get_arrays(0)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	if (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != nv or index_hash(idx) != sig:
		return null
	for a in Mesh.ARRAY_INDEX:
		var v = arr[a]
		if v == null or v.is_empty():
			continue
		var w: int = v.size() / nv
		var add = v.slice(0, 0)
		for i in ne:
			var from: int = extra[i * 2 + (1 if a in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TANGENT] else 0)] * w
			add.append_array(v.slice(from, from + w))
		v.append_array(add)
		arr[a] = v
	var flags := src.surface_get_format(0) & ~((1 << Mesh.ARRAY_MAX) - 1)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], lods, flags)
	m.surface_set_material(0, src.surface_get_material(0))
	m.surface_set_name(0, src.surface_get_name(0))
	m.resource_name = src.resource_name
	m.shadow_mesh = _shadow(arr, lods)
	return m

## Depth-only copy: vertices at the same place joined, the same number of LODs (the renderer uses the
## index it picked for the visible mesh). Skinned meshes keep their own vertices.
static func _shadow(arr: Array, lods: Dictionary) -> ArrayMesh:
	if arr[Mesh.ARRAY_BONES] != null:
		return null
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var seen := {}
	var map := PackedInt32Array()
	map.resize(pos.size())
	var v := PackedVector3Array()
	for i in pos.size():
		if not seen.has(pos[i]):
			seen[pos[i]] = v.size()
			v.append(pos[i])
		map[i] = seen[pos[i]]
	var re := func(ix: PackedInt32Array) -> PackedInt32Array:
		var o := ix.duplicate()
		for i in o.size():
			o[i] = map[o[i]]
		return o
	var sl := {}
	for key in lods:
		sl[key] = re.call(lods[key])
	var sa := []
	sa.resize(Mesh.ARRAY_MAX)
	sa[Mesh.ARRAY_VERTEX] = v
	sa[Mesh.ARRAY_INDEX] = re.call(arr[Mesh.ARRAY_INDEX])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sa, [], sl, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	return m

static func index_hash(ix: PackedInt32Array) -> int:
	return hash(ix.to_byte_array()) & 0xffffffff
