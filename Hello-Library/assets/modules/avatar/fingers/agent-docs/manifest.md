---
depends_on: [avatar, avatar/rig, lod]
conflicts_with: []
exposes: [avatar/fingers, avatar/fingers/pose, avatar/fingers/poses]
keywords: [avatar, fingers, hands, curl, grip, hold, hand pose, trigger]
---

# avatar/fingers

The fingers of a posable body, closed as its winning request asks (`avatar/solver`'s `left.fingers` and `right.fingers`, from `avatar/hands`). A request's five curls, 0 to 1, turn each finger segment about its own axis from its rotation as found, so a rig whose fingers rest half closed curls from there. A request's hand pose, a posed model of the body's own skeleton, gives each finger segment its rotation instead: what curls cannot shape, the thumb across the palm or a spread hand. It reads the bones through the body's rig handles (`avatar/rig/bones`, those with `avatar/rig/finger`) and writes only their `Transform`. Client only, never synced: `avatar` adds it with the rig and takes it off with itself.

## Components

- `avatar/fingers = { curl_angles, within }`, on the body. `within`: metres from this client's nearest active camera (`lod/view`) within which another player's fingers are closed; farther, or not seen last frame, the clip's. Default 6. `curl_angles = { <thumb|index|middle|ring|pinky> = { <radians a full curl turns each segment, base to tip> } }`; a finger with more segments than angles repeats the last. Defaults: the thumb 35°, 45°, 45°; the others 80°, 90°, 70°. A game sets its own by putting the component on the body before its first hand request; `avatar` adds one only when there is none.
- `avatar/fingers/pose = { path, frames_left, last_count, stable }`: an entity of this mod's own holding a pose's scene, hidden, until its bones are read; then it is despawned.
- `avatar/fingers/poses = { [<path>] = { state, bones } }`: a Lua resource, made when the first body gets `avatar/fingers`: each pose a request has named, `state` `"loading"`, `"ready"` or `"failed"`, and `bones`, each bone's local rotation by its name as it stands in the pose's scene. A pose is read once on each client and kept while the mod is loaded.

## Systems

| Schedule | Set | What |
|---|---|---|
| First (client) | `avatar/fingers/init` | On an added `avatar/fingers`: make `avatar/fingers/poses` if it is not there |
| Update (client) | `avatar/fingers/load` | A pose a winning request names (or one it blends from) that is not in `avatar/fingers/poses`: marked `"loading"`, and its scene (the path's first, unless it names one) spawned hidden on an entity with `avatar/fingers/pose` |
| Update (client) | `avatar/fingers/read` | Polls, bounded (240 tries). Once the count of a pose scene's nodes has held for three tries: every named node's rotation into `avatar/fingers/poses` (`"ready"`), and the entity despawned. Out of tries: `"failed"`, printed |
| PostUpdate (client), after `avatar/solve` and Bevy's `AnimationSystems`, before `TransformSystems.Propagate` | `avatar/fingers` | Polls (motion: the clip rewrites every finger each frame). For each body posed this frame, its rig's handles there and no rig being looked for again: each hand whose fingers' weight (`w_fingers_l`, `w_fingers_r`) is over 0.01 has each segment turned from the clip's rotation toward its target by the weight: a ready pose's rotation for that bone, else the request's curl (its rest turned by its angle times the curl), else the clip's. A new winner blends from the old one's targets. Another player's body is closed only while its `lod/view` is within `within` and seen; this client's own always, and a body with no view yet too |

## Notes

- Renamed from `vr/avatar/fingers`, with its tuning. A world that tuned `vr/avatar/fingers` now sets `avatar/fingers`.
- A pose must come from the body's own skeleton, posed in Blender and exported so its nodes hold the grip (one frame): its bones are matched to the finger handles by name, and a segment it does not name keeps the clip's rotation. A pose from another skeleton matches nothing and changes nothing. Until it has loaded, the request's curls stand in, if it gives any.
- `tests/test_avatar_fingers.lua` (headless, the Mixamo test model): this client's own fingers curled by a request's curls and the other hand's, at curl 0, at rest; another player's within `within` curled and one beyond kept at the clip's; a hand no request closes kept at the clip's; a game's curl angles kept and used; `avatar` taken off takes it. `avatar/tests/test_avatar_hands.lua`: curls by their shares, a hand pose's thumb, the fingers' own precedence.
- Cost: about 0.7 ms a body for the Unreal test model's 30 segments (`vr/avatar/tests/bench_avatar_solve.lua`), one `Transform` write a segment.
