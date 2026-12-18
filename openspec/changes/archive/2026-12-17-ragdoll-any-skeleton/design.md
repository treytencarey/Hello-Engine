## Context

`avatar/ragdoll` today plans its bodies from `avatar/rig` roles and sizes each capsule from `tune.radius[<role>]` in metres (`client/init.lua`, the start system). Lua can read `SkinnedMesh.joints`; with the new engine build it also reads `Mesh:attribute(name)` and `Assets<SkinnedMeshInverseBindposes>:get(handle)`.

## Decisions

- **Bones from the skin.** The joints of every `SkinnedMesh` under the body's model, joined by their parent links.
- **The analysis, once per mesh asset**, cached in a Lua resource keyed by the mesh's asset path:
  - Each vertex goes to its dominant joint (largest weight), turned into that joint's space by its inverse bind pose.
  - **Which bones get a body:** a joint gets one when it holds at least 2% of the model's vertices and its bone is at least 4% of the model's height long. Otherwise its vertices join its parent's, so fingers lengthen the forearm. A cap of 24 bodies merges the smallest first.
  - **The capsule:** from the joint to its heaviest child joint, or at a leaf to the far end of its vertices. Its radius is the 90th percentile of its vertices' distances from that segment, its ends trimmed to their span, its near cap inset as today.
  - **Fallback** with no mesh data (no main-world data, no weights): capsules to each child, radius 0.25 of the bone's length.
- **Joints:**
  - The default is a spherical impulse joint at the child's origin, cone ±`tune.cone` (0.9 rad) about each axis from the pose it went limp in, contacts off per pair.
  - When `avatar/rig` is ready, each body at a rig role takes today's joint for that role: revolute elbows and knees about the rig's `bend`, the ball limits elsewhere.
  - `tune.joints[<bone name>]` overrides any bone.
- **Carried over:**
  - the request;
  - collisions (the group out of the body's own filters while limp; `solid = false` sets none);
  - the writer last in PostUpdate;
  - between-bones held as they went limp, the rest at the clip's pose;
  - the fade over `avatar.fade.out_time`, or `tune.fade` without `avatar`;
  - every body starting with the character's rotation.
- **Removed:** the per-role radius table and `avatar/ragdoll/palm`, which the merge covers.
- **Cost:** under 50 ms of analysis for the Mixamo fixture, printed by a suite; above that on production models, a Rust helper is a follow-up.

## Built

What the implementation does where it differs from the decisions above, and why:

- **The engine's reads.** `mesh:attribute(Mesh.ATTRIBUTE_POSITION)` (and `ATTRIBUTE_JOINT_INDEX`, `ATTRIBUTE_JOINT_WEIGHT`), each answer `{ <format> = { ... } }`, through `Assets<Mesh>:get_mut`: `get` answers plain data with no methods. The mesh is then marked changed and sent to the GPU once more, once per model.
- **The cache** is per model, keyed by its meshes' assets and the tuning that chooses and shapes the bodies. A body tuned otherwise is planned again. It is a Lua resource (`avatar/ragdoll/plans`), not the "Lua resource keyed by the mesh's asset path" as a module table: a module-level table empties on a hot reload, which the mod standard forbids.
- **Hot reload.** A reload takes the physics bodies the mod spawned, and a body still limp gets new ones from the kept plan, where its bones lie. Its top bone's place for the fade back (`held.rest`) is kept from the earlier start whenever `held` stands, not only during a fade, or the fade after a reload would leave the hips where they fell.
- **Bones by name.** The skeleton is gathered by bone name, and the bone above each is found by Bevy's ancestor walk. The first build used tables keyed by entity and a hand walk up `ChildOf`, and the standard forbids both.
- **The thresholds** are `share` 0.01 and `min_length` 0.08 of the model's longest extent, with `turn` 0.8 rad: a bone half that long keeps a body where it turns past it. On the Mixamo test model every bone carries 48 of 2808 vertices (1.7%), so at 2% the forearms would merge away. At 4% the spine splits into three bodies, the neck and toes get bodies, and the torso folds like a chain. The turn rule exists because a foot merged into a shin made the shin 0.21 m thick. The result is fifteen bodies: hips with the lower spine, chest, head, and on each side clavicle, upper arm, forearm (hand and fingers), thigh, shin and foot.
- **The capsule's line** runs to the body below that it continues straightest to; of children about as straight, the heaviest; at a top, the heaviest. "The heaviest child joint" pointed the chest at a clavicle and an upper arm at its twist bone.
- **Extra capsules** (`avatar/ragdoll/shape`, a child collider of the body). A merged branch whose vertices lie outside the body's capsule gets a capsule of its own on the same body; one lying within joins the line. One capsule round a forearm, hand and fingers was 0.08 to 0.12 m thick, or else left the thumb 2 to 6 cm under the floor.
- **Both capsule ends** stop at their joints. A cap reaching past a joint touched the next body's siblings (the hips' cap into the clavicles).
- **A top carrying less than `share`** with one bone below is passed over, so an Unreal `root` on the floor gets no body. The Unreal test model still keeps `root`, because its joint boxes put vertices there and on its IK bones.
- **The fade back** takes a top bone's translation to where it stood as the body first went limp (`held.rest`). A clip that turns the bones but doesn't move them never puts it back.
- **The cost** is about 10 ms on the Mixamo test model (8 to 10 ms in the suite) after the hot loops went to plain numbers. With them in vector tables it was 20 to 60 ms.
- **Components.** `avatar/ragdoll/of` carries `bone`, `role` (where the rig knows it), `top`, `above`, `tip`, `radius`, `hinge` and `limits`. `avatar/ragdoll/held` carries the skin's `bones`, `rest` and `plan` (source, ms, bodies) and stays until the fade back ends.

