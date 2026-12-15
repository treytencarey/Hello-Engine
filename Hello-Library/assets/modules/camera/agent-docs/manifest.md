---
depends_on: []
conflicts_with: []
exposes: [camera, camera/view, camera/lens, camera/lenses]
keywords: [view, viewpoint, colour grading, saturation]
---

# camera

A camera's view state on an entity. Camera mods extend it and drive it: `camera/3d` (`base = "camera"`) owns a Camera3d eye for `camera/first_person` and `camera/third_person` (`base = "camera/3d"`); `camera/2d` and `camera/vr` extend `camera` and handle their own camera. The client owns it: the owner's client writes it, and only that client receives it.

It also holds what other mods ask of a carrier's view (`camera/view`), applied to the cameras its camera mod marks as that carrier's lenses (`camera/lens`). The world's look on those cameras is `camera/look`, a mod of its own.

## Components

- `camera = { yaw = <radians>, pitch = <radians>, distance = <metres from the target>, height = <metres above the target>, offset = { x, y, z } }`. Fields missing when it is added get defaults (yaw 0, pitch -0.3, distance 8, height 1.5, offset { x = 1, y = 0, z = 0 }). State carried from another world is kept.
- `camera/view = { [<asker>] = { saturation, exposure_offset } }`, on a carrier: standing requests, one entry per asking mod, keyed by that mod's name. Each asker writes and removes only its own entry. The entries combine: saturations multiply (missing is 1), exposure offsets add, in EV (missing is 0). Client only; this mod declares no sync for it.
- `camera/lens = { entity = <the carrier> }`: on a camera, put there by the camera mod that spawns it. It says the camera shows that carrier's view: it takes the carrier's `camera/view` and the world's `camera/look`. `camera/3d`'s eye, `camera/vr`'s window camera and the headset's eyes carry it, naming their player. A game's own camera mod puts it on its cameras to take part, naming the carrier whose view it shows (a fixed viewpoint names the player it shows). A declared relationship, in the client half's return value: `relationships = { ["camera/lens"] = { target = "camera/lenses" } }`. A mod that marks cameras declares the same pair, since it may load before this one. Client only, never synced.
- `camera/lenses = { <entity>, ... }`: on the carrier, kept by the engine: the cameras marked as its lenses. Added with the first, removed with the last; read only.

The view is written onto each lens as Bevy's `ColorGrading` (`global.post_saturation`, `global.exposure`). Nothing else touches a lens's grading.

## Open lenses

A lens takes effect components from other mods, so a game puts its own camera effect (`VolumetricFog`, `DistanceFog`, ...) on the player's cameras with no library change.

- The library writes only `ColorGrading` (this mod) and `Tonemapping`, `Exposure`, `AmbientLight`, `Bloom`, `Smaa` (`camera/look`) on a lens. A game must not write those. Every other component on a lens belongs to the mod that wrote it, and the library never removes or overwrites it.
- A writer puts its component on every lens it wants, new ones included. It adds on `camera/lens` added (the frame a lens is marked, as a respawned headset eye is) and on its own trigger's edge. It removes its own from every lens when its trigger goes. A despawned lens takes the component with it.
- Each component has one writer. Two mods that write the same one conflict, and their manifests say so.
- Check an effect in a headset before a game relies on it: the eyes have a custom projection and per-eye targets.

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| PostUpdate | `camera/view` | Grade the lenses of each carrier whose `camera/view` was added, changed or removed (its `camera/lenses`), and each lens newly marked or moved to another carrier: `ColorGrading` from the carrier's entries combined, neutral (saturation 1, exposure 0) where it has none |

## Use

```lua
commands:entity(player):patch({ camera = { distance = 12 } })   -- the rest get defaults

-- a camera mod: every field is there once this mod has loaded
app:add_systems(First, {
    Query[{ changed = { "camera" } }],
}, function(cameras)
    for _, e in ipairs(cameras:iter()) do
        -- read `camera`, move your Camera3d
    end
end):in_set("my/camera")

-- ask for a drained view on this client's player, and take the ask back
commands:entity(player):entry("camera/view"):or_default():and_modify(function(view)
    view.sanity = { saturation = 0.3 }
end)
commands:entity(player):entry("camera/view"):and_modify(function(view)
    view.sanity = nil
end)

-- a game's camera mod marks the cameras it spawns
commands:spawn({
    Camera3d = {},
    ["my/camera/viewpoint"] = {},
    ["camera/lens"] = { entity = player },
})
-- and declares the pair in its return value
return { relationships = { ["camera/lens"] = { target = "camera/lenses" } } }
```

## Notes

- The server half only declares sync (client authority, sent to the owner); it declares no defaults.
- A player handed over through a portal to another world's server keeps its `yaw`, `pitch` and `distance`: `player/spawner` sends them in the switch, and the target's spawner spawns the player with them and with this component's sync, so they reach the owner in the spawn, before the client's own defaults would. `height` and `offset` are the new world's.
- A lens is graded from the frame it is marked, neutral while its carrier asks nothing: Bevy's default grading, so a world that writes no `camera/view` looks the same. Write `camera/view` in the client half (a server-side asker declares its sync to the owner, as the mod that reads across the network). It is applied in `PostUpdate`, so an entry written in `Update` shows in that frame.
- A view's edge reaches only its carrier's lenses, through the engine's `camera/lenses`.
- When the carrier despawns, its lenses lose `camera/lens` (the eye goes with it, as its child).
- `camera/view` and `camera/lens` are parts of `camera`. When `camera` leaves a carrier that stays, the registry takes `camera/view` off it and despawns its descendants marked `camera/lens` (as the eye goes with `camera/3d`). When `camera`'s last carrier on a side goes, `camera/lens` is taken off every camera, those that are not a carrier's child too. A game's camera mod that marks a camera outside its carrier marks it again when a carrier gains `camera` (`added = { "camera" }`).
- Only marked cameras are written. A camera with no `camera/lens` keeps what its mod gave it.
- Bevy 0.17 has no vignette, so the view starts with colour grading.
- In VR, the player's lenses are the window's camera and the headset's eyes. The eyes are the engine's `VmXrEyeCamera`, and `camera/vr` marks them while the player has it. The headset shows the view, the look and any open-lens effect, as the window does.
- Suites: `tests/test_camera_view.lua`, headless (V0 a lens whose carrier asks nothing is neutral, and the carrier lists its lenses; V1 two askers combine; V2 a marked camera outside the carrier takes its view; V3 another carrier's eye, and a lens marked for it while the first has a view, stay neutral; V4 an unmarked camera is never written; V5 one asker removed leaves the other; V6 the view removed puts back neutral grading; V7 a foreign component on a lens survives a view and a look change).
