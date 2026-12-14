---
depends_on: [vr/input, animation, avatar, avatar/rig, vr/avatar/spine, vr/avatar/legs]
conflicts_with: []
exposes: [vr/avatar, vr/avatar/pose, vr/avatar/pose/live, vr/avatar/pose/sent, vr/avatar/calibration, vr/avatar/solver]
keywords: [vr body, hands, fingers, legs, feet, crouch, calibration, full body, ik, avatar]
---

# vr/avatar

A VR player's body. The owner's client turns its headset and controllers into a pose in the body's own space and sends it, and every client in the world receives it. The hands are `avatar`'s: on every client the pose asks for them in the body's `avatar/hands["vr/avatar"]` at priority 10, each tracked controller's place and its trigger and grip curls, which brings `avatar/rig` (the humanoid skeleton of the model `animation` draws) and `avatar/arms` and `avatar/fingers`. Once the pose says the body is tracked, each client adds this mod's own parts, which pose the rest every frame from the pose: `vr/avatar/spine` the hips under the head, the spine and neck sharing the head's turn and the head following the headset. Standing, `vr/avatar/legs` solves the legs too: the feet planted on the body's floor, stepping when the head carries the hips away or the body turns, and the knees bending as the head lowers; walking, jumping and falling are the clip's. A head lowered past `legs.crouch_at` of standing plays the model's `crouch` clip when it has one. A player measured in the Avatar panel (`vr/avatar/panel`) has `vr/avatar/calibration`, and its body grows to its height on every client.

## Components

- `vr/avatar = { hide_head, weights, send_rate, ease, max_reach, stale_after, curl_deadzone, legs }`, on a player, synced from the server. Missing fields get defaults when it is added:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `hide_head` | collapse the own head while it is tracked | true |
  | `weights` | `{ head, torso }`, how much tracking overrides the animation | 1 each |
  | `send_rate` | poses sent a second, at most | 20 |
  | `ease` | how fast another client's pose follows, per second | 12 |
  | `max_reach` | metres from the body a tracked point may be | 3 |
  | `stale_after` | seconds without a headset pose before tracking counts as stale | 0.35 |
  | `curl_deadzone` | how far a trigger or grip goes before a finger curls | 0.06 |
  | `legs` | `{ step_distance, step_angle, step_time, step_height, crouch_at, knee_out }`: how far (metres) a planted foot may be from its home and how far (radians) the body may turn from it before it steps, how long a step takes and how high it lifts, how low the hips go as a share of standing before a crouch, and how far outward each knee points. Lengths are the model's own, scaled with it | 0.25, 40°, 0.2 s, 0.06, 0.7, 0.1 |

