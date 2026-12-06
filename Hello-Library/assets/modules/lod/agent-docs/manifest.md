---
depends_on: []
conflicts_with: []
exposes: [lod, lod/view]
keywords: [lod, level of detail, distance, culling, visibility, performance, camera]
---

# lod

How near and how seen an entity is from this client, for mods that do less work on what is far or out of view. It gives a distance, not levels: each mod compares it with its own limit, so mods never agree on shared bands. Client only, never synced.

## Components

- `lod = { step }`, on an entity. Added by any mod that wants it, when the entity has none, and left when that mod goes (another may read it), as Bevy leaves a required component. `step`: metres the distance is rounded to; default 1.
- `lod/view = { distance, seen }`, written by this mod only when either changes, so a mod can react to the edge. `distance`: metres from the entity's `GlobalTransform` to the nearest active `Camera3d`, rounded to `step`; 0 with no active camera. `seen`: whether any mesh under the entity had Bevy's `ViewVisibility` last frame; true with no active camera, and when its meshes have no visibility to read (a run with no renderer). It goes with `lod`.

## Systems

| Schedule | Set | What |
|---|---|---|
| Update (client) | `lod/view` | Polls (motion: cameras and entities move every frame). From last frame's propagation and culling, each carrier's distance and seen; `lod/view` written when either changed, landing before PostUpdate |

## Notes

- Users: `vr/avatar` (a body's solve, within its `detail.body`) and `vr/avatar/fingers` (within its `within`).
- A mod's own player is near its camera anyway; a mod that must always work on this client's own entity says so itself.
- Cost (release, headless): about 0.02 ms an entity with no camera, about 0.09 ms with one, most of it the walk to its meshes.
- `tests/test_lod.lua` (headless): no camera reads near and seen; the nearest active camera, rounded, an inactive one not counted; `step`; a move rounding the same writes nothing; one past it writes; taken off, the view goes. The windowed `seen` is shown by `vr/avatar/tests/test_avatar_visible.lua` (a body behind the camera not posed).