### Added during implementation: the model's own joint limits

Added at the owner's request, so a custom model brings its joints with it instead of a game naming each bone in `tune.joints`.

- **Where they live.** `avatar/ragdoll/joint` on a bone. It has the same form as a `tune.joints` entry: `{ axis, limits }` for a hinge, or `{ x, y, z }` for a ball. An artist sets it as a Blender custom property on the bone, and it is exported as the node's glTF extras.
- **How it is read.** The component comes first: a mod's, or `gltf/mod_registry`'s copy of the extras. Otherwise the ragdoll reads the extras' key itself, with `dkjson`, as `gltf/mod_registry` does. A model then needs no carrier tag for its limits to apply. A value of the wrong form is passed over.
- **Which limits win.** `tune.joints`, then the model's, then the rig role's preset, then the cone. The game stays in charge, and the model's own beats the library's humanoid guesses.
- **Hinges from rest.** A hinge's limits are measured from the bone's rest pose against the bone above (`Plan.fold`), with rest taken from the first skin's bind pose (`body.rest`). This matches Blender's Limit Rotation. Before, limits ran from the pose the bone went limp in, which shifted a crouched hock's whole range by the crouch. The `tune.joints` hinges change the same way, as no game uses them yet. A plan from the skeleton has no bind pose, so its hinge limits still run from the limp pose.
- **Balls stay where they went limp.** Ball limits still run from the pose the bone went limp in, because each joint's frames meet unturned. Taking them from rest needs the joint's frames turned to the rest pose (Rapier's local bases), and that can come later.
- **Not done:** body choices on a bone (no body, a thickness), the standard `OMI_physics_joint` extension, and limits from the clips' range of motion. The last two need engine work.

## Risks / Trade-offs

- A humanoid the rig can't read falls with generic cones; knees may bend sideways.
- A bone weighted to a thin rim (a cape) gets a wide, flat body; the percentile and `tune.joints` limit it.
- A many-boned creature hits the cap and merges, smallest first, so the trunk keeps its bodies.
