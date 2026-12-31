---
depends_on: []
conflicts_with: []
exposes: [texture/mipmaps]
keywords: [texture, mipmaps, mip levels, anisotropic filtering, shimmer, aliasing, moire, distant floor, sampler]
---

# texture/mipmaps

Gives every texture of the standard materials in the world a full chain of mip levels, a little each frame, and samples it with anisotropic filtering, so a distant floor or wall stops shimmering as the camera moves. Every client world has it from the engine, on its world entity, so there is nothing to add; one carrier anywhere in the world turns it on, and no object, material or Blender file needs a mark. A PNG or JPG in a glTF arrives with one level, so without this mod its far side sparkles.

Client half only (`client/init.lua`): a server has no renderer and makes no levels. Declares no `core/net/sync`.

## Components

- `texture/mipmaps = { anisotropy }`, on one entity of the world. The engine puts `{}` on every client world's entity (`core/world_defaults`, with `lod/auto`); a server world, root and a player's library VM get none. A game's own carrier still works, but a world carries it once, and with more than one, any one's value may be used: for a value of its own, a game writes it on the world entity's `texture/mipmaps`, or opts out and spawns its own.
  - `anisotropy`: how many samples the GPU takes along a surface seen at a slant, a whole number from 1 (none) to 16. Default 8. It is read when a texture is finished, so a change applies to the textures finished after it.
