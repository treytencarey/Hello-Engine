---
depends_on: [vr/avatar, vr/avatar/rig, lod]
conflicts_with: []
exposes: [vr/avatar/fingers]
keywords: [avatar, vr, fingers, hands, curl, grip, trigger]
---

# vr/avatar/fingers

The fingers of a tracked body, curled from its pose. Each hand's five curls, 0 to 1 (`vr/avatar/pose`'s `fl` and `fr`), turn each finger segment about its own axis from its rotation as found, so a rig whose fingers rest half closed curls from there. It reads the bones through the body's rig handles (`vr/avatar/rig/bones`, those with `vr/avatar/rig/finger`) and writes only their `Transform`. Client only, never synced: `vr/avatar` adds it with the rig and takes it off with itself.

## Components

- `vr/avatar/fingers = { curl_angles, within }`, on the body. `within`: metres from this client's nearest active camera (`lod/view`) within which another player's fingers are curled; farther, or not seen last frame, the clip's. Default 6. `curl_angles = { <thumb|index|middle|ring|pinky> = { <radians a full curl turns each segment, base to tip> } }`; a finger with more segments than angles repeats the last. Defaults: the thumb 35°, 45°, 45°; the others 80°, 90°, 70°. A game sets its own by putting the component on the body before it is tracked; `vr/avatar` adds one only when there is none.

## Systems

| Schedule | Set | What |
|---|---|---|
| PostUpdate (client), after `vr/avatar/solve` and Bevy's `AnimationSystems`, before `TransformSystems.Propagate` | `vr/avatar/fingers` | Polls (motion: the clip rewrites every finger each frame). For each body with a pose, its rig's handles and no rig being looked for again: each hand whose arm's weight (`vr/avatar/solver`'s `w_arm_l`, `w_arm_r`, faded by the solve) is over 0.01 has each segment set to its rest turned by its angle times the curl times the weight. Another player's body is curled only while its `lod/view` is within `within` and seen; this client's own always, and a body with no view yet too |

## Notes


- `tests/test_avatar_fingers.lua` (headless, the Mixamo test model): this client's own fingers curled by their curls and the other hand at rest; another player's within `within` curled and one beyond kept at the clip's; a lost hand kept at the clip's; a game's curl angles kept and used; `vr/avatar` taken off takes it.
- Cost: about 0.7 ms a body for the Unreal test model's 30 segments (`tests/bench_avatar_solve.lua`), one `Transform` write a segment.
