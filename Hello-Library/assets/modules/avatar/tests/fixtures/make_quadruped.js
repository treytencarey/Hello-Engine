// Writes the four-legged test models beside this file: `quadruped.gltf` and `quadruped_wide.gltf`.
//
//   node make_quadruped.js
//
// A skinned animal standing on y = 0, facing +Z, a box round each bone (a box's vertices weighted
// wholly to its bone), and a clip (`Animation0`, `idle`) holding every bone at rest. The bones are named
// as no humanoid's are, so `avatar/rig` finds none of its roles. A second clip (`Animation1`,
// `crouch`) holds each hind shin turned `CROUCH` from rest. `quadruped_wide.gltf` is the same
// skeleton with every box twice as wide about its bone. The joints carry no rotation, so each
// inverse bind matrix is the joint's place, negated. Each hind shin carries its joint's limits
// (`avatar/ragdoll/joint`) in its node's extras, as a Blender custom property.

const fs = require("fs");
const path = require("path");

// name, parent, head (world, metres), half-width of its box; a leaf's box runs to `tip`
const BONES = [
    ["pelvis", null, [0, 0.62, -0.32], 0.12],
    ["spine", "pelvis", [0, 0.64, -0.06], 0.13],
    ["chest", "spine", [0, 0.66, 0.22], 0.13],
    ["neck", "chest", [0, 0.72, 0.42], 0.06],
    ["skull", "neck", [0, 0.86, 0.56], 0.08, [0, 0.84, 0.78]],
    ["tail_a", "pelvis", [0, 0.64, -0.48], 0.03],
    ["tail_b", "tail_a", [0, 0.6, -0.72], 0.025, [0, 0.52, -0.95]],
];
for (const [side, x] of [["l", 0.12], ["r", -0.12]]) {
    BONES.push(
        [`fore_thigh_${side}`, "chest", [x, 0.56, 0.3], 0.045],
        [`fore_shin_${side}`, `fore_thigh_${side}`, [x, 0.31, 0.32], 0.035],
        [`fore_paw_${side}`, `fore_shin_${side}`, [x, 0.06, 0.3], 0.035, [x, 0.02, 0.42]],
        [`hind_thigh_${side}`, "pelvis", [x, 0.56, -0.36], 0.05],
        [`hind_shin_${side}`, `hind_thigh_${side}`, [x, 0.31, -0.42], 0.035],
        [`hind_paw_${side}`, `hind_shin_${side}`, [x, 0.06, -0.38], 0.035, [x, 0.02, -0.26]],
    );
}

// the model's own joint limits, as Blender writes a bone's custom property into the node's extras:
// each hind shin a hinge about its own x, from its rest
const HOCK = { axis: [1, 0, 0], limits: [-1.2, 0.3] };
const JOINTS = { hind_shin_l: HOCK, hind_shin_r: HOCK };
// radians the `crouch` clip turns each hind shin about its x from rest
const CROUCH = -0.6;

const index = new Map(BONES.map((b, i) => [b[0], i]));
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const mul = (a, k) => [a[0] * k, a[1] * k, a[2] * k];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = (a) => mul(a, 1 / Math.hypot(...a));

// a bone's far end: its tip, else its heaviest-looking child (the first)
function tail(i) {
    const b = BONES[i];
    if (b[4]) return b[4];
    const child = BONES.find((c) => c[1] === b[0]);
    return child[2];
}

