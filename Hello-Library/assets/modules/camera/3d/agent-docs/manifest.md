---
depends_on: [camera, transform/follow]
conflicts_with: []
exposes: [camera/3d, camera/3d/eye, camera/3d/view_of, camera/3d/viewed_by]
---

# camera/3d

The eye of a 3D camera. Extends `camera` (`base = "camera"`). The local player's carrier gets an eye: a Camera3d child turned to the carrier's `camera` yaw and pitch and placed at `camera/3d.offset` from the carrier. The eye moves with the carrier but does not turn with it (`transform/follow`). Remote carriers get no eye. The local carrier is one in this client's own nets' `core/net/owns`, found on its `core/net/owner` edges.

Another mod can show the carrier's view from somewhere else, such as a fixed camera in the map, by putting `camera/3d/view_of` on that entity. While any such view exists the carrier has no eye; when the last one goes, a fresh eye is spawned. The screen shows the camera added last, so only a new eye takes the screen back.

Camera mods that look through a 3D eye (`camera/first_person`, `camera/third_person`) extend this one with `base = "camera/3d"` and write only the offset; they never touch the eye. Switching between them keeps the same eye.

## Components

- `camera/3d = { offset = { x, y, z } }`: where the eye sits relative to the carrier, in world metres, whatever the carrier's scale. The camera mod extending this one writes it. Missing when added, it defaults to the carrier's origin.
- `camera/3d/eye = {}`: marks the eye, a child of the carrier. Added and despawned by this mod.
- The eye is spawned with the base's `camera/lens = { entity = <the carrier> }`, so it takes the world's `camera/look` and the carrier's `camera/view`. The client half declares that relationship's pair too (`["camera/lens"] = { target = "camera/lenses" }`), since it may load before the base. A mod showing the carrier's view through its own camera (`camera/3d/view_of`) marks that camera the same way.
- `camera/3d/view_of = { entity = <the carrier> }`: on an entity that shows the carrier's view instead. A relationship, declared in the client half's return value: `relationships = { ["camera/3d/view_of"] = { target = "camera/3d/viewed_by" } }`. The mod that shows the view adds it, removes it when the view moves on, and declares the same pair, since either mod may load first. Client only, never synced. When the carrier despawns, the entity loses it.
- `camera/3d/viewed_by = { <entity>, ... }`: on the carrier, kept by the engine: the entities showing its view, in the order they were added. Added with the first, removed with the last; read only.

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| First | `camera/3d/spawn` | On the local carrier, spawn the eye already aimed. Back from another world, its eye turned off when it left is despawned and a fresh one spawned, as the screen shows the camera added last; an eye still on (a switch of camera mod) stays. Nothing while the carrier has `camera/3d/viewed_by`, so a reload during a view spawns no eye |
| First | `camera/3d/yield` | When `camera/3d/viewed_by` is added, despawn the carrier's eye |
| First | `camera/3d/resume` | When `camera/3d/viewed_by` is removed, spawn a fresh eye, already aimed |
| First | `camera/3d/teardown` | When the player leaves for another world (its `core/net/owner` removed, or no longer one of this client's own nets), turn the eye off |
| Update | `camera/3d/aim` | When `camera` or `camera/3d` changes, set the eye's `transform/follow` rotation (yaw, then pitch) and offset. The camera mods extending this one order their writers `:before` it |

## Use

```lua
-- in a camera mod's client half: place the eye, after your own system that turns `camera`
-- and before `camera/3d` aims the eye
app:add_systems(Update, {
    Query[{
        ["or"] = {
            changed = { "camera" },
            added = { "my/camera", "camera/3d" },
        },
        with = { "camera", Mut["camera/3d"], "my/camera" },
    }],
}, function(carriers)
    for _, e in ipairs(carriers:iter_mut()) do
        local cam = e:get("camera")
        e:patch({ ["camera/3d"] = { offset = { x = 0, y = cam.height, z = 0 } } })
    end
end):in_set("my/camera/aim"):after("my/camera"):before("camera/3d/aim")

return { base = "camera/3d" }

-- find a player's eye: the marker among its children, through a declared
-- Query[{ with = { "camera/3d/eye" } }] and a player row that names `Children`
local eye = eyes:iter_many(player:get("Children") or {})[1]
```

## Notes

- Write `camera/3d` only once it exists (`with = { "camera/3d" }`). Writing it first puts it on the entity directly, and it then stays when your mod is removed.
- `camera` arrives as `{}` and gets its defaults when its own mod loads, which can be a frame after `camera/3d`. A new eye starts level and is turned when the defaults arrive. A mod reading `camera` fields must allow for them being missing until then.
- Order every system that writes `camera` or `camera/3d` `:before("camera/3d/aim")`, so the eye turns and moves in the frame the look changes.
- The server half only chains the base to `camera`. The eye and offset are the client's view and are not synced.
- The eye is a child, so it despawns with its carrier.
- A frame of the old view may show on the way back, until the fresh eye is drawn.
