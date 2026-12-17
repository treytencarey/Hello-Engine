## 1. The part

Needs the engine release with the joint builders (`SphericalJointBuilder`, `RevoluteJointBuilder3d`, `ImpulseJoint3d.new`); check with `hello --version` and a one-line script before starting.

- [x] 1.1 `Hello-Library/assets/modules/avatar/ragdoll/client/init.lua` and `shared/init.lua` (the tuning component's defaults): the request, the bodies and joints spawned from the rig's handles on the first entry, linked to the character with `linked_spawn`; the start pose and velocity; collision groups and `solid`.
- [x] 1.2 The bone writer, in PostUpdate after `avatar/arms` and `avatar/fingers`, before `TransformSystems.Propagate`, from the hips down; the end: last pose kept, bodies despawned, fade back over `avatar.fade.out_time`.
- [x] 1.3 `Hello-Library/assets/modules/avatar/client/init.lua`: attach brings the rig for an `avatar/ragdoll` entry; removal of `avatar` takes the part's bodies.
- [x] 1.4 Joints are `ImpulseJoint3d` throughout (design); on the test model a body dropped standing comes to rest within 2 s; each forearm carries its hand's collider.

## 2. Documents and suites

- [x] 2.1 `avatar/ragdoll/agent-docs/manifest.md` (components, tuning table, systems, the PostUpdate order); `avatar` and `avatar/rig` manifests name it.
- [x] 2.2 `avatar/ragdoll/tests/test_ragdoll.lua`, headless, on the Mixamo test model `avatar/tests` uses: limp from standing (hips below 0.4 m and still within 2 s, no bone 2 cm under the floor); a walking body falls forward; a second copy with no request plays its clip; the body's own capsule doesn't push it; `solid = false` falls through the floor; removal fades back within 1 cm and leaves no body; despawn leaves no body; a hand request on a limp body loses.

Acceptance: the master `avatar-ragdoll` spec's library scenarios pass; every `avatar`, `avatar/*`, `vr/avatar` and `player` suite still passes.
Validate: from `Hello-Library/`, `hello --script modules/avatar/ragdoll/tests/test_ragdoll.lua --host --headless`; then `hello --script modules/avatar/tests/test_avatar_hands.lua --host --headless` and the other avatar and player suites.
