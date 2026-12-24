"""Merge VARCO per-animation GLBs into one GLB with multiple named animations, downscale textures.
blender -b -P merge_character.py -- OUT.glb TEX_SIZE name1=file1 name2=file2 ...
(first entry is the base mesh/armature). With a single static file it just downsizes textures.
Environment: TRIS=<n> reduces the body (reduce_body), CUT=<box> removes something the generator made
up (cut_box), ALBEDO_SHIFT=<...> nudges one colour family, CENTER=0 keeps the hips where they are."""
import bpy, sys, os
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
out = argv[0]
tex_size = int(argv[1])
pairs = [a.split("=", 1) for a in argv[2:]]

bpy.ops.wm.read_factory_settings(use_empty=True)


def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    return [o for o in bpy.data.objects if o not in before]


base_name, base_file = pairs[0]
base_objs = import_glb(base_file)
# some rig exports carry an untextured helper sphere next to the body: drop it
for o in list(base_objs):
    if o.type == "MESH" and not any(sl.material for sl in o.material_slots) and len(o.data.polygons) < 200:
        print("DROP helper mesh", o.name)
        base_objs.remove(o)
        bpy.data.objects.remove(o, do_unlink=True)
arm = next((o for o in base_objs if o.type == "ARMATURE"), None)
meshes = [o for o in base_objs if o.type == "MESH"]
for m in meshes:
    m.name = "Body"

actions = []
if arm is not None and arm.animation_data and arm.animation_data.action:
    act = arm.animation_data.action
    act.name = base_name
    act.use_fake_user = True
    actions.append(act)

for name, path in pairs[1:]:
    objs = import_glb(path)
    a2 = next((o for o in objs if o.type == "ARMATURE"), None)
    if a2 and a2.animation_data and a2.animation_data.action:
        act = a2.animation_data.action
        act.name = name
        act.use_fake_user = True
        actions.append(act)
        a2.animation_data.action = None
    for o in objs:
        data = o.data
        bpy.data.objects.remove(o, do_unlink=True)
        if data is not None and data.users == 0:
            if isinstance(data, bpy.types.Mesh):
                bpy.data.meshes.remove(data)
            elif isinstance(data, bpy.types.Armature):
                bpy.data.armatures.remove(data)

# purge orphan materials/images from the extra imports
for img in list(bpy.data.images):
    if img.users == 0:
        bpy.data.images.remove(img)
for mat in list(bpy.data.materials):
    if mat.users == 0:
        bpy.data.materials.remove(mat)

TRIS = int(os.environ.get("TRIS", 0))


