---
depends_on: [avatar, avatar/rig]
conflicts_with: []
exposes: [avatar/ragdoll, avatar/ragdoll/tune, avatar/ragdoll/of, avatar/ragdoll/bodies, avatar/ragdoll/shape, avatar/ragdoll/joint, avatar/ragdoll/held, avatar/ragdoll/clip, avatar/ragdoll/fade]
keywords: [avatar, ragdoll, limp, death, down, knocked out, physics body, joints, fall, creature, animal, skinned]
---

# avatar/ragdoll

A limp body, for any skinned model: a humanoid, a four-legged animal, a tail. While any asker holds an entry in a body's `avatar/ragdoll`, its bones follow jointed physics bodies spawned where they stood, over the clip and every other part (hand requests, a headset's pose). When the last entry goes, the bones fade back to the clip and the physics bodies are despawned.

The bodies are chosen and shaped from the model's mesh: the skin's joints are the bones, a bone carrying enough of the mesh gets a capsule as thick as the vertices skinned to it, and small bones (fingers, twist bones, tips) merge into the body above. A model with no `avatar` goes limp all the same. On a body whose rig (`avatar/rig`) has read a humanoid, the elbows and knees are hinges and the other joints take anatomical limits; elsewhere each joint is a cone. A model can carry its own limits on its bones (`avatar/ragdoll/joint`, a Blender custom property), and a game can set any bone's. The mod writes only the bones' `Transform`. It runs on the client only and is never synced: each client writes its own request from synced state, as `avatar/hands` works. On an avatar, the first entry brings the rig through `avatar/attach`.

## Components

- `avatar/ragdoll = { [<asker>] = { solid } }`, on the body: standing requests. Each asker writes and removes its own key. A body with any entry is limp. `solid = false` in any entry lets the physics bodies fall through the world (a final death); otherwise they collide with it.
- `avatar/ragdoll/tune`, on the body, added with the first request where there is none, so a game's own tuning stays. The defaults are in `shared/init.lua`:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `group` | the collision group the physics bodies are members of. While limp, the body's own `CollisionGroups3d` leaves it out of its filters, so the ragdoll does not hit its own capsule | `"GROUP_32"` |
  | `share` | the least part of the model's vertices a bone carries (its own and those merged into it) to have a body of its own | 0.01 |
  | `min_length` | the least length a bone has to have a body of its own, as a part of the model's longest extent at bind. A bone's length runs from its head to the joint it continues to, or at a leaf to the far end of its vertices | 0.08 |
  | `turn` | radians a bone turns from the bone above past which half `min_length` will do (a foot under a shin, a clavicle off the chest) | 0.8 |
  | `max_bodies` | the most bodies; past it, the body carrying fewest vertices joins the one above, again and again | 24 |
  | `percentile` | how much of a body's vertices its capsule takes in: its radius is that percentile of their distances from its line | 0.9 |
  | `density` | kilograms per cubic metre of every collider | 1000 |
  | `damping` | `{ linear, angular }`: how fast the physics bodies lose speed and spin | 0.5, 4 |
  | `cone` | radians each way a joint with nothing else to go by turns, about each axis, from the pose it went limp in | 0.9 |
  | `fade` | seconds the bones take back to the clip on a body with no `avatar`, which has its own `fade.out_time` | 0.4 |
  | `limits` | by rig role, its side left off, on a body whose rig is ready. `Spine`, `Head`, `Shoulder`, `UpperArm`, `Hand`, `UpperLeg`, `Foot = { x, y, z }`: radians each way a ball joint turns from the pose it went limp in, about the body's right, up and forward, each `{ min, max }`. `LowerArm`, `LowerLeg = { min, max }`: radians an elbow or knee folds, 0 straight, about the way the rig says the limb bends. `Chest` and `UpperChest` take `Spine`'s, `Neck` takes `Head`'s | Spine ±1.3, ±0.9, ±0.9; Head ±1.3, ±1.4, ±1.1; Shoulder ±0.4, ±0.4, ±0.5; UpperArm ±1.8, ±1, ±1.8; Hand ±1.2, ±0.6, ±1; UpperLeg ±1.6, ±0.4, ±0.7; Foot ±0.8, ±0.3, ±0.4; LowerArm 0 to 2.5; LowerLeg 0 to 2.4 |
  | `joints` | `{ [<bone name>] = <limits, as `avatar/ragdoll/joint` takes them> }`: a game's own, over the model's and everything above (see Joints) | none |

