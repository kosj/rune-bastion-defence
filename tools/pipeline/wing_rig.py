"""Give a static flying creature (VARCO image->3D, wings spread along X, facing +Z in Godot) a small
skeleton so its wings can beat: Body (root), WingL/WingR at the shoulders and WingL2/WingR2 halfway
out (the outer half lags and bends more), and optionally Tail. The weights blend smoothly across
each joint, so the skin bends there instead of cracking like a mesh cut in three. The game turns
the bones in code (enemy.gd _flap); the file has no animations.

blender -b -P wing_rig.py -- IN.glb OUT.glb [hinge=0.22,0.40] [tip=0.55,0.78] [tail=0.25] [tris=0] [pitch=0]
  hinge: |x| / half-span where the wing starts to follow the shoulder bone (from, to)
  tip:   |x| / half-span where it starts to follow the outer bone (from, to)
  tail:  share of the length behind the body that follows the Tail bone (0 = no tail bone)
  tris:  decimate to about this many triangles first (0 = keep)
  pitch: lean the creature forward by this many degrees first. The generator makes fliers upright
         and facing the camera (a hovering pose, a tail hanging straight down); a glider is turned
         toward level flight so its tail trails behind. The game turns the wings about the same
         leaned axis (DB "flap" third value).
"""
import bpy, sys
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
src, out = argv[0], argv[1]
opt = dict(a.split("=", 1) for a in argv[2:])
h0, h1 = (float(v) for v in opt.get("hinge", "0.22,0.40").split(","))
t0, t1 = (float(v) for v in opt.get("tip", "0.55,0.78").split(","))
tail = float(opt.get("tail", "0"))
tris = int(opt.get("tris", "0"))
pitch = float(opt.get("pitch", "0"))

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
for o in bpy.data.objects:
    if o.type == "ARMATURE":
        bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.object.select_all(action="DESELECT")
for m in meshes:
    m.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.join()
body = bpy.context.view_layer.objects.active
body.name = "Body"
# bake the object transform into the vertices (the importer's Y-up -> Z-up turn lives there)
body.parent = None
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if tris > 0 and len(body.data.polygons) > tris:
    mod = body.modifiers.new("dec", "DECIMATE")
    mod.ratio = tris / len(body.data.polygons)
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)

if pitch != 0:
    import math
    from mathutils import Matrix
    zc = sum(v.co.z for v in body.data.vertices) / len(body.data.vertices)
    # top toward the front (Blender -Y is the game's forward)
    body.data.transform(Matrix.Translation((0, 0, zc)) @ Matrix.Rotation(math.radians(pitch), 4, "X") @ Matrix.Translation((0, 0, -zc)))
    body.data.update()

vs = body.data.vertices
# Blender axes after import: game X = X, game up = Z, game forward (+Z) = -Y
xs = [v.co.x for v in vs]
cx = (max(xs) + min(xs)) * 0.5
half = (max(xs) - min(xs)) * 0.5
zs = [v.co.z for v in vs]
ys = [v.co.y for v in vs]


def smooth(a, b, x):
    t = min(max((x - a) / max(b - a, 1e-6), 0.0), 1.0)
    return t * t * (3 - 2 * t)


# the shoulder height: mean height of the vertices around the hinge
band = [v.co for v in vs if h0 * half < abs(v.co.x - cx) < h1 * half]
sh_z = sum(c.z for c in band) / max(len(band), 1)
sh_y = sum(c.y for c in band) / max(len(band), 1)

bpy.ops.object.armature_add(location=(0, 0, 0))
arm = bpy.context.object
arm.name = "Rig"
arm.data.name = "Rig"
bpy.ops.object.mode_set(mode="EDIT")
eb = arm.data.edit_bones
root = eb[0]
root.name = "Body"
root.head = Vector((cx, sh_y, sh_z - 0.3 * half))
root.tail = Vector((cx, sh_y, sh_z))
bones = {}
for side, sgn in (("L", 1.0), ("R", -1.0)):
    # wings point along the creature's own left/right (+X is the model's left when it faces +Z)
    a = eb.new("Wing" + side)
    a.head = Vector((cx + sgn * h0 * half, sh_y, sh_z))
    a.tail = Vector((cx + sgn * t0 * half, sh_y, sh_z))
    a.parent = root
    b = eb.new("Wing" + side + "2")
    b.head = a.tail.copy()
    b.tail = Vector((cx + sgn * half, sh_y, sh_z))
    b.parent = a
    b.use_connect = True
    bones[side] = (a.name, b.name)
tail_y0 = None
if tail > 0:
    # the tail grows toward the back: game -Z = Blender +Y
    back = max(ys)
    front = min(ys)
    tail_y0 = back - (back - front) * tail
    t = eb.new("Tail")
    t.head = Vector((cx, tail_y0, sh_z - 0.15 * half))
    t.tail = Vector((cx, back, sh_z - 0.25 * half))
    t.parent = root
bpy.ops.object.mode_set(mode="OBJECT")

groups = {n: body.vertex_groups.new(name=n) for n in ["Body", "WingL", "WingL2", "WingR", "WingR2"] + (["Tail"] if tail > 0 else [])}
for v in vs:
    dx = v.co.x - cx
    side = "L" if dx > 0 else "R"
    r = abs(dx) / half
    w1 = smooth(h0, h1, r)
    w2 = smooth(t0, t1, r)
    wt = 0.0
    if tail_y0 is not None and abs(dx) < h0 * half:
        wt = smooth(tail_y0, tail_y0 + (max(ys) - tail_y0) * 0.35, v.co.y)
    wb = (1.0 - w1) * (1.0 - wt)
    if wb > 0:
        groups["Body"].add([v.index], wb, "REPLACE")
    if wt > 0:
        groups["Tail"].add([v.index], (1.0 - w1) * wt, "REPLACE")
    if w1 * (1 - w2) > 0:
        groups[bones[side][0]].add([v.index], w1 * (1 - w2), "REPLACE")
    if w1 * w2 > 0:
        groups[bones[side][1]].add([v.index], w1 * w2, "REPLACE")
body.parent = arm
m = body.modifiers.new("Armature", "ARMATURE")
m.object = arm

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_animations=False,
                          export_skins=True, export_yup=True, export_image_format="AUTO")
print("WROTE", out, "verts", len(vs), "tris", sum(len(p.vertices) - 2 for p in body.data.polygons),
      "span", round(2 * half, 3), "shoulder", round(sh_z, 3))
