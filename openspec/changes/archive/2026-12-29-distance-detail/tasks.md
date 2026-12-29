`texture/mipmaps` and `lod/range` are independent; `lod/auto` comes after `lod/range`. Each needs its engine build; check first with a headless one-line script.

## 1. `texture/mipmaps`

- [x] 1.1 The owner's answer on the name and the field.
- [x] 1.2 The design's open point settled by measuring, and written into it.
- [x] 1.3 `Hello-Library/assets/modules/texture/mipmaps/client/init.lua`, with `defaults` for `anisotropy`, on the engine build with hello-plans:handle-fields. Its filter, `client/filter.lua`, is tested by `tests/test_filter.lua`; `tests/test_texture_mipmaps_server.lua` shows a server makes no levels.
- [x] 1.4 `texture/mipmaps/tests/test_texture_mipmaps.lua`, headless, on a glTF fixture with small PNGs: level count and byte length; a black and white checkerboard averaging to the right grey in colour and in data textures; a shared texture done once; nothing marked on any object (dropped in 4.1: a suite can't list an entity's components, so the case could not fail); the larger surface's texture done first; a mesh that lands later covered; a texture of one pixel and one that is not square; a compressed, a multi-level and a render target image untouched; a hot reload in the middle. Prints pixels a millisecond and the longest frame.
- [x] 1.5 `texture/mipmaps/tests/test_texture_mipmaps_visible.lua`, windowed: a fine checkerboard on a far floor has less contrast than without the mod, and a portal view or screen in the same world keeps moving.
- [x] 1.6 `texture/mipmaps/agent-docs/manifest.md`: the component, the systems, how a game turns it on, the cost of one surface and of a whole map.

## 2. `lod/range`

- [x] 2.1 `Hello-Library/assets/modules/lod/range/client/init.lua`: the systems in the design, with `defaults` for `near` and `fade`.
- [x] 2.2 `lod/range/tests/fixtures/`: a glTF with a two-level prop, one object of two materials, and one object inside another, with the properties in its extras.
- [x] 2.3 `lod/range/tests/test_lod_range.lua`, headless: the range on every material's mesh; an inner object keeps its own; changed and removed; a mesh landing after the component; a bad value reported and left drawn; a hot reload leaves one range on each mesh.
- [x] 2.4 `lod/range/tests/test_lod_range_visible.lua`, windowed: two cameras at 2 m and 30 m draw different levels of one prop in the same frame.
- [x] 2.5 `lod/range/agent-docs/manifest.md`: the component, the systems, a two-level example, the Blender steps (apply the Decimate modifier, same origin, siblings, one collider), what `fade` is for in a headset. `lod/agent-docs/manifest.md`: one line to `lod/range` (taken out in 4.1: a parent mod never names its child mods).

## 3. `lod/auto`

- [x] 3.1 The design's open point, as 1.2 settled it, measured on a 45,000 triangle mesh.
- [x] 3.2 `Hello-Library/assets/modules/lod/auto/client/simplify.lua`: the simplifier, a plain function with no engine calls.
- [x] 3.3 `lod/auto/tests/test_simplify.lua`, headless: a flat grid collapses with no error; a cube with hard edges and a texture seam keeps both; an open border stays; two halves that share a border still meet at every level; no triangle turned over; the reported error is never less than the measured one. Prints triangles a millisecond.
- [x] 3.4 `Hello-Library/assets/modules/lod/auto/client/init.lua`: the systems in the design, with `defaults` for `min_triangles` and `fade`.
- [x] 3.5 `collider/mesh`, `collider/bb` and `lod/range` leave out `lod/auto/level`; their manifests say so. (4.1: `lod/range` no longer does, as `lod/auto` takes its levels off a mesh given a range of another's; the colliders leave out a mesh drawn only from afar instead, `VisibilityRange` starting past 0, tested by `collider/tests` B7 and M6; a range written after the build builds the carrier again when it changes which meshes have a shape, B8 and M7.)
- [x] 3.6 `lod/auto/tests/test_lod_auto.lua`, headless, on glTF fixtures: nothing marked on any object; levels made once for copies and for one that lands late; a light mesh, a skinned one and one under `lod/range` untouched; a collider built after the levels is the original's, and a mesh ray cast answers the original; a changed mesh, a changed material, removal and a hot reload in the middle each leave one right set. Prints the longest frame.
- [x] 3.7 `lod/auto/tests/test_lod_auto_visible.lua`, windowed: two cameras near and far draw different levels of one prop in the same frame; pictures with and without the mod at each switch distance differ by little; shadows with two cameras.
- [x] 3.8 `lod/auto/agent-docs/manifest.md`: the component, the systems, how a game turns it on, what it leaves alone, its cost, `lod/range` as the override. `lod/agent-docs/manifest.md`: one line to it (taken out in 4.1, as for 2.5).

## 4. Audit

- [x] 4.1 The mod audit (`agent-docs/mod-audit.md`) on all three, its findings fixed. Two exceptions added to `agent-docs/mod-standard.md`, approved by the owner on 2026-12-29: a mod that draws what is already there differently may put an engine draw component and marked children on entities that never declared it, and take them back (`lod/auto`); a loop over every vertex or triangle writes its arithmetic on numbers (`lod/auto/client/simplify.lua`).

Acceptance: every scenario of the contracts passes, each with a mutation that turns it red, and no Lua errors. Validate with the engine repository's `scripts/run-lua-module-tests.ps1 -NoBuild -Exe <the engine build> -LibraryRoot <this checkout's Hello-Library> -Filter 'texture.mipmaps|modules.lod'`.
