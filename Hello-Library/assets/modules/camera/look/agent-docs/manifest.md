---
depends_on: [camera]
conflicts_with: []
exposes: [camera/look]
keywords: [tonemapping, exposure, ambient light, bloom, smaa, render look]
---

# camera/look

How a world is seen: tonemapping, exposure, a per-view ambient light, bloom and SMAA, applied to every camera marked `camera/lens` (the `camera` base's marker, which camera mods put on the cameras they spawn). It sits on any entity, usually a map's scene root, where `gltf/mod_registry` puts the Blender scene's custom property of the same name. One per world: the first is applied. Client only; it replicates nothing.

It is a mod of its own, not a part of `camera`: it sits on the map, not on a camera's carrier, and a part of `camera` would be swept off the map whenever `camera`'s last carrier left (a player despawning to respawn). It has no `base`.

## Components

- `camera/look = { tonemapping, exposure_ev100, ambient_color, ambient_brightness, bloom, smaa }`. Missing fields get defaults when it is added:

  | Field | Meaning | Written on each lens as | Default |
  |-------|---------|-------------------------|---------|
  | `tonemapping` | Bevy's `Tonemapping` variant (`"AgX"`, `"TonyMcMapface"`, `"Reinhard"`, `"None"`, ...) | `Tonemapping` | `"AgX"`, Blender's view transform |
  | `exposure_ev100` | EV100; 9.7 is Bevy's `Exposure::BLENDER`, Blender's exposure 0 | `Exposure { ev100 }` | 9.7 |
  | `ambient_color` | `{ r, g, b, a }`, sRGB | `AmbientLight.color` | white |
  | `ambient_brightness` | cd/m² | `AmbientLight.brightness` | 0 |
  | `bloom` | intensity; 0 is none | `Bloom { intensity }`, removed at 0 | 0 |
  | `smaa` | SMAA on or off | `Smaa`, removed when false | true |

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| PostUpdate | `camera/look/apply` | Runs only when a `camera/look` was added, changed or removed, or a camera was newly marked `camera/lens` (a run condition): write the first look onto every lens, as the look is the same on all and lenses are few. With no look left, put each lens back: `Tonemapping` TonyMcMapface and `Exposure` ev100 9.7 (Bevy's defaults), and `AmbientLight`, `Bloom` and `Smaa` removed |

## Use

In Blender, give the scene a custom property named `camera/look` (Scene Properties > Custom Properties), holding the fields above as a JSON object, and export with Include > Custom Properties ticked. The map's scene root carries `gltf/mod_registry`, which puts it on the scene's node.

```lua
-- or from code, on any entity of the world
commands:spawn({ ["camera/look"] = { tonemapping = "AgX", exposure_ev100 = 9.7, ambient_brightness = 239 } })
```

## Notes

- The mod loads with the first look and stops a frame after the last has gone, after putting the lenses back. A world without a look keeps its cameras as their mods made them.
- Only marked cameras are written. A camera with no `camera/lens` (a game's camera mod that does not mark its cameras) keeps its own tonemapping and exposure, which shows on screen at once.
- A carrier's own view (`camera/view`, colour grading) is the `camera` base's and goes on top of the look.
- It writes only `Tonemapping`, `Exposure`, `AmbientLight`, `Bloom` and `Smaa` on a lens, and removes only those. Any other component on a lens belongs to the mod that put it there (the `camera` manifest's open lenses), and stays.
- In VR, the headset's eyes are lenses (`camera/vr` marks them), so the headset takes the look as the window does.
- With two looks in the world, which is first is the engine's query order. Keep one.
- `Exposure` does not read back into Lua; it is written, never read.
- Suite: `tests/test_camera_look.lua`, headless (L0 nothing written before a look, and the eye is marked as its carrier's lens; L1 an existing `camera/3d` eye takes the look; L2 an unmarked camera is never written; L3 a camera marked later takes it; L4 with two looks the first is applied; L5 the first removed, the other is applied, without what it leaves out; L6 a hot reload keeps the look, and a change after it still reaches every lens; L7 the last look removed puts back the defaults).
