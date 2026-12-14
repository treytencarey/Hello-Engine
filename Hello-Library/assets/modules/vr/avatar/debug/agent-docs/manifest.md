---
depends_on: [vr/avatar, avatar/rig, avatar/arms]
conflicts_with: []
exposes: [vr/avatar/debug]
keywords: [avatar, vr, debug, skeleton, gizmos, ik, poles]
---

# vr/avatar/debug

The avatar's solve drawn with Bevy's gizmos, on this client only: each posed bone as a line from the bone above it (fingers in orange), the pose's head and hand targets as spheres turned as they are, and each elbow's pole (`avatar/arms/poles`) as a sphere with a line from its upper arm. Drawn each frame from the body's rig handles (`avatar/rig/bones`), not spawned, so nothing is added to the model and there is nothing to clean up. Client only, never synced: the Avatar panel (`vr/avatar/panel`) puts it on this client's own player.

## Components

- `vr/avatar/debug = { skeleton, targets, poles, others }`, on a body: each part is drawn unless set `false`; `others = true` draws every other body this client draws too, with the same parts (a body carrying its own `vr/avatar/debug` is drawn by its own). Taken off, nothing is drawn.

## Systems

| Schedule | Set | What |
|---|---|---|
| PostUpdate (client), after `TransformSystems.Propagate` | `vr/avatar/debug/draw` | Polls (motion). For each carrier, its own body and, with `others`, every body with `vr/avatar` and a rig's handles: the parts it asks for. A body another client sees as the clip alone is drawn too |

## Notes

- A bone's line runs from its parent bone, when that bone has a handle too and is not the `Top` handle's (the armature): 59 lines on the Mixamo test model, 40 of them fingers.
- No suite: Bevy's gizmo buffer cannot be read back from Lua. The panel's suite (`panel/tests/test_avatar_panel.lua`) covers what puts it on and takes it off.