- `avatar/ragdoll/joint = { axis, limits } | { x, y, z }`, on a bone: the model's own limits for the joint joining its body to the body above (see Joints). Set by a model as a custom property on the bone, which reaches the ragdoll as glTF extras, or put there by a mod; read when the body goes limp.
- `avatar/ragdoll/of = { entity, bone, role, top, above, offset, tip, radius, hinge, limits, group }`: on each physics body, a relationship to the limp body (`avatar/ragdoll/bodies`) with `linked_spawn`, so a despawned body takes its physics bodies. `bone` is the name of the bone that follows it, `role` its rig role where the rig has read it, `top` true on a body with none above it (its bone is placed there too), `above` the bone of the body it is joined to, `offset` the bone's rotation in the physics body's space, `tip` the far end of the bone's span in its space (its head is the body's origin), `radius` its capsule's in metres, `hinge` the axis of a hinge in the space of the body above, `limits` that hinge's `{ min, max }` in radians from where it went limp, and `group` the collision group it was spawned for. This mod's own.
- `avatar/ragdoll/shape = { entity }`: a capsule more on a physics body, a child of it, so it moves and is despawned with it: a merged branch of bones whose vertices lie outside the body's own capsule (a thumb on a forearm's body). This mod's own.
- `avatar/ragdoll/held = { bones, rot, rest, plan }`, from the start until the fade back ends: `bones`, the skin's joints parents first (`{ entity, name, up }`); `rot`, the local rotation of each bone between two physics bodies (a clavicle, the chest, the neck) as the body went limp, held so the joints meet where the bones do; `rest`, each top bone's local translation as the body first went limp, where the fade back takes it; `plan = { source, ms, bodies }`, whether the bodies came from the `"mesh"` or the `"skeleton"`, the analysis's time and how many there are. This mod's own.
- `avatar/ragdoll/clip = { rot }`: while a request stands, the local rotation the clip gave each bone this frame, read before any part poses it. The writer puts each bone with no physics body back at it (hands, feet, fingers, twist bones). Removed when the limp ends. This mod's own.
- `avatar/ragdoll/plans`, a Lua resource made with the first request: each model's plan by its meshes' assets and the tuning that chooses and shapes its bodies, so a model is analysed once a session and not again after a reload. This mod's own.
- `avatar/ragdoll/fade = { left, time, from }`: after the last entry goes, the seconds still to go and all of them, and each bone's local pose (`rotation`, and `translation` on a top bone) as the body was last limp. This mod's own.

## The bodies

The analysis (`shared/plan.lua`, plain math) runs once per model, keyed by its meshes' assets and the tuning, and is kept for the session in `avatar/ragdoll/plans`:

1. Each vertex goes to its dominant joint (largest weight), turned into that joint's space by the skin's inverse bind pose and back out by the joint's bind pose of the first skin that has it, so every mesh of the model lies in one space.
2. Children first, a bone keeps a body when it carries at least `share` of the vertices and is at least `min_length` long (half that where it turns past `turn`). A bone at least `min_length` long that runs on to a bone with a body keeps one at any share, so the body above never reaches past the joint between them (an upper arm skinned mostly to its twist bones). Otherwise its vertices join the bone above. A top carrying less than `share`, with one bone below it (an Unreal `root` on the floor), is passed over. Past `max_bodies`, the body carrying fewest joins the one above.
3. Each body's capsule runs from its bone's head to the body below that it continues straightest to (at a top, the heaviest); a body with none below runs toward the joint ahead, or its vertices' middle, as far as its vertices go. Its line takes in the merged bones it runs straight on through (a hand and its middle finger past a forearm). Its radius is the `percentile` of those vertices' distances from that line. A merged branch off the line joins it when its vertices lie within that capsule (the fingers beside the middle one), and otherwise gets an `avatar/ragdoll/shape` capsule of its own on the same body (a thumb).
4. Each capsule fills its span with its rounded ends at the joints, so it reaches no body it is not joined to past either joint.

