"""Delete loose pieces the generator left beside a model (a torn-off flag tip, floating chips).
blender -b -P drop_islands.py -- IN.glb OUT.glb x0,x1,y0,y1,z0,z1 [box ...]
Every connected piece (UV seams joined) that lies wholly inside a box is removed. Coordinates are
Blender's after import (Z up). Textures, UVs and materials stay as they are."""
import sys

import bmesh
import bpy

a = sys.argv[sys.argv.index("--") + 1:]
src, dst, boxes = a[0], a[1], [[float(v) for v in b.split(",")] for b in a[2:]]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
for o in [x for x in bpy.data.objects if x.type == "MESH"]:
    bm = bmesh.new()
    bm.from_mesh(o.data)
    # pieces are found on a welded copy of the positions, so a UV seam does not cut one in two
    key = {}
    eps = 1e-4 * max(o.dimensions)
    for v in bm.verts:
        key.setdefault(tuple(round(c / eps) for c in v.co), []).append(v)
    twin = {v: vs for vs in key.values() for v in vs}
    seen, drop = set(), []
    for v0 in bm.verts:
        if v0 in seen:
            continue
        seen.add(v0)
        todo, isl = [v0], []
        while todo:
            v = todo.pop()
            isl.append(v)
            for w in [e.other_vert(v) for e in v.link_edges] + twin[v]:
                if w not in seen:
                    seen.add(w)
                    todo.append(w)
        co = [o.matrix_world @ v.co for v in isl]
        for x0, x1, y0, y1, z0, z1 in boxes:
            if all(x0 <= c.x <= x1 and y0 <= c.y <= y1 and z0 <= c.z <= z1 for c in co):
                drop += isl
                break
    bmesh.ops.delete(bm, geom=drop, context="VERTS")
    bm.to_mesh(o.data)
    n = len(drop)
    bm.free()
    print("DROPPED", n, "vertices from", o.name)
bpy.ops.export_scene.gltf(filepath=dst, export_format="GLB", export_yup=True, export_image_format="AUTO")
print("WROTE", dst)
