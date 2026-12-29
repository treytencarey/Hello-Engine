Implements hello-plans:distance-detail

## Why

Two things look wrong or cost too much at a distance. A detailed texture loaded from a PNG or JPG has no smaller versions of itself, so far floors and walls shimmer. And nothing in the library draws a simpler mesh when an object is far away: `lod` reports a distance for mods that do less work, and swaps no meshes.

## What Changes

- **A new mod, `texture/mipmaps`** (name awaiting the owner). `texture/mipmaps = { anisotropy }`, carried once in a world, makes the missing mip levels of every texture in it, a little each frame, largest surfaces first, and turns on anisotropic filtering. No object needs a mark.
- **A new mod, `lod/range`.** `lod/range = { near, far, fade }` on an object draws its meshes only for cameras between `near` and `far` metres away, fading over `fade` metres at each end. It writes Bevy's `VisibilityRange`, so the test is per camera and costs no Lua per frame. A level-of-detail set is several objects at the same origin, each with its own range. A small prop can simply vanish past `far`.
- **A new mod, `lod/auto`.** `lod/auto = { min_triangles, fade }`, carried once in a world, makes up to three simpler versions of every heavy mesh in it, a little each frame, and shows each from where the difference can't be seen. No object needs a mark. `lod/range` is the override, for levels made by hand.
- In Blender `lod/range` is a custom property on the object. `texture/mipmaps` and `lod/auto` need nothing in Blender.
- `lod` and its users don't change.

Each needs an engine build: `texture/mipmaps` one in which Lua reads and writes an image's fields, `lod/range` one in which Lua can set `VisibilityRange`, `lod/auto` that and one in which Lua can make a `Mesh`.

## Capabilities

### New Capabilities

None here: the contracts are the master's `texture-mipmaps` and `mesh-lod` specs, restated in the manifests.

### Modified Capabilities

None.

## Impact

- `Hello-Library/assets/modules/texture/mipmaps/` `Hello-Library/assets/modules/lod/range/` and `Hello-Library/assets/modules/lod/auto/`: each `client/init.lua`, `agent-docs/manifest.md`, `tests/` with a fixture.
- `Hello-Library/assets/modules/lod/agent-docs/manifest.md`: a line pointing to `lod/range` and `lod/auto`.
- `Hello-Library/assets/modules/collider/mesh/`, `collider/bb/`: they skip a mesh drawn only from afar (its `VisibilityRange` starting past 0), as every level `lod/auto` spawns is.
