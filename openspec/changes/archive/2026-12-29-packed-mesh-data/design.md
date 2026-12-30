## Context

On the engine build this change needs, `mesh:attribute(id)` answers `{ Float32x3 = s }`, where `s` is the numbers little-endian in order, a vertex's three floats in 12 bytes. `mesh:indices()` answers `{ U16 = s }` or `{ U32 = s }`. `insert_attribute` and `insert_indices` take the same form, or tables as before. Reading a string is a copy of its bytes. In the engine's Lua (5.4), parsing 123,540 positions with `string.unpack` takes 18–19 ms in all, and packing them takes 10 ms at four vertices a call.

## Decisions

1. **`lod/auto` reads in two steps.** An attribute's string is read alone in its run, one copy. Then each unit unpacks a slice (32,768 vertices) into the flat lists the simplifier takes (`{ width = k, n = count, … }`). The strings are dropped once unpacked, so no later collection walks a table per vertex.
2. **`lod/auto` builds in slices.** Each unit packs a slice of a level's vertices, four a `string.pack` call, into a list of chunks. One `table.concat` joins them, and the attribute is inserted alone in its run. Indices are packed as `U32` the same way.
3. **A triangle count is the index string's length.** `#s // (name == "U16" and 2 or 4) // 3`, so the look needs no index list.
4. **`avatar/ragdoll` keeps its plan's lists.** It unpacks positions, joints and weights at the boundary into the per-vertex lists its planner already takes, so the planner doesn't change. Its meshes are small.
