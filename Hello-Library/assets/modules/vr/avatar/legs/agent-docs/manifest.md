---
depends_on: [vr/avatar, avatar, avatar/rig]
conflicts_with: []
exposes: [vr/avatar/legs, vr/avatar/legs/feet, vr/avatar/legs/hold]
keywords: [avatar, vr, legs, feet, knees, steps, stance, ik]
---

# vr/avatar/legs

The legs of a body standing in VR. A headset tracks no feet, so each foot is planted on the body's floor and kept here as a world point: it stays put while the hips sway over it, and steps, one foot at a time, when the head has carried the hips away from it, the body has turned from it, or its leg would overstretch. Each leg is bent by two-bone IK from the hip to its foot. Walking with the stick, jumping and falling are the clip's: the legs fade to it while the body does not stand (`vr/avatar/solver`'s `w_legs`), and are planted again where it left them. It reads the bones through the body's rig handles (`avatar/rig/bones`, those with `avatar/rig/leg`, and the hips' `avatar/rig/spine`) and writes only their `Transform`. Client only, never synced: `vr/avatar` adds it with the first tracked pose and takes it off with itself. The steps' tuning is `vr/avatar.legs`, which crosses from the server.

## Components

- `vr/avatar/legs = { knee_max }`, on the body: radians a knee may bend, which sets how low the hips may go. Default 150°. A game sets its own by putting the component on the body before it is tracked.
- `vr/avatar/legs/feet = { left, right, revision }`: each planted foot `{ at, yaw, step }` (`at` a world point on the floor, `step = { from, to, from_yaw, to_yaw, t }` while it steps), and the rig `revision` they were kept for (a new rig plants them again). This mod's own.
- `vr/avatar/legs/hold = { low, anchor, reach, weight }`: what the spine may do with the hips, written each frame before it. `low`, the lowest the hips may stand (the knees bent to `knee_max`); `anchor`, where they lean from, over the planted feet (none while the legs are the clip's); `reach`, for each planted foot `{ from, foot, length, base }`: hips over a point `p` stand no higher than `base + sqrt(length² - d²)`, `d` the flat distance from `p + from` to `foot`; `weight`, how much the legs hold.

## Systems

| Schedule | Set | What |
|---|---|---|
| PostUpdate (client), after `vr/avatar/solve` and Bevy's `AnimationSystems`, before the spine and `TransformSystems.Propagate` | `vr/avatar/legs/plan` | For each body posed this frame with both legs: a foot not yet planted is planted where the clip has it, and `vr/avatar/legs/hold` is written. While the legs hold nothing (the head untracked, or the body not standing) the feet are forgotten |
| PostUpdate (client), after `avatar/torso` (the spine), before `TransformSystems.Propagate` | `vr/avatar/legs` | Polls (motion). A foot steps (on an arc, `step_time`, `step_height`) to its home under the head when it is more than `step_distance` from it, the body has turned `step_angle` from it, or its leg would overstretch; a foot carried more than twice the leg's length away is planted there. Each leg bent toward its foot, the knee pointing the foot's way and `knee_out` outward, the thigh rolled to its `bend`, the foot at its rest rotation turned to its yaw |

## Notes

- A foot stands on the floor plane under the body (`avatar/solver`'s `floor`): slopes and stairs are not followed.
- Suites: `vr/avatar/tests/test_avatar_solve.lua` (standing, swaying, stepping, turning, bending, handed to the clip and back, a calibration, the crouch).
