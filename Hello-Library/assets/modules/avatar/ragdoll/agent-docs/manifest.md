---
depends_on: [avatar, avatar/rig]
conflicts_with: []
exposes: [avatar/ragdoll, avatar/ragdoll/tune, avatar/ragdoll/of, avatar/ragdoll/bodies, avatar/ragdoll/palm, avatar/ragdoll/held, avatar/ragdoll/clip, avatar/ragdoll/fade]
keywords: [avatar, ragdoll, limp, death, down, knocked out, physics body, joints, fall]
---

# avatar/ragdoll

A limp body. While any asker holds an entry in a body's `avatar/ragdoll`, its limbs follow jointed physics bodies spawned where its bones stood, over the clip and every other avatar part (hand requests, a headset's pose). When the last entry goes, the bones fade back to the clip and the physics bodies are despawned. It reads the bones through the body's rig handles (`avatar/rig/bones`) and writes only their `Transform`. It runs on the client only and is never synced: each client writes its own request from synced state, as `avatar/hands` works. The first entry brings the rig through `avatar/attach`.

## Components

- `avatar/ragdoll = { [<asker>] = { solid } }`, on the body: standing requests. Each asker writes and removes its own key. A body with any entry is limp. `solid = false` in any entry lets the physics bodies fall through the world (a final death); otherwise they collide with it.
- `avatar/ragdoll/tune`, on the body, added with the first request where there is none, so a game's own tuning stays. The defaults are in `shared/init.lua`:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `group` | the collision group the physics bodies are members of. While limp, the body's own `CollisionGroups3d` leaves it out of its filters, so the ragdoll does not hit its own capsule | `"GROUP_32"` |
  | `radius` | `{ Hips, Spine, Head, Hand, UpperArm, LowerArm, UpperLeg, LowerLeg }`: each capsule's radius, in metres. `Spine` is the torso's, from the spine's head to the neck's. `Hand` is the ball over a hand whose fingers the rig did not find | 0.11, 0.11, 0.1, 0.05, 0.045, 0.04, 0.065, 0.05 |
  | `density` | kilograms per cubic metre of every collider | 1000 |
  | `damping` | `{ linear, angular }`: how fast the physics bodies lose speed and spin | 0.5, 4 |
  | `limits` | `Spine`, `Head`, `UpperArm`, `UpperLeg = { x, y, z }`: radians each way a ball joint turns from the pose it went limp in, about the body's right, up and forward, each `{ min, max }`. `LowerArm`, `LowerLeg = { min, max }`: radians an elbow or knee folds, 0 straight | Spine ±1.3, ±0.9, ±0.9; Head ±1.3, ±1.4, ±1.1; UpperArm ±1.8, ±1, ±1.8; UpperLeg ±1.6, ±0.4, ±0.7; LowerArm 0 to 2.5; LowerLeg 0 to 2.4 |

- `avatar/ragdoll/of = { entity, role, offset, tip, group }`: on each physics body, a relationship to the limp body (`avatar/ragdoll/bodies`) with `linked_spawn`, so a despawned body takes its physics bodies. `role` is the rig role whose bone follows it, `offset` the bone's rotation in the physics body's space, `tip` the next joint in its space (the far end of its capsule), and `group` the collision group it was spawned for. This mod's own.
- `avatar/ragdoll/palm = { entity }`: a collider over a hand, a child of its forearm's physics body, so it moves and is despawned with it. It is a box round the wrist and the finger bones as the clip lays them, in the hand's space, padded by a finger's thickness, or a ball halfway along a hand with no fingers found. It keeps the hand, which has no physics body of its own, on the floor rather than through it. This mod's own.
- `avatar/ragdoll/held = { revision, rot }`: the local rotation of each bone between two physics bodies (a clavicle, the chest, the neck) as the body went limp, held so the joints meet where the bones do. This mod's own.
- `avatar/ragdoll/clip = { revision, rot }`: while a request stands, the local rotation the clip gave each bone this frame, read before any part poses it. The writer puts each bone with no physics body back at it (hands, feet, fingers, twist bones), and the start lays each hand's collider from it. Removed when the limp ends. This mod's own.
- `avatar/ragdoll/fade = { left, revision, from }`: after the last entry goes, the seconds still to go and each bone's local pose (`rotation`, and `translation` on the hips) as the body was last limp. This mod's own.

## Systems

