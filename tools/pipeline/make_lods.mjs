// Step 2 of make_lods.sh: distance meshes for the static models.
//   node make_lods.mjs <dump dir> <out dir>          (needs `npm i meshoptimizer@1.3`)
//
// The generated models are thousands of small texture islands, and a simplifier that keeps every
// island border whole cannot remove much. This one may cross borders (meshoptimizer "permissive"),
// weighing the albedo colour so a roof does not run into a wall, and then repairs the triangles that
// ended up between two islands: their corners get copies of the vertices that take the texture
// position from one single island. Without that step those triangles smear across the whole atlas.
//
// File (read by scripts/tools/mesh_lods.gd): "RBL1", u32 meshes, then per mesh u32 vertices, u32 hash
// of the triangle list, u32 copies, copies x (u32 vertex, u32 texture position of), u32 LODs, each
// f32 error, u32 indices, u16 indices (padded to four bytes).
import { MeshoptSimplifier as M } from 'meshoptimizer/simplifier';
import fs from 'fs';
import path from 'path';

// [error in metres, error written into the mesh]. Godot swaps a LOD in where the written error is
// `mesh_lod_threshold` pixels: 1 on high settings, 4 on low. High settings therefore never show more
// than a pixel of difference, low ones under three. Finer or coarser steps would never be picked at
// the zoom range of the game and only add to the download.
const ERRORS = [[0.025, 0.025], [0.05, 0.06], [0.1, 0.15]];
const MIN_TRIS = 16;
const W = [0.1, 0.1, 0.1, 1, 1, 1.5, 1.5, 1.5]; // normal, texture position, colour
const STEP = 0.8; // a LOD has to save at least this much over the one before

await M.ready;
const [, , inDir, outDir] = process.argv;
fs.mkdirSync(outDir, { recursive: true });

function read(file) {
  const b = fs.readFileSync(file);
  const ab = b.buffer.slice(b.byteOffset, b.byteOffset + b.length);
  const [nv, ni, hash] = new Uint32Array(ab, 0, 3);
  let o = 12;
  const take = (T, n) => { const a = new T(ab, o, n); o += n * 4; return a; };
  return { nv, ni, hash, pos: take(Float32Array, nv * 3), nrm: take(Float32Array, nv * 3),
    uv: take(Float32Array, nv * 2), idx: take(Uint32Array, ni), col: take(Float32Array, nv * 3) };
}

function islands(m) {
  const p = Int32Array.from({ length: m.nv }, (_, i) => i);
  const find = (i) => { while (p[i] !== i) { p[i] = p[p[i]]; i = p[i]; } return i; };
  for (let i = 0; i < m.ni; i += 3) {
    const a = find(m.idx[i]);
    p[find(m.idx[i + 1])] = a;
    p[find(m.idx[i + 2])] = a;
  }
  const members = new Map();
  for (let i = 0; i < m.nv; i++) {
    const r = find(i);
    if (!members.has(r)) members.set(r, []);
    members.get(r).push(i);
  }
  return { of: find, members };
}

for (const file of fs.readdirSync(inDir).filter((f) => f.endsWith('.bin')).sort()) {
  const m = read(path.join(inDir, file));
  const attr = new Float32Array(m.nv * 8);
  for (let i = 0; i < m.nv; i++) {
    attr.set(m.nrm.subarray(i * 3, i * 3 + 3), i * 8);
    attr.set(m.uv.subarray(i * 2, i * 2 + 2), i * 8 + 3);
    attr.set(m.col.subarray(i * 3, i * 3 + 3), i * 8 + 5);
  }
  const isl = islands(m);
  const dist = (a, b) => (m.pos[a * 3] - m.pos[b * 3]) ** 2 + (m.pos[a * 3 + 1] - m.pos[b * 3 + 1]) ** 2 + (m.pos[a * 3 + 2] - m.pos[b * 3 + 2]) ** 2;
  const nearest = (island, v) => {
    let best = -1, bd = Infinity;
    for (const j of isl.members.get(island)) { const d = dist(j, v); if (d < bd) { bd = d; best = j; } }
    return [best, bd];
  };
  const copies = [], known = new Map(), lods = [];
  let last = m.ni;
  for (const [err, key] of ERRORS) {
    const res = M.simplifyWithAttributes(m.idx, m.pos, 3, attr, 8, W, null, 0, err, ['ErrorAbsolute', 'Prune', 'Permissive'])[0];
    if (res.length > last * STEP || res.length < MIN_TRIS * 3) continue;
    last = res.length;
    const ix = res.slice();
    for (let i = 0; i < ix.length; i += 3) {
      const t = [ix[i], ix[i + 1], ix[i + 2]], r = t.map(isl.of);
      if (r[0] === r[1] && r[1] === r[2]) continue;
      let best = null, cost = Infinity;
      for (const island of new Set(r)) { // the island that has to reach least far
        let c = 0;
        const q = t.map((v, k) => { if (r[k] === island) return v; const [b, d] = nearest(island, v); c += d; return b; });
        if (c < cost) { cost = c; best = q; }
      }
      for (let k = 0; k < 3; k++) {
        if (best[k] === t[k]) continue;
        const key = t[k] + ',' + best[k];
        if (!known.has(key)) { known.set(key, m.nv + copies.length); copies.push([t[k], best[k]]); }
        ix[i + k] = known.get(key);
      }
    }
    lods.push([key, Uint16Array.from(ix), err]);
  }
  if (m.nv + copies.length > 65535) throw new Error(file + ': too many vertices for 16-bit indices');
  const u32 = (...a) => Buffer.from(new Uint32Array(a).buffer);
  const out = [Buffer.from('RBL1'), u32(1, m.nv, m.hash, copies.length), Buffer.from(new Uint32Array(copies.flat()).buffer), u32(lods.length)];
  for (const [e, ix] of lods) out.push(Buffer.from(new Float32Array([e]).buffer), u32(ix.length), Buffer.from(ix.buffer), Buffer.alloc(ix.length % 2 * 2));
  const name = path.join(outDir, file.replace('.bin', '.lods'));
  if (lods.length) fs.writeFileSync(name, Buffer.concat(out)); else fs.rmSync(name, { force: true });
  console.log(file.replace('.bin', '').padEnd(16), String(m.ni / 3).padStart(6), '+' + copies.length + 'v', lods.map(([, ix, e]) => `${e.toFixed(3)}m:${ix.length / 3}`).join('  '));
}
