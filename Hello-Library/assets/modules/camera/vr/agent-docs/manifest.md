---
depends_on: [camera, input, transform/follow]
conflicts_with: [camera/third_person, camera/first_person, camera/2d]
exposes: [camera/vr, camera/vr/lift]
---

# camera/vr

The camera of this client's player in VR. Extends `camera` (`base = "camera"`). The headset's two eyes belong to the engine, which places them from `VmXrRig` on the player. This mod writes the rig from the player's position and the right stick's turn, and writes `camera.yaw`, which is where the player walks. The window gets a camera of its own at the headset's pose. `player/vr` adds it on the server while the player is in VR, so it reaches every client; it acts only on this client's own player.

## Components

- `camera/vr = { height, turn_speed, movement_direction }`, synced from the server. Missing fields get defaults when it is added:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `height` | metres the tracking space sits above the player's origin. It is the body's floor, so the real floor is the virtual one: the default is where `animation`'s default offset (-0.9) puts an unscaled model's feet, and a game that scales its players sets its own (0.85 × -0.9 = -0.765) | -0.9 |
  | `turn_speed` | radians per second at full stick | 2 |
  | `movement_direction` | `"head"`: `camera.yaw` is where the head looks; `"body"`: only the stick's turn | `"head"` |

- `camera/vr/lift = { y }`: metres more the tracking space is raised, on this client's own player only, never synced. The Avatar panel's "Seated" switch (`vr/avatar/panel`) writes it so a seated player stands: the view, the hands and the body every client sees rise by `y`. It goes with `camera/vr`.
- `VmXrRig = { translation, yaw }`: the engine's component, on the player. Added here and removed when `camera/vr` goes or the player stops being this client's.
- `camera/vr/mirror = {}`: marks the window's camera, a child of the player that follows it without its rotation (`transform/follow`). It goes with `camera/vr`. It is spawned with the base's `camera/lens = { entity = <the player> }` (a relationship whose pair the client half declares too, as it may load before the base), so the window takes the world's `camera/look` and the player's `camera/view`.
- The headset's eyes, `VmXrEyeCamera = { eye }`: the engine spawns them in each world, as roots, and spawns them again on a resolution change. This mod marks each one `camera/lens = { entity = <this client's player> }` while that player has `camera/vr`, so the headset takes the look, the view and any open-lens effect (the `camera` manifest), as the window does. It marks an eye again whenever it has no lens (a new eye, or `camera` back on a carrier after its last one went). When `camera/vr` goes, the eyes it marked for that player lose `camera/lens`. An engine that does not reflect `VmXrEyeCamera` shows no eyes to Lua, and nothing is marked.
- It binds `input/game.camera_vr = { turn_left = { key = "ArrowLeft" }, turn_right = { key = "ArrowRight" } }` and reads their action components for strength. `vr/input` presses those keys from the right stick.
- It reads `vr/input/pose` when it is there, and writes `camera.yaw`.

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| First | `camera/vr/bind` | On the local carrier, bind the turn keys (again when `input` is added back) |
| First | `camera/vr/spawn` | On the local carrier, spawn its mirror, or turn it back on |
| First | `camera/vr/eyes` | Polls for a headset eye with no `camera/lens` (none on most frames) and marks it as the local carrier's lens |
| First | `camera/vr/teardown` | The player stopped being this client's: turn the mirror off and remove the rig |
| First | `camera/vr/removed` | When `camera/vr` goes: take `camera/lens` off the eyes marked for that carrier; from an entity that stays, also remove the rig and unbind |
| Update, before `movement/walk` | `camera/vr/rig` | Polls: turn by the stick, write the rig (at `height` plus any `camera/vr/lift`) only when it differs, write `camera.yaw` by `movement_direction`. A player with no rig yet (new, crossed in, or back) starts it from `camera.yaw`, which a crossing hands over with the door's turn: as is for `"body"`, and for `"head"` less the head's own turn, so it waits for the first `vr/input/pose` |
| Update | `camera/vr/mirror` | On a changed `vr/input/pose`: put the mirror at the headset's pose |

## Use

```lua
-- on the server: walk where the stick has turned, whatever the head does
commands:entity(player):insert({ ["camera/vr"] = { movement_direction = "body" } })
```

## Notes

- It extends `camera`, and `camera/third_person` extends `camera/3d`, which extends `camera`: adding either replaces the other, and the third-person eye goes or comes with `camera/3d`. `camera` stays.
- It does not spawn the eyes or place them; it only marks them. What a headset shows, and whether the rig's numbers suit one (`height`, the direction of the turn), has not been checked on a headset.
- A mod that holds the rig on something else (a fixed viewpoint) takes `camera/vr` off first: its removal takes the rig.
- Suite: `camera/vr/tests/test_camera_vr.lua`, headless, with the messages the engine's VR plugin writes; a lift raising and lowering the rig is CV14; the mirror marked as the player's lens is CV5; the eyes marked, marked again when respawned, and unmarked when `camera/vr` goes are CV15 (it needs an engine that reflects `VmXrEyeCamera`).
