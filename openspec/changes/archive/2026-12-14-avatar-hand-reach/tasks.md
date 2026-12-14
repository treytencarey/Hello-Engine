## 1. avatar

- [x] 1.1 `Hello-Library/assets/modules/avatar/shared/init.lua`: `avatar` defaults (`max_stretch`, `elbow`, `fade`, `detail`) and the component comments for `avatar/hands` and `avatar/solver`.
- [x] 1.2 `avatar/client/init.lua`: attach (rig, solver, parts and `lod` on the first hand entry; a game's tuning kept); the winning place and fingers per hand by priority, then the asker's name; `avatar/solver` (hand weights through `fade`, `posed`, `size`, `floor`); set `avatar/torso` before `avatar/arms`; taken off with `avatar`.
- [x] 1.3 Move `vr/avatar/rig` → `avatar/rig` (component names, handles, `revision`), keeping its suite.
- [x] 1.4 Move `vr/avatar/arms` → `avatar/arms`: target from the winning place, `elbow` hint replacing the pole, frame `by` from the place's asker (0 without a pose).
- [x] 1.5 Move `vr/avatar/fingers` → `avatar/fingers`: the winning curls, or a hand pose: load the model once, match the bones below each hand by name to the finger handles, cache rotations by path in the mod's resource, and apply over the clip.

## 2. vr/avatar

- [x] 2.1 `vr/avatar/client/init.lua`: write `avatar/hands["vr/avatar"]` (priority 10) on every client from the pose (`cl`/`cr` places for tracked controllers, `fl`/`fr` curls); remove it with `vr/avatar`; no attach of arm and finger parts; the rig read as `avatar/rig`; `vr/avatar/solver` keeps `w_head`/`w_legs`; calibration grows the top node before `avatar` reads size.
- [x] 2.2 `vr/avatar/spine`, `legs`, `debug`, `panel`: read the rig and solver under their new names; `vr/avatar/spine` in set `avatar/torso`.
- [x] 2.3 `vr/avatar/shared/init.lua`: drop `max_stretch`, `elbow` and `fade` (moved to `avatar`).

## 3. player

- [x] 3.1 `player/server/init.lua`: add `avatar` with `player`, remove it with `player`.

## 4. Manifests

- [x] 4.1 New: `avatar`, `avatar/rig`, `avatar/arms`, `avatar/fingers` (hand poses: same skeleton, one frame).
- [x] 4.2 Updated: `vr/avatar` (its entry, what moved, the rename), `vr/avatar/spine`, `vr/avatar/legs`, `player`.

## 5. Suites

- [x] 5.1 `avatar/tests/test_avatar_hands.lua`, headless, on the test models (`humanoid_mixamo.gltf`, `humanoid_ue.gltf`, moved to `avatar/tests/fixtures`): a desktop body's right hand at its point within 2 cm and the left on the clip; both hands with elbows out; the entry removed fades back; curls turn each segment by its share; a hand pose sets the thumb within 1°; a higher priority wins the place and a separate one the fingers; a body with no entry has no rig.
- [x] 5.2 Move `vr/avatar/rig/tests/test_avatar_rig.lua` and `vr/avatar/fingers/tests/test_avatar_fingers.lua` under `avatar/`, renamed to the new components. `vr/avatar/tests/test_avatar_solve.lua`: the controllers place the hands through the `vr/avatar` entry; a game's priority-0 entry never moves a tracked hand; leaving VR hands over to a game's entry.

Acceptance: the hello-plans:avatar-hand-reach `avatar-hands` scenarios pass, and every suite under `modules/avatar/`, `modules/vr/avatar/`, `modules/player/tests/` and `modules/player/vr/tests/` passes.

Validate, from `Hello-Library/`: `hello --script modules/avatar/tests/test_avatar_hands.lua --host --headless` and `hello --script modules/vr/avatar/tests/test_avatar_solve.lua --host --headless`, then each suite in those folders. Green is `ALL TESTS PASSED` and no Lua errors in `logs/`.
