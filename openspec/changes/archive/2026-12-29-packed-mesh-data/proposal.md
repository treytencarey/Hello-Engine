Implements hello-plans:packed-mesh-data

## Why

`lod/auto` copies a heavy mesh's data into Lua and its levels back out, a table per vertex. Each copy is one engine call the mod can't split: 9 to 26 ms for a 123,540-vertex mesh on the Backrooms prologue (measured 2026-12-29). Counting a mesh's triangles copies every index. An engine build in which mesh attributes and indices cross as packed strings makes each copy a copy of bytes, and lets the mod parse and build the data a slice each budget unit. `avatar/ragdoll` reads skinned meshes through `get_mut`, which marks each mesh changed. If the engine's `get` reads meshes in place, ragdoll reads through it.

## What Changes

- `lod/auto` reads each attribute and the indices as packed strings and unpacks a slice each unit (`string.unpack`). It builds each level's attributes and indices a slice each unit (`string.pack`), and counts triangles from the length of the index string.
- `avatar/ragdoll` unpacks a skinned mesh's positions, joint indices and weights, read through `get`, which no longer marks the mesh changed.
- `animation/clip` reads a clip's length as `asset:duration()`: that build's `get` reads an animation clip in place too.
- The suites and manifests of `lod/auto` and `avatar/ragdoll`.

Needs the engine build from the master's first part. The old table answers stop with that build, so this change goes in with it.

## Capabilities

### New Capabilities

None here: the contract is the master's `lua-mesh-building` delta, restated in the manifests.

### Modified Capabilities

None.

## Impact

- `Hello-Library/assets/modules/lod/auto/`: `client/init.lua`, `agent-docs/manifest.md`, `tests/test_lod_auto.lua`, `tests/test_lod_auto_large.lua`.
- `Hello-Library/assets/modules/avatar/ragdoll/`: `client/init.lua`, `agent-docs/manifest.md`, `tests/`.
- `Hello-Library/assets/modules/animation/clip/shared/init.lua`, one line.