def reduce_body(o, tris):
    """TRIS=<n>: collapse a high-poly skinned body (VARCO gives the cleanest surface at 40k) to the
    game budget. Three things keep the result close to the source: the UV seams are welded first (a
    split mesh lets both sides of every seam drift apart: cracks), vertex groups and UVs are carried
    by the collapse itself, and the source's smooth normals are copied back onto the low mesh, so
    its normal map still fits. Asking VARCO for a 6k mesh instead gave faceted faces and boots."""
    import bmesh
    from mathutils.bvhtree import BVHTree

    def count(m):
        m.calc_loop_triangles()
        return len(m.loop_triangles)
    t0 = count(o.data)
    if t0 <= tris:
        return
    high = o.copy()
    high.data = o.data.copy()
    high.name = "High"
    bpy.context.scene.collection.objects.link(high)
    high.modifiers.clear()
    mods = [(m.type, m.object) for m in o.modifiers if m.type == "ARMATURE"]
    o.modifiers.clear()
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    if o.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4 * max(o.dimensions))
    # (loose crumbs of the generator: a few triangles that float beside the body)
    seen = set()
    drop = []
    for v0 in bm.verts:
        if v0 in seen:
            continue
        isl, todo = [], [v0]
        seen.add(v0)
        while todo:
            v = todo.pop()
            isl.append(v)
            for e in v.link_edges:
                w = e.other_vert(v)
                if w not in seen:
                    seen.add(w)
                    todo.append(w)
        if len(isl) < 12:
            drop += isl
    bmesh.ops.delete(bm, geom=drop, context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    mod = o.modifiers.new("dec", "DECIMATE")
    mod.ratio = tris / count(o.data)
    bpy.ops.object.modifier_apply(modifier="dec")
    bpy.ops.object.shade_smooth()
    # per vertex, not per corner: corner normals that differ by a hair split nearly every vertex
    high.data.calc_loop_triangles()
    hn = [v.normal.copy() for v in high.data.vertices]
    tris_h = [tuple(t.vertices) for t in high.data.loop_triangles]
    bvh = BVHTree.FromPolygons([v.co for v in high.data.vertices], tris_h)
    nrm = []
    for v in o.data.vertices:
        n0 = v.normal
        best = None
        for co, fn, i, d in bvh.find_nearest_range(v.co, 0.012 * max(o.dimensions)) or []:
            # (thin cloth: the other side is as near, but faces away)
            if fn.dot(n0) > 0.2 and (best is None or d < best[1]):
                best = (i, d, co)
        if best is None:
            nrm.append(n0.copy())
            continue
        ids = tris_h[best[0]]
        n = sum((hn[k] / ((best[2] - high.data.vertices[k].co).length + 1e-6) for k in ids), Vector())
        nrm.append(n.normalized())
    o.data.normals_split_custom_set_from_vertices(nrm)
    for _, target in mods:
        am = o.modifiers.new("Armature", "ARMATURE")
        am.object = target
    bpy.data.objects.remove(high, do_unlink=True)
    print("REDUCED", t0, "->", count(o.data), "dropped crumbs", len(drop))


def cut_box(o, box):
    """CUT=x0,x1,y0,y1,z0,z1 (bind pose, Blender axes): delete what lies in the box and close the
    hole. For things the generator made up, like the pole that grew out of the goblin's belt."""
    import bmesh
    x0, x1, y0, y1, z0, z1 = box
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4 * max(o.dimensions))
    vs = {v for v in bm.verts if x0 <= v.co.x <= x1 and y0 <= v.co.y <= y1 and z0 <= v.co.z <= z1}
    rim = {e for v in vs for f in v.link_faces for e in f.edges if not any(w in vs for w in e.verts)}
    bmesh.ops.delete(bm, geom=list(vs), context="VERTS")
    rim = [e for e in rim if e.is_valid and len(e.link_faces) < 2]
    r = bmesh.ops.holes_fill(bm, edges=rim, sides=0)
    # (tangents are only computed for triangles and quads)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bm.to_mesh(o.data)
    n = len(vs)
    bm.free()
    print("CUT", n, "vertices, capped with", len(r["faces"]), "faces")


if arm is not None:
    # the generator centres the bounding box, so a staff or a pole on one side pushes the body off
    # the origin, and in the game he would turn about a point beside him: hips back over the origin
    hip = next((arm.data.bones[n] for n in ("Hips", "hips", "Root") if n in arm.data.bones), arm.data.bones[0])
    off = hip.head_local.copy()
    if (off.x ** 2 + off.y ** 2) ** 0.5 > 0.03 and os.environ.get("CENTER", "0" if not TRIS else "1") == "1":
        T = Matrix.Translation((-off.x, -off.y, 0))
        arm.data.transform(T)
        for m in meshes:
            m.data.transform(T)
        print("CENTRED by", round(-off.x, 3), round(-off.y, 3))
if os.environ.get("CUT"):
    for m in meshes:
        cut_box(m, [float(v) for v in os.environ["CUT"].split(",")])

if TRIS:
    if arm is not None:
        arm.data.pose_position = "REST"
    for m in meshes:
        reduce_body(m, TRIS)
    if arm is not None:
        arm.data.pose_position = "POSE"

TRIM = {"attack": (0.62, 0.42)}  # seconds before/after the fastest hand movement


def hand_peak(act):
    """Frame where the hands move fastest (= impact moment)."""
    arm.animation_data.action = act
    if hasattr(act, "slots") and len(act.slots):
        arm.animation_data.action_slot = act.slots[0]
    scn = bpy.context.scene
    f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
    prev = None
    best, best_f = -1.0, f0
    speeds = []
    for f in range(f0 + 6, f1 - 2):
        scn.frame_set(f)
        pts = []
        for bn in ("RightHand", "LeftHand"):
            if bn in arm.pose.bones:
                pts.append(arm.matrix_world @ arm.pose.bones[bn].head)
        if prev is not None and pts:
            sp = max((a - b).length for a, b in zip(pts, prev))
            speeds.append((round(f / bpy.context.scene.render.fps, 2), round(sp, 4)))
            if sp > best:
                best, best_f = sp, f
        prev = pts
    top = sorted(speeds, key=lambda x: -x[1])[:6]
    print("SPEEDS", act.name, top)
    return best_f


