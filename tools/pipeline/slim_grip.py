#!/usr/bin/env python3
"""Make the handle of a weapon thinner so that a fist can close round it.

usage: slim_grip.py IN.glb OUT.glb y0 y1 kx kz [pommel]

Generated weapons have handles as thick as a wrist (w_sword: 0.10 x 0.07 on a 1.44 m sword): the
fingers cannot reach round them and end up inside. Between y0 and y1 (the handle, along the weapon)
the cross-section is scaled by kx and kz about the weapon's axis, easing in and out over the last
0.02 at each end so that the collars still meet it. `pommel`: scale everything below y0 by this
much, about the point where the handle meets it. Positions and normals are rewritten in place;
nothing else changes. Run it once on the output of process_hq.py."""
import sys

import numpy as np

from hand_pose import GLB, smooth

src, dst = sys.argv[1:3]
y0, y1, kx, kz = (float(v) for v in sys.argv[3:7])
kp = float(sys.argv[7]) if len(sys.argv) > 7 else 1.0
g = GLB(src)
at = g.j["meshes"][0]["primitives"][0]["attributes"]
P, N = g.read(at["POSITION"]).astype(float), g.read(at["NORMAL"]).astype(float)
y = P[:, 1]
E = 0.02
w = smooth((y - y0) / E + 0.5) * smooth((y1 - y) / E + 0.5)
low = 1.0 - smooth((y - y0) / E + 0.5)
sx, sz = 1.0 + (kx - 1.0) * w + (kp - 1.0) * low, 1.0 + (kz - 1.0) * w + (kp - 1.0) * low
P[:, 0] *= sx
P[:, 2] *= sz
P[:, 1] = np.where(y < y0, y0 + (y - y0) * kp, y)
N[:, 0] /= sx
N[:, 2] /= sz
N /= np.linalg.norm(N, axis=1, keepdims=True)
g.write(at["POSITION"], P.astype(np.float32))
g.write(at["NORMAL"], N.astype(np.float32))
g.save(dst)
m = w > 0.9
print("WROTE", dst, "handle now %.3f x %.3f" % (np.ptp(P[m, 0]), np.ptp(P[m, 2])))