- `vr/avatar/pose = { h, cl, cr, by, fl, fr, conf }`: the head (`h`) and the left and right controllers (`cl`, `cr`), each `{ p = { x, y, z }, r = { x, y, z, w } }` in the body's own space (its Transform undone, scale included); `by`, the yaw the body faces there, which holds while the head turns on the neck and is dragged round only past `vr/avatar/spine`'s `neck_yaw` (a body facing the headset outright would turn at every glance, and its head never would); `fl` and `fr`, the curl of each finger from thumb to pinky, 0 to 1; `conf = { h, l, r }`, 2 while the headset's poses arrive and 1 once they are stale. Written by the owner's client and synced with client authority. Positions are rounded to a millimetre and rotations to a thousandth, so a still player sends nothing.
- `vr/avatar/calibration = { height, scale }`: the player's height in metres, measured standing, and how much its body grows to it (`height` over the avatar's eye height at the size the world draws it). Written by the owner's client (the Avatar panel's "Measure height"), synced with client authority, and refused by the server outside 0.5 to 2.5 m and 0.5 to 2. Not remembered between sessions. Without it a body keeps the model's size.
- `vr/avatar/pose/live`, the same shape at full rate and full precision, every frame on the owner's client. Never synced.
- `vr/avatar/pose/sent = { at, pose, seen }`: when a send was last weighed, the last pose sent, and when the last headset pose arrived. On the owner's client, never synced.
- On another client's copy, `core/net/sync/vr/avatar/pose` holds the pose as it arrives.
- `avatar/hands["vr/avatar"] = { priority = 10, by, left, right }`: this mod's entry in `avatar`'s requests, written on every client every frame once the pose tracks anything, from the pose (`live` on the owner's client): `by` the pose's yaw, and for each controller tracked, `{ p, r, curl }` from `cl`/`cr` and `fl`/`fr`, unchanged, as the pose is already in the body's own space. A lost controller leaves its hand out, so it fades to another request or to the clip. Taken out when `vr/avatar` goes. A game's request at the default priority 0 never moves a tracked hand; one at a higher priority giving only fingers closes them round a held item while the controller keeps the place.
- `avatar` itself is `player`'s, on every player: this mod requires it and never adds it. Its request brings `avatar/rig`, `avatar/arms`, `avatar/fingers` and `lod`.
- `vr/avatar/spine`, `vr/avatar/legs`: this mod's part mods, each added with the first tracked pose unless the body has one already (a game's own tuning), and taken off with `vr/avatar`. Each holds its own tuning (the limits and shares); what crosses from the server stays on `vr/avatar` (`legs`, `weights`). The arms' and the fades' tuning is `avatar`'s (`max_stretch`, `elbow`, `fade`, `detail`).
- Debug drawing is `vr/avatar/debug`, its own mod.
- `vr/avatar/solver = { w_head, w_legs, revision }`: what the head, spine and legs read, on each client, never synced: the head's weight as its tracking fades in and out (stale holds at 0.65) and the legs' (only while the body stands), and the rig `revision` they were kept for (a new rig starts them again). Whether the body is posed this frame, its size and its floor are `avatar/solver`'s. The planted feet are `vr/avatar/legs/feet`.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server) | `vr/avatar/sync` | On an added `vr/avatar`, not on a `WorldMirror` nor on a body the net does not sync (`core/net/sync = false`): declare `vr/avatar/pose`'s and `vr/avatar/calibration`'s sync with client authority |
| First (server) | `vr/avatar/unsync` | When `vr/avatar` is removed from an entity that stays: take those syncs off |
| Update (server) | `vr/avatar/check` | On a changed pose: one with a value that is not a number, a NaN, or a point farther than `max_reach` from the body is removed. On a changed calibration: one whose `height` is not 0.5 to 2.5 m or whose `scale` is not 0.5 to 2 is removed |
| PostUpdate (client), after Bevy's `AnimationSystems`, before `vr/avatar/solve` | `vr/avatar/pose/write` | Polls. On this client's own player with `vr/input/pose`: the pose in the body's space from `vr/input/pose` and the body's Transform as it stands this frame, and the curls from the latest `VrInputRaw` (index from the trigger, the last three from the grip, the thumb between), into `vr/avatar/pose/live`; at most `send_rate` times a second, once the server has declared the sync and if the rounded pose differs from the last sent, into `vr/avatar/pose` |
| First (client) | `vr/avatar/pose/shadow` | On another client's copy with an added `vr/avatar/pose`: start its shadow from it |
| First (client) | `vr/avatar/attach` | On a changed pose that says some part is tracked: add `vr/avatar/solver`, `vr/avatar/spine` and `vr/avatar/legs` to a carrier with none of each |
| PostUpdate (client), after `vr/avatar/pose/write` and Bevy's `AnimationSystems`, before `avatar/solve` | `vr/avatar/hands` | Polls. On each carrier with `avatar`: `avatar/hands["vr/avatar"]` written from the pose while it tracks anything (above), and taken out once it tracks nothing |
| PostUpdate (client), after Bevy's `AnimationSystems`, before `avatar/solve` | `vr/avatar/grow` | Polls. On each carrier with a ready rig: a calibration grows the bone of the rig's `Top` handle by its `scale` about the model's origin (back to its rest without one), so `avatar` reads the grown size |
| PostUpdate (client), after `avatar/solve`, `vr/avatar/pose/write` and Bevy's `AnimationSystems`, before `TransformSystems.Propagate` | `vr/avatar/solve` | Polls. For each carrier `avatar/solver` says is posed, with a pose and its rig's hips, and no rig being looked for again: the head's weight faded toward its tracking (stale holds at 0.65), the legs' only while the body stands (`animation/playing` idle, or none), through `avatar.fade`. On this client's own body whose `animation.clips` has `crouch`, hips that would hang below `crouch_at` of standing write `animation/action = { state = "crouch" }` when no action is there, and take it off 0.05 above the line; every copy plays it through `animation/playing`, and while it plays the clip holds the hips and the legs. Then the parts pose the body: `vr/avatar/legs/plan`, `vr/avatar/spine` (in `avatar/torso`), `vr/avatar/legs`, and `avatar`'s `avatar/arms` and `avatar/fingers` |
| First (client) | `vr/avatar/removed` | When `vr/avatar` is removed from a carrier that stays: its `avatar/hands` entry is taken out, the bone of the rig's `Top` handle goes back to its rest (a calibrated body to the model's size), a crouch it started (`animation/action` `crouch`) is taken off, and so are `vr/avatar/spine` and `vr/avatar/legs`. The rig stays with `avatar` |
| Update (client) | `vr/avatar/pose/ease` | Polls. Another client's pose moves toward its shadow at `ease` a second: positions by `lerp`, rotations by `slerp`, the yaw the short way round |

