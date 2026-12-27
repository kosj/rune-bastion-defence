@tool
extends EditorScenePostImport
## Import step of the heavy models (`import_script/path`, set by tools/patch_imports.py): replaces the
## automatic mesh LODs with the ones tools/pipeline/make_lods.sh worked out (assets/lods/<name>.lods,
## mobile/lods for the phone meshes).
##
## Godot's generator locks open borders and texture seams. The generated buildings are thousands of
## small texture islands, so it stopped at half the triangles with an error of a metre or more (never
## picked on screen), and the round tree, the house and the bat got no LOD at all: every tower and
## tree was drawn in full at every distance and again in each shadow pass.
##
## A .lods file fits exactly one mesh: vertex count and a hash of the triangle list are compared, and
## a model that was regenerated since keeps Godot's own LODs (with a warning) until the tool is run again.

const DIR := "res://assets/lods/"
const MeshLods := preload("res://scripts/tools/mesh_lods.gd")

func _post_import(scene: Node) -> Object:
	var p := DIR + get_source_file().get_file().get_basename() + ".lods"
	if not FileAccess.file_exists(p):
		return scene
	var f := FileAccess.open(p, FileAccess.READ)
	if f.get_buffer(4).get_string_from_ascii() != "RBL1":
		push_error("not a .lods file: " + p)
		return scene
	var parts := f.get_32()
	var k := 0
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var src := mi.mesh as ArrayMesh
		if src == null or k >= parts or src.get_surface_count() != 1 or src.get_blend_shape_count() > 0:
			continue
		k += 1
		var out := MeshLods.apply(src, f)
		if out == null:
			push_warning("%s: %s is for another version of the mesh, run tools/pipeline/make_lods.sh" % [get_source_file(), p])
			return scene
		mi.mesh = out
	return scene
