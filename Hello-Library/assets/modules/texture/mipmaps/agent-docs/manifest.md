---
depends_on: []
conflicts_with: []
exposes: [texture/mipmaps]
keywords: [texture, mipmaps, mip levels, anisotropic filtering, shimmer, aliasing, moire, distant floor, sampler]
---

# texture/mipmaps

Gives every texture of the standard materials in the world a full chain of mip levels, a little each frame, and samples it with anisotropic filtering, so a distant floor or wall stops shimmering as the camera moves. One carrier anywhere in the world turns it on; no object, material or Blender file needs a mark. A PNG or JPG in a glTF arrives with one level, so without this mod its far side sparkles.

Client half only (`client/init.lua`): a server has no renderer and makes no levels. Declares no `core/net/sync`.

## Components

- `texture/mipmaps = { anisotropy }`, on one entity of the world (a game adds it where it boots; a world carries it once, and with more than one, any one's value may be used).
  - `anisotropy`: how many samples the GPU takes along a surface seen at a slant, a whole number from 1 (none) to 16. Default 8. It is read when a texture is finished, so a change applies to the textures finished after it.
- Nothing goes on any object or material: the levels and the sampler are written into the images themselves. Each material using a finished texture is marked changed the frame after, as Bevy draws a material with the texture it was prepared with until the material changes; nothing in it is written.
- Lua resource `texture/mipmaps/work`: the texture in hand (its handle, its pixels and the levels made so far), whether a look over the world is due, the images the mod found it can't use (forgotten when one changes or goes), and the texture written last, whose materials are marked the next frame; all plain data. It survives a hot reload, and goes with the last carrier.

## Systems

| Schedule | Set | Purpose |
|---|---|---|
| First (client) | `texture/mipmaps/start` | On the first `texture/mipmaps` added, the resource, which asks for a look over the world |
| Update (client) | `texture/mipmaps/watch` | Edges: a mesh's `Aabb` added (Bevy computes it once the mesh has loaded; a glTF's meshes bring their own), a mesh given another material, a material changed that has a texture the mod could work on, the carrier changed, and an image added, loaded or changed that the mod could work on. An image changed while it is in hand is taken again |
| Update (client) | `texture/mipmaps/work` | The work in hand, paced by `LuaFrameBudget`: a look over the world picks the texture on the largest surface, its levels are made about 4,000 output pixels at a time, then written with its sampler in one go; the next frame, each material using it is marked changed, and the next look picks the next texture. It runs only while there is a texture in hand, a look due or materials to mark, and a carrier |

## Use

```lua
-- where the game boots, on any entity of the world
commands:spawn({ ["texture/mipmaps"] = {} })
-- or with its own value
commands:spawn({ ["texture/mipmaps"] = { anisotropy = 16 } })
```

Nothing is needed in Blender. Textures are drawn as loaded until their levels are ready, and each changes once. Measured on screen: a fine checkerboard on a floor 15 to 70 m off, which without the mod shimmers (its brightness spread 19 over the region), is one even grey with it (0.3).

## What it covers, and in what order

- **Covered:** the base colour, emissive, metallic-roughness, normal and occlusion textures of every `StandardMaterial` on a mesh with bounds (`Aabb`) in the world, a mesh landing later too. A texture two materials share is done once: one with more than one level is passed over, so no list of finished textures is kept.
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
- **Units that can't be split:** the engine copying a texture's pixels into Lua, and its levels back, each in one call: about 17 ms for a 2048 texture (16 MB in, 22 MB back), a few ms for a 1024 one. Each has a run of the work system to itself. The suite's longest run is about 11 ms, with a 2048 texture.
- **Upload:** a finished texture goes to the GPU in one frame: 5.6 MB for a 1024 texture, 22 MB for a 2048 one.
- **Memory:** a texture's levels add a third to it, on the CPU and the GPU. The texture in hand is held twice while it is worked on.

## Notes

- **On removal** of the last carrier, `mod_registry` stops the mod at the end of that frame, and the resource, with the texture in hand, goes with it. The levels already made stay: they belong to the images. A texture written in the frame of the removal keeps its levels, but its materials are not marked, so they draw the old texture until something else changes them.
- **A texture reloaded** (a file saved again) comes back with one level, and gets its levels again.
- **A hot reload** keeps the texture in hand, which carries on where it was.
- **Bevy keeps a material on the texture it was prepared with** until the material changes, so an image written in place is not drawn until each material using it is marked changed. Marked in the frame of the write, a material was at times prepared again with the old texture (one run in three in the windowed suite), as rendering runs a frame behind; the mod marks them the frame after. A mod writing into an image a material shows must do the same; a UI `ImageNode` needs nothing.
- The filter is `client/filter.lua`: plain functions on plain data, with no engine calls.

## Tests

- `texture/mipmaps/tests/test_filter.lua` (headless): the filter on its own: level sizes and byte lengths, odd and one pixel wide sizes, a checkerboard's grey in colour and in data, alpha, and its speed.
- `texture/mipmaps/tests/test_texture_mipmaps.lua` (headless), on `tests/fixtures/zz_mipmaps.gltf` and images made in Lua: M1 every texture gets its full chain, sampled with the default anisotropy and its own repeat; M2 a checkerboard averages to the right grey in colour and in data; M3 each texture changes once, with all its levels, the shared one too, and each material using it changes with it; M4 the largest surface first and colour first; M5 one pixel untouched; M6 a mesh landing later, its bounds later still, gets levels, and an image changed back to one level gets them again; M7 a compressed, float, BGRA, multi-level, render target, storage and data-less image untouched, and the data-less one, removed, forgotten; M8 a hot reload while a 2048x2048 texture is in hand ends with its 12 right levels written once; M9 removed while a texture is in hand, the work stops and lets it go, and back it is done with the carrier's anisotropy; M10 no run of the work system is long; M11 an image whose pixels change while it is in hand ends with the levels of its new pixels. Prints output pixels a millisecond, the longest run and the longest frame.
- `texture/mipmaps/tests/test_texture_mipmaps_server.lua` (headless): S1 a server, with the component and the map, makes no levels.
- `texture/mipmaps/tests/test_texture_mipmaps_visible.lua` (windowed): V1 a fine checkerboard on a far floor varies less in brightness with the mod than without, under a quarter (prints both); V2 a screen in the same world keeps moving, is never blank, and its target keeps one level.