With no vertex data in the main world (a mesh kept for the GPU only) or no weights, the plan comes from the skeleton as it stands: a body on each bone long enough with a child, a quarter as thick as it is long. A mesh is read in place through `Assets<Mesh>:get`, which marks nothing changed. Its attributes cross packed, a string of their numbers little-endian (`{ Float32x3 = s }` for positions, `{ Uint16x4 = s }` for joint indices, `{ Float32x4 = s }` for weights); the mod unpacks each into a table a vertex, the form the planner takes, and a mesh in another format is planned from the skeleton. On the Mixamo test model (2808 vertices, 65 joints) the analysis takes about 10 ms; the four-legged suite prints it and fails past 50 ms.

## Joints

Each body's joint to the body above takes the first of:

1. the game's `tune.joints[<bone name>]`;
2. the model's own, `avatar/ragdoll/joint` on the bone: the component where there is one (a mod's, or `gltf/mod_registry`'s from the extras), else the key in the bone's glTF extras, read straight, so the model needs nothing more;
3. on a body whose rig is ready, a revolute elbow or knee about the way the rig says the limb bends, or the role's ball limits from `tune.limits`;
4. a cone of `tune.cone` each way.

Limits come in two forms. A hinge `{ axis, limits = { min, max } }` turns about `axis`, in the bone's own space (a list of three or `{ x, y, z }`), `limits` radians from the bone's rest pose against the bone above it, as Blender's Limit Rotation reads them. A model that goes limp already turned (a crouch) keeps that range; a pose past the limits starts at the nearer one. On a plan from the skeleton (no mesh read) the rest is unknown and the limits are from where it went limp. A ball `{ x, y, z }` takes each axis's `{ min, max }`, radians from where it went limp about the bone's right, up and forward; an axis left out is the cone's. A value that is neither (a missing axis, a min past its max) is passed over, to the next source.

## Systems

| Schedule | Set | What |
|---|---|---|
| First (client) | `avatar/ragdoll/init` | On an added `avatar/ragdoll`: `avatar/ragdoll/tune` where there is none, and the `avatar/ragdoll/plans` resource where there is none |
| First (client) | `avatar/ragdoll/removed` | On `avatar/ragdoll` removed from a body that stays: its physics bodies despawned at once, with no fade, the ragdoll's group let back into the body's filters, `avatar/ragdoll/clip`, `held` and `fade` taken off |
| Update (client) | `avatar/ragdoll/solid` | On a changed request with physics bodies: each body's and extra capsule's groups set to `{ tune.group, "ALL" }`, or `NONE` when an entry says `solid = false` |
| Update (client) | `avatar/ragdoll/start` | Polls the bodies with an entry and no physics bodies: once the model's skinned meshes and their inverse bind poses are there (and on a body with a rig, once it has looked), the plan (above); a dynamic capsule per planned bone where it stood, with the character's rotation and linear velocity, its extra capsules as children; each joined to the body above by an `ImpulseJoint3d` with contacts off between the pair, its limits as Joints says; the ragdoll's group taken out of the character's own filters; `avatar/ragdoll/held` written |
| PostUpdate (client), after Bevy's `AnimationSystems`, before `avatar/solve`, `vr/avatar/pose/write`, `vr/avatar/hands` and `vr/avatar/grow` | `avatar/ragdoll/clip` | Polls (motion: the clip rewrites every bone each frame). On a body with an entry and `held`: every bone's local rotation into `avatar/ragdoll/clip` |
| PostUpdate (client), after `avatar/solve`, `avatar/torso`, `avatar/arms`, `avatar/fingers`, `vr/avatar/legs` and `AnimationSystems`, before `TransformSystems.Propagate` | `avatar/ragdoll` | Polls (motion). Last of every part, parents first. A limp body posed this frame: each top bone placed at its physics body, each bone with a physics body turned as it is, the bones between held, every other bone put back at the clip's rotation. The last entry gone: the pose kept in `avatar/ragdoll/fade`, the physics bodies despawned, the group let back, the clip snapshot taken off. Fading: each bone blended from the kept pose to what the clip and the parts give it, a top bone to its place in `held.rest`, over `avatar.fade.out_time` or `tune.fade`; then `fade` and `held` taken off |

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