function build(widen) {
    const pos = [], nrm = [], joints = [], weights = [], idx = [];
    BONES.forEach((b, i) => {
        const a = b[2], e = tail(i), w = b[3] * widen;
        const along = norm(sub(e, a));
        const ref = Math.abs(along[1]) > 0.9 ? [1, 0, 0] : [0, 1, 0];
        const u = norm(cross(along, ref)), v = cross(u, along);
        // the box's eight corners, from head to tail
        const corner = (t, su, sv) => add(add(t ? e : a, mul(u, su * w)), mul(v, sv * w));
        const faces = [
            [[0, -1, -1], [0, 1, -1], [0, 1, 1], [0, -1, 1], mul(along, -1)],
            [[1, -1, -1], [1, -1, 1], [1, 1, 1], [1, 1, -1], along],
            [[0, 1, -1], [1, 1, -1], [1, 1, 1], [0, 1, 1], u],
            [[0, -1, -1], [0, -1, 1], [1, -1, 1], [1, -1, -1], mul(u, -1)],
            [[0, -1, 1], [0, 1, 1], [1, 1, 1], [1, -1, 1], v],
            [[0, -1, -1], [1, -1, -1], [1, 1, -1], [0, 1, -1], mul(v, -1)],
        ];
        for (const f of faces) {
            const base = pos.length;
            for (let k = 0; k < 4; k++) {
                pos.push(corner(...f[k]));
                nrm.push(f[4]);
                joints.push([i, 0, 0, 0]);
                weights.push([1, 0, 0, 0]);
            }
            idx.push(base, base + 1, base + 2, base, base + 2, base + 3);
        }
    });

    const chunks = [];
    let offset = 0;
    const views = [], accessors = [];
    function view(buf, target) {
        while (offset % 4) { chunks.push(Buffer.alloc(1)); offset++; }
        views.push({ buffer: 0, byteOffset: offset, byteLength: buf.length, ...(target ? { target } : {}) });
        chunks.push(buf);
        offset += buf.length;
        return views.length - 1;
    }
    function floats(list, type, target, extra = {}) {
        const flat = list.flat();
        const buf = Buffer.alloc(flat.length * 4);
        flat.forEach((x, k) => buf.writeFloatLE(x, k * 4));
        accessors.push({ bufferView: view(buf, target), componentType: 5126, count: list.length, type, ...extra });
        return accessors.length - 1;
    }
    function shorts(list, type, target) {
        const flat = list.flat();
        const buf = Buffer.alloc(flat.length * 2);
        flat.forEach((x, k) => buf.writeUInt16LE(x, k * 2));
        accessors.push({ bufferView: view(buf, target), componentType: 5123, count: list.length, type });
        return accessors.length - 1;
    }
    const lo = [0, 1, 2].map((k) => Math.min(...pos.map((p) => p[k])));
    const hi = [0, 1, 2].map((k) => Math.max(...pos.map((p) => p[k])));
    const P = floats(pos, "VEC3", 34962, { min: lo, max: hi });
    const N = floats(nrm, "VEC3", 34962);
    const J = shorts(joints, "VEC4", 34962);
    const W = floats(weights, "VEC4", 34962);
    const I = shorts(idx.map((x) => [x]), "SCALAR", 34963);
    // each joint's inverse bind matrix: its place negated (column-major)
    const IBM = floats(BONES.map((b) => [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -b[2][0], -b[2][1], -b[2][2], 1]), "MAT4");
    // the clip: every bone at rest over a second
    const T = floats([[0], [1]], "SCALAR", undefined, { min: [0], max: [1] });
    const R = floats([[0, 0, 0, 1], [0, 0, 0, 1]], "VEC4");
    // the crouch: each hind shin turned CROUCH about its x, every other bone at rest
    const half = CROUCH / 2;
    const C = floats([[Math.sin(half), 0, 0, Math.cos(half)], [Math.sin(half), 0, 0, Math.cos(half)]], "VEC4");
    const clip = (name, turned) => ({
        name,
        samplers: BONES.map((b) => ({ input: T, output: turned(b[0]) ? C : R, interpolation: "LINEAR" })),
        channels: BONES.map((_, k) => ({ sampler: k, target: { node: k, path: "rotation" } })),
    });

    const nodes = BONES.map((b) => {
        const up = b[1] === null ? [0, 0, 0] : BONES[index.get(b[1])][2];
        const children = BONES.map((c, k) => (c[1] === b[0] ? k : -1)).filter((k) => k >= 0);
        return { name: b[0], translation: sub(b[2], up), ...(children.length ? { children } : {}),
            ...(JOINTS[b[0]] ? { extras: { "avatar/ragdoll/joint": JOINTS[b[0]] } } : {}) };
    });
    const MESH = nodes.length;
    nodes.push({ name: "Body", mesh: 0, skin: 0 });
    nodes.push({ name: "Quadruped", children: [0, MESH] });

    const buffer = Buffer.concat(chunks);
    return {
        asset: { version: "2.0", generator: "avatar make_quadruped.js" + (widen !== 1 ? " wide" : "") },
        scene: 0,
        scenes: [{ name: "Scene", nodes: [nodes.length - 1] }],
        nodes,
        meshes: [{ name: "Body", primitives: [{ attributes: { POSITION: P, NORMAL: N, JOINTS_0: J, WEIGHTS_0: W }, indices: I, material: 0 }] }],
        materials: [{ name: "Fur", pbrMetallicRoughness: { baseColorFactor: [0.6, 0.45, 0.3, 1], metallicFactor: 0, roughnessFactor: 0.9 } }],
        skins: [{ name: "Skeleton", inverseBindMatrices: IBM, joints: BONES.map((_, k) => k), skeleton: 0 }],
        animations: [clip("idle", () => false), clip("crouch", (name) => JOINTS[name] !== undefined)],
        buffers: [{ byteLength: buffer.length, uri: "data:application/octet-stream;base64," + buffer.toString("base64") }],
        bufferViews: views,
        accessors,
    };
}

for (const [file, widen] of [["quadruped.gltf", 1], ["quadruped_wide.gltf", 2]]) {
    fs.writeFileSync(path.join(__dirname, file), JSON.stringify(build(widen)));
    console.log("wrote", file);
}