- Nothing goes on any object or material: the levels and the sampler are written into the images themselves. Each material using a finished texture is marked changed the frame after, as Bevy draws a material with the texture it was prepared with until the material changes; nothing in it is written.
- Lua resource `texture/mipmaps/work`: the texture in hand (its handle, its pixels and the levels made so far); whether a pick of the next texture is due; what the mod knows of each material on a mesh with bounds, by material asset (its id, the largest surface it covers, and its textures' ids, not their handles, so it keeps no image alive); the mesh entities still to visit; the images the mod found it can't use (forgotten when one changes or goes) and those a pick passes over (levels already, or a kind it leaves alone; forgotten at any event about the image); the texture written last, whose materials are marked the next frame; and how many textures it has given levels and found it can't use since it started, with the counts its last done line printed. Plain data but for entity ids and asset ids. It survives a hot reload, and goes with the last carrier.

## Systems

| Schedule | Set | Purpose |
|---|---|---|
| First (client) | `texture/mipmaps/start` | On the first `texture/mipmaps` added, the resource, which asks for every mesh in the world to be visited |
| Update (client) | `texture/mipmaps/watch` | Edges: a mesh's `Aabb` added (Bevy computes it once the mesh has loaded; a glTF's meshes bring their own) or a mesh given another material, each queued to be visited; a material the mod knows loaded or changed, read again; the carrier changed; and an image added, loaded or changed that the mod could work on. An image changed while it is in hand is taken again |
| Update (client) | `texture/mipmaps/work` | The work in hand, paced by `LuaFrameBudget`: meshes queued are visited 64 at a time (each one's surface, at its world scale, and its material); a pick, from what visits learned, of the texture on the largest surface; its levels made about 4,000 output pixels at a time, joined, then written with its sampler in one go; the next frame, each material using it is marked changed, and the next pick follows. It runs only while there is a texture in hand, a pick due, meshes to visit or materials to mark, and a carrier |

## Use

Nothing to add: every client world has it from the engine, with the default above.

**To opt out**, remove `core/world_defaults` from the world entity in the client half of your `world/boot`:

```lua
app:add_systems(First, { Query[{ added = { "world/boot" } }], Commands }, function(boots, commands)
    for _, e in ipairs(boots:iter()) do commands:entity(e:id()):remove("core/world_defaults") end
end):in_set("world/boot/client")
```

That takes `lod/auto` too. To keep one of the two, opt out and spawn it yourself. **Do it at boot:** a texture the mod has finished keeps its levels and sampler, as they are written into the image itself, so opting out later stops only the textures not yet done.

**A carrier of your own**, after opting out or in a VM the engine gives none (a test, a VM built by hand):

```lua
commands:spawn({ ["texture/mipmaps"] = {} })
-- or with its own value
commands:spawn({ ["texture/mipmaps"] = { anisotropy = 16 } })
```

Nothing is needed in Blender. Textures are drawn as loaded until their levels are ready, and each changes once. Measured on screen: a fine checkerboard on a floor 15 to 70 m off, which without the mod shimmers (its brightness spread 19 over the region), is one even grey with it (0.3).

## What it covers, and in what order

- **Covered:** the base colour, emissive, metallic-roughness, normal and occlusion textures of every `StandardMaterial` on a mesh with bounds (`Aabb`) in the world, a mesh landing later too. A texture two materials share is done once: one with more than one level is passed over, and kept as passed over until an event about the image.
- **Largest surface first:** a texture's surface is the area of the box round the largest mesh using it, at that mesh's world scale. So floors, walls and ceilings are done before small props, with nothing naming them, and a big surface landing late is next, not behind the props already waiting. On one surface, colour first, as it shimmers the most.
- **Averaging:** each level is half the size of the one above (an odd size drops its last column or row), down to one pixel, each pixel the average of four. A colour texture (an sRGB format: base colour and emissive in a glTF) is averaged in linear light, so a black and white checkerboard turns to the grey it looks from afar (188), not a darker one; a data texture (normal, metallic-roughness, occlusion) is averaged as stored (128). Alpha is averaged as stored.
- **The sampler:** linear between levels, the carrier's anisotropy, and the texture's own address modes where it has a sampler of its own (a glTF's repeat); otherwise the engine's default ones.

## What it leaves alone

Decided by reading the image before any write, since a write has Bevy upload the image again:

- a render target or a storage texture (a portal's view, a `ui/screen`), so a live picture never blanks;
- an image with no data on the CPU;
- anything but 8-bit RGBA (`rgba8unorm` or `rgba8unorm-srgb`): a compressed one, a KTX2 file's, a 16-bit or float one, BGRA;
- anything but a plain 2D picture (an array or a cube map);
- an image that already has more than one level, such as a KTX2 file with its own;
- a one pixel image, which is a full chain already.

## Cost

Measured on the installed engine, release, headless:

- **One surface:** the filter makes about 1,400 to 2,300 output pixels a millisecond of Lua, so a 1024x1024 texture's levels (350,000 pixels) are about 0.2 s of work; paced within the frame budget, it is done in 0.25 to 0.5 s of play. A 2048x2048 texture is four times that.
- **A whole map:** the sum over its textures, one after another, largest surface first: a map of 40 textures of 1024x1024 is about 10 to 20 s of play before the last is done, the floors in the first seconds.
- **Units that can't be split:** the engine copying a texture's pixels into Lua, the join of each finished level's rows, the join of the image and its levels into one string (one `..`, which sizes the result once; `table.concat`, growing its buffer, was four to six times slower), and the engine copying that back, each in one call: about 11 to 17, 3, 4 and 17 to 21 ms for a 2048 texture (16 MB in, 22 MB back), a few ms for a 1024 one. Each has a run of the work system to itself. The suite's longest run is about 11 ms, with a 2048 texture.
- **A 4096 texture is about a frame:** its copy in is 30 to 50 ms, its joins 12 and 15 to 35 ms (85 MB), its copy back about 24 ms. On the prologue's ten 4096 textures these, with the garbage collections they set off, were the only runs of the mod's own over 30 ms. Keep a map's textures at 2048 or under.
- **Each frame:** while it works, the work system takes what is left of the frame's Lua budget, and one unit (2 to 3 ms) when nothing is left: the engine answers a run's first `over_budget()` false whatever the time, so the system spends that answer before its loop. Nothing it does looks over every mesh: a mesh is visited once, when it lands or changes material, and a pick reads only the materials it knows (on the prologue's 965 meshes, a look over every mesh and its `GlobalTransform` was 20 to 35 ms, and the old pick and repaint made one each per texture).
- **Garbage:** a texture is about 2.7 times its bytes of strings over its work (its pixels, its rows, the join), which the collector frees; these, not the filter, set how often the VM collects while the mod works.
- **Upload:** a finished texture goes to the GPU in one frame: 5.6 MB for a 1024 texture, 22 MB for a 2048 one.
- **Memory:** a texture's levels add a third to it, on the CPU and the GPU. The texture in hand is held twice while it is worked on.

## Notes

- **Done line.** Whenever nothing is left to pick and it has written or refused a texture since its last line, the mod prints one line, the counts since it started: `[texture/mipmaps] done: 168 textures given levels, 0 it can't use`. A map that lands more later gets a new line once that is done too. It is how a run shows the mod worked, as its effect is meant to be subtle.
- **On removal** of the last carrier, `mod_registry` stops the mod at the end of that frame, and the resource, with the texture in hand, goes with it. The levels already made stay: they belong to the images. A texture written in the frame of the removal keeps its levels, but its materials are not marked, so they draw the old texture until something else changes them.
- **A texture reloaded** (a file saved again) comes back with one level, and gets its levels again.
- **A hot reload** keeps the texture in hand, which carries on where it was.
- **Bevy keeps a material on the texture it was prepared with** until the material changes, so an image written in place is not drawn until each material using it is marked changed. Marked in the frame of the write, a material was at times prepared again with the old texture (one run in three in the windowed suite), as rendering runs a frame behind; the mod marks them the frame after. A mod writing into an image a material shows must do the same; a UI `ImageNode` needs nothing.
- The filter is `client/filter.lua`: plain functions on plain data, with no engine calls. Each join (a finished level's rows; the image and its levels at the end) is a call of `Filter.step` to itself.

## Tests

- `texture/mipmaps/tests/test_filter.lua` (headless): the filter on its own: level sizes and byte lengths, odd and one pixel wide sizes, a checkerboard's grey in colour and in data, alpha, and its speed.
- `texture/mipmaps/tests/test_texture_mipmaps.lua` (headless), on `tests/fixtures/zz_mipmaps.gltf` and images made in Lua: M1 every texture gets its full chain, sampled with the default anisotropy and its own repeat; M2 a checkerboard averages to the right grey in colour and in data; M3 each texture changes once, with all its levels, the shared one too, and each material using it changes with it; M4 the largest surface first and colour first; M5 one pixel untouched; M6 a mesh landing later, its bounds later still, gets levels, and an image changed back to one level gets them again; M7 a compressed, float, BGRA, multi-level, render target, storage and data-less image untouched, and the data-less one, removed, forgotten; M8 a hot reload while a 2048x2048 texture is in hand ends with its 12 right levels written once; M9 removed while a texture is in hand, the work stops and lets it go, and back it is done with the carrier's anisotropy; M10 no run of the work system is long; M11 an image whose pixels change while it is in hand ends with the levels of its new pixels. Prints output pixels a millisecond, the longest run and the longest frame.
- `texture/mipmaps/tests/test_texture_mipmaps_large.lua` (headless), on a large world made in Lua (960 boxes with transforms and meshes of their own, 180 materials, 120 textures of 64 to 1024 pixels): M12 every texture gets its levels, and the mod's systems, timed by the engine's diagnostic rows `lua/texture/mipmaps/watch` and `lua/texture/mipmaps/work`, stay under 33 ms in every frame and under 8 ms a frame on average while it works; M13 its done line counts every texture, none it can't use. Prints both (measured: 15 ms longest, 3.2 ms mean; before the visits, 83 ms and 10.5 ms). `lod/auto`'s large suite runs both mods together.
- `texture/mipmaps/tests/test_texture_mipmaps_server.lua` (headless): S1 a server, with the component and the map, makes no levels.
- `texture/mipmaps/tests/test_texture_mipmaps_visible.lua` (windowed): V1 a fine checkerboard on a far floor varies less in brightness with the mod than without, under a quarter (prints both); V2 a screen in the same world keeps moving, is never blank, and its target keeps one level.
