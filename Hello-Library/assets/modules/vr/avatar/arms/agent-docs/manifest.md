---
depends_on: [vr/avatar, vr/avatar/rig]
conflicts_with: []
exposes: [vr/avatar/arms, vr/avatar/arms/poles]
keywords: [avatar, vr, arms, hands, elbows, controllers, ik, forearm twist]
---

# vr/avatar/arms

The arms of a tracked body: each hand at its controller by two-bone IK from the shoulder, the clavicle leaning toward a hand out of reach, the elbow toward a pole from the head and controller alone, the hand aimed and rolled to the controller, and the hand's roll shared along the forearm. It reads the bones through the body's rig handles (`vr/avatar/rig/bones`, those with `vr/avatar/rig/arm`) and writes only their `Transform`. Client only, never synced: `vr/avatar` adds it with the rig and takes it off with itself. The elbow's tuning is `vr/avatar.elbow` and `max_stretch`, which cross from the server.

## Components

- `vr/avatar/arms = { shoulder_max, twist_share, grip_axes }`, on the body. A game sets its own by putting the component on the body before it is tracked.

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `shoulder_max` | radians a clavicle may lean toward a hand out of reach | 35° |
  | `twist_share` | how much of the hand's roll about the forearm the forearm takes on a rig with no twist bones there; the wrist takes the rest. A rig's own twist bones take it by where they sit (`along`) instead | 0.5 |
  | `grip_axes` | `{ finger, palm }`: a controller's grip pose in its own space, where the fingers point and the right palm's outward normal. The rig's `palm` flips between hands, so the left uses the same axes | Touch: `(0, -1, 0)`, `(1, 0, 0)` |

- `vr/avatar/arms/poles = { left, right, revision }`: last frame's elbow poles, in the world, smoothed by `elbow.stabilize` so the elbow never shivers while the arm never lags; and the rig `revision` they were kept for. This mod's own.

## Systems

| Schedule | Set | What |
|---|---|---|
| PostUpdate (client), after `vr/avatar/spine`, before `TransformSystems.Propagate` | `vr/avatar/arms` | Polls (motion). For each body posed this frame, each arm whose weight (`w_arm_l`, `w_arm_r`) is over 0.001: the clavicle leaned toward a target farther than the arm reaches, up to `shoulder_max`; the elbow placed by IK toward the pole, the upper arm rolled so the elbow folds toward its `bend`; the forearm bent from its rest under the upper arm about that hinge alone; the hand aimed down its length where the controller's fingers point and rolled so its `palm` meets the controller's; the hand's roll about the forearm shared out along the forearm |

## Notes

- Suites: `vr/avatar/tests/test_avatar_solve.lua` (the hands at their controllers on both test models, a lost controller, the elbow's fold, the roll along the forearm and its twist bones).
