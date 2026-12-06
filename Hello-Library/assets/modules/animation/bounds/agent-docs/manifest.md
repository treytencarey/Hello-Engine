---
depends_on: [animation]
conflicts_with: []
exposes: [animation/bounds, animation/bounds/rest]
keywords: [culling, aabb, bounds, skinned mesh, frustum]
---

# animation/bounds

A skinned model's boxes, which Bevy culls it by, grown to hold its skeleton in any pose, so a body posed by a clip or by another mod is drawn while any part of it is in view and culled once none is. Client only, never synced: `animation` puts it on each model it spawns.

## Components

- `animation/bounds = {}`: on a model (`animation/model`), on each client.
- `animation/bounds/rest = { center, half_extents }`: on each skinned mesh of the model: the box the loader gave it (the bind pose's). Its `Aabb` is grown from it.

## Systems

| Schedule | Set | What |
|---|---|---|
| Update (client) | `animation/bounds/grow` | On a `SkinnedMesh` added under a model with the carrier, and on the carrier added (this mod loaded or reloaded after the meshes came): each mesh not yet grown gets its `Aabb` grown, through `TransformHelper` reads of its joints, and the loader's box kept in `animation/bounds/rest` |
| First (client) | `animation/bounds/removed` | When the carrier is taken off a model that stays: its meshes get the loader's boxes back, and `animation/bounds/rest` goes |

## Notes

- Bevy culls a mesh by its `Aabb`, which the glTF loader sets once from the bind pose and nothing in Bevy writes again. A clip, or `vr/avatar` posing a body from tracking, takes a skinned mesh's skin out of that box, and the whole body would vanish while a hand was still in view. So each skinned mesh's box is grown, once, to hold its skeleton in any pose: bones keep their lengths, so no joint gets farther from its skeleton's root joint than the longest chain of bones from it, and the skin reaches past the joints by as much as the bind box reaches past the farthest one. The box is the bind box joined with that reach around each root joint (about 1 m for a humanoid), in the mesh's own space, so a node above both the skeleton and the mesh scaled (a calibration) scales it too. A body is culled once no part of that box is in view. Not counted: a clip carrying the hips far from rest without moving the body (a jump keyed in place). A skeleton not all there when its mesh arrives keeps the loader's box, and says so.
- `tests/test_animation_bounds.lua` runs headless on `tests/fixtures/humanoid.gltf` (a copy of `vr/avatar`'s Mixamo test model, two skinned meshes): the grown box holds the loader's, a body bent over with an arm raised leaves the loader's box and stays in the grown one, a scaled armature grows it in the world, a model spawned again is grown, and the carrier taken off gives the meshes back the loader's boxes. `vr/avatar/tests/test_avatar_visible.lua` (windowed) shows a body with only the space over its head in view drawn, and the same body with the loader's box culled.
