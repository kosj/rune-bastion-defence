#!/usr/bin/env python3
"""Shortens a blade-like spike that sticks out of a fist, in the bind pose of a GLB.

The barracks footman (VARCO image->3D) holds his sword with the grip running on through the fist
and out the other side as a second silver blade, almost as long as the real one (about 0.22 vs
0.26 model units). Wherever the hand points the sword, one of the two "blades" points the wrong
way: in the idle clip the sword looked as if it were held sideways, and turned down at rest it
looked bent. This pulls that spike back into a short pommel: every vertex skinned mostly to the
hand that lies more than START past the hand joint on the spike's side is moved along the spike's
axis so the spike ends KEEP past START. Positions only (the rest of the GLB stays byte-identical);
running it again changes nothing.

usage: trim_spike.py IN.glb OUT.glb JOINT HINT_X,HINT_Y,HINT_Z [START] [KEEP]
  e.g. trim_spike.py footman.glb footman.glb RightHand 0,0,-1 0.05 0.025
HINT: roughly where the spike points from the joint, in the bind pose (model space).
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from hand_pose import GLB  # noqa: E402


def main():
    a = sys.argv[1:]
    if len(a) < 4:
        sys.exit(__doc__)
    src, dst, joint = a[0], a[1], a[2]
    hint = np.array([float(x) for x in a[3].split(",")])
    hint /= np.linalg.norm(hint)
    start = float(a[4]) if len(a) > 4 else 0.05
    keep = float(a[5]) if len(a) > 5 else 0.025
    g = GLB(src)
    at = g.j["meshes"][0]["primitives"][0]["attributes"]
    P = g.read(at["POSITION"]).astype(np.float64)
    J = g.read(at["JOINTS_0"])
    W = g.read(at["WEIGHTS_0"])
    skin = g.j["skins"][0]
    names = [g.j["nodes"][k]["name"] for k in skin["joints"]]
    jt = names.index(joint)
    ibm = g.read(skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1).astype(np.float64)
    H = np.linalg.inv(ibm[jt])[:3, 3]  # the joint in the bind pose
    dom = J[np.arange(len(J)), W.argmax(1)] == jt
    D = P - H
    sel = dom & (D @ hint > start)
    if not sel.any():
        sys.exit(f"no vertices of {joint} past {start} toward {hint}")
    axis = D[sel].mean(0)
    axis /= np.linalg.norm(axis)
    proj = D @ axis
    sel &= proj > start
    reach = proj[sel].max() - start
    print(f"{joint}: {sel.sum()} vertices, spike axis {np.round(axis, 3)}, reaches {reach + start:.3f}")
    if reach <= keep * 1.2:
        print("already short; nothing to do")
        if src != dst:
            g.save(dst)
        return
    k = keep / reach
    P[sel] -= np.outer((proj[sel] - start) * (1.0 - k), axis)
    print(f"spike now ends {start + keep:.3f} from the joint")
    g.write(at["POSITION"], P.astype(np.float32))
    g.save(dst)
    print("WROTE", dst)


if __name__ == "__main__":
    main()
