---
depends_on: []
conflicts_with: []
exposes: [lod/auto, lod/auto/level]
keywords: [lod, level of detail, mesh simplification, decimate, draw distance, visibility range, performance, triangles]
---

# lod/auto

Makes up to three simpler versions of every heavy mesh in the world, a little each frame, and draws each one only from where its difference from the original is smaller than a pixel, cross-fading between them, for each camera separately. One carrier anywhere in the world turns it on; no object, mesh or Blender file needs a mark. For levels made by hand, `lod/range` is the override.

Client half only (`client/init.lua`): what is solid or synced does not change, and a server, which has no renderer, makes no levels. Declares no `core/net/sync`.

## Components

- `lod/auto = { min_triangles, fade, pixel, merge, fractions }`, on one entity of the world (a game adds it where it boots; a world carries it once, and with more than one, any one's values may be used).
  - `min_triangles`: a mesh with fewer triangles is left as it is. Default 500.
  - `fade`: metres each switch cross-fades over. Default 1.
  - `pixel`: metres a pixel spans one metre from the camera; a level is drawn from where its error is smaller than one. Default 0.001, about 1080p and a 60 degree view; a headset or another resolution sets its own.
  - `merge`: a level drawn over less than this share of its own distance is skipped, the one before it staying until the next, so two switches that nearly meet become one. Default 1.25.
  - `fractions`: the share of the original's triangles each level aims for, finest first. Default `{ 0.5, 0.25, 0.1 }`.
- `lod/auto/level = { index }`: marks a level, a child of the original's mesh entity, with no transform of its own, the level's `Mesh3d`, the original's `MeshMaterial3d<StandardMaterial>`, the original's `Aabb` and a `VisibilityRange`. `index` is the level's place in `fractions`: with the defaults 1, 2 or 3, a half, a quarter or a tenth of the triangles.
- Writes Bevy's `VisibilityRange` on each original: drawn from 0 m to where its first level begins. Each level begins where the one before ends; the last never ends. Nothing else of the mod's goes on an original or on any object.
- Lua resource `lod/auto/work`: the mesh in hand, with the entities of its copies and its attributes kept flat (a few lists of numbers, not a table for each vertex); a look under way, each mesh asset's copies by entity; what is known of each mesh asset (done, its triangle count, refused); where the range it gave each original ends, by entity; and how many mesh assets it has given levels and left with none since it started, with the counts its last done line printed. Plain data but for entity ids, mesh handles and, while a level is built, its `Mesh`. It survives a hot reload.

## Systems

| Schedule | Set | Purpose |
|---|---|---|
| First (client) | `lod/auto/start` | On the first `lod/auto` added, the resource, which asks for a look over the world |
| Update (client) | `lod/auto/watch` | Edges: a `Mesh3d` added or switched to another mesh; a mesh asset changed, which makes its levels again; an original's material changed, which its levels follow; a `VisibilityRange` of another's arriving on an original with levels (`lod/range` writes one), which takes them and keeps that range; a `VisibilityRange` removed, which lets the mod in again |
| Update (client) | `lod/auto/work` | The work in hand, paced by `LuaFrameBudget`: a look over the world, one pass over the meshes, then walked a mesh asset at a time: copies of a finished mesh get its levels, a mesh not yet counted has its triangles counted from its index string's length; then the heaviest mesh waiting (triangles times copies) is read through `get`, an attribute's packed string a run, each unpacked into a flat list a slice a unit, simplified, and its levels packed a slice a unit and inserted an attribute a run, then their indices, and given to every copy. It runs only while there is a mesh in hand, a look under way or one due, and a carrier |
| Last (client) | `lod/auto/fresh_slots` | In a frame where any `VisibilityRange` was added, changed or removed, anywhere, the `ViewVisibility` of every mesh with a range is marked changed, its value kept, so Bevy takes each into the renderer again with its range's new slot (see Notes, Fresh slots) |
| Update (client) | `lod/auto/removed` | `lod/auto` gone with no carrier left: every original loses the range the mod gave it. `mod_registry` takes the levels, marked `lod/auto/level`, and the resource as the mod stops |

## Use

```lua
-- where the game boots, on any entity of the world
commands:spawn({ ["lod/auto"] = {} })
-- or with its own values
commands:spawn({ ["lod/auto"] = { min_triangles = 2000, fade = 2 } })
```

Nothing is needed in Blender. Heavy meshes are drawn in full until their levels are made, and every copy of a mesh, one landing later too, uses the same level meshes.

## What it leaves alone

- A mesh with a `VisibilityRange` of another's, such as the one `lod/range` writes: the artist's own levels win. One arriving on a mesh with levels takes them away; its going lets the mod give them back. The mod names no other mod: its own range is one it wrote, its resource keeping where each ends, by mesh entity. A mesh landed this frame waits for the next look, so a range another mod writes on it as it lands is there first.
- The carrier's values are read as levels are made: a change applies to meshes made after it.
- A mesh with a `VisibilityRange` another mod wrote.
- A skinned mesh, one with morph targets, anything but a triangle list, a mesh with no data on the CPU, and a material other than a `StandardMaterial`.
- A mesh of fewer than `min_triangles` triangles.
- A mesh whose collapsing stops short of half its triangles: one torn into islands with most of its edges open, as each open border moves only along itself.

A mesh read and left with no levels is named once in the log, with the reason: `[lod/auto] <asset>: no levels (<reason>)`. The reasons are: not a triangle list, no positions, fewer than one triangle, collapsing stopped at N of M triangles short of half, an attribute in a format with no numbers to unpack (`<attribute> as <format>`), and no CPU copy of the mesh.

## How a level is made and where it is drawn

- **The simplifier** (`client/simplify.lua`, plain functions on plain data, taking positions and looks as lists of tables or flat lists of numbers) collapses the edge that changes the shape least, over and over (quadric error), to a half, a quarter and a tenth of the triangles. A corner moves onto a neighbouring corner, each of its vertices onto the neighbour's vertex on the same side of a seam, so a level reuses the original's own vertices and attributes (positions, normals, texture coordinates, tangents, colours), and nothing is interpolated: textures stay in place.
- **Hard edges stay hard, flat shading too.** A vertex's look is its texture coordinates and colour; two vertices at one place of one look differ only in normal, a hard edge. The triangles a corner shares with its neighbour pair each of its looks with the neighbour's vertex on that side; a vertex with no partner, on a hard edge, becomes a new vertex of the level: that vertex's position, texture coordinates and colour, and its own normal and tangent. A flat-shaded mesh, every triangle with its own three vertices, is simplified this way, each triangle keeping its face's shade, and a texture seam slides along itself. A look with no vertex on the neighbour, or one meeting two looks there, refuses the collapse, so a seam is never crossed or torn. An open border moves only along itself, so a glTF object of several materials, one mesh each, never opens a gap between them. A collapse that would turn a triangle more than 60 degrees, or lay it on another, is refused.
- **Its error is measured**: the largest distance from an original corner to the level. It is 0 on a flat surface.
- **The switch distance** is the largest error so far, in metres at the copy's world scale, over the size of a pixel seen at one metre (0.001 m, 1080p at a 60 degree view). A copy at scale 2 switches twice as far. A level drawn over less than a quarter of its own distance is skipped, so two switches that nearly meet become one; a flat mesh, all of whose levels are exact, gets only the coarsest, from 0 m.
- **The distance is to the mesh's origin** (`use_aabb = false`), as in `lod/range`.

## Freed

Level meshes are held by the level entities alone, which are children of the copies. When the last copy of a mesh goes, its levels go with it and Bevy frees the level meshes. A copy landing while another copy has levels takes that copy's level meshes, with no work. A copy landing after every copy has gone gets its levels made again: a mesh file loaded again after all its handles dropped is a new asset to Bevy anyway. A game that streams tiles should keep repeated pieces in one file that stays loaded, so their copies share one mesh and its levels stay.

## Cost

Measured on the engine build with packed mesh data (hello-rust2 `70d5be04`, `iter` profile), headless:

- **Making levels**: about 18 triangles a millisecond of Lua, so a 45,000 triangle mesh is about 2.5 s of work, spread over frames within the system's share of the frame budget. Collapsing makes no garbage, as every garbage collection walks the large state of the mesh in hand.
- **Mesh data crosses packed**: an attribute or the indices is a string of its numbers, little-endian (`{ Float32x3 = s }`, `{ U32 = s }`). The engine copying one in or out of Lua is a copy of bytes, the units that can't be split: for 123,540 vertices, 0.26 ms to read positions and 0.30 ms to insert them, 0.08 and 0.06 ms for as many indices, each in a run of its own. Unpacking a read string into a flat list, and packing a level's (four vertices a `string.pack` call, or twelve indices), goes 32,768 vertices or triangles a unit, a few ms. A mesh's triangle count is its index string's length, so counting copies nothing.
- **Each frame:** while it works, the work system takes what is left of the frame's Lua budget, and one unit when nothing is left: the engine answers a run's first `over_budget()` false whatever the time, so the system spends that answer before its loop. A look is one pass over the meshes, which leaves out their bounds and transforms (on the prologue's 965 meshes, a query reading every `GlobalTransform` was 20 to 35 ms), then walked a mesh asset at a time; a copy's transform is read only as it is given levels. The engine is asked for a mesh's levels only when it has children.
- **Garbage:** a string read from the engine is one object; the mod unpacks it into a flat list and drops it, so a mesh in hand is a few lists of numbers, and a level's attribute is a string for each unit joined once. Kept as a table for each vertex, as the engine once gave them, the heaviest mesh's attributes were about 600,000 tables, which every major collection walked: with `texture/mipmaps` at work beside it, frames of 100 to 400 ms.
- **Memory**: a level's mesh lives in the render world only (`RenderAssetUsages::RENDER_WORLD`), up to 85% of the original's triangles again across three levels; one entity for each level of each copy.
- **Reading a mesh marks nothing**: the engine's `get` reads it in place, so Bevy uploads nothing again and no change edge follows a read.

## Notes

- **Done line.** Whenever a look ends with nothing left to make and nothing landed meanwhile, and it has made or refused a mesh since its last line, the mod prints one line, the counts since it started: `[lod/auto] done: 99 meshes given levels, 15 left with none`. A map that lands more later gets a new line once that is done too. It is how a run shows the mod worked, as levels are meant not to be seen; each mesh left with none is also named once as it is refused.
- **Levels are for drawing only.** Their meshes leave the main world once uploaded, so Bevy's mesh ray cast never answers a level, and `collider/mesh` and `collider/bb` leave out a mesh drawn only from afar, as each level is: a collider and a ray's answer are the original's.
- **A faceted look changes some.** Simplifying a flat-shaded mesh leaves fewer facets, each with its own shade: on the windowed suite's rock, 5% and 11% of its own pixels differ at its two switch distances, along the line between its lit and shadowed sides (a smooth ball: 0.2 to 1.5%), though under 0.02% of the window.
- **Shadows** with two cameras: measured with a point light, the near camera's picture is the same with the far camera on, even with levels offset 5 cm from their originals, so two levels leave no dark spots. The windowed suite prints it.
- **A hot reload** takes the levels, as the mod's files spawned them, and its new systems see every mesh as new: every mesh is made again, the mesh in hand too. Each unit of work is safe to repeat.
- **Fresh slots.** Bevy 0.17.3 keeps the ranges in a table on the GPU and gives every range a new slot whenever any range is added, changed or removed (`extract_visibility_ranges`), but hands a mesh its slot only when one of the mesh's own components changes (`extract_meshes_for_gpu_building`). A mesh that stood still meanwhile keeps a stale slot, and the shader fades it by another mesh's range, often culling it, while `ViewVisibility` still counts it seen. In Level 0, where the mod gives levels over minutes while rooms come and go, stools, desks and bins far off vanished. So `lod/auto/fresh_slots` marks every ranged mesh's `ViewVisibility` changed in such a frame: `ViewVisibility`, not the range, as only Bevy's renderer watches it change, while `collider/mesh` and `collider/bb` watch ranges and would build again a carrier whose primitive has no shape. It covers `lod/range`'s ranges too, while `lod/auto` runs; a world with `lod/range` alone is open to the same fault. A fix in Bevy, taking every ranged mesh again when the table is rebuilt, would make this system unneeded.
- **Levels are never synced or saved**: they are entities the client spawns.
- Reuse: it knows meshes, materials and distances only.

## Tests

- `lod/auto/tests/test_simplify.lua` (headless): the simplifier on its own: a flat grid with no error; a cube's hard edges and texture seam kept; an open border kept; two halves that share a border meet at every level; no triangle turned over; the reported error never less than the measured one; a level keeps only the vertices it uses; a 45,000 triangle mesh reaches every level, in calls of 500 units of which none is long; seams on a curved surface, a seam line, a seam that stops; a closed mesh stays closed; quality as measured; switch distances never shrink, and two that nearly meet become one; flat shading: a cube collapses exactly and every corner keeps a normal of its own face, a cube textured face by face reaches every level and keeps each triangle on one face, a texture seam on a flat sheet is never crossed even at 2%, a seam that stops keeps its sides flat shaded too, and a flat-shaded ball gets the levels the smooth one gets and none without its looks.
- `lod/auto/tests/test_lod_auto.lua` (headless), on `tests/fixtures/zz_lod_auto.gltf` and meshes made in Lua: A1 every copy gets levels in order, with the original's bounds, and nothing is marked on any object, and each level of the props has every attribute for every vertex its triangles name; A2 every copy uses the same level meshes, and a copy at scale 2 switches twice as far; A3 a copy landing later gets the same level meshes; A4 a light, a skinned and a morph mesh and one under `lod/range` are left alone, `lod/range` arriving takes the levels and leaving gives them back, and a copy under `lod/range` from its spawn gets levels once it goes; A5 `collider/mesh` and `collider/bb` built after the levels are the original's; A6 a changed material is followed; A7 a changed mesh asset makes its levels again; A8 a mesh being made is drawn in full over many frames, and a hot reload meanwhile leaves one set on each copy; A9 the last copy gone takes the levels, and a copy landing afterwards gets them made again; A10 removal takes every level and range but the artist's, and back with a pixel twice the size every switch is half as far; A11 a flat grid gets one level; A12 a grid under `min_triangles`, a line list and a mesh with another's range are left alone, and a range another mod writes in the frame a copy of a finished mesh lands is kept, while a grid of 800 triangles on 16-bit indices, counted from its index string, gets levels; A13 a copy switched to another mesh gets that mesh's levels, made again as its copies had gone; A14 a light mesh made heavy gets levels, and a mesh changed while in hand gets levels of its new shape; A15 no frame of the mod's own is long (under 200 ms; prints the longest); A16 a flat-shaded box gets levels whose every corner has the normal of its own face, and one textured face by face keeps each triangle on one face's texture; no level has a triangle of no area, and each of its attributes has a value for every vertex.
- `lod/auto/tests/test_lod_auto_large.lua` (headless), on a large world made in Lua (840 boxes of their own, 36 copies of 12 bumpy balls of 1,900 to 5,500 triangles with normals and texture coordinates, all with transforms and bounds; 180 materials over 120 textures): A17 every heavy copy gets levels, and the mod's systems, timed by the engine's diagnostic rows `lua/lod/auto/watch` and `lua/lod/auto/work`, stay under 33 ms in every frame and under 8 ms a frame on average while it works; A18 the same with `texture/mipmaps` turned on as a second batch of balls lands, both mods' systems together under 33 ms in every frame and 12 ms on average, every texture and new copy given levels; A19 each mod's done line counts what it did (12 meshes after A17, 24 after A18, none refused; every texture). Prints both (measured with packed mesh data: 17.5 and 16.4 ms longest, 2.0 and 1.5 ms mean; with tables, 15.6 and 17.9 ms, 2.3 and 1.5 ms; before the look's walk and flat attributes, 56 and 131 ms, 14.1 and 22.1 ms).
- `lod/auto/tests/test_lod_auto_visible.lua` (windowed): W1 a near and a far camera draw the original and a level in the same frame; W2 each alone draws only its own; W3 a mesh ray cast answers the original; W4 at each level's distance the picture differs by little from the one without the mod (measured: 0.004 to 0.012% of pixels); W5 both cameras on draw the original and a level, and it prints how much the near camera's picture changes with the far one on (measured: not at all); W6 W4 on a flat-shaded rock (measured: 0.016% and 0.011%), printing the share of the rock's own pixels that differ; W7 six ranges added elsewhere, after one spawned first so their table takes the first slots, leave the rock's coarsest level drawn, the picture the same as before (without `lod/auto/fresh_slots` the rock's share of the window fell from 0.097% to 0.004%), and a quiet second takes no ranged mesh into the renderer again. A screenshot reaches Lua only as the image's debug text; the suite reads its bytes out of it, about a second a picture.
