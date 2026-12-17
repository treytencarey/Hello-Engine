## Context

`avatar/rig` gives each found bone a handle with `role`, `dir`, `len`, rest pose and `up`, linked to the bone and to the body by relationships with `linked_spawn`. The avatar parts pose bones in PostUpdate, after Bevy's `AnimationSystems` and before `TransformSystems.Propagate`, ordered by their Lua sets: `avatar/solve`, `avatar/torso`, `avatar/arms`, `avatar/fingers`. Rapier joints are built from Lua with anchors and limits through Rapier's builders, as core-v3's `joint-forms` chose with the owner's approval: `SphericalJointBuilder.new():local_anchor1(a):local_anchor2(b):limits("AngX", { min, max }):build()`, `RevoluteJointBuilder3d.new(axis)...:limits({ min, max }):build()`, then `joint:set_contacts_enabled(false)` and `ImpulseJoint3d.new(parent, { SphericalJoint = joint })`. The table forms (`{ SphericalJoint = { local_anchor1, ... } }`) are refused.

## Decisions

- **A part, keyed by asker.** `avatar/ragdoll[<asker>]` follows `avatar/hands`: each asker writes and removes its own key, and nothing is synced. A body with any entry is limp. Tuning goes on a component of the part's own with declared defaults: per-role radius, joint limits, mass, damping, and the collision group the bodies take.
- **Its own bodies, not the bones.** On the first entry, the part spawns one dynamic capsule per role:
  - Roles: `Hips`, `Spine` (or `Chest` when there is no spine), `Head`, and per side `UpperArm`, `LowerArm`, `UpperLeg` and `LowerLeg`.
  - Each capsule runs from the bone's head to the next joint (the torso to the neck, a limb to the next limb's head; the head along its own length), with the role's radius. Its near cap is inset by its radius so it does not reach into bodies it is not joined to (a thigh's top into the torso).
  - Every body starts with the character's rotation, its capsule turned inside it, so each joint's frames meet unturned and its limits are about the pose it went limp in.
  - Each is joined to the body of the role its `up` leads to: a spherical joint for the hips-spine, spine-head, shoulders and hips, and a revolute one for the elbows and knees about the bone's `bend`. Anchors sit at the joint in each body's space, with contacts disabled between the pair.
  - Each body is linked to the character by a relationship with `linked_spawn`, as the rig's handles are, and is not a child of it. Rapier then moves it in world space, and it goes with the character.

  - Each forearm body carries a collider over its hand (`avatar/ragdoll/palm`), a child of it: a box round the wrist and the finger bones as the clip lays them, in the hand's space, padded by a finger's thickness, or a ball on a hand with no fingers found. It keeps the hand, which has no body, on the floor rather than through it. Still eleven bodies.

  Making the bones themselves rigid bodies was rejected. Bevy's animation and the physics writeback would both write their Transforms in PostUpdate with no order between them, and the bones belong to the model's scene.
- **The bones, last.** A Lua system in PostUpdate, after `avatar/arms` and `avatar/fingers`, before propagation, writes each limb bone's local Transform from its physics body's world pose and its parent bone's world pose this frame. It goes through Bevy's methods, as the other parts do. It runs from the hips down. The bones between two bodies (a clavicle, the chest, the neck) are held at the local rotation they had as the body went limp, so the joints meet where the bones do. Every other bone without a body (hands, feet, fingers, twist bones) is put back at the clip's local pose, read each frame while a request stands, after `AnimationSystems` and before any part poses it; the start also lays each hand's collider from it.
- **The start.** The bodies are placed where the bones stand this frame, with the character's linear velocity.
- **Collisions.** The bodies are members of the part's own group (default `GROUP_32`) and filter every group. While limp, the part takes that group out of the character's own `CollisionGroups3d` filters, so the bodies don't hit its capsule, and puts it back at the end (the owner's choice). `solid = false` in any entry sets the bodies' and hand colliders' groups to none.
- **The end.** On the last entry removed, the part keeps each bone's last pose and despawns the bodies. It blends from that pose to the clip's over `avatar.fade.out_time`.
- **Impulse joints.** Every joint is an `ImpulseJoint3d`, the owner's choice (2026-12-16). Multibody joints, the lead's first choice for reduced coordinates, were dropped: Rapier 0.31 ignores a velocity written on a multibody link (its generalized coordinates start at zero, so a walking body cannot keep its speed), and despawning a multibody leaves stale entries that panic at `multibody_joint_set.rs:218`. Check: a body dropped standing comes to rest within 2 s.

## Risks / Trade-offs

- **Joint stretch:** impulse joints stretch a few centimetres on impact and hold within millimetres at rest.
- **Limbs crossing jitter:** contacts between non-adjacent bodies stay on, so radii are kept small, and a suite checks that the body comes to rest.
- **A far body:** past `avatar.detail.body` the bones are not written, but the bodies still simulate. Accepted: it costs only while the body is limp.
- **No rig yet:** the body is posed by its clip until the rig is found, then goes limp from where it stands.
