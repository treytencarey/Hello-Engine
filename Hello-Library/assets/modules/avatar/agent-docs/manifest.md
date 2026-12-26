---
depends_on: [animation, lod, avatar/rig, avatar/arms, avatar/fingers]
conflicts_with: []
exposes: [avatar, avatar/hands, avatar/solver]
keywords: [body, hands, hold, grip, arms, fingers, ik, two handed, hand pose, avatar]
---

# avatar

A posable body: the hands a game or a headset asks for, on any client, with or without a headset. An asker writes its own entry in the body's `avatar/hands`. For each hand, the highest-priority entry giving a place puts the hand there through the arm's two-bone IK (`avatar/arms`), and the highest-priority entry giving fingers closes them (`avatar/fingers`), by five curls or by a hand pose. The first entry brings the rig (`avatar/rig`) and the parts, so a body nobody asks for pays for no rig and plays its clips as before. `vr/avatar` is one asker: in VR it places the hands at the controllers at priority 10. A body can also go limp: an entry in `avatar/ragdoll` (`avatar/ragdoll`'s own manifest) brings the rig the same way, and the ragdoll outranks every hand request. The ragdoll itself needs neither `avatar` nor the rig: it shapes its bodies from any skinned model's mesh, and on an avatar the rig gives a humanoid its elbow and knee hinges.

## Components

- `avatar = { max_stretch, elbow, fade, detail }`, on a body, synced from the server. `player` adds it to every player and takes it off with itself. Missing fields get defaults when it is added:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `max_stretch` | how far past its length an arm may stretch to reach, as a factor | 1.02 |
  | `elbow` | `{ out, back, down, roll, stabilize }`: the computed elbow pole, metres out, back and down from the shoulder, how much the wrist's roll swings it, and how fast the pole follows, per second | 0.55, 0.45, 1, 0.5, 12 |
  | `fade` | `{ in_time, out_time }`: seconds a hand takes to come to a request and to go back to the clip; a new winning request blends in over `in_time` | 0.25, 0.4 |
  | `detail` | `{ body }`: metres from this client's nearest active camera (`lod`) within which another player's body is posed; farther, or not seen, the clip plays alone. The fingers' distance is `avatar/fingers`'s `within` | 40 |

- `avatar/hands = { [<asker>] = { priority, by, left, right } }`: standing requests, on each client that wants them. Each asker writes and removes its own key; the library never syncs it, so a request on another player's body is that client's own (derived from synced state, as `vr/avatar` does). `priority` defaults to 0; the higher wins, and a tie goes to the asker's name in order. `by` is optional: the body's yaw the computed elbow pole is taken in, in the body's own space; without it, the way the model faces. Each hand is `{ p, r, elbow, curl, pose }`, every field optional:
  - `p` and `r`: the wrist's point and the hand's rotation in the body's own space (its Transform undone, scale included). `r` is a grip pose, read through `avatar/arms.grip_axes` (Touch's by default: the fingers along its -Y, the right palm's outward normal along +X). Both are needed for the entry to place the hand.
  - `elbow`: a direction in the body's own space the elbow points toward, in place of the computed pole (elbows out for a box held in both hands).
  - `curl = { thumb, index, middle, ring, pinky }`, each 0 open to 1 closed.
  - `pose`: the path of a posed model of the body's own skeleton (a glTF file, its first scene unless the path names one), whose bones below the hand set each finger segment's rotation as they stand in that scene. It outranks `curl`, which stands in until the pose has loaded.

  Per hand, the place (`p`, `r`, `elbow`) and the fingers (`curl`, `pose`) compete apart: a headset can keep the place while a game closes the fingers round what the hand holds.
- `avatar/solver = { posed, size, floor, w_hand_l, w_hand_r, w_fingers_l, w_fingers_r, left, right, revision }`: what the parts read, on each client, never synced. `posed`: whether the parts pose the body this frame (its rig found, its model there, and within `detail.body` of a camera and seen, or this client's own). `size`: the model's scale in the world times the growth of the rig's `Top` node (a calibration). `floor`: the height of the model's origin. `w_hand_*`: how much a place holds each hand, fading toward 1 while an entry places it and back to 0 when none does; `w_fingers_*` likewise for the fingers. `left` and `right`: `{ place = { asker, p, r, elbow, by, from, blend }, fingers = { asker, curl, pose, from, blend } }`, the winners, each blending from `from` over `fade.in_time` when the winner changes, and kept while the hand fades back. `revision`: the rig they were kept for.
- `avatar/rig`, `avatar/arms`, `avatar/fingers`: added on each client with the first entry, a part only where the body has none (a game's own tuning stays), and taken off with `avatar`. `lod`: added with them when the body has none, and left when `avatar` goes, as Bevy leaves a required component.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (client) | `avatar/attach` | On a changed `avatar/hands` or `avatar/ragdoll`, or an added `avatar` with one, either holding any entry: add `avatar/rig = {}` and `avatar/solver` to a body with no rig, and `avatar/arms`, `avatar/fingers` and `lod` to one with none of each |
| First (client) | `avatar/removed` | When `avatar` is removed from a body that stays: take off `avatar/rig`, `avatar/arms`, `avatar/fingers` and `avatar/ragdoll` (whose own system then despawns its physics bodies). The registry takes `avatar/hands` and `avatar/solver` |
| PostUpdate (client), after Bevy's `AnimationSystems`, before `TransformSystems.Propagate` | `avatar/solve` | Polls. For each body with a ready rig and a model, and no rig being looked for again: another player's body farther than `detail.body` or not seen last frame is not posed; `size` and `floor` from the body's and the model's Transforms and the `Top` node's growth; per hand, the winning place and fingers by priority, then name; the weights faded toward them through `fade`; a new winner blended in from where the hand was |
| PostUpdate (client) | `avatar/torso` | No system of this mod's: a mod posing the torso the shoulders hang from puts its system in this set, after `avatar/solve` (`vr/avatar/spine`). `avatar/arms` runs after it |

Then the parts pose the body: whatever is in `avatar/torso`, `avatar/arms`, `avatar/fingers`, and last `avatar/ragdoll` on a limp body.

## Use

A world doesn't add it; `player` does. A game asks for a hand on the client that draws it:

```lua
-- the right hand on an item ahead of the chest, gripping it; the left on the clip
commands:entity(body):entry("avatar/hands"):or_default():and_modify(function(hands)
    hands.item = {
        priority = 0,
        right = {
            p = { x = -0.2, y = 0.35, z = 0.3 },
            r = Quat.from_rotation_x(-math.pi / 2), -- a handshake: the fingers ahead, the palm in
            curl = { 0.5, 0.75, 0.8, 0.8, 0.8 },
        },
    }
end)

-- in VR, close the fingers round the item while the controller keeps the place
hands.item = { priority = 20, right = { curl = { 0.6, 0.85, 0.9, 0.9, 0.9 } } }

-- both hands on a box, the elbows out
hands.box = {
    left = { p = { x = 0.2, y = 0.3, z = 0.35 }, r = grip_l, elbow = { x = 1, y = 0, z = 0 } },
    right = { p = { x = -0.2, y = 0.3, z = 0.35 }, r = grip_r, elbow = { x = -1, y = 0, z = 0 } },
}

-- done: take the key out
commands:entity(body):entry("avatar/hands"):and_modify(function(hands) hands.item = nil end)
```

## Notes

- Body space is the body's Transform undone, scale included; a model drawn by `animation` hangs 0.9 m below its origin by default and faces its own way (glTF's +Z).
- A hand pose must come from the body's own skeleton: its bones are matched to the rig's finger handles by name, and a bone it does not name keeps the clip's rotation. Pose it in Blender and export the posed model, so its nodes hold the grip; one frame is enough, as a held grip is static. Animated hand clips would need bone masks, which `animation/clip` does not have.
- The rig, once brought, stays until `avatar` goes: a body whose last entry went plays the clip, at the cost of its handles.
- Suites: `tests/test_avatar_hands.lua` (headless, both test models: a desktop body's hand at its point and the other on the clip, two hands with the elbows out, a request removed fading back, curls, a hand pose, precedence, no rig without a request), `vr/avatar/tests/test_avatar_solve.lua` (the headset's entry, a game's priority-0 entry under it, leaving VR), `rig/tests/test_avatar_rig.lua`, `fingers/tests/test_avatar_fingers.lua`, `shared/tests/test_avatar_skeleton.lua`.
- The test models, `tests/fixtures/humanoid_mixamo.gltf` (65 joints) and `humanoid_ue.gltf` (81), are generated: a box body on a skeleton shaped as each production rig is, names, centimetres, the armature's 0.01 scale, bone axes, twist bones and metacarpals included, and an `Idle` clip that holds the rest pose, keying every bone's rotation and the hips' translation, as a production model always plays one.
- `shared/ik.lua` (two-bone IK) and `shared/skeleton.lua` (a part's bones for one frame) are functions on plain values, required by `avatar/arms` and by `vr/avatar`'s spine and legs, which depend on `avatar`. `shared/head.lua` (a skeleton's heads and necks, found by name) is required by `avatar/look` and by `hide_head`, which depends on `avatar`.
