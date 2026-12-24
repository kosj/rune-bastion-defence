"""Put a clip of one VARCO rig onto another mesh rigged with the same skeleton (same bone names).

VARCO animates a mesh in the direction it faces along the depth axis. A quadruped generated from a
three-quarter picture can come out facing sideways: its rig fits, but every clip swings the legs
across the body (the 2026-12 wolf). Instead of rolling the dice on another generation, this turns
the mesh to face the front and copies the motion from the older wolf, whose clips were right.

blender -b -P retarget_clip.py -- SRC.glb CLIP DST_RIGGED.glb OUT.glb
  SRC.glb          the GLB that has the clip (merged characters work: clips are found by name)
  DST_RIGGED.glb   the new mesh with its own rig (any per-animation download; its clip is dropped)
Per bone and frame: the source's turn away from its bind pose, then the smallest turn that makes the
limb point where the source's does (the two bind poses never match exactly). The root also takes
the source's travel, scaled by the height of the hips."""
import math
import sys

import bpy
from mathutils import Matrix, Vector

src_path, clip, dst_path, out = sys.argv[sys.argv.index("--") + 1:][:4]
bpy.ops.wm.read_factory_settings(use_empty=True)


def load(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    return new, next(o for o in new if o.type == "ARMATURE")


acts0 = set(bpy.data.actions)
src_objs, src = load(src_path)
act = next(a for a in bpy.data.actions if a not in acts0 and (a.name == clip or a.name.split("_Armature")[0] == clip))
dst_objs, dst = load(dst_path)


def heading(arm):
    b = arm.data.bones
    v = b["spine.003"].tail_local - b["spine"].head_local
    return math.atan2(v.y, v.x)


# turn (and centre on the hips) the new rig and its mesh in their bind pose
hip = dst.data.bones["Root"].head_local
turn = heading(src) - heading(dst)
fix = Matrix.Rotation(turn, 4, "Z") @ Matrix.Translation((-hip.x, -hip.y, 0))
dst.data.transform(fix)
for o in dst_objs:
    if o.type == "MESH":
        o.data.transform(fix)
print("TURN %.1f deg" % math.degrees(turn))

for arm in (src, dst):
    if arm.animation_data is None:
        arm.animation_data_create()
    for t in list(arm.animation_data.nla_tracks):
        arm.animation_data.nla_tracks.remove(t)
src.animation_data.action = act
if len(act.slots):
    src.animation_data.action_slot = act.slots[0]
new = bpy.data.actions.new(clip + "_new")
dst.animation_data.action = new

order = []


def walk(b):
    order.append(b.name)
    for c in b.children:
        walk(c)


for b in dst.data.bones:
    if b.parent is None:
        walk(b)
S, D = src.data.bones, dst.data.bones
ratio = D["Root"].head_local.z / S["Root"].head_local.z
scn = bpy.context.scene
f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
for n in order:
    dst.pose.bones[n].rotation_mode = "QUATERNION"
prev_q = {}
for f in range(f0, f1 + 1):
    scn.frame_set(f)
    bpy.context.view_layer.update()
    world = {}
    for n in order:
        db = D[n]
        rest = db.matrix_local
        parent = db.parent
        base = (world[parent.name] @ (parent.matrix_local.inverted() @ rest)) if parent else rest.copy()
        if n in S:
            sp = src.pose.bones[n].matrix
            delta = sp.to_quaternion() @ S[n].matrix_local.to_quaternion().inverted()
            q = delta @ rest.to_quaternion()
            if n != "Root":
                aim_src = sp.to_quaternion() @ Vector((0, 1, 0))
                aim_new = q @ Vector((0, 1, 0))
                q = aim_new.rotation_difference(aim_src) @ q
        else:
            q = base.to_quaternion()
        loc = base.to_translation()
        if n == "Root":
            loc = rest.to_translation() + (src.pose.bones[n].matrix.to_translation() - S[n].matrix_local.to_translation()) * ratio
        m = Matrix.Translation(loc) @ q.to_matrix().to_4x4()
        world[n] = m
        basis = base.inverted() @ m
        pb = dst.pose.bones[n]
        bq = basis.to_quaternion()
        if n in prev_q and bq.dot(prev_q[n]) < 0:
            bq.negate()
        prev_q[n] = bq.copy()
        pb.rotation_quaternion = bq
        pb.keyframe_insert("rotation_quaternion", frame=f)
        if n == "Root":
            pb.location = basis.to_translation()
            pb.keyframe_insert("location", frame=f)
for o in src_objs:
    bpy.data.objects.remove(o, do_unlink=True)
for a in list(bpy.data.actions):
    if a is not new:
        bpy.data.actions.remove(a)
new.name = clip
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_yup=True, export_image_format="AUTO",
                          export_animations=True, export_animation_mode="ACTIVE_ACTIONS", export_force_sampling=True)
print("WROTE", out)
