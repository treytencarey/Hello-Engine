---
depends_on: [avatar, avatar/rig]
conflicts_with: []
exposes: [avatar/arms, avatar/arms/poles]
keywords: [avatar, arms, hands, elbows, reach, hold, ik, forearm twist]
---

# avatar/arms

The arms of a posable body: each hand at the place its winning request asks (`avatar/solver`'s `left.place` and `right.place`, from `avatar/hands`) by two-bone IK from the shoulder, the clavicle leaning toward a hand out of reach, the elbow toward the request's `elbow` direction or else a pole from the shoulder and the hand alone, the hand aimed and rolled to the request's grip, and the hand's roll shared along the forearm. It reads the bones through the body's rig handles (`avatar/rig/bones`, those with `avatar/rig/arm`) and writes only their `Transform`. Client only, never synced: `avatar` adds it with the rig and takes it off with itself. The elbow's tuning is `avatar.elbow` and `max_stretch`, which cross from the server.

## Components

- `avatar/arms = { shoulder_max, twist_share, grip_axes }`, on the body. A game sets its own by putting the component on the body before its first hand request.

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `shoulder_max` | radians a clavicle may lean toward a hand out of reach | 35° |
  | `twist_share` | how much of the hand's roll about the forearm the forearm takes on a rig with no twist bones there; the wrist takes the rest. A rig's own twist bones take it by where they sit (`along`) instead | 0.5 |
  | `grip_axes` | `{ finger, palm }`: a grip pose (a request's `r`, a controller's) in its own space, where the fingers point and the right palm's outward normal. The rig's `palm` flips between hands, so the left uses the same axes | Touch: `(0, -1, 0)`, `(1, 0, 0)` |

- `avatar/arms/poles = { left, right, revision }`: last frame's elbow poles, in the world, smoothed by `elbow.stabilize` so the elbow never shivers while the arm never lags (a request's `elbow` direction is smoothed the same way); and the rig `revision` they were kept for. This mod's own.

## Systems

| Schedule | Set | What |
|---|---|---|
| PostUpdate (client), after `avatar/solve`, `avatar/torso` and Bevy's `AnimationSystems`, before `TransformSystems.Propagate` | `avatar/arms` | Polls (motion). For each body posed this frame, each hand with a place and a weight (`w_hand_l`, `w_hand_r`) over 0.001: the clavicle leaned toward a target farther than the arm reaches, up to `shoulder_max`; the elbow placed by IK toward the request's `elbow` direction, or the computed pole in the frame of the request's `by` (the way the model faces without one); the upper arm rolled so the elbow folds toward its `bend`; the forearm bent from its rest under the upper arm about that hinge alone; the hand aimed down its length where the grip's fingers point and rolled so its `palm` meets the grip's; the hand's roll about the forearm shared out along the forearm |

## Notes

- Renamed from `vr/avatar/arms`, with its tuning. A world that tuned `vr/avatar/arms`, or `vr/avatar.elbow` and `max_stretch`, now sets `avatar/arms` and `avatar`.
- Suites: `avatar/tests/test_avatar_hands.lua` (a desktop hand at its point, both hands with the elbows out), `vr/avatar/tests/test_avatar_solve.lua` (the hands at their controllers on both test models, a lost controller, the elbow's fold, the roll along the forearm and its twist bones).
