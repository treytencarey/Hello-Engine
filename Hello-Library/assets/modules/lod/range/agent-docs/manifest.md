---
depends_on: []
conflicts_with: []
exposes: [lod/range]
keywords: [lod, level of detail, draw distance, visibility range, fade, cull distance, performance]
---

# lod/range

Draws an object's meshes only for cameras between two distances, fading at each end. Several objects at one origin, each with its own range, make a level-of-detail set; a small prop with only `far` simply vanishes past it. It writes Bevy's `VisibilityRange`, so Bevy tests each mesh against each camera and no Lua runs per frame.

Client half only (`client/init.lua`): what is solid or synced does not change. On a server the component is plain data. Declares no `core/net/sync`.

## Components

- `lod/range = { near, far, fade }`, on the object (in Blender, a custom property of that name; `gltf/mod_registry` puts it on the node).
  - `near`: metres from a camera where it starts to draw. Default 0, which has no fade in.
  - `far`: metres where it stops. Absent, it never stops.
  - `fade`: metres it fades over, from `near` to `near + fade` and from `far` to `far + fade`. Default 1.
- Writes Bevy's `VisibilityRange` on every mesh entity (`Mesh3d`) at or below the object whose nearest `lod/range`, the object itself included, is that object: a glTF object of two materials arrives as two mesh entities, and both get it; an object inside another keeps its own range. `start_margin = near .. near + fade`, `end_margin = far .. far + fade`, `use_aabb = false`, so the distance is to the mesh's origin and the levels of a set, which share it, switch at the same distance. With no `far` the end is 1e9 m.
- Puts no component of its own on the meshes: they are not entities it spawned.

## Systems

| Schedule | Set | Purpose |
|---|---|---|
| Update (client) | `lod/range/apply` | On `lod/range` added, changed or removed (from an object that stays), every mesh at or below the object; on a `Mesh3d` added below a carrier (a scene that lands later, a re-export), that mesh; one landing with no carrier above it is left alone, so a range another wrote stays. Each takes the range of its nearest carrier, written only when it differs, or loses `VisibilityRange` with none. A bad value is reported once with the object's name |

## Use

A prop with two levels, as siblings under one empty, both at the empty's origin:

```lua
local prop = commands:spawn({ Transform = {} }):id()
-- drawn from 0 to 6 m, fading out to 7 m
commands:spawn({ ["lod/range"] = { far = 6 }, Mesh3d = high, ["MeshMaterial3d<StandardMaterial>"] = mat, ChildOf = prop })
-- fading in from 6 to 7 m, drawn to 40 m, fading out to 41 m
commands:spawn({ ["lod/range"] = { near = 6, far = 40 }, Mesh3d = low, ["MeshMaterial3d<StandardMaterial>"] = mat, ChildOf = prop })
```

Past 41 m neither is drawn. A level with `far = 6` and the next with `near = 6` cross-fade between 6 and 7 m.

In Blender:

1. Duplicate the object, add a Decimate modifier to the copy and **apply** it (an unapplied modifier exports the full mesh, or nothing of the reduction).
2. Keep every level's **origin at the same place**: the switch is measured to each mesh's origin, so levels whose origins differ switch at different distances. The mod does not check it.
3. Make the levels **siblings** under one empty, not one inside another: an inner object keeps its own range, but a collider built from the outer one takes every mesh below it.
4. Give each level the custom property `lod/range` as JSON, `{"far": 6}`, `{"near": 6, "far": 40}`.
5. Put **one collider** on the set: `collider/mesh` or `collider/bb` on one level (usually the lowest), or on a separate invisible box. A collider on the empty leaves out the far levels, which start past 0, and builds from the nearest one.

## Notes

- **`fade` in a headset.** Bevy cross-fades the two levels with a dither over `fade` metres instead of swapping them in one frame. A head is never still, so a hard switch at one distance flickers between levels as the player sways across it; the fade turns that into a soft blend. Keep it at 1 m or more for a headset.
- **Bad values** (`far` under `near + fade`, a negative number) are printed once with the object's name, `[lod/range] <name>: ... drawn at every distance`, and its meshes get no range, so they stay drawn. A good value written later gives them their range.
- **Removed** from an object that stays, the mod takes `VisibilityRange` off its meshes, or gives them the range of an object above that has one. A despawned object takes its meshes with it.
- **Shadows**: a light draws what is in range of a camera, so with two cameras two levels of one prop can cast at once.
- **The artist's levels win over `lod/auto`'s**: `lod/auto` makes no levels at or below an object with `lod/range`, and takes away any it made when `lod/range` arrives; `lod/range` names no other mod.
- **Fresh slots are core's.** `core/visibility_range`, in every VM, keeps each mesh with a `VisibilityRange` drawn by its own range when ranges are added, changed or removed elsewhere (Bevy 0.17.3 otherwise fades a still mesh by another's range, often to nothing).
- **Bevy does not pass a range down to children**, which is why it goes on each mesh.
- Reuse: it knows meshes and distances only.

## Tests

- `lod/range/tests/test_lod_range.lua` (headless), on `tests/fixtures/zz_lod_range.gltf`: R1 every material's mesh gets the range, `fade` past `far`; R2 two levels fade into each other between 6 and 7 m, `near = 0` with no fade in; R3 an inner object keeps its own range; R4 a changed range rewrites every mesh; R5 a mesh landing later gets the range, a carrier that is itself a mesh gets it on itself, and a mesh landing with no carrier keeps a range another wrote; R6 a bad or negative value leaves the meshes drawn, and one made good gets its range; R7 a hot reload leaves one range on each mesh, rewriting none; R8 an inner range removed takes the outer one, the outer removed leaves both drawn.
- `lod/range/tests/test_lod_range_visible.lua` (windowed): V1 with cameras at 2 m and 30 m both levels of one prop are drawn in the same frame; V2 the near camera alone draws only the high level; V3 the far camera alone only the low one.