A creature with no `avatar` asks the same way. A model gives a joint its own limits with a custom property on the bone in Blender, named `avatar/ragdoll/joint`, exported with the glTF (Include, Custom Properties). For a hock folding back to 1.2 rad and forward to 0.3 from rest:

```json
{ "axis": [1, 0, 0], "limits": [-1.2, 0.3] }
```

A game overrides any bone by name:

```lua
commands:entity(dog):insert({ ["avatar/ragdoll/tune"] = {
    joints = { tail_a = { x = { -0.3, 0.3 }, y = { -1.2, 1.2 }, z = { -0.3, 0.3 } } },
} })
```

## Notes

- Take your key out to end a limp. Removing the whole component ends it with no fade, for every asker.
- The number of bodies follows the model: eleven to fifteen on a humanoid of ordinary proportions, and on the Mixamo test model fifteen (hips with the lower spine, chest, head, each clavicle, upper arm, forearm with the hand and fingers, thigh, shin and foot).
- Joints are `ImpulseJoint3d`, not multibody joints. Rapier 0.31's multibody joints ignore a velocity written on a link (generalized coordinates start at zero, so the body could not keep its walk), and despawning a multibody leaves stale entries that panic at `multibody_joint_set.rs:218`. The cost: impulse joints stretch a few centimetres on impact and hold within millimetres at rest.
- Joints are built through Rapier's builders (`SphericalJointBuilder`, `RevoluteJointBuilder3d`).
- Every physics body starts with the character's rotation, its capsule turned inside it, so each joint's frames meet unturned and a ball's limits are about the pose it went limp in; a hinge's are taken back to the bone's rest where the plan knows it (Joints).
- Physics bodies collide with each other, a ragdoll's own included, other than a joined pair. The capsules ending at their joints keep neighbours that are not joined apart, and the suites check that the body comes to rest.
- A humanoid the rig cannot read, with no limits of its own on its bones, falls with cones: its knees may bend sideways. A bone weighted to a thin rim (a cape) gets a wide body; lower `percentile` or a `joints` entry limits it.
- Only the character's own entity's filters are narrowed. A game whose body has colliders on other entities leaves `tune.group` out of their filters itself.
- A far body (past `avatar.detail.body`, or unseen) still simulates, but its bones are left to the clip.
- A reload of the mod takes the physics bodies and extra capsules it spawned. A body still limp gets new ones where its bones lie, from the kept plan, and keeps the place its top bone fades back to (`held.rest`).
- Bones are known by name throughout (the skin's joints, the bone above each through any node between, by Bevy's ancestor walk). A joint with no name is no bone.
- `tests/test_ragdoll.lua` (headless, the Mixamo test model): limp from standing comes to rest low with no bone under the floor and no finger with a body; a walking body falls forward; the copy with no request plays its clip; its own capsule does not push it; `solid = false` falls through the floor; removal fades back within 1 cm and leaves no body; despawn leaves no body; a hand request closing the fingers loses on a limp body; each knee bends about its hinge alone.
- `tests/test_ragdoll_any.lua` (headless, the four-legged test model and its wide copy, `avatar/tests/fixtures/make_quadruped.js`): a model with no `avatar` goes limp and lies still above the floor; the wide copy's bodies are thicker bone for bone; the humanoid's analysis takes under 50 ms; the skeleton's plan with no mesh; released, it fades back over `tune.fade` to where its clip has it; the hind shins' hinges from their glTF extras, from rest on a crouched copy, under a game's `tune.joints` and a mod's component, and settled on their axis within their limits; the fold from rest; a light bone between two bodies keeping its own; a reload while limp spawns the bodies once more, none doubled, keeping the plan and the top bone's place.
