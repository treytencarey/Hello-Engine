# Export a skinned Blender character to GLB and verify it in Hello

Use for an animated player, NPC or VR avatar. Obtain an approved source scene, intended runtime skeleton, expected clips and moving facial shapes, material references, world units and the target project's asset path. Preserve the editable rig. Run export and re-import jobs in isolated copies.

## UVs, textures and stylized materials

Mark seams in low-visibility areas. Inspect a checker at mouth corners, fingers, shoulders and folds. Check the whole atlas for accidental overlaps, including between separate objects. Allow dilation and mip padding. Match bake and delivery triangulation. Isolate bake pairs if a nearby sleeve or strand contaminates normals.

Start with supported Principled inputs. Use sRGB for color and non-color reads for masks and tangent normals. Verify roughness in green and metallic in blue if packed, and verify how occlusion is connected. Inspect alpha, double-sided materials and hair sorting. Use painted color separation and controlled normals for an anime look. Blender toon graphs and drivers need an explicit destination solution. Confirm any custom shader path in the target Hello build before depending on it.

## Prepare the export copy

- Check meter scale, floor, orientation, bind pose, action ownership, material slots and all intended mesh/armature objects. Exclude helper rigs, high sources and hidden alternatives. Ensure the selected hierarchy includes all required joints.
- Resolve construction modifiers before authoring final shape keys. For Blender 5.2, keep Apply Modifiers off on morph meshes (`export_apply=False`). Enabling shape export cannot recover keys discarded by evaluation. Test normals and tangents when shapes change.
- Bake the required transforms and shape animation. Decide explicitly how actions or NLA tracks are grouped. Compare the output inventory to the expected list. Inspect whether body and facial actions that should play together reached the same clip.
- Start with plain GLB, Y up, skins, morphs, animations and embedded textures. Preserve relevant metadata in a reviewed sidecar or explicitly enabled extras. Avoid exporting unrelated custom properties. Test optional compression separately.

## Read actual clip indices and morph names

Use this standard-library reader on a local GLB from the Blender exporter. It reads the first JSON chunk. It lists named targets from Blender's mesh extras when present. It checks requested names, clip uniqueness and target counts. Use a full validator for binary accessors, joint data and format conformance.

```python
import json
import struct
from pathlib import Path

def glb_inventory(path, clips=(), shapes=()):
    path = Path(path)
    with path.open("rb") as f:
        magic, ver, size, n, tag = struct.unpack("<4sIII4s", f.read(20))
        if (magic, ver, tag) != (b"glTF", 2, b"JSON"):
            raise ValueError("Expected a glTF 2 binary with JSON first")
        if size != path.stat().st_size or n > size-20:
            raise ValueError("Bad GLB length")
        doc = json.loads(f.read(n))
    indices = {}
    for i, a in enumerate(doc.get("animations", [])):
        name = a.get("name", "")
        if not name or name in indices:
            raise ValueError(f"Missing or duplicate clip name: {name!r}")
        indices[name] = i
    meshes = doc.get("meshes", [])
    targets = {}
    for i, mesh in enumerate(meshes):
        names = mesh.get("extras", {}).get("targetNames", [])
        counts = {len(p.get("targets", [])) for p in mesh["primitives"]}
        if len(counts) != 1 or (names and counts != {len(names)}):
            raise ValueError(f"Inconsistent morph count on mesh {i}")
        targets[i] = {"names": names, "count": counts.pop()}
    missing = set(clips).difference(indices)
    absent = set(shapes).difference(*(m["names"] for m in targets.values()))
    if missing or absent:
        raise ValueError(f"Missing clips {sorted(missing)}, shapes {sorted(absent)}")
    return dict(meshes=len(meshes), skins=len(doc.get("skins", [])),
                scenes=len(doc.get("scenes", [])), clips=indices, targets=targets)
```

Call `glb_inventory(path, ["Idle","Walk"], ["blink_L"])` with your actual requirements. Check that the intended scene, meshes and skins exist. Verify shape ownership per mesh and actual deltas after import. An unnamed target needs an explicit verified mapping or repaired export. Never silently substitute index zero.

## Verify independently

Run the [Khronos glTF Validator](https://github.com/KhronosGroup/glTF-Validator) locally and retain its report. Resolve errors and classify warnings. Reopen the GLB in a fresh Blender process. Compare bounds, materials, UVs, joint order and bind transforms, weight distribution, clip duration and animated shapes. Sample contacts, joint extremes, blink and jaw poses. UV seams can duplicate vertices on export, so compare evaluated surfaces before assuming matching vertex indices.

## Connect the asset to Hello mods

Use the checkout's repo and branch for every Hello MCP call. Call `get_standard` first. Find existing mods and read `animation`, `animation/clip` and `animation/bounds` with `get_mod`. Resolve dependencies before combining mods. Record cycles or missing entries and compare with the actual world. Keep ownership and configuration with the appropriate mod. Update and audit any changed mod's manifest.

For a single file at `modules/<owner>/assets/Actor.glb`, a candidate `animation.model` prefix is `modules/<owner>/assets/Actor`. Set the scene suffix to `.glb#Scene0` if that scene contains the body. For each state derive the suffix `.glb#Animation<N>` from the exported clip index. For example, Walk at index 2 maps to `.glb#Animation2`. Replace default suffixes that assume separate files. Direct `animation/clip` users can also check scene-local named playback. Verify the current manifest and inspect the actual running model.

## Test real gameplay

- Check idle, walk/run speeds, transitions, jump, fall, crouch trigger, foot travel, shadows and screen-edge culling. Confirm remote clients see the same motion where relevant.
- For first person inspect head clipping, arm reach and local versus remote visibility. Read `hide_head` and `avatar/rig` before changing the mesh. For third person check facing and camera obstruction. For NPCs test seated hip placement, gaze and speech up close.
- Check discovered rig roles, finger curls and optional VR calibration. Test live facial input independently of a baked expression clip. Verify actual game materials before promising lighting bands, dynamic outlines or face masks.

Record validator, re-import and Hello results separately. Mark unavailable tests as pending. See the [Blender glTF manual](https://docs.blender.org/manual/en/5.2/addons/scene_gltf2.html) and `agent-docs/workflows/characters/create-humanoid.md`.
