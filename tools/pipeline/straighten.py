#!/usr/bin/env python3
"""Stand a weapon up along +Y when the generator delivered it leaning.

usage: straighten.py IN.glb OUT.glb y0 y1 [height]

The shaft between y0 and y1 (as delivered) gives the axis: a line is fitted through the middle of
its cross-sections, and the whole mesh is turned so that this line is the +Y axis through the
origin. The game puts weapons into a fist by that axis (character_model.gd), so a hammer that leans
35 degrees in its own file points 35 degrees off in every pose. `height`: scale it to this total
length afterwards (standing up it is longer than process_hq.py measured). Rewrites positions, normals and
tangents in place. Run it on the output of process_hq.py."""
import sys

import numpy as np

from hand_pose import GLB

src, dst = sys.argv[1:3]
y0, y1 = float(sys.argv[3]), float(sys.argv[4])
g = GLB(src)
at = g.j["meshes"][0]["primitives"][0]["attributes"]
P = g.read(at["POSITION"]).astype(float)
axis = np.array([0.0, 1.0, 0.0])
mid = None
for _ in range(12):  # (sections across the leaning shaft: refine the axis with each pass)
    t = (P - (mid if mid is not None else np.zeros(3))) @ axis
    lo, hi = (y0, y1) if mid is None else (-half, half)
    pts = []
    for a, b in zip(np.linspace(lo, hi, 9), np.linspace(lo, hi, 9)[1:]):
        q = P[(t >= a) & (t < b)]
        if mid is not None:
            r = q - mid - np.outer((q - mid) @ axis, axis)
            q = q[np.linalg.norm(r, axis=1) < 0.12]
        if len(q) > 5:
            pts.append(0.5 * (q.min(0) + q.max(0)))
    pts = np.array(pts)
    mid = pts.mean(0)
    axis = np.linalg.svd(pts - mid)[2][0]
    axis *= np.sign(axis[1])
    half = 0.5 * (y1 - y0) / axis[1] * 0.8
lean = np.degrees(np.arccos(np.clip(axis[1], -1, 1)))
k = np.cross(axis, [0, 1, 0])
s_, c_ = np.linalg.norm(k), axis[1]
k = k / max(s_, 1e-9)
K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
R = np.eye(3) + s_ * K + (1 - c_) * K @ K
foot = mid - axis * (mid @ axis)  # the point of the line nearest the origin stays the grip
Q = (P - foot) @ R.T
if len(sys.argv) > 5:
    Q *= float(sys.argv[5]) / np.ptp(Q[:, 1])
g.write(at["POSITION"], Q.astype(np.float32))
g.write(at["NORMAL"], (g.read(at["NORMAL"]).astype(float) @ R.T).astype(np.float32))
if "TANGENT" in at:
    T = g.read(at["TANGENT"]).astype(float)
    T[:, :3] = T[:, :3] @ R.T
    g.write(at["TANGENT"], T.astype(np.float32))
g.save(dst)
print("WROTE %s leaned %.1f deg" % (dst, lean))