if arm is not None:
    if arm.animation_data is None:
        arm.animation_data_create()
    fps = bpy.context.scene.render.fps
    ranges = {}
    for act in actions:
        r = (act.frame_range[0], act.frame_range[1])
        if act.name in TRIM:
            pk = hand_peak(act)
            b, a = TRIM[act.name]
            r = (max(act.frame_range[0], pk - b * fps), min(act.frame_range[1], pk + a * fps))
            print("TRIM", act.name, "peak", pk / fps, "range", r[0] / fps, r[1] / fps)
        ranges[act.name] = r
    arm.animation_data.action = None
    for tr in list(arm.animation_data.nla_tracks):
        arm.animation_data.nla_tracks.remove(tr)
    for act in actions:
        r = ranges[act.name]
        tr = arm.animation_data.nla_tracks.new()
        tr.name = act.name
        st = tr.strips.new(act.name, int(r[0]), act)
        if hasattr(act, "slots") and len(act.slots) and hasattr(st, "action_slot"):
            st.action_slot = act.slots[0]
        st.action_frame_start = r[0]
        st.action_frame_end = r[1]
        st.frame_end = r[0] + (r[1] - r[0])
        st.name = act.name
        tr.mute = False

# downscale textures by role and keep them lossless (role-aware compression happens on engine import)
sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import tex_roles  # noqa: E402
NORMAL_PX = int(os.environ.get("NORMAL_PX", max(tex_size // 2, 256)))
ORM_PX = int(os.environ.get("ORM_PX", 256))
if arm is not None:
    arm.data.pose_position = "REST"
body = [o for o in bpy.data.objects if o.type == "MESH"]
_zs = [(o.matrix_world @ Vector(c)).z for o in body for c in o.bound_box]
hgt = (max(_zs) - min(_zs)) if _zs else 1.0
ao_img = tex_roles.bake_ao(body, 512, hgt * 0.15) if body else None
if arm is not None:
    arm.data.pose_position = "POSE"
if os.environ.get("ALBEDO_SHIFT"):
    # hue_lo,hue_hi,turn,saturation x,value x (degrees): nudge one colour family back to the palette the
    # game had (the regenerated goblin's skin came out lemon yellow; the rest of him was right)
    import numpy as np
    lo, hi, turn, ks, kv = (float(v) for v in os.environ["ALBEDO_SHIFT"].split(","))
    for o in body:
        for sl in o.material_slots:
            node = tex_roles.material_roles(sl.material).get("albedo") if sl.material else None
            if node is None or node.image is None:
                continue
            img = node.image
            px = np.array(img.pixels[:], dtype=np.float32).reshape(-1, 4)
            r, g, b = px[:, 0], px[:, 1], px[:, 2]
            mx, mn = px[:, :3].max(1), px[:, :3].min(1)
            d = mx - mn + 1e-6
            h = np.where(mx == r, ((g - b) / d) % 6, np.where(mx == g, (b - r) / d + 2, (r - g) / d + 4)) * 60
            sat = d / (mx + 1e-6)
            w = np.clip((h - lo) / 6, 0, 1) * np.clip((hi - h) / 6, 0, 1) * np.clip((sat - 0.35) / 0.2, 0, 1)
            h2, s2, v2 = (h + turn * w) % 360, sat * (1 + (ks - 1) * w), mx * (1 + (kv - 1) * w)
            k = [(n + h2 / 60) % 6 for n in (5, 3, 1)]
            for c in range(3):
                px[:, c] = v2 - v2 * s2 * np.clip(np.minimum(k[c], 4 - k[c]), 0, 1)
            img.pixels.foreach_set(px.ravel())
            img.update()
            print("ALBEDO_SHIFT", img.name, "%.2f of the texels" % float((w > 0.5).mean()))
tex_roles.finalize_images({"albedo": tex_size, "normal": NORMAL_PX, "orm": ORM_PX}, ao=ao_img)

print("ACTIONS:", [a.name for a in actions], "IMAGES:", [(i.name, tuple(i.size)) for i in bpy.data.images])
kw = dict(filepath=out, export_format="GLB", export_yup=True, export_apply=False,
          export_image_format="AUTO", export_tangents=True)
if arm is not None and actions:
    kw.update(export_animations=True, export_animation_mode="NLA_TRACKS", export_force_sampling=True,
              export_optimize_animation_size=True)
else:
    kw.update(export_animations=False)
bpy.ops.export_scene.gltf(**kw)
print("WROTE", out, os.path.getsize(out))