| Schedule | Set | What |
|---|---|---|
| First (client) | `avatar/ragdoll/init` | On an added `avatar/ragdoll`: `avatar/ragdoll/tune` where there is none |
| First (client) | `avatar/ragdoll/removed` | On `avatar/ragdoll` removed from a body that stays: its physics bodies despawned at once, with no fade, the ragdoll's group let back into the body's filters, `avatar/ragdoll/clip` taken off |
| Update (client) | `avatar/ragdoll/start` | On a changed request, rig or tuning, or an added clip snapshot. While limp: each physics body's and palm's groups set to `{ tune.group, "ALL" }`, or `NONE` when an entry says `solid = false`. Otherwise, once the rig is ready and the clip has been read: a dynamic capsule per role (hips, torso, head, upper and lower arms and legs: eleven) where its bone stood, with the character's rotation and linear velocity; each capsule's near cap inset so it does not reach into bodies it is not joined to; a palm on each forearm; each body joined to the one above it by an `ImpulseJoint3d`, a revolute joint for an elbow or knee about the way the rig says it bends, a spherical one elsewhere, with contacts off between the pair; the ragdoll's group taken out of the character's own filters; `avatar/ragdoll/held` written |
| PostUpdate (client), after Bevy's `AnimationSystems`, before `avatar/solve`, `vr/avatar/pose/write`, `vr/avatar/hands` and `vr/avatar/grow` | `avatar/ragdoll/clip` | Polls (motion: the clip rewrites every bone each frame). On a body with an entry: every handled bone's local rotation into `avatar/ragdoll/clip` |
| PostUpdate (client), after `avatar/solve`, `avatar/torso`, `avatar/arms`, `avatar/fingers`, `vr/avatar/legs` and `AnimationSystems`, before `TransformSystems.Propagate` | `avatar/ragdoll` | Polls (motion). Last of the avatar's parts, from the hips down. A limp body posed this frame: the hips placed at their physics body, each bone with a physics body turned as it is, the bones between held, every other handled bone put back at the clip's rotation. The last entry gone: the pose kept in `avatar/ragdoll/fade`, the physics bodies despawned, the group let back, the clip snapshot taken off. Fading: each bone blended from the kept pose to what the clip and the parts give it over `avatar.fade.out_time` |

The avatar's PostUpdate order is `avatar/solve`, then `avatar/torso`, then `avatar/arms` and `avatar/fingers`, then `avatar/ragdoll`, then `TransformSystems.Propagate`. Running last is how the ragdoll outranks every other pose.

## Use

On each client that draws the body, from synced state (Backrooms' `death/down`):

```lua
-- limp
commands:entity(body):entry("avatar/ragdoll"):or_default():and_modify(function(r)
    r.death = {}
end)

-- the final death: through the floor
commands:entity(body):entry("avatar/ragdoll"):and_modify(function(r) r.death = { solid = false } end)

-- up again: take the key out, and the body fades back to its clip
commands:entity(body):entry("avatar/ragdoll"):and_modify(function(r) r.death = nil end)
```

## Notes

- Take your key out to end a limp. Removing the whole component ends it with no fade, for every asker.
- Joints are `ImpulseJoint3d`, not multibody joints. Rapier 0.31's multibody joints ignore a velocity written on a link (generalized coordinates start at zero, so the body could not keep its walk), and despawning a multibody leaves stale entries that panic at `multibody_joint_set.rs:218`. The cost: impulse joints stretch a few centimetres on impact and hold within millimetres at rest.
- Joints are built through Rapier's builders (`SphericalJointBuilder`, `RevoluteJointBuilder3d`), as core-v3's `joint-forms` chose; the table forms the design names are refused.
- Every physics body starts with the character's rotation, its capsule turned inside it, so each joint's frames meet unturned and its limits are about the pose it went limp in.
- Physics bodies collide with each other, a ragdoll's own included, other than a joined pair. The narrow radii and the inset near caps keep crossing limbs from jittering, and the suite checks that the body comes to rest.
- Only the character's own entity's filters are narrowed. A game whose body has colliders on other entities leaves `tune.group` out of their filters itself.
- A far body (past `avatar.detail.body`, or unseen) still simulates, but its bones are left to the clip.
- `tests/test_ragdoll.lua` (headless, the Mixamo test model): limp from standing comes to rest low with no bone under the floor; a walking body falls forward; the copy with no request plays its clip; its own capsule does not push it; `solid = false` falls through the floor; removal fades back within 1 cm and leaves no body; despawn leaves no body; a hand request closing the fingers loses on a limp body.
