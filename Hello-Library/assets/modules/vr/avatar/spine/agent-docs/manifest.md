---
depends_on: [vr/avatar, avatar, avatar/rig]
conflicts_with: []
exposes: [vr/avatar/spine]
keywords: [avatar, vr, spine, hips, neck, head, headset, lean]
---

# vr/avatar/spine

The hips, spine, neck and head of a tracked body, from the tracked head alone. Turning the whole body with the headset makes it spin at every glance, and turning only the head makes an owl, so the head's turn from the body is split into yaw and the rest, each shared down the spine within limits. The hips hang below the head along the world's up, held no higher than at rest and within the planted feet's reach (`vr/avatar/legs/hold`). It reads the bones through the body's rig handles (`avatar/rig/bones`, those with `avatar/rig/spine`) and writes only their `Transform`. Client only, never synced: `vr/avatar` adds it with the first tracked pose and takes it off with itself. It poses the torso `avatar`'s arms reach from, so its system is in `avatar`'s set `avatar/torso`.

## Components

- `vr/avatar/spine = { yaw_share, pitch_share, neck_yaw, neck_pitch }`, on the body. A game sets its own by putting the component on the body before it is tracked; `vr/avatar` adds one only when there is none.

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `yaw_share`, `pitch_share` | `{ Spine, Chest, UpperChest, Neck, Head }`: how much of the head's turn from the body each joint takes, shared out over the joints a rig has | yaw 0.10, 0.15, 0.15, 0.25, 0.35; pitch 0.05, 0.08, 0.12, 0.25, 0.50 |
  | `neck_yaw` | radians the head may turn from the body. `vr/avatar`'s pose turns the body past it | 55° |
  | `neck_pitch` | radians the head may nod or tilt from the body | 45° |

## Systems

| Schedule | Set | What |
|---|---|---|
| PostUpdate (client), after `vr/avatar/legs/plan`, `vr/avatar/solve` and Bevy's `AnimationSystems`, before `avatar/arms` and `TransformSystems.Propagate` | `avatar/torso` | Polls (motion: the clip rewrites every bone each frame). For each body `avatar/solver` says is posed this frame, with a pose and a head weight (`vr/avatar/solver`): the hips placed below the head by the rig's `measure.spine_len`, leaning at most a third of it from over the planted feet, between the legs' `low` and the lower of their rest height and the feet's reach, unless a crouch clip plays (it holds the hips); the hips turned about the up until their `front` faces the body's yaw; the spine and neck turned by their shares of the head's yaw and of the rest; the head given the headset's rotation through `from_look`; all faded by the head's weight times `vr/avatar.weights.torso`. This client's own head collapses while it is tracked (`vr/avatar.hide_head`) |

## Notes

- A world transform comes from Bevy's `TransformHelper` for the bone the hips hang from, and below it from this system's own writes (`vr/avatar/shared/skeleton.lua`): the helper does not see a write the asking system made.
- Suites: `vr/avatar/tests/test_avatar_solve.lua` (the head's look and the hips' facing, the head collapsing, the hips over the feet), `avatar/shared/tests/test_avatar_skeleton.lua`.