## Use

A world doesn't add it. `player/vr` does, on the server, while the player is in VR.

```lua
-- read where another player's right hand is, in its body's space, on any client
local pose = e:get("vr/avatar/pose")
-- pose.cr.p, pose.cr.r
```

## Notes

- How a skeleton is read, and which way a finger closes: `avatar/rig`. How the hands are placed and closed, and how a game asks for them beside the headset: `avatar`.
- Renamed out of this mod, BREAKING for a world that tuned them: `vr/avatar/rig`, `vr/avatar/arms` and `vr/avatar/fingers` are `avatar/rig`, `avatar/arms` and `avatar/fingers`, with their components; `vr/avatar.max_stretch`, `elbow`, `fade` and `detail` are `avatar`'s; `weights.arms` is gone (a hand is held at full weight while its request stands).
- The solve turns each bone from what the clip sampled this frame, which carries the model's own facing, so no bone is given a rotation built from a forward vector. The head takes the headset's rotation through the rig's `from_look`, and the hips turn about the up until their `front` faces the body's yaw.
- The floor is the model's origin, where `animation.offset` hangs it; `camera/vr.height` puts the tracking space's floor there, so the real floor is the virtual one. A foot stands on the floor plane under the body: slopes and stairs are not followed.
- Walking around the room moves the headset, not the player's Transform: the feet step after the head. Walking with the stick moves the Transform, and the legs and hips go back to the clip's over the fade, wherever the head had taken them in the room.
- The parts run after `AnimationSystems`, or the clip overwrites the pose the same frame, and before propagation, each a Bevy system of PostUpdate ordered against the others by its Lua sets.
- Cost, measured on release with the Unreal test model (`tests/bench_avatar_solve.lua`) before the hands moved to `avatar`, every part included: about 2.6 to 2.8 ms a body (this solve 0.11, the legs' plan 0.17, the spine 0.5, the legs 0.55, the arms 0.8, the fingers 0.55). Fifty bodies on an 18 by 8 m grid: 135 ms of Lua and 189 ms of the frame; seen from one corner, the fingers past their `within`, 121 and 151.
- Past `avatar.detail`, a bone shows what the clip writes: one the clip does not animate keeps its last posed rotation.

- The pose is in the body's own space, so the body's predicted or eased place carries it: turning with the stick and walking change none of its numbers while the headset and controllers hold still.
- A Touch controller tells only a trigger and a grip, so the index follows the trigger, the last three fingers the grip, and the thumb is halfway.
- A peer mirror of the player in another world gets no sync, so its arms do not move.
- Suites: `tests/test_avatar_pose.lua` (the owner's client fed the engine's `VrPoseInput` and `VrInputRaw`, through `vr/input`, and another client's copy), `tests/test_avatar_server.lua`, `avatar/rig/tests/test_avatar_rig.lua` (the rig and its handles), `tests/test_avatar_visible.lua` (windowed: a body with only the space over its head in view is drawn, through `animation`'s grown box; another player's body behind the camera is not posed, and this client's own is), `tests/test_avatar_capture.lua` (this client's own body posed from the pose taken the same frame, the controller jumping every frame), `avatar/shared/tests/test_avatar_skeleton.lua` (a part's bones composed through nodes it does not pose, on plain values) and `tests/test_avatar_solve.lua` (every part on both test models, read after propagation, the headset's `avatar/hands` entry, a game's priority-0 entry under it and leaving VR handing the hand to it, the detail by distance from a camera, the elbow's fold, the head's look and the hips' facing against untracked copies, a controller's roll along the forearm, the legs standing, stepping, turning, bending and handed to the clip, a calibration grown and undone, and the crouch). `tests/bench_avatar_solve.lua` measures the solve; it is not a suite. No headset is involved.
- The test models are `avatar`'s (`avatar/tests/fixtures`).
